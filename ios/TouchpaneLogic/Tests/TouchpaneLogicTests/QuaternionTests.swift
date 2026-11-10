import Testing
@testable import TouchpaneLogic

struct QuaternionTests {
    @Test func relativeOrientationUndoesTheNeutralPose() {
        let neutral = Quaternion.axisAngle([0, 1, 0], 0.8)
        let turned = (neutral * Quaternion.axisAngle([0, 0, 1], 0.2)).normalized
        let r = turned.relative(to: neutral).rotationVector
        #expect(abs(r[0]) < 1e-9 && abs(r[1]) < 1e-9 && abs(r[2] - 0.2) < 1e-9)
        #expect(neutral.relative(to: neutral).rotationVector.allSatisfy { abs($0) < 1e-9 })
    }

    @Test func theMeanOfOppositeSignsIsTheSameOrientation() {
        let q = Quaternion.axisAngle([1, 0, 0], 0.1)
        let flipped = Quaternion(x: -q.x, y: -q.y, z: -q.z, w: -q.w)  // same rotation
        let m = Quaternion.mean([q, flipped, q])
        #expect(abs(abs(m.x) - abs(q.x)) < 1e-9 && abs(abs(m.w) - abs(q.w)) < 1e-9)
    }
}
