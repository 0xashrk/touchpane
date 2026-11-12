import Foundation
import Testing
@testable import TouchpaneLogic

struct HeadingAlignmentTests {
    /// A wrist pointing at (u, v) in the calibration stream: turned about z for u, tilted about y for v, from a
    /// neutral pose that isn't the identity.
    let neutral = Quaternion.axisAngle([0, 1, 0], 0.4) * Quaternion.axisAngle([1, 0, 0], -0.2)
    func pose(_ u: Double, _ v: Double) -> Quaternion {
        (Quaternion.axisAngle([0, 0, 1], (u - 0.5) * 0.6) * neutral * Quaternion.axisAngle([0, 1, 0], (v - 0.5) * 0.4)).normalized
    }

    @Test func aNewStreamsHeadingIsUndoneExactly() throws {
        let points = [0.1, 0.5, 0.9].flatMap { v in [0.1, 0.5, 0.9].map { u in OrientationFit.Point(pose(u, v), ScreenPoint(u: u, v: v)) } }
        let fit = try #require(OrientationFit.fit(points))
        for beta in [-2.5, -0.7, 0.3, 1.9, 3.0] {
            // The same physical poses, measured in a stream whose heading zero is turned by beta.
            let turn = Quaternion.axisAngle([0, 0, 1], beta)
            let align = HeadingAlignment.between(neutral: fit.neutralPose, centre: turn * pose(0.5, 0.5))
            for (u, v) in [(0.2, 0.3), (0.8, 0.7), (0.5, 0.5)] {
                let before = fit.predict(pose(u, v))
                let after = fit.predict(align.apply(turn * pose(u, v)))
                #expect(abs(before.u - after.u) < 1e-6 && abs(before.v - after.v) < 1e-6)
            }
        }
    }

    @Test func withoutAlignmentANewStreamIsOffToTheSide() throws {
        let points = [0.1, 0.5, 0.9].flatMap { v in [0.1, 0.5, 0.9].map { u in OrientationFit.Point(pose(u, v), ScreenPoint(u: u, v: v)) } }
        let fit = try #require(OrientationFit.fit(points))
        let shifted = fit.predict(Quaternion.axisAngle([0, 0, 1], 0.3) * pose(0.5, 0.5))
        #expect(abs(shifted.u - 0.5) > 0.2)  // why the alignment is needed
    }
}
