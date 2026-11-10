import CoreMotion
import CryptoKit
import Foundation
import TouchpaneLogic

/// Pairs with the Mac and streams device motion to it: 50 Hz samples, sent in batches every 100 ms, oldest first, kept
/// until the Mac acknowledges them (up to 10 s, then the oldest are dropped and counted). A clock exchange every 2 s.
@MainActor @Observable
final class WatchLink {
    enum Phase: Equatable { case idle, streaming, paused }

    var host: String = UserDefaults.standard.string(forKey: "macHost") ?? "" {
        didSet { UserDefaults.standard.set(host, forKey: "macHost") }
    }
    private(set) var isPaired = WatchKeyStore.read() != nil && !(UserDefaults.standard.string(forKey: "macHost") ?? "").isEmpty
    private(set) var phase: Phase = .idle
    private(set) var problem: String?
    private(set) var busy = false
    /// Measured from the samples' own timestamps (spec: check the actual rate, don't assume 50 Hz).
    private(set) var measuredRate: Double = 0
    private(set) var queued = 0
    private(set) var dropped = 0
    private(set) var sent = 0
    private(set) var lastRoundTripMs: Double?
    private(set) var lastAckAt: Date?

    private let motion = CMMotionManager()
    private let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 2
        config.httpMaximumConnectionsPerHost = 1
        config.waitsForConnectivity = false
        return URLSession(configuration: config)
    }()
    private var key: SymmetricKey? = WatchKeyStore.read().map { SymmetricKey(data: $0) }
    private var counter = UserDefaults.standard.integer(forKey: "requestCounter")
    private var pending: [MotionSample] = []
    private var nextSeq = 0
    private var sessionID = UUID().uuidString
    private var lastExchange: ClockSync.Exchange?
    private var loops: [Task<Void, Never>] = []
    private var rateWindow: [Double] = []

    static var uptime: Double { ProcessInfo.processInfo.systemUptime }

    private func url(_ path: String) -> URL? { URL(string: "http://\(host.trimmingCharacters(in: .whitespaces)):\(Wire.port)\(path)") }

    // MARK: pairing

    func pair(code: String) async {
        problem = nil
        busy = true
        defer { busy = false }
        guard let helloURL = url("/hello"), let pairURL = url("/pair") else { problem = "Check the Mac address."; return }
        do {
            let (data, _) = try await session.data(from: helloURL)
            let hello = try JSONDecoder().decode(Wire.Hello.self, from: data)
            guard hello.pairingOpen else { problem = "Pairing is closed. On the Mac, choose Pair a Watch."; return }
            let watchNonce = Pairing.newNonce()
            let body = Wire.PairRequest(macNonce: hello.macNonce, watchNonce: watchNonce,
                                        proof: Pairing.proof(code: code, macNonce: hello.macNonce, watchNonce: watchNonce))
            var request = URLRequest(url: pairURL)
            request.httpMethod = "POST"
            request.httpBody = try JSONEncoder().encode(body)
            let (_, response) = try await session.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { problem = "Wrong code, or pairing closed."; return }
            let key = Pairing.key(code: code, macNonce: hello.macNonce, watchNonce: watchNonce)
            WatchKeyStore.write(Pairing.keyData(key))
            self.key = key
            isPaired = true
        } catch {
            problem = "Can't reach the Mac at \(host). Same Wi-Fi? (\((error as NSError).code))"
        }
    }

    func forgetMac() {
        pause()
        WatchKeyStore.delete()
        key = nil
        isPaired = false
    }

    // MARK: streaming

    func start() {
        guard phase != .streaming, motion.isDeviceMotionAvailable else {
            if !motion.isDeviceMotionAvailable { problem = "Motion isn't available on this Watch." }
            return
        }
        problem = nil
        sessionID = UUID().uuidString
        nextSeq = 0
        pending = []
        dropped = 0
        motion.deviceMotionUpdateInterval = 1.0 / 50
        // @Sendable: Core Motion calls this on its own queue. Without it the closure inherits the main actor and Swift
        // traps on the first reading (crashed on Start, 10 Nov).
        motion.startDeviceMotionUpdates(using: .xArbitraryZVertical, to: OperationQueue()) { @Sendable [weak self] m, _ in
            guard let m else { return }
            let a = m.attitude.quaternion, r = m.rotationRate, u = m.userAcceleration, g = m.gravity
            let sample = (t: m.timestamp, q: [a.x, a.y, a.z, a.w], rot: [r.x, r.y, r.z], acc: [u.x, u.y, u.z], grav: [g.x, g.y, g.z])
            Task { @MainActor in self?.append(sample) }
        }
        phase = .streaming
        loops = [
            Task { [weak self] in
                while !Task.isCancelled { await self?.sendBatch(); try? await Task.sleep(for: .milliseconds(100)) }
            },
            Task { [weak self] in
                while !Task.isCancelled { await self?.syncClock(); try? await Task.sleep(for: .seconds(2)) }
            },
        ]
    }

    func pause() {
        motion.stopDeviceMotionUpdates()
        loops.forEach { $0.cancel() }
        loops = []
        if phase == .streaming { phase = .paused }
    }

    private func append(_ s: (t: Double, q: [Double], rot: [Double], acc: [Double], grav: [Double])) {
        guard phase == .streaming else { return }
        pending.append(MotionSample(seq: nextSeq, watchUptime: s.t, q: s.q, rot: s.rot, acc: s.acc, grav: s.grav))
        nextSeq += 1
        if pending.count > 500 {  // 10 s at 50 Hz: keep the newest
            dropped += pending.count - 500
            pending.removeFirst(pending.count - 500)
        }
        queued = pending.count
        rateWindow.append(s.t)
        if let first = rateWindow.first, s.t - first > 2 {
            rateWindow.removeAll { s.t - $0 > 2 }
            measuredRate = Double(rateWindow.count - 1) / max(0.001, (rateWindow.last ?? s.t) - (rateWindow.first ?? s.t))
        }
    }

    private func sendBatch() async {
        guard !pending.isEmpty else { return }
        let samples = Array(pending.prefix(25))
        let batch = MotionBatch(session: sessionID, sentAt: Self.uptime, samples: samples)
        guard let body = try? JSONEncoder().encode(batch),
              let data = await signedPost("/batch", body: body),
              let ack = try? JSONDecoder().decode(BatchAck.self, from: data) else { return }
        let before = pending.count
        pending.removeAll { $0.seq <= ack.through }
        sent += before - pending.count
        queued = pending.count
        lastAckAt = .now
    }

    private func syncClock() async {
        let t0 = Self.uptime
        guard let body = try? JSONEncoder().encode(Wire.TimeRequest(t0: t0, last: lastExchange)),
              let data = await signedPost("/time", body: body),
              let reply = try? JSONDecoder().decode(Wire.TimeReply.self, from: data) else { return }
        let exchange = ClockSync.Exchange(t0: t0, t1: reply.t1, t2: reply.t2, t3: Self.uptime)
        lastExchange = exchange
        lastRoundTripMs = exchange.roundTrip * 1000
    }

    /// Signs and posts; nil on any failure (shown as the problem line).
    private func signedPost(_ path: String, body: Data) async -> Data? {
        guard let key, let target = url(path) else { return nil }
        counter = max(counter + 1, Int(Date().timeIntervalSince1970 * 1000))  // always increasing, even after a reinstall
        UserDefaults.standard.set(counter, forKey: "requestCounter")
        let signature = RequestSignature.sign(method: "POST", path: path, body: body,
                                              time: Date().timeIntervalSince1970, counter: counter, key: key)
        var request = URLRequest(url: target)
        request.httpMethod = "POST"
        request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(String(format: "%.3f", signature.time), forHTTPHeaderField: RequestSignature.timeHeader)
        request.setValue("\(signature.counter)", forHTTPHeaderField: RequestSignature.counterHeader)
        request.setValue(signature.mac, forHTTPHeaderField: RequestSignature.signatureHeader)
        do {
            let (data, response) = try await session.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard status == 200 else {
                problem = status == 401 ? "The Mac refused the request. Pair again." : "Mac answered \(status)."
                return nil
            }
            problem = nil
            return data
        } catch {
            problem = "Can't reach the Mac (\((error as NSError).code))."
            return nil
        }
    }
}
