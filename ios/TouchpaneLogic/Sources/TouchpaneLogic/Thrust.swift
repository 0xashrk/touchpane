import Foundation

/// How Ash's double thrust looks (spec section 5, step 1 "Learn the movement"): the forward direction in the Watch's
/// frame and the speeds and timing that count. The default works before any learning: on the left wrist with the
/// crown towards the hand, the Watch's +x axis points along the forearm to the fingers, so a push towards the screen
/// is +x user acceleration.
public struct ThrustProfile: Codable, Sendable, Equatable {
    /// Unit vector in the Watch's device frame.
    public var forward: [Double]
    /// Forward speed (m/s, from leaky integration of user acceleration) that starts a push; the return must reach
    /// the same speed backwards.
    public var onSpeed: Double
    /// Speed below which a push or return has ended.
    public var offSpeed: Double
    /// Longest time from the start of the first push to the start of the second (spec: about 450 ms to start).
    public var maxGap: Double
    /// Shortest gap: faster than this is a shake, not two pushes.
    public var minGap: Double
    /// Sideways acceleration may be at most this share of forward acceleration over the gesture (RMS).
    public var maxSideways: Double

    public init(forward: [Double] = [1, 0, 0], onSpeed: Double = 0.12, offSpeed: Double = 0.04, maxGap: Double = 0.6,
                minGap: Double = 0.12, maxSideways: Double = 0.8) {
        self.forward = forward
        self.onSpeed = onSpeed
        self.offSpeed = offSpeed
        self.maxGap = maxGap
        self.minGap = minGap
        self.maxSideways = maxSideways
    }

    public static let standard = ThrustProfile()

    /// Learns from recorded deliberate double thrusts (`examples`) and ordinary arm movement (`negatives`): the
    /// forward direction is the average direction of the strongest acceleration in each example (signed towards the
    /// default), the start speed half the typical peak, raised if needed so no negative recording would click, and the
    /// gap from the slowest example plus a margin. Nil if there's nothing to learn from.
    public static func learn(examples: [[MotionSample]], negatives: [[MotionSample]] = [],
                             base: ThrustProfile = .standard) -> ThrustProfile? {
        guard !examples.isEmpty else { return nil }
        var sum = [0.0, 0.0, 0.0]
        for ex in examples {
            guard let peak = ex.max(by: { $0.accelerationSize < $1.accelerationSize }), peak.accelerationSize > 0 else { continue }
            let sign = dot(peak.acc, base.forward) >= 0 ? 1.0 : -1.0
            for i in 0..<3 { sum[i] += sign * peak.acc[i] / peak.accelerationSize }
        }
        let n = (sum.map { $0 * $0 }.reduce(0, +)).squareRoot()
        guard n > 1e-9 else { return nil }
        var learned = base
        learned.forward = sum.map { $0 / n }

        let peaks = examples.map { ForwardSpeed.trace($0, forward: learned.forward).map(\.speed).max() ?? 0 }
        guard let typical = Stats.median(peaks), typical > 0 else { return nil }
        learned.onSpeed = max(0.06, typical * 0.5)
        learned.offSpeed = learned.onSpeed / 3
        let gaps = examples.compactMap { ex -> Double? in
            var r = ThrustRecognizer(profile: learned)
            for s in ex { r.ingest(s, at: s.watchUptime, frozenAt: nil) }
            return r.lastGap
        }
        if let slowest = gaps.max() { learned.maxGap = min(max(slowest * 1.3, 0.35), 0.9) }

        // Raise the start speed until no negative recording clicks, but never above 90% of the typical peak.
        while negatives.contains(where: { clicks($0, learned) > 0 }), learned.onSpeed < typical * 0.9 {
            learned.onSpeed *= 1.1
            learned.offSpeed = learned.onSpeed / 3
        }
        return learned
    }

    static func clicks(_ samples: [MotionSample], _ p: ThrustProfile) -> Int {
        var r = ThrustRecognizer(profile: p)
        return samples.reduce(0) { n, s in n + (r.ingest(s, at: s.watchUptime, frozenAt: nil) != nil ? 1 : 0) }
    }
}

func dot(_ a: [Double], _ b: [Double]) -> Double { zip(a, b).map(*).reduce(0, +) }

/// Forward speed from user acceleration: a leaky integral (time constant `tau`) so drift and slow posture changes
/// fade out. Not a position estimate (spec section 3: no double integration as the position source).
public enum ForwardSpeed {
    public static let tau = 0.25
    static let g = 9.81

