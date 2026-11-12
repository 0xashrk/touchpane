import Foundation
import TouchpaneLogic

/// One calibration session (spec sections 2 and 3, plan slices 4 to 7): stage 1 touches on nine targets twice, a fit
/// checked on held-out visits, stage 2 traces along straight sweeps, then the session is saved and its fit becomes the
/// active profile. Keys: Space confirms, R rejects a trace, Esc pauses (and, paused, Q quits).
@MainActor @Observable
final class CalibrationModel {
    enum Stage: Equatable { case touch, check, trace, done }
    enum TracePhase: Equatable { case start, moving(start: Double, duration: Double), end }
    struct Feedback: Equatable {
        let text: String
        let good: Bool
    }

    let display: DisplayInfo
    let notes: String
    private(set) var stage = Stage.touch
    private(set) var paused = false
    /// Waiting for the second half of the still window to arrive after Space.
    private(set) var judging = false
    private(set) var feedback: Feedback?

    let visits: [ScreenPoint]
    private(set) var visit = 0
    private(set) var points: [SessionRecord.PointLabel] = []

    private(set) var sweep = 0
    private(set) var tracePhase = TracePhase.start
    private(set) var traces: [SessionRecord.TraceLabel] = []

    private(set) var fit: OrientationFit?
    private(set) var report: FitCheck.Report?
    /// Median and 95th-percentile pointer-to-marker distance over accepted traces, logical points.
    private(set) var traceError: (median: Double, p95: Double)?
    private(set) var savedAs: String?
    private(set) var saveProblem: String?

    private let link: LinkModel
    /// A new one for each attempt: a redo after a failed check is saved as its own session.
    private var id = CalibrationModel.newID()
    private var subscription: UUID?
    private var samples: [MotionSample] = []
    private var lastSeq: [String: Int] = [:]
    /// Called when the window should close.
    var onFinish: (() -> Void)?

    /// After Space, judging waits until readings from past the end of the still window (0.25 s after the press) have
    /// arrived, up to `maxSettle`: a fixed short wait failed every touch when the link ran a second or more behind
    /// (12 Nov).
    static let maxSettle = 3.0

