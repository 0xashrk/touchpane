import Foundation

/// The active calibration (spec section 4, "Saved profile"): the fitted mapping, the display it was fitted on, the
/// session it came from and how well it checked. Live control uses it; recalibrating replaces it.
public struct Profile: Codable, Sendable, Equatable {
    public var fit: OrientationFit
    public var display: DisplayInfo
    public var sessionID: String
    public var createdAt: Date
    /// Held-out median error as a share of the display diagonal; nil if the check couldn't run.
    public var medianShare: Double?
    /// Recorded double-thrust profile, when Ash has taught one.
    public var thrust: ThrustProfile?
    /// The fit includes stage 2 traces at lower confidence because they improved the held-out touches.
    public var traceAssisted: Bool?
    /// The Watch stream the calibration came from: the fit's heading belongs to it (D14). Any other stream needs a
    /// `HeadingAlignment` first.
    public var streamSession: String?

    public init(fit: OrientationFit, display: DisplayInfo, sessionID: String, createdAt: Date, medianShare: Double?,
                thrust: ThrustProfile? = nil, traceAssisted: Bool = false, streamSession: String? = nil) {
        self.fit = fit
        self.display = display
        self.sessionID = sessionID
        self.createdAt = createdAt
        self.medianShare = medianShare
        self.thrust = thrust
        self.traceAssisted = traceAssisted
        self.streamSession = streamSession
    }

    public static func load(from url: URL) -> Profile? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(Profile.self, from: data)
    }

    public func save(to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(self).write(to: url, options: [.atomic])
    }
}
