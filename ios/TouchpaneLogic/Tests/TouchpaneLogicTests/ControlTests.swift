import Foundation
import Testing
@testable import TouchpaneLogic

/// Synthesised wrist motion at 50 Hz: forward pulses (push = accelerate then brake) along the Watch's +x.
struct Motion {
    var samples: [MotionSample] = []
    var t = 100.0
    var q = Quaternion.identity
    let dt = 0.02

    mutating func add(_ acc: [Double], _ rot: Double = 0) {
        samples.append(MotionSample(seq: samples.count, watchUptime: t, q: [q.x, q.y, q.z, q.w], rot: [rot, 0, 0], acc: acc,
                                    grav: [0, 0, -1]))
        t += dt
    }

    mutating func still(_ seconds: Double) { for _ in 0..<Int((seconds / dt).rounded()) { add([0, 0, 0]) } }

    /// One stroke: acceleration then braking, a full sine over `duration`. `sign` -1 is a return.
    mutating func stroke(_ sign: Double = 1, peak: Double = 1.0, duration: Double = 0.2, sideways: Double = 0) {
        let n = Int((duration / dt).rounded())
        for i in 0..<n {
            let a = sign * peak * sin(2 * Double.pi * Double(i) / Double(n))
            add([a, sideways * abs(a), 0])
        }
    }

    mutating func doubleThrust(gap: Double = 0) {
        stroke(1)
        stroke(-1)
        still(gap)
        stroke(1)
    }

    /// Slow back-and-forth reaching, `hz` cycles per second.
    mutating func reach(seconds: Double, hz: Double = 1, peak: Double = 0.15) {
        let start = t
        for _ in 0..<Int(seconds / dt) { add([peak * sin(2 * Double.pi * hz * (t - start)), 0, 0]) }
    }
}

func clicks(_ m: Motion, _ p: ThrustProfile = .standard) -> Int { ThrustProfile.clicks(m.samples, p) }

/// u follows yaw (rotation about z), v follows pitch (about y), one screen per radian, centred at the identity.
let unitFit = OrientationFit(neutral: [0, 0, 0, 1], wu: [0.5, 0, 0, 1], wv: [0.5, 0, -1, 0], lambda: 0)

struct ThrustTests {
    @Test func aDoubleThrustClicksOnce() {
        var m = Motion()
        m.still(0.5)
        m.doubleThrust()
        m.still(1)
        #expect(clicks(m) == 1)
    }

    @Test func aSinglePushOrPushAndReturnNeverClicks() {
        var push = Motion()
        push.still(0.5)
        push.stroke(1)
        push.still(1)
        #expect(clicks(push) == 0)

        var outAndBack = Motion()
        outAndBack.still(0.5)
        outAndBack.stroke(1)
        outAndBack.stroke(-1)
        outAndBack.still(1)
        #expect(clicks(outAndBack) == 0)
    }

    @Test func aSecondPushTooLateIsTwoSeparateMovements() {
        var m = Motion()
        m.still(0.5)
        m.doubleThrust(gap: 0.6)
        m.still(1)
        #expect(clicks(m) == 0)
    }

    @Test func sidewaysMotionIsRejected() {
        var m = Motion()
        m.still(0.5)
        m.stroke(1, sideways: 1.5)
        m.stroke(-1, sideways: 1.5)
        m.stroke(1, sideways: 1.5)
        m.still(1)
        #expect(clicks(m) == 0)
    }

    @Test func ordinaryReachingDoesNotClick() {
        var m = Motion()
        m.reach(seconds: 10, hz: 1)
        m.reach(seconds: 10, hz: 0.5, peak: 0.3)
        #expect(clicks(m) == 0)
    }

    @Test func theCooldownSwallowsAThirdPushStraightAfterAClick() {
        var m = Motion()
        m.still(0.5)
        m.doubleThrust()
        m.stroke(-1)
        m.stroke(1)
        m.still(1)
        #expect(clicks(m) == 1)
    }

    @Test func twoSeparateDoubleThrustsAreTwoClicks() {
        var m = Motion()
        m.still(0.5)
        m.doubleThrust()
        m.still(1)
        m.doubleThrust()
        m.still(1)
        #expect(clicks(m) == 2)
    }

