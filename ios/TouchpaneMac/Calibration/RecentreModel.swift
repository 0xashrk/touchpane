import SwiftUI
import TouchpaneLogic

/// Recentre (D14): one target in the middle of the screen. Ash touches it and presses Space; the held-still
/// orientation, compared with the calibration's neutral pose, gives this Watch stream's heading alignment.
@MainActor @Observable
final class RecentreModel: StageKeys {
    private(set) var judging = false
    private(set) var feedback: CalibrationModel.Feedback?
    private(set) var done = false
    var onFinish: (() -> Void)?

    private let link: LinkModel
    private let profile: Profile
    private let control: ControlModel
    private var subscription: UUID?
    private var samples: [MotionSample] = []
    private var session: String?

    init(link: LinkModel, profile: Profile, control: ControlModel) {
        self.link = link
        self.profile = profile
        self.control = control
        subscription = link.subscribe { [weak self] batch in
            guard let self else { return }
            if self.session != batch.session { self.samples.removeAll() }  // only this stream's readings
            self.session = batch.session
            self.samples.append(contentsOf: batch.samples)
            if self.samples.count > 500 { self.samples.removeFirst(self.samples.count - 500) }
        }
    }

    var instruction: String {
        if done { return "Done. Space closes." }
        if judging { return "Hold still…" }
        return "Touch the centre target the way you did when calibrating, then press Space. Esc cancels."
    }

    func space() {
        if done { finish(); return }
        guard !judging else { return }
        let at = LinkModel.now
        judging = true
        Task { [weak self] in
            guard let me = self else { return }
            await CalibrationModel.waitForWindow(at: at, link: me.link) { [weak me] in me?.samples ?? [] }
            guard let self else { return }
            self.judging = false
            guard let offset = self.link.clock.offset, let session = self.session else {
                self.feedback = .init(text: "No motion from the Watch yet. Check it's streaming.", good: false)
                return
            }
            let verdict = Capture.judge(Capture.window(self.samples, around: at, offset: offset))
            guard case let .accepted(q) = verdict else {
                self.feedback = .init(text: verdict.message, good: false)
                return
            }
            let alignment = HeadingAlignment.between(neutral: self.profile.fit.neutralPose, centre: q)
            self.control.setAlignment(alignment, for: session)
            self.done = true
            self.feedback = .init(text: String(format: "Lined up (heading turned %.0f°)", alignment.radians * 180 / .pi), good: true)
        }
    }

    func reject() {}
    func escape() { finish() }
    func quit() { finish() }

    func stop() {
        if let subscription { link.unsubscribe(subscription) }
        subscription = nil
    }

    private func finish() {
        stop()
        onFinish?()
    }
}

/// The recentre screen: one target in the middle, what to do under it.
struct RecentreCanvas: View {
    let model: RecentreModel
    @Environment(LinkModel.self) private var link

    var body: some View {
        GeometryReader { geo in
            TimelineView(.periodic(from: .now, by: 0.25)) { _ in
                ZStack(alignment: .topLeading) {
                    Theme.bg
                    TargetRing(feedback: model.feedback, judging: model.judging)
                        .position(x: geo.size.width / 2, y: geo.size.height / 2)
                    VStack(spacing: 6) {
                        if let f = model.feedback {
                            Text(f.text).font(.system(size: 17, weight: .semibold)).foregroundStyle(f.good ? Theme.good : Theme.bad)
                        }
                        Text(model.instruction).font(.system(size: 15)).foregroundStyle(Theme.ink2)
                    }
                    .multilineTextAlignment(.center).frame(width: 460)
                    .position(x: geo.size.width / 2, y: geo.size.height / 2 + 70)
                    StreamBadge(stale: link.isStale, rate: link.rate, synced: link.clock.offset != nil).padding(16)
                }
            }
        }
        .ignoresSafeArea()
    }
}
