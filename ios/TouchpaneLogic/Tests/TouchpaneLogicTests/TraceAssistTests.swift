import Foundation
import Testing
@testable import TouchpaneLogic

struct TraceAssistTests {
    /// The wrist pose that points at `p` on the unit wrist (one screen per radian), plus an error in radians.
    func pose(_ p: ScreenPoint, du: Double = 0, dv: Double = 0) -> Quaternion {
        Quaternion.axisAngle([0, 0, 1], p.u - 0.5 + du) * Quaternion.axisAngle([0, 1, 0], -(p.v - 0.5 + dv))
    }

    /// Pass 1 has `noise` (a fidgety first round); pass 2 is clean, so the fold trained on pass 1 shows the fit's own
    /// error.
    func passes(noise: Double, seed: UInt64) -> [[OrientationFit.Point]] {
        var rng = SplitMix64(seed: seed)
        return [noise, 0].map { noise in
            CalibrationTargets.nine.map { t in
                OrientationFit.Point(pose(t, du: Double.random(in: -noise...noise, using: &rng),
                                          dv: Double.random(in: -noise...noise, using: &rng)), t)
            }
        }
    }

    func traces(lag: Double = 0) -> [OrientationFit.Point] {
        Sweep.standard.flatMap { s in
            stride(from: 0.0, through: 1.0, by: 0.05).map { x in
                // A finger lagging the marker points where the marker was a moment ago.
                OrientationFit.Point(pose(s.position(at: max(x - lag, 0), duration: 1)), s.position(at: x, duration: 1))
            }
        }
    }

    @Test func cleanTracesImproveNoisyTouchesAndAreKept() throws {
        let c = try #require(FitCheck.choose(passes(noise: 0.05, seed: 1), traces: traces(), width: 1728, height: 1117))
        #expect(c.useTraces)
        #expect(c.chosen.median < c.pointOnly.median)
    }

    @Test func laggingTracesThatHurtAreDropped() throws {
        let c = try #require(FitCheck.choose(passes(noise: 0.0005, seed: 2), traces: traces(lag: 0.3), width: 1728,
                                             height: 1117))
        #expect(!c.useTraces)
        #expect(c.chosen == c.pointOnly)
    }

    @Test func withoutTracesThePointFitStands() throws {
        let c = try #require(FitCheck.choose(passes(noise: 0.01, seed: 3), traces: [], width: 1728, height: 1117))
        #expect(c.traceAssisted == nil && !c.useTraces)
    }
}
