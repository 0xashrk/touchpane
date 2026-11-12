import Carbon.HIToolbox
import AppKit
import Foundation
import TouchpaneLogic

/// Live control on the Mac (spec steps 3 and 4): the active profile's mapping drives the system pointer, a double
/// thrust clicks, tilt scrolls or zooms. Starts paused. Control runs only while both sides agree: Ash allows it here and
/// presses Start control on the Watch (D8). Stale motion, a changed display, the emergency shortcut or Pause stop it;
/// only a new Start from the Watch resumes.
@MainActor @Observable
final class ControlModel {
    private(set) var profile: Profile?
    /// The Mac side of arming. Turning it off stops control at once.
    var allowed = false {
        didSet { if !allowed { stop(.user) } }
    }
    private(set) var armed = false
    private(set) var mode = ControlEngine.Mode.pointer
    private(set) var reason: String? = ControlEngine.PauseReason.notArmed.rawValue
    private(set) var lastClick = 0
    private(set) var clicks = 0
    private(set) var hasPermission = InputAdapter.hasPermission
    /// Heading alignments for Watch streams other than the calibration's own, by stream session (D14).
    private(set) var alignments: [String: HeadingAlignment] = [:]

    /// How to read the given stream's orientations with the profile: identity for the calibration's own stream, the
    /// recentred alignment for others, nil until Ash has recentred in that stream.
    func alignment(for session: String?) -> HeadingAlignment? {
        guard let profile, let session else { return nil }
        if session == profile.streamSession { return .identity }
        return alignments[session]
    }

    func setAlignment(_ a: HeadingAlignment, for session: String) {
        alignments[session] = a
        trace(String(format: "[control] recentred: heading turned %.1f°", a.radians * 180 / .pi))
    }

    /// The current stream needs a recentre before the profile can be used.
    var needsRecentre: Bool { profile != nil && link.session != nil && alignment(for: link.session) == nil }

    /// Clicks only after the double thrust and ordinary movement were both taught (spec section 5).
    var clicksEnabled: Bool { profile?.thrust != nil }
    let teacher = ThrustTeacher()
    var shortcut: EmergencyShortcut = EmergencyShortcut(rawValue: UserDefaults.standard.string(forKey: "shortcut") ?? "")
        ?? .controlOptionSpace {
        didSet {
            UserDefaults.standard.set(shortcut.rawValue, forKey: "shortcut")
            registerShortcut()
        }
    }

    private let link: LinkModel
    private let input = InputAdapter()
    @ObservationIgnored private var engine: ControlEngine?
    @ObservationIgnored private var ticker: Timer?
    @ObservationIgnored private var hotKey: HotKey?
    /// False if another app already holds the shortcut.
    private(set) var shortcutRegistered = false
    @ObservationIgnored private var screenObserver: NSObjectProtocol?

