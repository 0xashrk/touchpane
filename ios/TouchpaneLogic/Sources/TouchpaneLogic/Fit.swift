import Foundation

/// The first model (spec section 3): a small regularised mapping from wrist orientation, relative to the neutral pose,
/// to a point on the display. Linear to start (the spec's first model): a constant and the rotation vector. Nine
/// points per cross-validation fold can't support curved terms; add them only if held-out trials improve.
/// Ridge regression, one model for u and one for v. The penalty is small because the features are radians (tilts of
/// 0.1 to 0.3, squares near 0.01): 0.02 shrank every prediction to the centre (checked on a synthetic wrist).
public struct OrientationFit: Codable, Sendable, Equatable {
    public static let version = 1
    public let neutral: [Double]
    public let wu: [Double]
    public let wv: [Double]
    public let lambda: Double

    public struct Point: Sendable, Equatable {
        public let orientation: Quaternion
        public let target: ScreenPoint
        public init(_ orientation: Quaternion, _ target: ScreenPoint) {
            self.orientation = orientation
            self.target = target
        }
    }

    static func features(_ q: Quaternion, neutral: Quaternion) -> [Double] {
        let r = q.relative(to: neutral).rotationVector
        return [1, r[0], r[1], r[2]]
    }

    /// Fits on confirmed points. The neutral pose is the mean orientation of the centre target's visits, or of all
    /// points when there's no centre. `extra` are lower-confidence labels (trace samples, spec section 3) counted at
    /// `extraWeight` each; they never move the neutral pose.
    public static func fit(_ points: [Point], extra: [Point] = [], extraWeight: Double = 0, lambda: Double = 1e-4)
        -> OrientationFit? {
        guard points.count >= 4 else { return nil }
        let centre = points.filter { abs($0.target.u - 0.5) < 1e-9 && abs($0.target.v - 0.5) < 1e-9 }
        let neutral = Quaternion.mean((centre.isEmpty ? points : centre).map(\.orientation))
        let used = extraWeight > 0 ? points + extra : points
        let weights = points.map { _ in 1.0 } + (extraWeight > 0 ? extra.map { _ in extraWeight } : [])
        let x = used.map { features($0.orientation, neutral: neutral) }
        guard let wu = ridge(x, used.map(\.target.u), weights, lambda),
              let wv = ridge(x, used.map(\.target.v), weights, lambda) else { return nil }
        return OrientationFit(neutral: [neutral.x, neutral.y, neutral.z, neutral.w], wu: wu, wv: wv, lambda: lambda)
    }

    public func predict(_ q: Quaternion) -> ScreenPoint {
        let f = Self.features(q, neutral: Quaternion(x: neutral[0], y: neutral[1], z: neutral[2], w: neutral[3]))
        return ScreenPoint(u: zip(f, wu).map(*).reduce(0, +), v: zip(f, wv).map(*).reduce(0, +))
    }

    /// Solves (XᵀWX + λΣw·I)w = XᵀWy, not penalising the constant. Nil if the system is singular.
    static func ridge(_ x: [[Double]], _ y: [Double], _ weights: [Double], _ lambda: Double) -> [Double]? {
        let n = x[0].count
        var a = [[Double]](repeating: [Double](repeating: 0, count: n), count: n)
        var b = [Double](repeating: 0, count: n)
        for ((row, target), w) in zip(zip(x, y), weights) {
            for i in 0..<n {
                b[i] += w * row[i] * target
                for j in 0..<n { a[i][j] += w * row[i] * row[j] }
            }
        }
        let total = weights.reduce(0, +)
        for i in 1..<n { a[i][i] += lambda * total }
        return solve(a, b)
    }

    /// Gaussian elimination with partial pivoting.
    static func solve(_ a: [[Double]], _ b: [Double]) -> [Double]? {
        var m = a, v = b
        let n = v.count
        for col in 0..<n {
            guard let pivot = (col..<n).max(by: { abs(m[$0][col]) < abs(m[$1][col]) }), abs(m[pivot][col]) > 1e-12 else {
                return nil
            }
            m.swapAt(col, pivot)
            v.swapAt(col, pivot)
            for r in 0..<n where r != col {
                let factor = m[r][col] / m[col][col]
                if factor == 0 { continue }
                for c in col..<n { m[r][c] -= factor * m[col][c] }
                v[r] -= factor * v[col]
            }
        }
        return (0..<n).map { v[$0] / m[$0][$0] }
    }
}

