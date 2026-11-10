import Foundation

/// One Core Motion device-motion reading from the Watch, as sent to the Mac (spec section 4, minimum fields).
/// `watchUptime` is CMDeviceMotion's timestamp: seconds since the Watch booted (monotonic, never adjusted). The Mac lines
/// samples up with its own events, which it times by its own uptime, through the clock offset (`ClockSync`).
public struct MotionSample: Codable, Sendable, Equatable {
    public var seq: Int
    public var watchUptime: Double
    /// Orientation as a unit quaternion (x, y, z, w), reference frame `xArbitraryZVertical`.
    public var q: [Double]
    /// Rotation rate, rad/s (x, y, z).
    public var rot: [Double]
    /// User acceleration (gravity removed), g (x, y, z).
    public var acc: [Double]
    /// Gravity direction, g (x, y, z).
    public var grav: [Double]

    public init(seq: Int, watchUptime: Double, q: [Double], rot: [Double], acc: [Double], grav: [Double]) {
        self.seq = seq
        self.watchUptime = watchUptime
        self.q = q
        self.rot = rot
        self.acc = acc
        self.grav = grav
    }

    public var quaternion: Quaternion { Quaternion(x: q[0], y: q[1], z: q[2], w: q[3]) }
    public var rotationSpeed: Double { (rot[0] * rot[0] + rot[1] * rot[1] + rot[2] * rot[2]).squareRoot() }
    public var accelerationSize: Double { (acc[0] * acc[0] + acc[1] * acc[1] + acc[2] * acc[2]).squareRoot() }
}

/// A small group of consecutive samples sent in one request (about 100 ms at 50 Hz).
public struct MotionBatch: Codable, Sendable, Equatable {
    /// The recording session on the Watch (new each time Start is pressed).
    public var session: String
    /// Watch uptime when the batch was sent.
    public var sentAt: Double
    public var samples: [MotionSample]

    public init(session: String, sentAt: Double, samples: [MotionSample]) {
        self.session = session
        self.sentAt = sentAt
        self.samples = samples
    }
}

/// What the Mac answers to a batch: the highest sequence number it now holds, so the Watch can drop delivered samples.
public struct BatchAck: Codable, Sendable, Equatable {
    public var through: Int
    public init(through: Int) { self.through = through }
}
