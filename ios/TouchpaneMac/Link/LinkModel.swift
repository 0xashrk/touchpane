import os
import CryptoKit
import Foundation
import TouchpaneLogic

/// The Watch connection on the Mac: pairing, signed requests, clock sync, the live motion stream and its statistics.
/// The spike's measurements (spec plan step 0) come from here.
@MainActor @Observable
final class LinkModel {
    private(set) var listenerState = "Starting"
    private(set) var pairingCode: String?
    private(set) var pairingUntil: Date?
    private(set) var isPaired = KeyStore.read() != nil
    private(set) var clock = ClockSync()
    /// Recent samples (last 60 s), on the Watch's uptime; `clock` maps them to the Mac's.
    private(set) var recent: [MotionSample] = []
    /// Mac uptime of the last batch.
    private(set) var lastBatchAt: Double?
    private(set) var session: String?
    private(set) var received = 0
    private(set) var gaps = 0
    private(set) var rejected = 0
    /// Per batch: Mac uptime at arrival minus the newest sample's time on the Mac's clock (ms): what pointer control
    /// would lag by.
    private(set) var delays: [Double] = []
    var addresses: [String] = LocalAddresses.ipv4()
    /// Every accepted batch goes to each subscriber (calibration recording, live control).
    @ObservationIgnored private var subscribers: [UUID: (MotionBatch) -> Void] = [:]

    @discardableResult
    func subscribe(_ handler: @escaping (MotionBatch) -> Void) -> UUID {
        let id = UUID()
        subscribers[id] = handler
        return id
    }

    func unsubscribe(_ id: UUID) { subscribers[id] = nil }

    /// Live control's answer to the Watch's control buttons, and its state for every acknowledgement.
    @ObservationIgnored var onControl: ((Wire.ControlRequest) -> Wire.ControlState)?
    @ObservationIgnored var controlState: (() -> Wire.ControlState)?
    /// SHA-256 of the TLS certificate the Watch pins.
    private(set) var fingerprint: String?
    /// The QR invite while pairing is open.
    private(set) var invite: PairingInvite?
    /// When the latest Watch paired (to confirm it on screen).
    private(set) var pairedAt: Date?
    /// The paired Watch's own name, as it gave it when pairing.
    private(set) var watchName = UserDefaults.standard.string(forKey: "watchName")
    /// The paired Watch used the QR secret (strong enough for control), not the typed code.
    private(set) var pairedByInvite = UserDefaults.standard.bool(forKey: LinkModel.strongKey)
    private static let strongKey = "pairedByInvite"

    private var server: HTTPServer?
    private var macNonce = Pairing.newNonce()
    private var failedPairs = 0
    private var verifier: SignatureVerifier? = KeyStore.read().map {
        SignatureVerifier(key: SymmetricKey(data: $0),
                          highestCounter: UserDefaults.standard.object(forKey: LinkModel.counterKey) as? Int ?? -1)
    }
    private static let counterKey = "highestRequestCounter"
    private var lastSeq: [String: Int] = [:]
    private var arrivals: [(at: Double, count: Int)] = []
    private var logTask: Task<Void, Never>?

    static var now: Double { ProcessInfo.processInfo.systemUptime }

