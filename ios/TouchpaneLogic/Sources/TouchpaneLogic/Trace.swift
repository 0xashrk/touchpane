import Foundation

/// Stage 2 (spec section 3): a marker moves along a straight sweep between two stage 1 targets and Ash follows it with
/// the same fingertip. Each sweep starts and ends on a confirmed, still target; the moving part is a weak label (the
/// Mac knows where the marker was, not where the fingertip was).
public struct Sweep: Codable, Sendable, Equatable, Hashable {
    public var from: ScreenPoint
    public var to: ScreenPoint
    public init(from: ScreenPoint, to: ScreenPoint) {
        self.from = from
        self.to = to
    }

    public var reversed: Sweep { Sweep(from: to, to: from) }

    /// Horizontal, vertical and both diagonals through the centre, each both ways: eight sweeps, all between stage 1
    /// targets so the ends are positions Ash already confirmed.
    public static let standard: [Sweep] = {
        let lo = CalibrationTargets.inset, hi = 1 - CalibrationTargets.inset
        let forward = [
            Sweep(from: ScreenPoint(u: lo, v: 0.5), to: ScreenPoint(u: hi, v: 0.5)),
            Sweep(from: ScreenPoint(u: 0.5, v: lo), to: ScreenPoint(u: 0.5, v: hi)),
            Sweep(from: ScreenPoint(u: lo, v: lo), to: ScreenPoint(u: hi, v: hi)),
            Sweep(from: ScreenPoint(u: hi, v: lo), to: ScreenPoint(u: lo, v: hi)),
        ]
        return forward.flatMap { [$0, $0.reversed] }
    }()

    /// Length in logical points on a display of this size.
    public func length(width: Double, height: Double) -> Double { from.distance(to: to, width: width, height: height) }

    /// Seconds the marker takes at `speed` logical points per second.
    public func duration(width: Double, height: Double, speed: Double = Trace.speed) -> Double {
        length(width: width, height: height) / speed
    }

    /// Marker position `t` seconds after it starts moving. Eased at both ends (half a cosine) so the finger isn't asked
    /// to jump to full speed; clamped before the start and after the end.
    public func position(at t: Double, duration: Double) -> ScreenPoint {
        let x = duration > 0 ? min(max(t / duration, 0), 1) : 1
        let s = (1 - cos(Double.pi * x)) / 2
        return ScreenPoint(u: from.u + (to.u - from.u) * s, v: from.v + (to.v - from.v) * s)
    }
}

public enum Trace {
    /// A comfortable following pace in logical points per second (a starting value; spec section 6 numbers are
    /// proposals).
    public static let speed = 250.0

    /// One labelled sample: what the Watch read and where the marker was at that instant on the Mac's clock.
    public struct Pair: Sendable, Equatable {
        public let sample: MotionSample
        public let marker: ScreenPoint
    }

    /// Pairs each sample taken while the marker moved (Mac uptime `start` to `start + duration`) with the marker's
    /// position at the sample's time, mapped onto the Mac's clock with `offset` (Mac uptime minus Watch uptime). The
    /// network arrival time plays no part: spec "packet arrival time alone is not the movement time".
    public static func pairs(_ samples: [MotionSample], sweep: Sweep, start: Double, duration: Double,
                             offset: Double) -> [Pair] {
        samples.compactMap { s in
            let t = s.watchUptime + offset - start
            guard t >= 0, t <= duration else { return nil }
            return Pair(sample: s, marker: sweep.position(at: t, duration: duration))
        }
    }

    /// How far a fitted pointer stayed from the marker over a trace, in logical points: median and 95th percentile.
    /// Nil without pairs.
    public static func error(_ pairs: [Pair], fit: OrientationFit, width: Double, height: Double)
        -> (median: Double, p95: Double)? {
        let d = pairs.map { fit.predict($0.sample.quaternion).distance(to: $0.marker, width: width, height: height) }
        guard let median = Stats.median(d), let p95 = Stats.percentile(d, 0.95) else { return nil }
        return (median, p95)
    }
}
