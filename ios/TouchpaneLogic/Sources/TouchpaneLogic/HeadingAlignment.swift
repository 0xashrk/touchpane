import Foundation

/// Lines a new Watch stream's heading up with the calibration's (D14). The Watch measures attitude from an arbitrary
/// zero for heading, fixed per stream: tilt is anchored to gravity, but which way is "straight ahead" can differ by any
/// angle about the vertical between streams. A profile's neutral pose belongs to the calibration's stream; to use it in
/// a later stream, Ash points at the screen's centre once, and the difference in heading between that and the neutral
/// pose is applied to every new orientation before the fit sees it.
public struct HeadingAlignment: Codable, Sendable, Equatable {
    /// Rotation about the vertical (world z) applied to orientations from the new stream, radians.
    public let radians: Double

    public static let identity = HeadingAlignment(radians: 0)

    public init(radians: Double) { self.radians = radians }

    /// Heading of an orientation about world z (the yaw of a z-y-x decomposition). A rotation about world z applied
    /// on the left changes exactly this angle.
    public static func heading(_ q: Quaternion) -> Double {
        atan2(2 * (q.w * q.z + q.x * q.y), 1 - 2 * (q.y * q.y + q.z * q.z))
    }

    /// From the calibration's neutral pose and the pose captured pointing at the centre in the new stream.
    public static func between(neutral: Quaternion, centre: Quaternion) -> HeadingAlignment {
        var d = heading(neutral) - heading(centre)
        d = atan2(sin(d), cos(d))  // shortest way round
        return HeadingAlignment(radians: d)
    }

    public func apply(_ q: Quaternion) -> Quaternion {
        (Quaternion.axisAngle([0, 0, 1], radians) * q).normalized
    }
}

extension OrientationFit {
    public var neutralPose: Quaternion { Quaternion(x: neutral[0], y: neutral[1], z: neutral[2], w: neutral[3]) }
}