    func start() {
        guard server == nil else { return }
        do {
            let tls = try TLSIdentity.loadOrCreate()
            fingerprint = tls.fingerprint
            let server = try HTTPServer(port: Wire.port, identity: tls.identity) { [weak self] request in
                guard let self else { return .problem(503, "closing") }
                return await self.handle(request)
            }
            server.start { [weak self] state in Task { @MainActor in self?.listenerState = state } }
            self.server = server
        } catch {
            listenerState = "Couldn't listen: \(error.localizedDescription)"
        }
        logTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                self?.log()
            }
        }
    }

    // MARK: pairing

    /// Opens pairing for three minutes: a QR invite for the iPhone to scan (D11), and a 6-digit code to type on the
    /// Watch as a fallback. One Watch can pair with either.
    func openPairing() {
        pairingCode = Pairing.newCode()
        #if DEBUG
        // Diagnostic for the Mac-side test client: a fixed code from the environment. The code is never logged.
        if let fixed = ProcessInfo.processInfo.environment["TOUCHPANE_TEST_PAIRING_CODE"], fixed.count == 6 { pairingCode = fixed }
        #endif
        pairingUntil = .now.addingTimeInterval(180)
        macNonce = Pairing.newNonce()
        failedPairs = 0
        addresses = LocalAddresses.ipv4()
        invite = fingerprint.map {
            PairingInvite(hosts: addresses, port: Wire.port, secret: PairingInvite.newSecret(), fingerprint: $0,
                          expires: pairingUntil!.timeIntervalSince1970)
        }
        trace("[link] pairing open for 180 s")
    }

    func closePairing() {
        pairingCode = nil
        pairingUntil = nil
        invite = nil
    }

    func forgetWatch() {
        KeyStore.delete()
        UserDefaults.standard.removeObject(forKey: Self.counterKey)
        UserDefaults.standard.removeObject(forKey: Self.strongKey)
        UserDefaults.standard.removeObject(forKey: "watchName")
        watchName = nil
        pairedByInvite = false
        verifier = nil
        isPaired = false
    }

    private var pairingOpen: Bool { pairingCode != nil && (pairingUntil ?? .distantPast) > .now }

    // MARK: requests

    func handle(_ request: HTTPServer.Request) -> HTTPServer.Response {
        switch (request.method, request.path) {
        case ("GET", "/hello"):
            return .json(Wire.Hello(macNonce: macNonce, pairingOpen: pairingOpen))
        case ("POST", "/pair"):
            return pair(request)
        case ("POST", "/time"), ("POST", "/batch"), ("POST", "/control"):
            guard let problem = verify(request) else {
                switch request.path {
                case "/time": return time(request)
                case "/batch": return batch(request)
                default: return control(request)
                }
            }
            rejected += 1
            return .problem(401, problem)
        default:
            return .problem(404, "not found")
        }
    }

    private func pair(_ request: HTTPServer.Request) -> HTTPServer.Response {
        guard pairingOpen, let fingerprint else {
            return .problem(403, "pairing is closed: open it on the Mac")
        }
        // The proof may use the scanned secret or the typed code.
        let secrets = [invite?.secret, pairingCode].compactMap { $0 }
        guard let body = try? JSONDecoder().decode(Wire.PairRequest.self, from: request.body), body.macNonce == macNonce,
              let code = secrets.first(where: {
                  Pairing.proofIsValid(body.proof, code: $0, macNonce: macNonce, watchNonce: body.watchNonce)
              }) else {
            failedPairs += 1
            if failedPairs >= 5 { closePairing() }  // no guessing the code
            return .problem(403, "wrong code")
        }
        let key = Pairing.key(code: code, macNonce: macNonce, watchNonce: body.watchNonce)
        KeyStore.write(Pairing.keyData(key))
        verifier = SignatureVerifier(key: key)
        UserDefaults.standard.removeObject(forKey: Self.counterKey)
        isPaired = true
        pairedAt = .now
        watchName = body.watchName.map { String($0.prefix(60)) }
        UserDefaults.standard.set(watchName, forKey: "watchName")
        // D8: a typed 6-digit code is fine for motion data but never authorises control; only the scanned secret does.
        pairedByInvite = code == invite?.secret
        UserDefaults.standard.set(pairedByInvite, forKey: Self.strongKey)
        closePairing()
        // The Watch saw this certificate on this very connection; the binding shows it's ours (D10).
        return .json(Wire.PairReply(fingerprint: fingerprint,
                                    binding: Pairing.certificateBinding(fingerprint: fingerprint, key: key),
                                    macName: Host.current().localizedName))
    }

    private func verify(_ request: HTTPServer.Request) -> String? {
        guard verifier != nil else { return "not paired" }
        guard let time = request.headers[RequestSignature.timeHeader.lowercased()].flatMap(Double.init),
              let counter = request.headers[RequestSignature.counterHeader.lowercased()].flatMap(Int.init),
              let mac = request.headers[RequestSignature.signatureHeader.lowercased()] else { return "unsigned" }
        let signature = RequestSignature(time: time, counter: counter, mac: mac)
        let rejection = verifier!.check(method: request.method, path: request.path, body: request.body, signature: signature,
                                        now: Date().timeIntervalSince1970)
        if rejection == nil { UserDefaults.standard.set(verifier!.highestCounter, forKey: Self.counterKey) }
        return rejection.map { "\($0)" }
    }

    private func control(_ request: HTTPServer.Request) -> HTTPServer.Response {
        guard let body = try? JSONDecoder().decode(Wire.ControlRequest.self, from: request.body) else {
            return .problem(400, "bad control request")
        }
        guard body.isFresh(now: Date().timeIntervalSince1970) else { return .problem(408, "control request too old") }
        guard let onControl else { return .problem(503, "control isn't available") }
        return .json(onControl(body))
    }

    private func time(_ request: HTTPServer.Request) -> HTTPServer.Response {
        guard let body = try? JSONDecoder().decode(Wire.TimeRequest.self, from: request.body) else {
            return .problem(400, "bad time request")
        }
        if let session = body.session { noteSession(session) }
        if let last = body.last { clock.add(last) }
        return .json(Wire.TimeReply(t1: request.receivedAt, t2: Self.now))
    }

    private func batch(_ request: HTTPServer.Request) -> HTTPServer.Response {
        guard let batch = try? JSONDecoder().decode(MotionBatch.self, from: request.body), batch.problem == nil,
              let last = batch.samples.last else {
            return .problem(400, "bad batch")
        }
        let fresh = batch.samples.filter { $0.seq > (lastSeq[batch.session] ?? -1) }
        if let first = fresh.first, let before = lastSeq[batch.session], first.seq > before + 1 { gaps += first.seq - before - 1 }
        noteSession(batch.session)
        lastSeq[batch.session] = max(lastSeq[batch.session] ?? -1, last.seq)
        received += fresh.count
        recent.append(contentsOf: fresh)
        if let cut = recent.firstIndex(where: { $0.watchUptime >= last.watchUptime - 60 }), cut > 0 { recent.removeFirst(cut) }
        lastBatchAt = request.receivedAt
        arrivals.append((request.receivedAt, fresh.count))
        if let offset = clock.offset {
            delays.append((request.receivedAt - (last.watchUptime + offset)) * 1000)
            if delays.count > 600 { delays.removeFirst(delays.count - 600) }
        }
        if !fresh.isEmpty {
            let delivered = MotionBatch(session: batch.session, sentAt: batch.sentAt, samples: fresh, frame: batch.frame)
            for handler in subscribers.values { handler(delivered) }
        }
        return .json(BatchAck(through: lastSeq[batch.session] ?? last.seq, control: controlState?()))
    }

    /// A new stream session starts the link's numbers again: after a Watch restart its uptime begins again, so old
    /// clock exchanges, delays and samples would place new motion at the wrong time.
    private func noteSession(_ id: String) {
        guard id != session else { return }
        if session != nil { trace("[link] new Watch session: clock and stats reset") }
        session = id
        clock = ClockSync()
        delays = []
        arrivals = []
        recent = []
        gaps = 0  // per stream, so "missed" describes this one, not every Start since launch
        received = 0
    }

    // MARK: stats

    /// Samples per second over the last 2 s of arrivals.
    var rate: Double {
        let now = Self.now
        let window = arrivals.filter { now - $0.at <= 2 }
        return Double(window.map(\.count).reduce(0, +)) / 2
    }

    /// Spec section 5: motion older than 250 ms is stale.
    var isStale: Bool { lastBatchAt.map { Self.now - $0 > 0.25 } ?? true }

    /// The connection in words, the same wording as the iPhone and Watch.
    var status: LinkStatus {
        LinkStatus.mac(paired: isPaired, sinceLastMotion: lastBatchAt.map { Self.now - $0 }, synced: clock.offset != nil,
                       rate: rate, delayMedian: delayP50, delayP95: delayP95)
    }

    var delayP50: Double? { Stats.percentile(delays, 0.5) }
    var delayP95: Double? { Stats.percentile(delays, 0.95) }

    private func log() {
        arrivals.removeAll { Self.now - $0.at > 10 }
        guard lastBatchAt != nil else { return }
        func ms(_ v: Double?) -> String { v.map { String(format: "%.0f", $0) } ?? "-" }
        trace("[link] rate \(String(format: "%.1f", rate))/s delay p50 \(ms(delayP50)) p95 \(ms(delayP95)) ms"
              + " rtt p95 \(ms(clock.roundTripPercentile(0.95).map { $0 * 1000 })) ms"
              + " offset ±\(ms(clock.uncertainty.map { $0 * 1000 })) ms gaps \(gaps) rejected \(rejected) received \(received)"
              + (isStale ? " STALE" : ""))
    }
}

/// Console line, flushed at once so it shows up when stdout goes to a file (`open --stdout`), and in the unified log
/// (`log stream --predicate 'subsystem == "dev.ashrk.TouchpaneMac"'`). Never pass a secret.
func trace(_ line: String) {
    print(line)
    fflush(stdout)
    traceLogger.notice("\(line, privacy: .public)")
}

private let traceLogger = Logger(subsystem: "dev.ashrk.TouchpaneMac", category: "link")
