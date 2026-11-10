import Foundation

/// A unit quaternion for orientation maths: relative orientation to the neutral pose and the rotation vector the fit
/// uses as features.
public struct Quaternion: Sendable, Equatable {
    public var x, y, z, w: Double
    public init(x: Double, y: Double, z: Double, w: Double) {
        self.x = x
        self.y = y
        self.z = z
        self.w = w
    }

    public static let identity = Quaternion(x: 0, y: 0, z: 0, w: 1)

    public var conjugate: Quaternion { Quaternion(x: -x, y: -y, z: -z, w: w) }

    public static func * (a: Quaternion, b: Quaternion) -> Quaternion {
        Quaternion(x: a.w * b.x + a.x * b.w + a.y * b.z - a.z * b.y,
                   y: a.w * b.y - a.x * b.z + a.y * b.w + a.z * b.x,
                   z: a.w * b.z + a.x * b.y - a.y * b.x + a.z * b.w,
                   w: a.w * b.w - a.x * b.x - a.y * b.y - a.z * b.z)
    }

    public var normalized: Quaternion {
        let n = (x * x + y * y + z * z + w * w).squareRoot()
        return n > 0 ? Quaternion(x: x / n, y: y / n, z: z / n, w: w / n) : .identity
    }

    /// The rotation from `neutral` to this orientation, as the shorter of the two equivalent quaternions.
    public func relative(to neutral: Quaternion) -> Quaternion {
        let r = (neutral.conjugate * self).normalized
        return r.w < 0 ? Quaternion(x: -r.x, y: -r.y, z: -r.z, w: -r.w) : r
    }

    /// Axis times angle (radians): small rotations are close to the three tilt angles.
    public var rotationVector: [Double] {
        let q = w < 0 ? Quaternion(x: -x, y: -y, z: -z, w: -w) : self
        let s = (q.x * q.x + q.y * q.y + q.z * q.z).squareRoot()
        guard s > 1e-12 else { return [2 * q.x, 2 * q.y, 2 * q.z] }
        let angle = 2 * atan2(s, q.w)
        return [q.x / s * angle, q.y / s * angle, q.z / s * angle]
    }

    /// Rotation about a unit axis by `angle` radians.
    public static func axisAngle(_ axis: [Double], _ angle: Double) -> Quaternion {
        let s = sin(angle / 2)
        return Quaternion(x: axis[0] * s, y: axis[1] * s, z: axis[2] * s, w: cos(angle / 2))
    }

    /// Mean of nearby orientations (component average then normalised; fine for the small spreads of one capture).
    public static func mean(_ qs: [Quaternion]) -> Quaternion {
        guard let first = qs.first else { return .identity }
        var x = 0.0, y = 0.0, z = 0.0, w = 0.0
        for q in qs {
            let sign = (q.x * first.x + q.y * first.y + q.z * first.z + q.w * first.w) < 0 ? -1.0 : 1.0
            x += sign * q.x; y += sign * q.y; z += sign * q.z; w += sign * q.w
        }
        return Quaternion(x: x, y: y, z: z, w: w).normalized
    }
}
