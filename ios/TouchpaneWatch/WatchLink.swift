import CoreMotion
import CryptoKit
import Foundation
import TouchpaneLogic
import WatchConnectivity
import WatchKit

/// Pairs with the Mac and streams device motion to it: 50 Hz samples, sent in batches every 100 ms, oldest first, kept
/// until the Mac acknowledges them (up to 10 s, then the oldest are dropped and counted). A clock exchange every 2 s.
/// Everything goes over HTTPS to the Mac's pinned certificate (D10). Control buttons arm, stop and switch modes.
@MainActor @Observable
final class WatchLink {
    enum Phase: Equatable { case idle, streaming, paused }

    var host: String = UserDefaults.standard.string(forKey: "macHost") ?? "" {
        didSet { UserDefaults.standard.set(host, forKey: "macHost") }
    }
    private(set) var isPaired = WatchKeyStore.read() != nil && UserDefaults.standard.string(forKey: "macFingerprint") != nil
        && !(UserDefaults.standard.string(forKey: "macHost") ?? "").isEmpty
    private(set) var phase: Phase = .idle
    private(set) var problem: String? {
        didSet { if problem != oldValue { report(force: false) } }
    }
    private(set) var busy = false
    /// Measured from the samples' own timestamps (spec: check the actual rate, don't assume 50 Hz).
    private(set) var measuredRate: Double = 0
    private(set) var queued = 0
    private(set) var dropped = 0
    private(set) var sent = 0
    private(set) var lastRoundTripMs: Double?
    private(set) var lastAckAt: Date?
    /// Control as the Mac last reported it.
    private(set) var control: Wire.ControlState?
    /// The paired Mac's name, as it gave it when pairing.
    private(set) var macName = UserDefaults.standard.string(forKey: "macName") {
        didSet { UserDefaults.standard.set(macName, forKey: "macName") }
    }

    private let motion = CMMotionManager()
    private let pinning = PinningDelegate(pinned: UserDefaults.standard.string(forKey: "macFingerprint"))
    private let session: URLSession
    private let clockSession: URLSession
    private var key: SymmetricKey? = WatchKeyStore.read().map { SymmetricKey(data: $0) }
    private var counter = UserDefaults.standard.integer(forKey: "requestCounter")
    private var pending: [MotionSample] = []
    private var nextSeq = 0
    private var sessionID = UUID().uuidString
    private var lastExchange: ClockSync.Exchange?
    private var loops: [Task<Void, Never>] = []
    private var rateWindow: [Double] = []
    /// The attitude reference in use, sent with each batch.
    private var frameName = "arbitrary"
    /// The delayed arm after Start control, cancelled by Stop, pause or forgetting the Mac.
    private var armTask: Task<Void, Never>?
    private let log = DiagnosticLog()
    /// Keeps the stream running with the screen off (D13).
    let runtime = RuntimeSession()
    private(set) var runtimeState = RuntimeSession.State.off

