import Foundation
import Testing
@testable import TouchpaneLogic

struct TraceTests {
    @Test func theStandardSweepsRunBetweenStageOneTargetsBothWays() {
        #expect(Sweep.standard.count == 8)
        let targets = Set(CalibrationTargets.nine)
        #expect(Sweep.standard.allSatisfy { targets.contains($0.from) && targets.contains($0.to) })
        #expect(Sweep.standard.allSatisfy { Sweep.standard.contains($0.reversed) })
    }

    @Test func theMarkerStartsStillEndsStillAndIsHalfwayAtHalfTime() {
        let s = Sweep.standard[0]
        #expect(s.position(at: -1, duration: 2) == s.from)
        #expect(s.position(at: 0, duration: 2) == s.from)
        #expect(s.position(at: 3, duration: 2) == s.to)
        let mid = s.position(at: 1, duration: 2)
        #expect(abs(mid.u - 0.5) < 1e-9 && abs(mid.v - 0.5) < 1e-9)
        #expect(abs(s.duration(width: 1000, height: 600) - 800.0 / Trace.speed) < 1e-9)
    }

    @Test func samplesArePairedOnTheMacsClockNotByArrival() {
        let sweep = Sweep(from: ScreenPoint(u: 0, v: 0.5), to: ScreenPoint(u: 1, v: 0.5))
        // Watch clock 10 s behind; the marker moved from Mac time 20 to 22.
        let samples = (0..<200).map { i in
            MotionSample(seq: i, watchUptime: 9 + Double(i) * 0.02, q: [0, 0, 0, 1], rot: [0, 0, 0], acc: [0, 0, 0], grav: [0, 0, -1])
        }
        let pairs = Trace.pairs(samples, sweep: sweep, start: 20, duration: 2, offset: 10)
        #expect(pairs.count == 101)
        #expect(pairs.first!.marker == sweep.from && pairs.last!.marker == sweep.to)
    }

    @Test func traceErrorMeasuresDistanceFromTheMarker() throws {
        let sweep = Sweep(from: ScreenPoint(u: 0.5, v: 0.5), to: ScreenPoint(u: 0.5, v: 0.5))
        // Pointer predicted at u = 0.6 throughout: 100 points away on a 1000-wide display.
        let q = Quaternion.axisAngle([0, 0, 1], 0.1)
        let samples = (0..<10).map { i in
            MotionSample(seq: i, watchUptime: Double(i) * 0.1, q: [q.x, q.y, q.z, q.w], rot: [0, 0, 0], acc: [0, 0, 0], grav: [0, 0, -1])
        }
        let pairs = Trace.pairs(samples, sweep: sweep, start: 0, duration: 1, offset: 0)
        let e = try #require(Trace.error(pairs, fit: unitFit, width: 1000, height: 600))
        #expect(abs(e.median - 100) < 1e-6)
    }
}

struct SessionTests {
    func record() -> SessionRecord {
        let sample = MotionSample(seq: 0, watchUptime: 1.5, q: [0, 0, 0, 1], rot: [0.1, 0, 0], acc: [0, 0, 0.01], grav: [0, 0, -1])
        let display = DisplayInfo(id: 1, x: 0, y: 0, width: 1728, height: 1117, scale: 2)
        return SessionRecord(
            id: "s1", createdAt: Date(timeIntervalSince1970: 1_800_000_000), display: display, notes: "left wrist, seated",
            offset: 12.5, offsetUncertainty: 0.002, samples: [sample],
            points: [
                .init(target: ScreenPoint(u: 0.5, v: 0.5), pass: 1, macTime: 3, accepted: true, reason: nil, orientation: [0, 0, 0, 1]),
                .init(target: ScreenPoint(u: 0.1, v: 0.1), pass: 2, macTime: 4, accepted: false, reason: "moving", orientation: nil),
            ],
            traces: [.init(sweep: Sweep.standard[0], start: 5, duration: 5.5, accepted: false, reason: "rejected by Ash")],
            fit: unitFit)
    }

    @Test func aSessionSurvivesSavingAndLoading() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = SessionStore(folder: folder)
        try store.save(record())
        #expect(store.list().map(\.id) == ["s1"])
        #expect(try store.load("s1") == record())
        try store.delete("s1")
        #expect(store.list().isEmpty)
    }

    @Test func onlyAcceptedPointsWithAnOrientationFeedTheFit() {
        let passes = record().passes
        #expect(passes[0].count == 1 && passes[1].isEmpty)
    }

    @Test func theProfileSurvivesSavingAndLoading() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("profile.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let profile = Profile(fit: unitFit, display: record().display, sessionID: "s1",
                              createdAt: Date(timeIntervalSince1970: 1_800_000_000), medianShare: 0.02, thrust: .standard)
        try profile.save(to: url)
        #expect(Profile.load(from: url) == profile)
        #expect(Profile.load(from: url.appendingPathExtension("missing")) == nil)
    }
}
