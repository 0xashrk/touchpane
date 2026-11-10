import Testing
@testable import TouchpaneLogic

struct ScreenTests {
    @Test func nineTargetsSitInsideTheBezelOnAGrid() {
        #expect(CalibrationTargets.nine.count == 9)
        #expect(CalibrationTargets.nine.allSatisfy { (0.1...0.9).contains($0.u) && (0.1...0.9).contains($0.v) })
        #expect(Set(CalibrationTargets.nine).count == 9)
        #expect(CalibrationTargets.nine[4] == ScreenPoint(u: 0.5, v: 0.5))
    }

    @Test func twoPassesVisitEveryTargetTwiceInDifferentOrders() {
        let visits = CalibrationTargets.visits(seed: 42)
        let first = Array(visits.prefix(9)), second = Array(visits.suffix(9))
        #expect(Set(first) == Set(CalibrationTargets.nine) && Set(second) == Set(CalibrationTargets.nine))
        #expect(first != second && first.last != second.first)
        #expect(CalibrationTargets.visits(seed: 42) == visits && CalibrationTargets.visits(seed: 7) != visits)
    }

    @Test func normalisedPointsMapToDisplayPoints() {
        // MacBook built-in screen at its default "looks like" size, top-left origin.
        let p = ScreenPoint(u: 0.25, v: 0.5).points(inX: 0, y: 0, width: 1728, height: 1117)
        #expect(p.x == 432 && p.y == 558.5)
        #expect(ScreenPoint(u: 0, v: 0).distance(to: ScreenPoint(u: 1, v: 1), width: 3, height: 4) == 5)
    }
}