    init(link: LinkModel) {
        self.link = link
        reloadProfile()
        link.onControl = { [weak self] request in self?.handle(request) ?? Self.unavailable }
        link.controlState = { [weak self] in self?.state ?? Self.unavailable }
        link.subscribe { [weak self] batch in self?.receive(batch) }
        ticker = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.screensChanged() }
        }
        registerShortcut()
    }

    static let unavailable = Wire.ControlState(allowedOnMac: false, armed: false, mode: .pointer,
                                               reason: "Control isn't available", lastClick: 0)

    var state: Wire.ControlState {
        Wire.ControlState(allowedOnMac: allowed, armed: armed, mode: mode, reason: reason, lastClick: lastClick)
    }

    /// The newest Test run on the active profile, if any (spec section 6).
    private(set) var latestTest: HeldOutTest.Record?

    /// What the pointer is, in honest words: spec decision rule, "if the finger map does not generalise beyond its
    /// calibration posture, retain a calibrated wrist-rotation controller and describe it as such".
    var mappingDescription: String? {
        guard let report = latestTest?.report else { return nil }
        return report.meetsGoal ? "Touch mapping: passed the test"
            : String(format: "Wrist-rotation pointer: the touch test reached %.0f%% within 30 pt, short of 90%%",
                     report.within * 100)
    }

    func reloadProfile() {
        profile = Profile.load(from: Storage.profileURL)
        latestTest = profile.flatMap { p in TestStore.all().first { $0.profileSession == p.sessionID } }
        stop(.notArmed)
        engine = profile.map { ControlEngine(fit: $0.fit, thrust: $0.thrust, firstClickID: lastClick + 1) }
        engine?.setMode(mode)
    }

    func refreshPermission() { hasPermission = InputAdapter.hasPermission }

    /// What blocks arming, in words; nil when it can arm.
    var blocker: String? {
        if !allowed { return "Control isn't allowed on the Mac" }
        if !link.pairedByInvite { return "The Watch was paired with a typed code: pair by scanning the QR code to use control" }
        guard let profile else { return "No calibration profile yet" }
        if needsRecentre { return "Recentre: point at the centre of the screen once for this Watch stream" }
        if latestTest == nil { return "Run the Test on this calibration first" }
        if !hasPermission { return "Touchpane needs the Accessibility permission to move the pointer" }
        if !Displays.isUnchanged(profile.display) { return "The calibrated display isn't connected as it was" }
        if link.isStale || link.clock.offset == nil { return "The Watch isn't streaming" }
        return nil
    }

    // MARK: arming

    private func handle(_ request: Wire.ControlRequest) -> Wire.ControlState {
        switch request.action {
        case .arm: arm()
        case .disarm: stop(.user)
        case .mode: if let m = request.mode { setMode(m) }
        }
        return state
    }

    private func arm() {
        refreshPermission()
        if let blocker {
            reason = blocker
            return
        }
        engine?.arm(now: LinkModel.now)
        input.reset()
        armed = true
        reason = nil
        trace("[control] armed")
    }

    /// Pause from the Mac (menu, shortcut, Allow off) or the Watch.
    func stop(_ why: ControlEngine.PauseReason) {
        engine?.disarm(why)
        if armed { trace("[control] paused: \(why.rawValue)") }
        armed = false
        reason = why.rawValue
    }

    func setMode(_ m: ControlEngine.Mode) {
        mode = m
        engine?.setMode(m)
        input.reset()
    }

    private func tick() {
        guard armed, var engine else { return }
        engine.tick(now: LinkModel.now)
        self.engine = engine
        if !engine.armed { stop(engine.pauseReason ?? .stale) }
    }

    private func screensChanged() {
        guard armed, let profile, !Displays.isUnchanged(profile.display) else { return }
        stop(.displayChanged)
    }

    // MARK: motion

    private func receive(_ batch: MotionBatch) {
        teacher.receive(batch)
        guard armed, var engine, let profile, let offset = link.clock.offset else { return }
        // A stream not lined up with the calibration's heading would put the pointer off to the side: stop.
        guard let align = alignment(for: batch.session) else {
            stop(.user)
            reason = "The Watch stream changed: recentre to continue"
            return
        }
        let now = LinkModel.now
        for s in batch.samples {
            let q = align.apply(s.quaternion)
            let aligned = MotionSample(seq: s.seq, watchUptime: s.watchUptime, q: [q.x, q.y, q.z, q.w], rot: s.rot, acc: s.acc,
                                       grav: s.grav)
            for action in engine.ingest(aligned, offset: offset, now: now) { perform(action, on: profile.display) }
        }
        self.engine = engine
    }

    private func perform(_ action: ControlEngine.Action, on display: DisplayInfo) {
        switch action {
        case let .move(p): input.move(to: p, on: display)
        case let .click(id, p):
            if input.click(id: id, at: p, on: display) {
                lastClick = id
                clicks += 1
                trace("[control] click \(id)")
            }
        case let .scroll(points): input.scroll(points: points)
        case let .zoom(inward): input.zoom(in: inward)
        }
    }

    // MARK: click gesture

    func saveLearnedThrust() -> Bool {
        guard var profile, let learned = teacher.learn() else { return false }
        profile.thrust = learned
        do {
            try profile.save(to: Storage.profileURL)
        } catch {
            return false
        }
        reloadProfile()
        teacher.clear()
        return true
    }

    // MARK: emergency shortcut

    private func registerShortcut() {
        hotKey?.unregister()
        hotKey = HotKey(keyCode: shortcut.keyCode, modifiers: shortcut.carbonModifiers) { [weak self] in self?.stop(.user) }
        shortcutRegistered = hotKey != nil
    }
}

/// The configurable Mac emergency shortcut (spec section 1): pauses control from any app.
enum EmergencyShortcut: String, CaseIterable, Identifiable {
    case controlOptionSpace, controlOptionCommandP, controlOptionEscape
    var id: String { rawValue }

    var title: String {
        switch self {
        case .controlOptionSpace: "Control-Option-Space"
        case .controlOptionCommandP: "Control-Option-Command-P"
        case .controlOptionEscape: "Control-Option-Escape"
        }
    }

    var keyCode: UInt32 {
        switch self {
        case .controlOptionSpace: UInt32(kVK_Space)
        case .controlOptionCommandP: UInt32(kVK_ANSI_P)
        case .controlOptionEscape: UInt32(kVK_Escape)
        }
    }

    var carbonModifiers: UInt32 {
        switch self {
        case .controlOptionSpace, .controlOptionEscape: UInt32(controlKey | optionKey)
        case .controlOptionCommandP: UInt32(controlKey | optionKey | cmdKey)
        }
    }
}
