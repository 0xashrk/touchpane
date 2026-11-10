import Foundation

/// Stage 1 capture: the 0.5 s of motion around a confirmation, accepted only if the wrist held still (spec section 2:
/// "Record about 0.5 seconds of low-motion data around confirmation. Reject an obviously moving sample").
public enum Capture {
    public struct Thresholds: Sendable, Equatable {
        /// Root-mean-square rotation speed, rad/s.
        public var rotation: Double
        /// Root-mean-square user acceleration, g.
        public var acceleration: Double
        /// Fewer samples than this in the window means the stream had a gap.
        public var minSamples: Int
        public init(rotation: Double = 0.12, acceleration: Double = 0.03, minSamples: Int = 18) {
            self.rotation = rotation
            self.acceleration = acceleration
            self.minSamples = minSamples
        }
    }

    public enum Verdict: Sendable, Equatable {
        case accepted(orientation: Quaternion)
        case tooFewSamples(Int)
        case moving(rotation: Double, acceleration: Double)

        public var isAccepted: Bool { if case .accepted = self { true } else { false } }

        /// What the Mac shows Ash.
        public var message: String {
            switch self {
            case .accepted: "Accepted"
            case let .tooFewSamples(n): "Only \(n) readings arrived. Check the Watch is connected, then press Space again."
            case .moving: "Your wrist moved. Hold still on the target and press Space again."
            }
        }
    }

    /// Samples taken in the half-open window [at - half, at + half) of Mac uptime (`offset` = Mac uptime minus Watch
    /// uptime).
    public static func window(_ samples: [MotionSample], around at: Double, half: Double = 0.25,
                              offset: Double) -> [MotionSample] {
        samples.filter { let t = $0.watchUptime + offset; return t >= at - half - 1e-9 && t < at + half - 1e-9 }
    }

    public static func judge(_ window: [MotionSample], _ limits: Thresholds = Thresholds()) -> Verdict {
        guard window.count >= limits.minSamples else { return .tooFewSamples(window.count) }
        let rot = Stats.rms(window.map(\.rotationSpeed)), acc = Stats.rms(window.map(\.accelerationSize))
        guard rot <= limits.rotation, acc <= limits.acceleration else { return .moving(rotation: rot, acceleration: acc) }
        return .accepted(orientation: Quaternion.mean(window.map(\.quaternion)))
    }
}