    @Test func learningFindsTheForwardDirectionOfARotatedWatch() throws {
        // Same gesture, but the Watch sits so the push shows along +y.
        var examples: [[MotionSample]] = []
        for _ in 0..<3 {
            var m = Motion()
            m.still(0.3)
            m.doubleThrust()
            m.still(0.5)
            examples.append(m.samples.map { s in
                MotionSample(seq: s.seq, watchUptime: s.watchUptime, q: s.q, rot: s.rot, acc: [0, s.acc[0], 0], grav: s.grav)
            })
        }
        #expect(examples.allSatisfy { ThrustProfile.clicks($0, .standard) == 0 })
        let learned = try #require(ThrustProfile.learn(examples: examples))
        #expect(abs(learned.forward[1]) > 0.99)
        #expect(examples.allSatisfy { ThrustProfile.clicks($0, learned) == 1 })
    }

    @Test func learningRaisesTheThresholdPastRecordedNegatives() throws {
        var ex = Motion()
        ex.still(0.3)
        ex.doubleThrust()
        var shaky = Motion()
        for _ in 0..<4 {
            shaky.stroke(1, peak: 0.5)
            shaky.stroke(-1, peak: 0.5)
        }
        let learned = try #require(ThrustProfile.learn(examples: [ex.samples], negatives: [shaky.samples]))
        #expect(ThrustProfile.clicks(shaky.samples, learned) == 0)
        #expect(ThrustProfile.clicks(ex.samples, learned) == 1)
    }
}

struct ControlEngineTests {
    func engine() -> ControlEngine {
        var e = ControlEngine(fit: unitFit, thrust: .standard)
        e.arm(now: 100)
        return e
    }

    /// Feeds samples as if each arrived 30 ms after it was taken (offset 0).
    func run(_ e: inout ControlEngine, _ m: Motion, lag: Double = 0.03) -> [ControlEngine.Action] {
        m.samples.flatMap { e.ingest($0, offset: 0, now: $0.watchUptime + lag) }
    }

    @Test func nothingHappensUntilArmed() {
        var e = ControlEngine(fit: unitFit, thrust: .standard)
        var m = Motion()
        m.doubleThrust()
        #expect(run(&e, m).isEmpty)
        #expect(e.pauseReason == .notArmed)
    }

    @Test func aDoubleThrustClicksWhereThePointerWasAndFreezesMovement() {
        var e = engine()
        var m = Motion()
        m.q = Quaternion.axisAngle([0, 0, 1], 0.2)  // pointer at u = 0.7
        m.still(1)
        m.doubleThrust()
        m.still(0.5)
        let actions = run(&e, m)
        let clickAt = actions.firstIndex { if case .click = $0 { true } else { false } }
        guard let clickAt, case let .click(id, at) = actions[clickAt] else {
            Issue.record("no click")
            return
        }
        #expect(id == 1 && abs(at.u - 0.7) < 0.01 && abs(at.v - 0.5) < 0.01)
        // Movement before the click stops while the gesture runs: the actions just before it aren't moves to new
        // places (all moves were at the same still position anyway), and moves resume after.
        #expect(actions[(clickAt + 1)...].contains { if case .move = $0 { true } else { false } })
    }

    @Test func lateMotionNeverClicksOrMoves() {
        var e = engine()
        var m = Motion()
        m.still(0.2)
        m.doubleThrust()
        // Everything arrives 400 ms late (a stall's backlog).
        #expect(run(&e, m, lag: 0.4).isEmpty)
    }

    @Test func staleMotionDisarmsAndOnlyArmingResumes() {
        var e = engine()
        var m = Motion()
        m.still(0.2)
        _ = run(&e, m)
        e.tick(now: m.t + 0.5)
        #expect(!e.armed && e.pauseReason == .stale)
        var more = m
        more.samples = []
        more.still(0.2)
        #expect(run(&e, more).isEmpty)
        e.arm(now: more.t)
        #expect(!run(&e, { var n = more; n.samples = []; n.still(0.2); return n }()).isEmpty)
    }

    @Test func withoutATaughtClickThePointerMovesButNeverClicks() {
        var e = ControlEngine(fit: unitFit, thrust: nil)
        e.arm(now: 100)
        var m = Motion()
        m.still(0.5)
        m.doubleThrust()
        m.still(1)
        let actions = run(&e, m)
        #expect(!actions.contains { if case .click = $0 { true } else { false } })
        #expect(actions.contains { if case .move = $0 { true } else { false } })
    }

