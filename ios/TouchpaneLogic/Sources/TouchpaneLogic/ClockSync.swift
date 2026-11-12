import Foundation

/// Estimates the offset between the Watch's uptime and the Mac's from request round trips (NTP-style), so samples can be
/// placed on the Mac's timeline. Spec section 3: "Estimate the clock offset and network delay before pairing them".
/// Both sides use uptime (seconds since boot, monotonic): wall clocks can be adjusted mid-session. The two devices
/// booted at different times, so the offset can be days; that's fine, it's just a number.
///
/// One exchange: the Watch sends at `t0` (Watch uptime), the Mac receives at `t1` and replies at `t2` (Mac uptime), the
/// Watch receives at `t3` (Watch uptime). offset = Mac uptime minus Watch uptime.
public struct ClockSync: Sendable {
    public struct Exchange: Codable, Sendable, Equatable {
        public let t0, t1, t2, t3: Double
        public init(t0: Double, t1: Double, t2: Double, t3: Double) {
            self.t0 = t0
            self.t1 = t1
            self.t2 = t2
            self.t3 = t3
        }
        /// Time on the wire both ways (the Mac's processing time removed).
        public var roundTrip: Double { (t3 - t0) - (t2 - t1) }
        public var offset: Double { ((t1 - t0) + (t2 - t3)) / 2 }
    }

    public private(set) var exchanges: [Exchange] = []
    /// Only the most recent exchanges count, so a drifting clock is followed.
    public let window: Int

    public init(window: Int = 30) { self.window = window }

    public mutating func add(_ e: Exchange) {
        guard e.roundTrip >= 0 else { return }
        exchanges.append(e)
        if exchanges.count > window { exchanges.removeFirst(exchanges.count - window) }
    }

    /// Fewer exchanges than this and there's no offset yet: calibration and control wait (nil means not synced).
    public static let minimumExchanges = 3

    /// The offset from the quickest third of recent exchanges, and at least three of them (their median): slow round
    /// trips are the ones whose two directions are least likely to have taken equal time.
    public var offset: Double? {
        guard exchanges.count >= Self.minimumExchanges else { return nil }
        // Round trips within a microsecond count as equal; ties go to the newer exchange, so a drifting clock is followed.
        func key(_ e: (offset: Int, element: Exchange)) -> (Double, Int) { ((e.element.roundTrip * 1e6).rounded(), -e.offset) }
        let fastest = exchanges.enumerated().sorted { key($0) < key($1) }
            .map(\.element).prefix(max(3, exchanges.count / 3))
        let offsets = fastest.map(\.offset).sorted()
        return offsets[offsets.count / 2]
    }

    /// Uncertainty of the offset: half the quickest round trip (the offset can be wrong by at most that much).
    public var uncertainty: Double? {
        guard exchanges.count >= Self.minimumExchanges else { return nil }
        return exchanges.map(\.roundTrip).min().map { $0 / 2 }
    }

    public func roundTripPercentile(_ p: Double) -> Double? {
        Stats.percentile(exchanges.map(\.roundTrip), p)
    }
}

public enum Stats {
    /// Nearest-rank percentile of `values` (p from 0 to 1); nil when empty.
    public static func percentile(_ values: [Double], _ p: Double) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let rank = Int((p * Double(sorted.count)).rounded(.up)) - 1
        return sorted[min(max(rank, 0), sorted.count - 1)]
    }

    public static func median(_ values: [Double]) -> Double? { percentile(values, 0.5) }

    public static func rms(_ values: [Double]) -> Double {
        values.isEmpty ? 0 : (values.map { $0 * $0 }.reduce(0, +) / Double(values.count)).squareRoot()
    }
}