    /// Waits until `samples()` holds a reading from after `at + 0.25` on the Mac's clock, or `maxSettle` passes.
    static func waitForWindow(at: Double, link: LinkModel, samples: @MainActor () -> [MotionSample]) async {
        let deadline = LinkModel.now + maxSettle
        while LinkModel.now < deadline {
            if let offset = link.clock.offset, let last = samples().last, last.watchUptime + offset >= at + 0.25 { return }
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    init(link: LinkModel, display: DisplayInfo, notes: String) {
        self.link = link
        self.display = display
        self.notes = notes
        visits = CalibrationTargets.visits(seed: UInt64.random(in: 1...UInt64.max))
        subscription = link.subscribe { [weak self] batch in self?.receive(batch) }
    }

    static func newID() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd-HHmmss"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f.string(from: .now)
    }

    func stop() {
        if let subscription { link.unsubscribe(subscription) }
        subscription = nil
    }

    /// The Watch stream this calibration's touches came from, and its attitude reference.
    private var streamSession: String?
    private(set) var frame: String?

    private func receive(_ batch: MotionBatch) {
        // A new Watch stream (Start pressed again, or the Watch restarted) may measure heading from a new zero: touches
        // from before and after can't be compared, so the calibration starts again rather than mix them.
        if let current = streamSession, current != batch.session, !points.isEmpty || !traces.isEmpty {
            restartForNewStream()
        }
        streamSession = batch.session
        frame = batch.frame ?? frame
        let fresh = batch.samples.filter { $0.seq > (lastSeq[batch.session] ?? -1) }
        if let last = fresh.last { lastSeq[batch.session] = last.seq }
        samples.append(contentsOf: fresh)
    }

    private func restartForNewStream() {
        guard stage != .done else { return }
        id = CalibrationModel.newID()
        points.removeAll()
        traces.removeAll()
        samples.removeAll()
        visit = 0
        sweep = 0
        tracePhase = .start
        lastMoving = nil
        fit = nil
        report = nil
        choice = nil
        stage = .touch
        feedback = Feedback(text: "The Watch restarted its stream, so the touches so far can't be trusted. Starting again.",
                            good: false)
    }

    // MARK: what's on screen

    var currentTarget: ScreenPoint? {
        switch stage {
        case .touch: visit < visits.count ? visits[visit] : nil
        case .trace:
            switch tracePhase {
            case .start: Sweep.standard[sweep].from
            case .moving: nil
            case .end: Sweep.standard[sweep].to
            }
        case .check, .done: nil
        }
    }

    func marker(at now: Double) -> ScreenPoint? {
        guard stage == .trace, case let .moving(start, duration) = tracePhase else { return nil }
        return Sweep.standard[sweep].position(at: now - start, duration: duration)
    }

    var instruction: String {
        if paused { return "Paused. Space resumes, Q quits." }
        if judging { return "Hold still…" }
        switch stage {
        case .touch:
            return "Touch the target with your left fingertip, then press Space. Target \(visit + 1) of \(visits.count)."
        case .check:
            return "Don't touch the screen now: the blue + shows where the fit thinks you're pointing."
        case .trace:
            let n = "Trace \(sweep + 1) of \(Sweep.standard.count)."
            switch tracePhase {
            case .start: return "Touch the target and press Space. The marker then moves: follow it. \(n)"
            case .moving: return "Follow the marker with your fingertip. R if you lost it. \(n)"
            case .end: return "Hold on the target and press Space. R to redo this trace. \(n)"
            }
        case .done:
            return "Done."
        }
    }

    /// The fit's estimate from the latest sample, for the test pointer.
    var estimate: ScreenPoint? {
        guard let fit, let last = samples.last else { return nil }
        return fit.predict(last.quaternion)
    }

    // MARK: keys

    func space() {
        if paused { paused = false; feedback = nil; return }
        guard !judging else { return }
        switch stage {
        case .touch: judgeStill { [weak self] verdict, at in self?.touched(verdict, at: at) }
        case .check:
            if let report, FitCheck.Verdict(report) == .poor {
                feedback = Feedback(text: "This calibration can't continue. Press R to redo the touches.", good: false)
                return
            }
            stage = .trace; tracePhase = .start; feedback = nil
        case .trace:
            switch tracePhase {
            case .start: judgeStill { [weak self] verdict, _ in self?.traceStart(verdict) }
            case .moving: break
            case .end: judgeStill { [weak self] verdict, _ in self?.traceEnd(verdict) }
            }
        case .done: finish()
        }
    }

    func reject() {
        guard !paused, !judging else { return }
        switch stage {
        case .check:
            id = CalibrationModel.newID()  // the failed attempt stays saved under its own name
            savedAs = nil
            samples.removeAll()  // its motion belongs to the failed attempt's file, not this one
            points.removeAll()
            visit = 0
            fit = nil
            report = nil
            stage = .touch
            feedback = Feedback(text: "Touches cleared: starting again", good: false)
        case .trace:
            guard case let .moving(start, duration) = tracePhase else {
                if tracePhase == .end { rejectTrace(start: nil, duration: nil) }
                return
            }
            rejectTrace(start: start, duration: duration)
        default: break
        }
    }

    func escape() {
        if stage == .done { finish(); return }
        if paused { return }
        paused = true
        // A trace in motion can't be paused midway: it's dropped and repeated.
        if stage == .trace, case let .moving(start, duration) = tracePhase {
            rejectTrace(start: start, duration: duration, reason: "paused")
        }
    }

    func quit() {
        guard paused || stage == .done else { return }
        finish()
    }

    private func finish() {
        stop()
        onFinish?()
    }

    // MARK: capture

    private func judgeStill(_ then: @escaping (Capture.Verdict, Double) -> Void) {
        let at = LinkModel.now
        judging = true
        Task { [weak self] in
            guard let me = self else { return }
            await Self.waitForWindow(at: at, link: me.link) { [weak me] in me?.samples ?? [] }
            guard let self else { return }
            self.judging = false
            // Esc during the hold wins: the touch is dropped, never accepted behind a "Paused" screen.
            guard !self.paused else { return }
            guard let offset = self.link.clock.offset else {
                then(.tooFewSamples(0), at)
                return
            }
            then(Capture.judge(Capture.window(self.samples, around: at, offset: offset)), at)
        }
    }

    private func show(_ verdict: Capture.Verdict) {
        feedback = Feedback(text: verdict.message, good: verdict.isAccepted)
    }

    private func touched(_ verdict: Capture.Verdict, at: Double) {
        guard stage == .touch, visit < visits.count else { return }
        let orientation: [Double]? = if case let .accepted(q) = verdict { [q.x, q.y, q.z, q.w] } else { nil }
        points.append(.init(target: visits[visit], pass: visit < CalibrationTargets.nine.count ? 1 : 2, macTime: at,
                            accepted: verdict.isAccepted, reason: verdict.isAccepted ? nil : verdict.message,
                            orientation: orientation))
        show(verdict)
        guard verdict.isAccepted else { return }
        visit += 1
        if visit == visits.count { check() }
    }

    private func check() {
        let record = makeRecord()
        fit = OrientationFit.fit(record.passes.flatMap { $0 })
        report = FitCheck.crossValidate(record.passes, width: display.width, height: display.height)
        stage = .check
        feedback = fit == nil ? Feedback(text: "The points couldn't be fitted. Press R to redo the touches.", good: false) : nil
        // Every attempt is kept, a failed one too: it's the evidence for why it failed. Only the end of a calibration
        // makes a profile.
        saveSession()
    }

    private func traceStart(_ verdict: Capture.Verdict) {
        show(verdict)
        guard verdict.isAccepted else { return }
        let duration = Sweep.standard[sweep].duration(width: display.width, height: display.height)
        let start = LinkModel.now
        tracePhase = .moving(start: start, duration: duration)
        let current = sweep
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(duration))
            guard let self, self.sweep == current, case .moving = self.tracePhase else { return }
            self.lastMoving = (start, duration)
            self.tracePhase = .end
        }
    }

    private func traceEnd(_ verdict: Capture.Verdict) {
        show(verdict)
        guard verdict.isAccepted, let moving = lastMoving else { return }
        traces.append(.init(sweep: Sweep.standard[sweep], start: moving.start, duration: moving.duration, accepted: true,
                            reason: nil))
        lastMoving = nil
        sweep += 1
        tracePhase = .start
        if sweep == Sweep.standard.count { complete() }
    }

    /// The motion of the trace waiting for its end confirmation.
    private var lastMoving: (start: Double, duration: Double)?

    private func rejectTrace(start: Double?, duration: Double?, reason: String = "rejected by Ash") {
        let s = start ?? lastMoving?.start, d = duration ?? lastMoving?.duration
        if let s, let d {
            traces.append(.init(sweep: Sweep.standard[sweep], start: s, duration: d, accepted: false, reason: reason))
        }
        lastMoving = nil
        tracePhase = .start
        feedback = Feedback(text: "Trace dropped: start it again from the first target", good: false)
    }

    // MARK: saving

    /// Spec section 3: fit on confirmed touches first, then try adding the traces at lower confidence and keep them
    /// only if the held-out touches improve.
    private func complete() {
        stage = .done
        let record = makeRecord()
        if let pointFit = fit, let offset = link.clock.offset {
            let pairs = traces.filter(\.accepted).flatMap {
                Trace.pairs(samples, sweep: $0.sweep, start: $0.start, duration: $0.duration, offset: offset)
            }
            traceError = Trace.error(pairs, fit: pointFit, width: display.width, height: display.height)
            // 10 Hz is plenty: neighbouring samples at 50 Hz say the same thing.
            let tracePoints = pairs.enumerated().filter { $0.offset % 5 == 0 }
                .map { OrientationFit.Point($0.element.sample.quaternion, $0.element.marker) }
            if let choice = FitCheck.choose(record.passes, traces: tracePoints, width: display.width, height: display.height) {
                self.choice = choice
                report = choice.chosen
                if choice.useTraces {
                    fit = OrientationFit.fit(record.passes.flatMap { $0 }, extra: tracePoints, extraWeight: FitCheck.traceWeight)
                }
            }
        }
        save()
    }

    /// Point-only against trace-assisted, after stage 2.
    private(set) var choice: FitCheck.Choice?

    private func makeRecord() -> SessionRecord {
        SessionRecord(id: id, createdAt: .now, display: display, notes: notes, offset: link.clock.offset,
                      offsetUncertainty: link.clock.uncertainty, samples: samples, points: points, traces: traces,
                      fit: fit, frame: frame)
    }

    private func saveSession() {
        do {
            try Storage.sessions.save(makeRecord())
        } catch {
            saveProblem = "Couldn't save: \(error.localizedDescription)"
        }
    }

    private func save() {
        do {
            try Storage.sessions.save(makeRecord())
            savedAs = id
            if let fit {
                // Keep a learned click gesture across recalibrations.
                let thrust = Profile.load(from: Storage.profileURL)?.thrust
                try Profile(fit: fit, display: display, sessionID: id, createdAt: .now, medianShare: report?.medianShare,
                            thrust: thrust, traceAssisted: choice?.useTraces ?? false,
                            streamSession: streamSession).save(to: Storage.profileURL)
            }
        } catch {
            saveProblem = "Couldn't save: \(error.localizedDescription)"
        }
    }
}
