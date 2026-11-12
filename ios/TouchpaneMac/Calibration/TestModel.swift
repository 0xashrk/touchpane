import Foundation
import TouchpaneLogic

/// The Test stage (spec sections 1 and 6): 20 targets calibration never used, each confirmed three times with every
/// pointer hidden, scored against the active profile. Keys as in calibration: Space confirms, R redoes the last
/// accepted visit, Esc pauses, Q quits when paused.
@MainActor @Observable
final class TestModel {
    let display: DisplayInfo
    let profile: Profile
    let notes: String
    let visits: [ScreenPoint]
    private(set) var visit = 0
    private(set) var results: [HeldOutTest.Result] = []
    private(set) var rejected = 0
    private(set) var judging = false
    private(set) var paused = false
    private(set) var feedback: CalibrationModel.Feedback?
    private(set) var report: HeldOutTest.Report?
    private(set) var savedAs: String?
    private(set) var saveProblem: String?
    var onFinish: (() -> Void)?

    private let link: LinkModel
    private let id = CalibrationModel.newID()
    private var subscription: UUID?
    private var samples: [MotionSample] = []
    private var lastSeq: [String: Int] = [:]

    /// The Watch stream this test runs in, and how its heading lines up with the calibration's (D14).
    let streamSession: String
    let alignment: HeadingAlignment
    /// The stream changed mid-test: its heading no longer matches, so the test stops.
    private(set) var streamChanged = false

    init(link: LinkModel, profile: Profile, display: DisplayInfo, notes: String, streamSession: String,
         alignment: HeadingAlignment) {
        self.link = link
        self.profile = profile
        self.display = display
        self.notes = notes
        self.streamSession = streamSession
        self.alignment = alignment
        let seed = UInt64.random(in: 1...UInt64.max)
        visits = HeldOutTest.visits(HeldOutTest.targets(seed: seed), seed: seed)
        subscription = link.subscribe { [weak self] batch in self?.receive(batch) }
    }

    private func receive(_ batch: MotionBatch) {
        guard batch.session == streamSession else {
            if !streamChanged, !done {
                streamChanged = true
                feedback = CalibrationModel.Feedback(
                    text: "The Watch restarted its stream. Q quits; recentre and start the test again.", good: false)
                paused = true
            }
            return
        }
        let fresh = batch.samples.filter { $0.seq > (lastSeq[batch.session] ?? -1) }
        if let last = fresh.last { lastSeq[batch.session] = last.seq }
        samples.append(contentsOf: fresh)
        // Only the last few seconds matter for a still window.
        if samples.count > 1500 { samples.removeFirst(samples.count - 1500) }
    }

    var done: Bool { visit >= visits.count }
    var currentTarget: ScreenPoint? { done ? nil : visits[visit] }

    var instruction: String {
        if paused { return "Paused. Space resumes, Q quits." }
        if judging { return "Hold still…" }
        if done { return "Saved. Space or Esc closes." }
        return "Touch the target, then press Space. \(visit + 1) of \(visits.count). R redoes the last one."
    }

    func space() {
        if streamChanged { return }
        if paused { paused = false; feedback = nil; return }
        if done { finish(); return }
        guard !judging else { return }
        let at = LinkModel.now
        judging = true
        Task { [weak self] in
            guard let me = self else { return }
            await CalibrationModel.waitForWindow(at: at, link: me.link) { [weak me] in me?.samples ?? [] }
            guard let self else { return }
            self.judging = false
            guard !self.paused else { return }  // Esc during the hold drops the touch
            let verdict: Capture.Verdict = self.link.clock.offset.map {
                Capture.judge(Capture.window(self.samples, around: at, offset: $0))
            } ?? .tooFewSamples(0)
            self.judged(verdict)
        }
    }

    private func judged(_ verdict: Capture.Verdict) {
        guard !done else { return }
        feedback = CalibrationModel.Feedback(text: verdict.message, good: verdict.isAccepted)
        guard case let .accepted(q) = verdict else {
            rejected += 1
            return
        }
        // The prediction is recorded, never shown (spec: "with the predicted cursor hidden").
        results.append(HeldOutTest.Result(target: visits[visit], predicted: profile.fit.predict(alignment.apply(q))))
        visit += 1
        if done { complete() }
    }

    func reject() {
        guard !paused, !judging, !done, visit > 0, !results.isEmpty else { return }
        results.removeLast()
        visit -= 1
        feedback = CalibrationModel.Feedback(text: "Redo this one", good: false)
    }

    func escape() {
        if done { finish(); return }
        paused = true
    }

    func quit() { if paused || done { finish() } }

    func stop() {
        if let subscription { link.unsubscribe(subscription) }
        subscription = nil
    }

    private func finish() {
        stop()
        onFinish?()
    }

    private func complete() {
        report = HeldOutTest.report(results, width: display.width, height: display.height)
        let record = HeldOutTest.Record(id: id, createdAt: .now, profileSession: profile.sessionID, display: display,
                                        notes: notes, results: results, rejected: rejected, report: report,
                                        streamSession: streamSession, alignment: alignment)
        do {
            try TestStore.save(record)
            savedAs = id
        } catch {
            saveProblem = "Couldn't save: \(error.localizedDescription)"
        }
    }
}

extension TestModel: StageKeys {}

/// Saved test runs, one JSON file each, next to the sessions.
enum TestStore {
    static var folder: URL { Storage.root.appendingPathComponent("Tests", isDirectory: true) }

    static func save(_ record: HeldOutTest.Record) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(record).write(to: folder.appendingPathComponent("\(record.id).json"), options: [.atomic])
    }

    /// Newest first.
    static func all() -> [HeldOutTest.Record] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let urls = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return urls.compactMap { try? decoder.decode(HeldOutTest.Record.self, from: Data(contentsOf: $0)) }
            .sorted { $0.createdAt > $1.createdAt }
    }
}
