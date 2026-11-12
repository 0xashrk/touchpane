import Foundation
import Testing
@testable import TouchpaneLogic

struct HeldOutTestTests {
    @Test func twentyUnseenTargetsInsideTheBezelAwayFromCalibration() {
        let t = HeldOutTest.targets(seed: 7)
        #expect(t.count == 20)
        #expect(t.allSatisfy { (0.06...0.94).contains($0.u) && (0.06...0.94).contains($0.v) })
        for p in t {
            #expect(CalibrationTargets.nine.allSatisfy { hypot($0.u - p.u, $0.v - p.v) >= 0.07 })
        }
        #expect(HeldOutTest.targets(seed: 7) == t && HeldOutTest.targets(seed: 8) != t)
    }

    @Test func eachTargetThreeTimesNeverTwiceInARow() {
        let t = HeldOutTest.targets(seed: 3)
        let v = HeldOutTest.visits(t, seed: 3)
        #expect(v.count == 60)
        #expect(t.allSatisfy { p in v.filter { $0 == p }.count == 3 })
        #expect(zip(v, v.dropFirst()).allSatisfy { $0 != $1 })
    }

    @Test func theReportCountsVisitsWithinThirtyPoints() throws {
        // 1000 × 1000 display: errors of 10, 20, 25, 40 points.
        let results = [10.0, 20, 25, 40].map {
            HeldOutTest.Result(target: ScreenPoint(u: 0.5, v: 0.5), predicted: ScreenPoint(u: 0.5 + $0 / 1000, v: 0.5))
        }
        let r = try #require(HeldOutTest.report(results, width: 1000, height: 1000))
        #expect(abs(r.within - 0.75) < 1e-9 && !r.meetsGoal)
        #expect(abs(r.median - 20) < 1e-6 && abs(r.p95 - 40) < 1e-6)
        #expect(abs(r.medianShare - 20 / 1000 / 2.squareRoot()) < 1e-9)
        #expect(HeldOutTest.report([], width: 1, height: 1) == nil)
    }
}

struct ClockSyncMinimumTests {
    @Test func oneOrTwoExchangesAreNotEnoughToSync() {
        var sync = ClockSync()
        for i in 0..<2 {
            sync.add(ClockSync.Exchange(t0: Double(i), t1: Double(i) + 5.01, t2: Double(i) + 5.011, t3: Double(i) + 0.021))
            #expect(sync.offset == nil && sync.uncertainty == nil)
        }
        sync.add(ClockSync.Exchange(t0: 2, t1: 7.01, t2: 7.011, t3: 2.021))
        #expect(sync.offset != nil && sync.uncertainty != nil)
    }
}
