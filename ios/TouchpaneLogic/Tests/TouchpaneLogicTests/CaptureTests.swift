import Testing
@testable import TouchpaneLogic

struct CaptureTests {
    func samples(rot: Double, acc: Double, count: Int = 25, start: Double = 100) -> [MotionSample] {
        (0..<count).map { i in
            MotionSample(seq: i, t: start + Double(i) * 0.02, q: [0, 0, 0, 1], rot: [rot, 0, 0], acc: [0, acc, 0], grav: [0, 0, -1])
        }
    }

    @Test func aStillTouchIsAcceptedAndAMovingOneIsNot() {
        #expect(Capture.judge(samples(rot: 0.02, acc: 0.005)).isAccepted)
        #expect(Capture.judge(samples(rot: 0.5, acc: 0.005)) == .moving(rotation: 0.5, acceleration: 0.005))
        #expect(!Capture.judge(samples(rot: 0.02, acc: 0.2)).isAccepted)
        #expect(Capture.judge(samples(rot: 0.0, acc: 0.0, count: 5)) == .tooFewSamples(5))
    }

    @Test func theWindowIsTakenOnTheMacsTimeline() {
        // Watch clock 3 s behind the Mac: a Space press at Mac time 103.25 is Watch time 100.25.
        let window = Capture.window(samples(rot: 0, acc: 0, count: 50), around: 103.25, offset: 3)
        #expect(window.count == 25 && window.first!.t >= 100.0 - 1e-9 && window.last!.t <= 100.5 + 1e-9)
    }
}
