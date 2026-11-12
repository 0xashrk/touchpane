import Foundation

/// The Test stage (spec section 6, "Position accuracy"): 20 targets the calibration never used, each confirmed three
/// times with the predicted pointer hidden. Reports median and 95th-percentile error in points and as a share of the
/// display diagonal, and how many visits landed within 30 points (aim: 90%).
public enum HeldOutTest {
    public static let targetCount = 20
    public static let visitsPerTarget = 3
    /// Spec: "Aim for 90% within 30 logical points".
    public static let goodWithin = 30.0
    public static let goal = 0.9

    /// Targets inside the bezel, at least `spacing` (screen fraction) from each stage 1 target and each other.
    public static func targets(seed: UInt64, count: Int = targetCount, spacing: Double = 0.07) -> [ScreenPoint] {
        var rng = SplitMix64(seed: seed)
        var out: [ScreenPoint] = []
        let lo = 0.06, hi = 0.94
        var attempts = 0
        while out.count < count, attempts < 10_000 {
            attempts += 1
            let p = ScreenPoint(u: Double.random(in: lo...hi, using: &rng), v: Double.random(in: lo...hi, using: &rng))
            let far = (CalibrationTargets.nine + out).allSatisfy { ($0.u - p.u) * ($0.u - p.u) + ($0.v - p.v) * ($0.v - p.v) >= spacing * spacing }
            if far { out.append(p) }
        }
        return out
    }

    /// Every target `visitsPerTarget` times: each round in a new shuffled order, never the same target twice in a row.
    public static func visits(_ targets: [ScreenPoint], seed: UInt64) -> [ScreenPoint] {
        var rng = SplitMix64(seed: seed ^ 0xA5A5)
        var out: [ScreenPoint] = []
        for _ in 0..<visitsPerTarget {
            var round = targets.shuffled(using: &rng)
            while round.count > 1, round.first == out.last { round = targets.shuffled(using: &rng) }
            out += round
        }
        return out
    }

    public struct Result: Codable, Sendable, Equatable {
        public let target: ScreenPoint
        public let predicted: ScreenPoint
        public init(target: ScreenPoint, predicted: ScreenPoint) {
            self.target = target
            self.predicted = predicted
        }
    }

    public struct Report: Codable, Sendable, Equatable {
        public let count: Int
        public let median: Double
        public let p95: Double
        public let medianShare: Double
        public let p95Share: Double
        /// Share of visits within `goodWithin` points.
        public let within: Double
        public var meetsGoal: Bool { within >= HeldOutTest.goal }
    }

    public static func report(_ results: [Result], width: Double, height: Double) -> Report? {
        let errors = results.map { $0.predicted.distance(to: $0.target, width: width, height: height) }
        guard let median = Stats.median(errors), let p95 = Stats.percentile(errors, 0.95) else { return nil }
        let diagonal = (width * width + height * height).squareRoot()
        return Report(count: errors.count, median: median, p95: p95, medianShare: median / diagonal, p95Share: p95 / diagonal,
                      within: Double(errors.filter { $0 <= goodWithin }.count) / Double(errors.count))
    }

    /// One saved test run.
    public struct Record: Codable, Sendable, Equatable {
        public let id: String
        public let createdAt: Date
        public let profileSession: String
        public let display: DisplayInfo
        public let notes: String
        public let results: [Result]
        public let rejected: Int
        public let report: Report?
        /// The Watch stream the touches came from, and the heading alignment used for it.
        public var streamSession: String?
        public var alignment: HeadingAlignment?
        public init(id: String, createdAt: Date, profileSession: String, display: DisplayInfo, notes: String,
                    results: [Result], rejected: Int, report: Report?, streamSession: String? = nil,
                    alignment: HeadingAlignment? = nil) {
            self.id = id
            self.createdAt = createdAt
            self.profileSession = profileSession
            self.display = display
            self.notes = notes
            self.results = results
            self.rejected = rejected
            self.report = report
            self.streamSession = streamSession
            self.alignment = alignment
        }
    }
}
