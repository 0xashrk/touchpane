import Foundation
import Testing
@testable import TouchpaneLogic

/// Synthetic wrist: pointing at (u, v) means turning about z by (u - 0.5) * 0.6 rad and about x by (v - 0.5) * 0.4 rad
/// from a neutral pose that isn't the identity.
struct FitTests {
    let neutral = Quaternion.axisAngle([0, 1, 0], 0.3)

    func pose(_ p: ScreenPoint, noise: Double = 0) -> Quaternion {
        let yaw = Quaternion.axisAngle([0, 0, 1], (p.u - 0.5) * 0.6 + noise)
        let pitch = Quaternion.axisAngle([1, 0, 0], (p.v - 0.5) * 0.4 - noise)
        return (neutral * yaw * pitch).normalized
    }

    @Test func aCleanWristIsRecoveredOnHeldOutPoints() throws {
        let points = CalibrationTargets.nine.map { OrientationFit.Point(pose($0), $0) }
        let model = try #require(OrientationFit.fit(points))
        let unseen = ScreenPoint(u: 0.3, v: 0.7)
        #expect(model.predict(pose(unseen)).distance(to: unseen, width: 1728, height: 1117) < 15)
    }

    @Test func crossValidationReportsErrorAndFlagsADisagreeingTarget() throws {
        var rng = SplitMix64(seed: 1)
        func pass(_ jitter: Double) -> [OrientationFit.Point] {
            CalibrationTargets.nine.map { t in
                OrientationFit.Point(pose(t, noise: Double.random(in: -jitter...jitter, using: &rng)), t)
            }
        }
        let clean = try #require(FitCheck.crossValidate([pass(0.004), pass(0.004)], width: 1728, height: 1117))
        #expect(clean.median < 25 && clean.unstable.isEmpty && clean.errors.count == 18)
        #expect(clean.medianShare < 0.02)

        var second = pass(0.004)
        let corner = second.firstIndex { $0.target == ScreenPoint(u: 0.9, v: 0.9) }!
        second[corner] = OrientationFit.Point(pose(ScreenPoint(u: 0.6, v: 0.6)), second[corner].target)  // posture shifted
        let shifted = try #require(FitCheck.crossValidate([pass(0.004), second], width: 1728, height: 1117))
        #expect(shifted.unstable.contains(ScreenPoint(u: 0.9, v: 0.9)))
        #expect(shifted.p95 > clean.p95)
    }

    @Test func tooFewPointsDontFit() {
        #expect(OrientationFit.fit(Array(CalibrationTargets.nine.prefix(3)).map { OrientationFit.Point(pose($0), $0) }) == nil)
    }

    @Test func theVerdictFollowsErrorAndDisagreement() {
        func report(_ share: Double, unstable: Int) -> FitCheck.Report {
            FitCheck.Report(errors: [], median: 0, p95: 0, medianShare: share,
                            unstable: Array(CalibrationTargets.nine.prefix(unstable)))
        }
        #expect(FitCheck.Verdict(report(0.02, unstable: 0)) == .good)
        #expect(FitCheck.Verdict(report(0.02, unstable: 2)) == .shaky)  // accurate on average, but spots disagree
        #expect(FitCheck.Verdict(report(0.05, unstable: 0)) == .shaky)
        #expect(FitCheck.Verdict(report(0.05, unstable: 9)) == .poor)
        #expect(FitCheck.Verdict(report(0.10, unstable: 0)) == .poor)
    }
}
