import Foundation

/// One Euro filter (Casiez, Roussel and Vogel, CHI 2012): a low-pass whose cut-off rises with speed, so a still pointer
/// stops trembling and a moving one doesn't lag. Units here are screen fractions (u, v) and seconds.
public struct OneEuroFilter: Sendable {
    /// Cut-off at rest, Hz: lower means steadier when still.
    public var minCutoff: Double
    /// How fast the cut-off rises with speed: higher means less lag when moving.
    public var beta: Double
    public var derivativeCutoff: Double

    private var last: (t: Double, x: Double, dx: Double)?

    public init(minCutoff: Double = 1.0, beta: Double = 4.0, derivativeCutoff: Double = 1.0) {
        self.minCutoff = minCutoff
        self.beta = beta
        self.derivativeCutoff = derivativeCutoff
    }

    static func alpha(cutoff: Double, dt: Double) -> Double {
        let tau = 1 / (2 * Double.pi * cutoff)
        return 1 / (1 + tau / dt)
    }

    public mutating func filter(_ x: Double, at t: Double) -> Double {
        guard let prev = last, t > prev.t else {
            if last == nil { last = (t, x, 0) }
            return last!.x
        }
        let dt = t - prev.t
        let dx = (x - prev.x) / dt
        let edx = prev.dx + Self.alpha(cutoff: derivativeCutoff, dt: dt) * (dx - prev.dx)
        let cutoff = minCutoff + beta * abs(edx)
        let ex = prev.x + Self.alpha(cutoff: cutoff, dt: dt) * (x - prev.x)
        last = (t, ex, edx)
        return ex
    }

    public mutating func reset() { last = nil }
}

/// The pointer from the fitted mapping: each orientation becomes a smoothed screen point, clamped to the display.
/// Keeps a short history so a click can be placed where the pointer was just before the push started (spec section 5:
/// "capture the last stable pointer location from a short history buffer").
public struct PointerTrack: Sendable {
    public let fit: OrientationFit
    private var fu: OneEuroFilter
    private var fv: OneEuroFilter
    private var history: [(t: Double, p: ScreenPoint)] = []
    public static let historySeconds = 1.0

    public init(fit: OrientationFit, filter: OneEuroFilter = OneEuroFilter()) {
        self.fit = fit
        fu = filter
        fv = filter
    }

    /// `t`: the sample's time on the Mac's clock.
    public mutating func update(_ q: Quaternion, at t: Double) -> ScreenPoint {
        let raw = fit.predict(q)
        let p = ScreenPoint(u: min(max(fu.filter(raw.u, at: t), 0), 1), v: min(max(fv.filter(raw.v, at: t), 0), 1))
        history.append((t, p))
        if let cut = history.firstIndex(where: { $0.t >= t - Self.historySeconds }), cut > 0 { history.removeFirst(cut) }
        return p
    }

    /// The latest point at or before `t`, or the oldest kept if all are later.
    public func point(at t: Double) -> ScreenPoint? {
        history.last(where: { $0.t <= t })?.p ?? history.first?.p
    }

    public var latest: ScreenPoint? { history.last?.p }

    public mutating func reset() {
        fu.reset()
        fv.reset()
        history.removeAll()
    }
}
