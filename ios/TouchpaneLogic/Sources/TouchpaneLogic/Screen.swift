import Foundation

/// A point on the selected display in normalised coordinates: u from 0 to 1 across, v from 0 to 1 top to bottom
/// (spec section 2). The Mac converts to logical points of the display; physical size isn't needed.
public struct ScreenPoint: Codable, Sendable, Equatable, Hashable {
    public var u: Double
    public var v: Double
    public init(u: Double, v: Double) {
        self.u = u
        self.v = v
    }

    /// Logical points in a display rectangle given with a top-left origin (Core Graphics global coordinates).
    public func points(inX x: Double, y: Double, width: Double, height: Double) -> (x: Double, y: Double) {
        (x + u * width, y + v * height)
    }

    public func distance(to other: ScreenPoint, width: Double, height: Double) -> Double {
        let dx = (u - other.u) * width, dy = (v - other.v) * height
        return (dx * dx + dy * dy).squareRoot()
    }
}

/// The nine stage 1 targets and the order they're visited in.
public enum CalibrationTargets {
    /// Inset from the edges so targets sit inside the bezel (spec: keep targets slightly inside it).
    public static let inset = 0.1

    /// Row by row, top-left first.
    public static let nine: [ScreenPoint] = [inset, 0.5, 1 - inset].flatMap { v in
        [inset, 0.5, 1 - inset].map { u in ScreenPoint(u: u, v: v) }
    }

    /// Two passes over all nine: the first in a shuffled order, the second in a different one (spec: "Visit all nine
    /// positions twice, with the second pass in a different order"). `seed` makes it repeatable for a session.
    public static func visits(seed: UInt64) -> [ScreenPoint] {
        var rng = SplitMix64(seed: seed)
        let first = nine.shuffled(using: &rng)
        var second = first
        while second == first || second.first == first.last { second = nine.shuffled(using: &rng) }
        return first + second
    }
}

/// A small seeded generator (Swift's default one can't be seeded).
public struct SplitMix64: RandomNumberGenerator, Sendable {
    var state: UInt64
    public init(seed: UInt64) { state = seed }
    public mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}
