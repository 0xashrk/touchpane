import Foundation

/// Live control (spec sections 1 and 5): turns the motion stream into pointer moves, double-thrust clicks, scrolling
/// and zoom steps. Pure: the Mac app posts the actions; this decides them.
///
/// Safety (spec "Stop safely"): nothing happens unless armed. Motion older than `staleAfter` on the Mac's clock, a
/// lost stream or a changed display disarms, and only an explicit `arm` resumes. Samples that arrive late are never
/// turned into clicks, so a queued burst after a stall can't click. Each click has a unique id.
public struct ControlEngine: Sendable {
    public enum Mode: String, Codable, Sendable, CaseIterable { case pointer, scroll, zoom }

    public enum Action: Sendable, Equatable {
        case move(ScreenPoint)
        case click(id: Int, at: ScreenPoint)
        /// Logical points to scroll; positive scrolls the content up (wrist tilted up).
        case scroll(points: Double)
        case zoom(in: Bool)
    }

    public enum PauseReason: String, Sendable, Equatable {
        case notArmed = "Not armed"
        case stale = "Motion stopped arriving"
        case displayChanged = "The display changed"
        case user = "Paused"
    }

    public struct Settings: Sendable, Equatable {
        /// Spec section 5: a 250 ms stale-motion timeout as a starting value.
        public var staleAfter = 0.25
        /// Scroll: tilt (in screen heights of predicted pointer travel) ignored around the reference.
        public var scrollDeadzone = 0.06
        /// Points per second per screen height of tilt beyond the deadzone.
        public var scrollGain = 3000.0
        /// Zoom: tilt beyond this issues a step; held, it repeats.
        public var zoomThreshold = 0.12
        public var zoomRepeat = 0.6
        public init() {}
    }

    public let settings: Settings
    public private(set) var armed = false
    public private(set) var pauseReason: PauseReason? = .notArmed
    public private(set) var mode: Mode = .pointer
    public private(set) var clicks = 0

    private var pointer: PointerTrack
    /// Nil until Ash has taught his double thrust and ordinary movement (spec section 5, step 1): no clicks before.
    private var thrust: ThrustRecognizer?
    private var lastSampleAt: Double?
    /// Mac time control was armed: motion must start arriving within `staleAfter` of it.
    private var armedAt = 0.0
    /// How far back the click position is taken from when a push is recognised.
    public static let freezeLead = 0.15
    /// Scroll and zoom measure tilt from where the wrist was when the mode was chosen.
    private var reference: Double?
    private var zoomHeld: (inward: Bool, next: Double)?
    private var nextClickID: Int

    public init(fit: OrientationFit, thrust: ThrustProfile?, settings: Settings = Settings(), firstClickID: Int = 1) {
        pointer = PointerTrack(fit: fit)
        self.thrust = thrust.map { ThrustRecognizer(profile: $0) }
        self.settings = settings
        nextClickID = firstClickID
    }

    public var latest: ScreenPoint? { pointer.latest }
    public var isGesturing: Bool { thrust?.isGesturing ?? false }
    public var clicksEnabled: Bool { thrust != nil }

    /// Arms control at Mac time `now`. Starts fresh: no history from before the pause can produce an action.
    public mutating func arm(now: Double) {
        armed = true
        pauseReason = nil
        armedAt = now
        resetMotion()
    }

    public mutating func disarm(_ reason: PauseReason) {
        armed = false
        pauseReason = reason
        resetMotion()
    }

    public mutating func setMode(_ m: Mode) {
        guard m != mode else { return }
        mode = m
        thrust?.reset()
        reference = nil
        zoomHeld = nil
    }

    private mutating func resetMotion() {
        pointer.reset()
        thrust?.reset()
        reference = nil
        zoomHeld = nil
        lastSampleAt = nil
    }

    /// `offset`: Mac uptime minus Watch uptime. `now`: Mac uptime as the sample is handled.
    public mutating func ingest(_ s: MotionSample, offset: Double, now: Double) -> [Action] {
        guard armed else { return [] }
        let t = s.watchUptime + offset
        let prev = lastSampleAt
        if let prev, t <= prev { return [] }  // a resent or out-of-order sample
        lastSampleAt = t
        let dt = prev.map { min(t - $0, 0.1) } ?? 0.02
        let late = now - t > settings.staleAfter
        // Where the pointer was just before the push began: detection lags the push's start by a few samples.
        let before = pointer.point(at: t - Self.freezeLead)
        let p = pointer.update(s.quaternion, at: t)
        if late {
            // Motion this old means the stream stalled: stop now, before any fresher sample in the same delivery can
            // act. Only an explicit arm resumes.
            disarm(.stale)
            return []
        }
        switch mode {
        case .pointer:
            if let click = thrust?.ingest(s, at: t, frozenAt: before ?? p) {
                let id = nextClickID
                nextClickID += 1
                clicks += 1
                return [.click(id: id, at: click.frozen ?? p)]
            }
            return isGesturing ? [] : [.move(p)]
        case .scroll:
            let tilt = tilt(p)
            let beyond = abs(tilt) - settings.scrollDeadzone
            guard beyond > 0 else { return [] }
            return [.scroll(points: (tilt > 0 ? 1 : -1) * beyond * settings.scrollGain * dt)]
        case .zoom:
            let tilt = tilt(p)
            guard abs(tilt) > settings.zoomThreshold else {
                zoomHeld = nil
                return []
            }
            let inward = tilt > 0
            if let held = zoomHeld, held.inward == inward, t < held.next { return [] }
            zoomHeld = (inward, t + settings.zoomRepeat)
            return [.zoom(in: inward)]
        }
    }

    /// Wrist tilted up (pointer would rise) is positive, in screen heights from the reference.
    private mutating func tilt(_ p: ScreenPoint) -> Double {
        if reference == nil { reference = p.v }
        return reference! - p.v
    }

    /// Call often (every frame or ~20 ms): disarms when motion stops arriving.
    public mutating func tick(now: Double) {
        guard armed else { return }
        if now - (lastSampleAt ?? armedAt) > settings.staleAfter { disarm(.stale) }
    }
}