    init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 2
        config.httpMaximumConnectionsPerHost = 1
        config.waitsForConnectivity = false
        session = URLSession(configuration: config, delegate: pinning, delegateQueue: nil)
        // Clock exchanges get their own connection: queued behind a slow batch they measured the queue, not the
        // network (12 Nov).
        clockSession = URLSession(configuration: config, delegate: pinning, delegateQueue: nil)
        runtime.onChange = { [weak self] state in
            self?.runtimeState = state
            self?.log.add("runtime: \(state)")
        }
    }

    static var uptime: Double { ProcessInfo.processInfo.systemUptime }

    private func url(_ path: String, host: String? = nil) -> URL? {
        URL(string: "https://\((host ?? self.host).trimmingCharacters(in: .whitespaces)):\(Wire.port)\(path)")
    }

    // MARK: pairing

    /// What pairing is doing, shown over whichever screen is up so a scan from the iPhone is always visible.
    enum PairingState: Equatable {
        case none
        /// The step under way, in words.
        case pairing(String)
        case paired
        case failed(String)
    }

    private(set) var pairingState = PairingState.none
    /// The invite being paired with now, so a second copy of it waits for the same result instead of pairing again.
    private var inFlight: (id: String, task: Task<String?, Never>)?
    /// Invites already paired with (a short hash of each secret, newest last), kept across launches: the iPhone hands
    /// each one over twice (a message and a stored copy) and the stored copy comes back at every launch. Only
    /// successes are kept, so a code that failed (Mac unreachable) can be scanned again and really retried.
    private var pairedInvites: [String] = UserDefaults.standard.stringArray(forKey: "pairedInvites") ?? []

    /// Pairing from the iPhone's scan of the Mac's QR code (D11): tries each address until one answers. Returns nil
    /// when paired, or the problem in words (shown here and sent back to the iPhone). `report`: false for the copy
    /// replayed at launch, which is dropped quietly if it's old.
    func accept(_ invite: PairingInvite, report: Bool) async -> String? {
        let id = SHA256.hash(data: Data(invite.secret.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
        if let inFlight, inFlight.id == id { return await inFlight.task.value }
        // Only while still paired: after Reset the same code must really pair again.
        if isPaired, pairedInvites.contains(id) {
            log.add("pair: already paired with this invite")
            return nil
        }
        guard invite.expires > Date().timeIntervalSince1970 else {
            log.add("pair: invite expired (\(report ? "reported" : "ignored"))")
            guard report else { return nil }
            let message = "That code has expired. Show a new one on the Mac and scan again."
            pairingState = .failed(message)
            return message
        }
        let task = Task { await self.pairWithInvite(invite) }
        inFlight = (id, task)
        let outcome = await task.value
        // Only this attempt's own slot: after a cancel, a newer invite may already be in flight.
        if inFlight?.id == id { inFlight = nil }
        if outcome == nil, !task.isCancelled {
            pairedInvites.append(id)
            if pairedInvites.count > 20 { pairedInvites.removeFirst(pairedInvites.count - 20) }
            UserDefaults.standard.set(pairedInvites, forKey: "pairedInvites")
        }
        return outcome
    }

    private func pairWithInvite(_ invite: PairingInvite) async -> String? {
        // Whatever the app was doing, pairing takes over: stop the stream so nothing competes for the Mac.
        pause()
        problem = nil
        pairingState = .pairing("Finding your Mac…")
        var lastProblem: String?
        for candidate in invite.hosts {
            log.add("pair: trying \(candidate)")
            let result = await pair(code: invite.secret, host: candidate, expectedFingerprint: invite.fingerprint)
            // Cancelled: the screen was already cleared; say nothing more.
            if Task.isCancelled { return "Pairing was cancelled." }
            switch result {
            case nil:
                log.add("pair: paired with \(candidate)")
                pairingState = .paired
                return nil
            case let problem?:
                log.add("pair: \(candidate) failed: \(problem)")
                lastProblem = problem
            }
        }
        let message = lastProblem ?? "Couldn't reach the Mac."
        pairingState = .failed(message)
        return message
    }

    /// Typed fallback: the Mac's address and the 6-digit code it shows.
    /// Tracked like a scanned invite, so Cancel and Reset stop it too.
    func pair(code: String) async {
        pause()
        problem = nil
        pairingState = .pairing("Finding your Mac…")
        let id = "typed-\(UUID().uuidString)"
        let host = self.host
        let task = Task { await self.pair(code: code, host: host, expectedFingerprint: nil) }
        inFlight = (id, task)
        let outcome = await task.value
        if inFlight?.id == id { inFlight = nil }
        guard !task.isCancelled else { return }  // Cancel already cleared the screen
        pairingState = outcome.map { .failed($0) } ?? .paired
    }

    func dismissPairingState() { pairingState = .none }

    /// Stops a pairing attempt at once and clears the screen (Cancel on the pairing card, and Reset).
    func cancelPairing() {
        if let inFlight {
            inFlight.task.cancel()
            log.add("pair: cancelled")
        }
        inFlight = nil
        busy = false
        pairingState = .none
    }

    /// One pairing attempt on its own connection and its own certificate check, so it never waits behind the stream
    /// or disturbs the saved pin until it succeeds. Nil when paired, or the problem.
    private func pair(code: String, host candidate: String, expectedFingerprint: String?) async -> String? {
        busy = true
        defer { busy = false }
        guard let helloURL = url("/hello", host: candidate), let pairURL = url("/pair", host: candidate) else {
            return "Check the Mac address."
        }
        // Scanned: only the Mac's own certificate. Typed: any for now; the signed reply proves it below.
        let check = PinningDelegate(pinned: expectedFingerprint)
        let config = URLSessionConfiguration.ephemeral
        // Bounded so "Pairing…" can't hang: each step gives up after 5 s (it sat on Pairing for long, 12 Nov).
        config.timeoutIntervalForRequest = 5
        config.timeoutIntervalForResource = 5
        config.waitsForConnectivity = false
        let pairing = URLSession(configuration: config, delegate: check, delegateQueue: nil)
        defer { pairing.finishTasksAndInvalidate() }
        do {
            let (data, _) = try await pairing.data(from: helloURL)
            let hello = try JSONDecoder().decode(Wire.Hello.self, from: data)
            guard hello.pairingOpen else { return "Pairing is closed. On the Mac, choose Pair a Watch." }
            pairingState = .pairing("Checking it's your Mac…")
            let watchNonce = Pairing.newNonce()
            let body = Wire.PairRequest(macNonce: hello.macNonce, watchNonce: watchNonce,
                                        proof: Pairing.proof(code: code, macNonce: hello.macNonce, watchNonce: watchNonce),
                                        watchName: WKInterfaceDevice.current().name)
            var request = URLRequest(url: pairURL)
            request.httpMethod = "POST"
            request.httpBody = try JSONEncoder().encode(body)
            let (replyData, response) = try await pairing.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { return "Wrong code, or pairing closed." }
            let key = Pairing.key(code: code, macNonce: hello.macNonce, watchNonce: watchNonce)
            guard let reply = try? JSONDecoder().decode(Wire.PairReply.self, from: replyData),
                  reply.fingerprint == check.lastSeen, expectedFingerprint.map({ $0 == reply.fingerprint }) ?? true,
                  Pairing.certificateBindingIsValid(reply.binding, fingerprint: reply.fingerprint, key: key) else {
                return "The Mac's certificate didn't check out. Pair again on your home network."
            }
            // Cancel or Reset while the reply was on its way: save nothing.
            guard !Task.isCancelled else { return "Pairing was cancelled." }
            WatchKeyStore.write(Pairing.keyData(key))
            UserDefaults.standard.set(reply.fingerprint, forKey: "macFingerprint")
            macName = reply.macName.map { String($0.prefix(60)) }
            pinning.pin(reply.fingerprint)
            self.key = key
            host = candidate
            control = nil
            problem = nil
            isPaired = true
            report(force: true)
            return nil
        } catch {
            if check.takeRejection() { return "That isn't the Mac that showed the code. Scan again." }
            return "Can't reach the Mac at \(candidate). Same Wi-Fi? (\((error as NSError).code))"
        }
    }

    func forgetMac() {
        pause()
        WatchKeyStore.delete()
        UserDefaults.standard.removeObject(forKey: "macFingerprint")
        pinning.pin(nil)
        key = nil
        control = nil
        macName = nil
        isPaired = false
        report(force: true)
    }

    /// The way out of any state, since watchOS can't force-quit apps: stop everything, forget the Mac, clear messages.
    func reset() {
        log.add("reset")
        cancelPairing()
        forgetMac()
        problem = nil
        pairingState = .none
        lastAckAt = nil
        lastRoundTripMs = nil
        measuredRate = 0
        sent = 0
        dropped = 0
        queued = 0
    }

    /// Back in front: an old error from before the app was put away no longer describes anything.
    func becameActive() {
        if phase != .streaming { problem = nil }
        // Raising the wrist brings the app to the front, the one moment a new session may start (after the hour, or
        // after watchOS ended one).
        if phase == .streaming { runtime.start() }
        report(force: true)
    }

    // MARK: streaming

    func start() {
        guard phase != .streaming, motion.isDeviceMotionAvailable else {
            if !motion.isDeviceMotionAvailable { problem = "Motion isn't available on this Watch." }
            return
        }
        problem = nil
        sessionID = UUID().uuidString
        lastExchange = nil  // an exchange from before belongs to the old session
        nextSeq = 0
        pending = []
        dropped = 0
        motion.deviceMotionUpdateInterval = 1.0 / 50
        // @Sendable: Core Motion calls this on its own queue. Without it the closure inherits the main actor and Swift
        // traps on the first reading (crashed on Start, 10 Nov).
        // Heading against magnetic north where available: it survives stream restarts and doesn't drift, so the same
        // spot reads the same on both rounds of calibration. The arbitrary frames start from wherever the wrist was
        // and drift; every spot disagreed between rounds on 12 Nov.
        let available = CMMotionManager.availableAttitudeReferenceFrames()
        let reference: CMAttitudeReferenceFrame
        if available.contains(.xMagneticNorthZVertical) {
            reference = .xMagneticNorthZVertical
            frameName = "magneticNorth"
        } else if available.contains(.xArbitraryCorrectedZVertical) {
            reference = .xArbitraryCorrectedZVertical
            frameName = "correctedArbitrary"
        } else {
            reference = .xArbitraryZVertical
            frameName = "arbitrary"
        }
        log.add("motion: reference \(frameName)")
        motion.startDeviceMotionUpdates(using: reference, to: OperationQueue()) { @Sendable [weak self] m, _ in
            guard let m else { return }
            let a = m.attitude.quaternion, r = m.rotationRate, u = m.userAcceleration, g = m.gravity
            let sample = (t: m.timestamp, q: [a.x, a.y, a.z, a.w], rot: [r.x, r.y, r.z], acc: [u.x, u.y, u.z], grav: [g.x, g.y, g.z])
            Task { @MainActor in self?.append(sample) }
        }
        phase = .streaming
        runtime.start()
        report(force: true)
        loops = [
            // Sends as soon as the previous batch is acknowledged, everything queued up to the batch limit, so the
            // queue drains faster than samples arrive even on a slow link. 25 samples per request followed by a
            // 100 ms pause fell behind on a 1 s round trip: seconds of delay and dropped samples (12 Nov).
            Task { [weak self] in
                while !Task.isCancelled {
                    guard let self else { return }
                    if self.pending.isEmpty {
                        try? await Task.sleep(for: .milliseconds(20))
                    } else {
                        await self.sendBatch()
                    }
                }
            },
            Task { [weak self] in
                while !Task.isCancelled { await self?.syncClock(); try? await Task.sleep(for: .seconds(2)) }
            },
        ]
    }

    func pause() {
        armTask?.cancel()
        armTask = nil
        if control?.armed == true { Task { await sendControl(.init(action: .disarm)) } }
        motion.stopDeviceMotionUpdates()
        loops.forEach { $0.cancel() }
        loops = []
        runtime.stop()
        if phase == .streaming { phase = .paused }
        report(force: true)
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
        let samples = Array(pending.prefix(MotionBatch.maxSamples))
        let batch = MotionBatch(session: sessionID, sentAt: Self.uptime, samples: samples, frame: frameName)
        guard let body = try? JSONEncoder().encode(batch),
              let data = await signedPost("/batch", body: body),
              let ack = try? JSONDecoder().decode(BatchAck.self, from: data) else { return }
        let before = pending.count
        pending.removeAll { $0.seq <= ack.through }
        sent += before - pending.count
        queued = pending.count
        lastAckAt = .now
        if let state = ack.control { update(state) }
        report(force: false)
    }

    // MARK: report to the iPhone

    @ObservationIgnored private var lastReport: (at: Date, key: String)?

    /// The link as the Watch sees it, for the iPhone and the line on the Watch's own screen.
    var currentReport: WatchReport {
        WatchReport(paired: isPaired, macName: macName, streaming: phase == .streaming, lastAck: lastAckAt,
                    roundTripMs: lastRoundTripMs, rate: measuredRate, controlArmed: control?.armed == true,
                    problem: problem, sentAt: .now)
    }

    /// Sends the report to the iPhone when the state changes, and at most every 3 s otherwise (application context
    /// keeps only the latest, and is delivered even if the iPhone app isn't running).
    func report(force: Bool) {
        let r = currentReport
        let key = "\(r.paired)|\(r.streaming)|\(r.controlArmed)|\(r.problem ?? "")|\(r.macName ?? "")"
        if !force, let last = lastReport, last.key == key, Date.now.timeIntervalSince(last.at) < 3 { return }
        guard WCSession.isSupported(), WCSession.default.activationState == .activated,
              let data = try? JSONEncoder().encode(r) else { return }
        try? WCSession.default.updateApplicationContext([WatchReport.contextKey: data])
        lastReport = (.now, key)
    }

    private func syncClock() async {
        let t0 = Self.uptime
        guard let body = try? JSONEncoder().encode(Wire.TimeRequest(t0: t0, last: lastExchange, session: sessionID)),
              let data = await signedPost("/time", body: body, using: clockSession),
              let reply = try? JSONDecoder().decode(Wire.TimeReply.self, from: data) else { return }
        let exchange = ClockSync.Exchange(t0: t0, t1: reply.t1, t2: reply.t2, t3: Self.uptime)
        lastExchange = exchange
        lastRoundTripMs = exchange.roundTrip * 1000
    }

    // MARK: control

    /// Start control: streams if needed, then asks the Mac to arm (it arms only if Ash allowed it there).
    func startControl() {
        if phase != .streaming { start() }
        armTask?.cancel()
        armTask = Task {
            // Give the first batches and a clock exchange a moment so the Mac sees fresh motion.
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            await sendControl(.init(action: .arm))
        }
    }

    /// Stop wins over a pending Start: the delayed arm is cancelled before the disarm goes out.
    func stopControl() {
        armTask?.cancel()
        armTask = nil
        Task { await sendControl(.init(action: .disarm)) }
    }

    func setMode(_ mode: ControlEngine.Mode) { Task { await sendControl(.init(action: .mode, mode: mode)) } }

    private func sendControl(_ request: Wire.ControlRequest) async {
        guard let body = try? JSONEncoder().encode(request), let data = await signedPost("/control", body: body),
              let state = try? JSONDecoder().decode(Wire.ControlState.self, from: data) else { return }
        update(state)
    }

    /// A click the Mac posted since the last state buzzes once (spec section 5: "Give a brief haptic after the Mac
    /// acknowledges the action").
    private func update(_ state: Wire.ControlState) {
        if let old = control, state.lastClick > old.lastClick { WKInterfaceDevice.current().play(.click) }
        if control?.armed == true, !state.armed { WKInterfaceDevice.current().play(.stop) }
        control = state
    }

    /// Signs and posts; nil on any failure (shown as the problem line).
    private func signedPost(_ path: String, body: Data, using session: URLSession? = nil) async -> Data? {
        let session = session ?? self.session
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
                log.add("\(path): status \(status)")
                problem = status == 401 ? "The Mac refused the request. Pair again." : "Mac answered \(status)."
                return nil
            }
            problem = nil
            return data
        } catch {
            let code = (error as NSError).code
            // Stopping the stream or the app suspending cancels requests in flight: not a problem to show.
            if Task.isCancelled { return nil }
            if pinning.takeRejection() {
                problem = "The Mac's certificate changed. Forget the Mac and pair again."
                log.add("\(path): certificate didn't match the pin")
            } else {
                problem = "Can't reach the Mac (\(code))."
                log.add("\(path): failed \(code)")
            }
            return nil
        }
    }
}
