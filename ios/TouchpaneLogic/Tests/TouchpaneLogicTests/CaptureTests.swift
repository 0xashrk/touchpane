import Testing
@testable import TouchpaneLogic

struct CaptureTests {
    func samples(rot: Double, acc: Double, count: Int = 25, start: Double = 100) -> [MotionSample] {
        (0..<count).map { i in
            MotionSample(seq: i, watchUptime: start + Double(i) * 0.02, q: [0, 0, 0, 1], rot: [rot, 0, 0], acc: [0, acc, 0], grav: [0, 0, -1])
        }
    }

    @Test func aStillTouchIsAcceptedAndAMovingOneIsNot() {
        #expect(Capture.judge(samples(rot: 0.02, acc: 0.005)).isAccepted)
        #expect(Capture.judge(samples(rot: 0.5, acc: 0.005)) == .moving(rotation: 0.5, acceleration: 0.005))
        #expect(!Capture.judge(samples(rot: 0.02, acc: 0.2)).isAccepted)
        #expect(Capture.judge(samples(rot: 0.0, acc: 0.0, count: 5)) == .tooFewSamples(5))
    }

    @Test func devicesBootedDaysApartStillLineUp() {
        // Watch up 1,000 s, Mac up four days: the offset is huge and only the difference matters.
        var sync = ClockSync()
        let offset = 4 * 86_400.0 - 1_000
        for i in 0..<5 {
            let t0 = 1_000 + Double(i)
            sync.add(ClockSync.Exchange(t0: t0, t1: t0 + 0.01 + offset, t2: t0 + 0.011 + offset, t3: t0 + 0.021))
        }
        let samples = self.samples(rot: 0, acc: 0, count: 100, start: 1_000)
        let press = 1_001.0 + offset  // Space pressed at Mac uptime matching Watch uptime 1001
        let window = Capture.window(samples, around: press, offset: sync.offset!)
        // The first 20 ms tick inside [1000.75, 1001.25) of Watch uptime.
        #expect(window.count == 25 && abs(window.first!.watchUptime - 1_000.76) < 1e-6)
    }

    @Test func theWindowIsTakenOnTheMacsTimeline() {
        // Watch clock 3 s behind the Mac: a Space press at Mac time 103.25 is Watch time 100.25.
        let window = Capture.window(samples(rot: 0, acc: 0, count: 50), around: 103.25, offset: 3)
        #expect(window.count == 25 && window.first!.watchUptime >= 100.0 - 1e-9 && window.last!.watchUptime <= 100.5 + 1e-9)
    }
}