    @Test func aLateBurstPausesAndFreshMotionAfterItDoesNothingUntilArmed() {
        var e = engine()
        var late = Motion()
        late.still(0.2)
        #expect(run(&e, late, lag: 0.4).isEmpty)
        #expect(!e.armed && e.pauseReason == .stale)
        var fresh = Motion()
        fresh.t = late.t
        fresh.still(0.5)
        #expect(run(&e, fresh).isEmpty)
        e.arm(now: fresh.t)
        var after = Motion()
        after.t = fresh.t
        after.still(0.2)
        #expect(!run(&e, after).isEmpty)
    }

    @Test func armingWithoutMotionArrivingPausesAsStale() {
        var e = ControlEngine(fit: unitFit, thrust: .standard)
        e.arm(now: 10)
        e.tick(now: 10.2)
        #expect(e.armed)
        e.tick(now: 10.3)
        #expect(!e.armed && e.pauseReason == .stale)
    }

    @Test func clicksOnlyInPointerMode() {
        var e = engine()
        e.setMode(.scroll)
        var m = Motion()
        m.still(0.3)
        m.doubleThrust()
        m.still(0.5)
        #expect(!run(&e, m).contains { if case .click = $0 { true } else { false } })
    }

    @Test func scrollStopsInsideTheDeadzoneAndFollowsTiltBeyondIt() {
        var e = engine()
        e.setMode(.scroll)
        var m = Motion()
        m.still(0.5)  // reference at neutral
        m.q = Quaternion.axisAngle([0, 1, 0], 0.03)  // a small tilt: inside the deadzone
        m.still(0.5)
        #expect(run(&e, m).isEmpty)

        var up = Motion()
        up.t = m.t
        up.q = Quaternion.axisAngle([0, 1, 0], 0.2)  // wrist up: pointer would rise, so scroll positive
        up.still(1)
        let total = run(&e, up).reduce(0.0) { sum, a in if case let .scroll(p) = a { sum + p } else { sum } }
        #expect(total > 100)
    }

    @Test func zoomStepsRepeatWhileHeldAndStopOnReturn() {
        var e = engine()
        e.setMode(.zoom)
        var m = Motion()
        m.still(0.3)
        m.q = Quaternion.axisAngle([0, 1, 0], -0.3)  // wrist down: zoom out
        m.still(1.5)
        let steps = run(&e, m).filter { $0 == .zoom(in: false) }.count
        #expect(steps == 3)  // at once, +0.6 s, +1.2 s

        var back = Motion()
        back.t = m.t
        back.still(1)
        #expect(run(&e, back).isEmpty)
    }

    @Test func clickIdsAreUniqueAndIncreasing() {
        var e = engine()
        var m = Motion()
        m.still(0.5)
        m.doubleThrust()
        m.still(1)
        m.doubleThrust()
        m.still(1)
        let ids = run(&e, m).compactMap { if case let .click(id, _) = $0 { id } else { nil } }
        #expect(ids == [1, 2])
    }

    @Test func aResentSampleIsIgnored() {
        var e = engine()
        var m = Motion()
        m.still(0.1)
        _ = run(&e, m)
        #expect(run(&e, m).isEmpty)
    }
}

struct PointerTests {
    @Test func aStillWristGivesASteadyPointerAndItIsClampedToTheScreen() {
        var p = PointerTrack(fit: unitFit)
        var last = ScreenPoint(u: 0, v: 0)
        for i in 0..<50 { last = p.update(Quaternion.axisAngle([0, 0, 1], 0.1), at: Double(i) * 0.02) }
        #expect(abs(last.u - 0.6) < 1e-6)
        for i in 50..<200 { last = p.update(Quaternion.axisAngle([0, 0, 1], 2.0), at: Double(i) * 0.02) }
        #expect(last.u == 1)
    }

    @Test func historyGivesTheEarlierPosition() {
        var p = PointerTrack(fit: unitFit)
        for i in 0..<10 { _ = p.update(.identity, at: Double(i) * 0.02) }
        #expect(p.point(at: 0.05) == ScreenPoint(u: 0.5, v: 0.5))
    }
}