/// How well a fit generalises (spec stage 1 step 5 and section 3): fit on one pass, test on the other, both ways.
public enum FitCheck {
    public struct TargetError: Sendable, Equatable {
        public let target: ScreenPoint
        /// Logical points on the display.
        public let error: Double
    }

    public struct Report: Sendable, Equatable {
        public let errors: [TargetError]
        public let median: Double
        public let p95: Double
        /// As a share of the display diagonal.
        public let medianShare: Double
        /// Targets whose two visits disagree by more than `disagreement` points: posture or mapping unstable.
        public let unstable: [ScreenPoint]
    }

    /// `passes`: two lists of confirmed points (pass 1, pass 2). Display size in logical points.
    /// `extra`/`extraWeight`: trace labels added to every training fold. They come from separate trials, so the
    /// held-out touches stay independent of them.
    public static func crossValidate(_ passes: [[OrientationFit.Point]], width: Double, height: Double,
                                     disagreement: Double = 60, extra: [OrientationFit.Point] = [],
                                     extraWeight: Double = 0) -> Report? {
        guard passes.count == 2 else { return nil }
        var errors: [TargetError] = []
        var predicted: [ScreenPoint: [ScreenPoint]] = [:]
        for (train, test) in [(0, 1), (1, 0)] {
            guard let model = OrientationFit.fit(passes[train], extra: extra, extraWeight: extraWeight) else { return nil }
            for p in passes[test] {
                let guess = model.predict(p.orientation)
                errors.append(TargetError(target: p.target, error: guess.distance(to: p.target, width: width, height: height)))
                predicted[p.target, default: []].append(guess)
            }
        }
        let values = errors.map(\.error)
        let diagonal = (width * width + height * height).squareRoot()
        let unstable = predicted.filter { _, guesses in
            guesses.count == 2 && guesses[0].distance(to: guesses[1], width: width, height: height) > disagreement
        }.map(\.key).sorted { ($0.v, $0.u) < ($1.v, $1.u) }
        let median = Stats.median(values) ?? 0
        return Report(errors: errors, median: median, p95: Stats.percentile(values, 0.95) ?? 0,
                      medianShare: median / diagonal, unstable: unstable)
    }

    /// Point-only versus trace-assisted (spec section 3: "Use trace data at lower confidence, and keep it only if it
    /// improves independent tests"). Both are judged on the same held-out touches; traces win only by lowering the
    /// median error by at least 5% without raising the 95th percentile.
    public struct Choice: Sendable, Equatable {
        public let pointOnly: Report
        public let traceAssisted: Report?
        public var useTraces: Bool {
            guard let t = traceAssisted else { return false }
            return t.median <= pointOnly.median * 0.95 && t.p95 <= pointOnly.p95
        }
        public var chosen: Report { useTraces ? traceAssisted! : pointOnly }
    }

    /// Trace samples count a tenth of a confirmed touch each: a moving marker is a weak label.
    public static let traceWeight = 0.1

    public static func choose(_ passes: [[OrientationFit.Point]], traces: [OrientationFit.Point], width: Double,
                              height: Double) -> Choice? {
        guard let pointOnly = crossValidate(passes, width: width, height: height) else { return nil }
        let assisted = traces.isEmpty ? nil
            : crossValidate(passes, width: width, height: height, extra: traces, extraWeight: traceWeight)
        return Choice(pointOnly: pointOnly, traceAssisted: assisted)
    }

    /// The check's verdict in one word, for the result card: how far off the fit was on touches it didn't see, as a
    /// share of the display diagonal, and how many spots disagreed between visits. Starting values (spec: thresholds
    /// are proposals).
    public enum Verdict: Sendable, Equatable {
        case good, shaky, poor

        public static let goodShare = 0.03
        public static let shakyShare = 0.06

        public init(_ report: Report) {
            if report.medianShare <= Self.goodShare, report.unstable.count <= 1 {
                self = .good
            } else if report.medianShare <= Self.shakyShare, report.unstable.count <= 3 {
                self = .shaky
            } else {
                self = .poor
            }
        }
    }
}
