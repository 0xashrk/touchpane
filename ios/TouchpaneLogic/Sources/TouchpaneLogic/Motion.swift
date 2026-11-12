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

    /// Decoding refuses vectors of the wrong length and non-finite numbers, so a bad payload is an error, never a crash
    /// later on `q[3]`.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        seq = try c.decode(Int.self, forKey: .seq)
        watchUptime = try c.decode(Double.self, forKey: .watchUptime)
        func vector(_ key: CodingKeys, _ count: Int) throws -> [Double] {
            let v = try c.decode([Double].self, forKey: key)
            guard v.count == count, v.allSatisfy(\.isFinite) else {
                throw DecodingError.dataCorruptedError(forKey: key, in: c, debugDescription: "expected \(count) finite numbers")
            }
            return v
        }
        q = try vector(.q, 4)
        rot = try vector(.rot, 3)
        acc = try vector(.acc, 3)
        grav = try vector(.grav, 3)
        guard watchUptime.isFinite else {
            throw DecodingError.dataCorruptedError(forKey: .watchUptime, in: c, debugDescription: "not finite")
        }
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
    /// The attitude reference the orientations use ("magneticNorth", "correctedArbitrary", "arbitrary"). Only
    /// magnetic north keeps its heading across stream restarts; the arbitrary ones start from wherever the wrist was.
    public var frame: String?

    public init(session: String, sentAt: Double, samples: [MotionSample], frame: String? = nil) {
        self.session = session
        self.sentAt = sentAt
        self.samples = samples
        self.frame = frame
    }
}

extension MotionBatch {
    /// At most this many samples per batch: 5 s at 50 Hz, so a slow link drains its queue in a few requests.
    public static let maxSamples = 250

    /// Why the Mac should refuse this batch, or nil. Readings must be in strictly increasing order, so a batch can't
    /// rewrite history or flood the Mac.
    public var problem: String? {
        guard !session.isEmpty, session.count <= 64 else { return "bad session" }
        guard sentAt.isFinite else { return "bad send time" }
        guard samples.count <= Self.maxSamples else { return "too many samples" }
        for (a, b) in zip(samples, samples.dropFirst()) where b.seq <= a.seq || b.watchUptime <= a.watchUptime {
            return "samples out of order"
        }
        return nil
    }
}

/// What the Mac answers to a batch: the highest sequence number it now holds, so the Watch can drop delivered samples,
/// and the control state.
public struct BatchAck: Codable, Sendable, Equatable {
    public var through: Int
    public var control: Wire.ControlState?
    public init(through: Int, control: Wire.ControlState? = nil) {
        self.through = through
        self.control = control
    }
}