    public static func trace(_ samples: [MotionSample], forward: [Double]) -> [(t: Double, speed: Double)] {
        var v = 0.0, last: Double?
        return samples.map { s in
            let dt = last.map { min(max(s.watchUptime - $0, 0), 0.1) } ?? 0.02
            last = s.watchUptime
            v = v * exp(-dt / tau) + dot(s.acc, forward) * g * dt
            return (s.watchUptime, v)
        }
    }
}

/// The double-thrust state machine (spec section 5): push, return, push again within the gap → one click at the
/// position frozen at the first push. A single push (with its braking), an incomplete sequence, too much sideways
/// motion or a second push too soon or too late cancels without clicking. A cooldown follows every click.
public struct ThrustRecognizer: Sendable {
    public let profile: ThrustProfile
    public static let cooldown = 0.4
    /// A push or return lasting longer than this is a reach, not a thrust.
    public static let maxStroke = 0.45

    enum Phase: Equatable { case idle, push(start: Double), waitReturn, returning, waitSecond }

    public struct Click: Sendable, Equatable {
        /// Mac time the first push started.
        public let firstPush: Double
        /// Mac time the click was recognised.
        public let at: Double
        public let frozen: ScreenPoint?
    }

    private var phase = Phase.idle
    private var speed = 0.0
    private var lastT: Double?
    private var firstPush = 0.0
    private var phaseStart = 0.0
    private var frozen: ScreenPoint?
    private var forwardEnergy = 0.0
    private var sideEnergy = 0.0
    private var cooldownUntil = -Double.infinity
    /// Gap between the two pushes of the last click (for learning).
    public private(set) var lastGap: Double?

    public init(profile: ThrustProfile = .standard) { self.profile = profile }

    /// True between the first push and the click or cancel: the pointer should stay frozen.
    public var isGesturing: Bool { phase != .idle }
    public var frozenPoint: ScreenPoint? { isGesturing ? frozen : nil }

    public mutating func reset() {
        phase = .idle
        speed = 0
        lastT = nil
        frozen = nil
    }

    /// `t`: the sample's time on the Mac's clock. `frozenAt`: where the pointer was just before now, frozen if this
    /// sample starts a push.
    @discardableResult
    public mutating func ingest(_ s: MotionSample, at t: Double, frozenAt: ScreenPoint?) -> Click? {
        let dt = lastT.map { min(max(t - $0, 0), 0.1) } ?? 0.02
        lastT = t
        let fwd = dot(s.acc, profile.forward)
        speed = speed * exp(-dt / ForwardSpeed.tau) + fwd * ForwardSpeed.g * dt
        let side2 = max(s.accelerationSize * s.accelerationSize - fwd * fwd, 0)
        if phase != .idle {
            forwardEnergy += fwd * fwd
            sideEnergy += side2
        }
        let on = profile.onSpeed, off = profile.offSpeed

        switch phase {
        case .idle:
            guard t >= cooldownUntil, speed > on else { return nil }
            phase = .push(start: t)
            firstPush = t
            phaseStart = t
            frozen = frozenAt
            forwardEnergy = fwd * fwd
            sideEnergy = side2
        case let .push(start):
            if t - start > Self.maxStroke { return cancel() }
            if speed < off { enter(.waitReturn, t) }
        case .waitReturn:
            if t - firstPush > profile.maxGap { return cancel() }
            if speed > on { return cancel() }  // pushed on without returning: one long reach
            if speed < -on { enter(.returning, t) }
        case .returning:
            if t - phaseStart > Self.maxStroke || t - firstPush > profile.maxGap { return cancel() }
            if speed > -off { enter(.waitSecond, t) }
        case .waitSecond:
            let gap = t - firstPush
            if gap > profile.maxGap { return cancel() }
            guard speed > on else { return nil }
            guard gap >= profile.minGap,
                  sideEnergy <= profile.maxSideways * profile.maxSideways * forwardEnergy else { return cancel() }
            let click = Click(firstPush: firstPush, at: t, frozen: frozen)
            lastGap = gap
            phase = .idle
            frozen = nil
            cooldownUntil = t + Self.cooldown
            return click
        }
        return nil
    }

    private mutating func enter(_ p: Phase, _ t: Double) {
        phase = p
        phaseStart = t
    }

    private mutating func cancel() -> Click? {
        phase = .idle
        frozen = nil
        return nil
    }
}
