import Foundation

/// The display a session or profile belongs to: Core Graphics id and bounds in global logical points (top-left
/// origin), and the backing scale (spec section 4: don't confuse backing pixels with logical coordinates).
public struct DisplayInfo: Codable, Sendable, Equatable {
    public var id: UInt32
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double
    public var scale: Double
    public init(id: UInt32, x: Double, y: Double, width: Double, height: Double, scale: Double) {
        self.id = id
        self.x = x
        self.y = y
        self.width = width
        self.height = height
        self.scale = scale
    }

    public var diagonal: Double { (width * width + height * height).squareRoot() }
}

/// One saved calibration session (spec section 4, "Record minimum fields"): the raw motion, every point and trace label
/// with its Mac time and whether it was accepted, the display, notes on wrist and posture, the neutral pose and the
/// model version. Times are Mac uptime; samples keep Watch uptime and `offset` maps them.
public struct SessionRecord: Codable, Sendable, Equatable {
    public static let formatVersion = 1

    public struct PointLabel: Codable, Sendable, Equatable {
        public var target: ScreenPoint
        /// 1 or 2.
        public var pass: Int
        /// Mac uptime of the Space press.
        public var macTime: Double
        public var accepted: Bool
        /// Why it was rejected; nil when accepted.
        public var reason: String?
        /// Mean orientation of the still window (x, y, z, w) when accepted.
        public var orientation: [Double]?
        public init(target: ScreenPoint, pass: Int, macTime: Double, accepted: Bool, reason: String?,
                    orientation: [Double]?) {
            self.target = target
            self.pass = pass
            self.macTime = macTime
            self.accepted = accepted
            self.reason = reason
            self.orientation = orientation
        }
    }

    public struct TraceLabel: Codable, Sendable, Equatable {
        public var sweep: Sweep
        /// Mac uptime the marker started moving, and how long it moved.
        public var start: Double
        public var duration: Double
        public var accepted: Bool
        public var reason: String?
        public init(sweep: Sweep, start: Double, duration: Double, accepted: Bool, reason: String?) {
            self.sweep = sweep
            self.start = start
            self.duration = duration
            self.accepted = accepted
            self.reason = reason
        }
    }

    public var format = SessionRecord.formatVersion
    public var id: String
    public var createdAt: Date
    public var display: DisplayInfo
    public var notes: String
    /// Mac uptime minus Watch uptime when saved, and its uncertainty (s).
    public var offset: Double?
    public var offsetUncertainty: Double?
    public var samples: [MotionSample]
    public var points: [PointLabel]
    public var traces: [TraceLabel]
    public var neutral: [Double]?
    public var modelVersion: Int
    public var fit: OrientationFit?
    /// The Watch's attitude reference for these samples (see `MotionBatch.frame`).
    public var frame: String?

    public init(id: String, createdAt: Date, display: DisplayInfo, notes: String, offset: Double?,
                offsetUncertainty: Double?, samples: [MotionSample], points: [PointLabel], traces: [TraceLabel],
                fit: OrientationFit?, frame: String? = nil) {
        self.id = id
        self.createdAt = createdAt
        self.display = display
        self.notes = notes
        self.offset = offset
        self.offsetUncertainty = offsetUncertainty
        self.samples = samples
        self.points = points
        self.traces = traces
        self.neutral = fit?.neutral
        self.modelVersion = OrientationFit.version
        self.fit = fit
        self.frame = frame
    }

    /// Accepted points split by pass, ready for `FitCheck.crossValidate`.
    public var passes: [[OrientationFit.Point]] {
        [1, 2].map { pass in
            points.compactMap { p in
                guard p.accepted, p.pass == pass, let q = p.orientation, q.count == 4 else { return nil }
                return OrientationFit.Point(Quaternion(x: q[0], y: q[1], z: q[2], w: q[3]), p.target)
            }
        }
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(self)
    }

    public static func decode(_ data: Data) throws -> SessionRecord {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(SessionRecord.self, from: data)
    }
}

/// Saved sessions, one JSON file each, in a folder (Application Support on the Mac; a temporary folder in tests).
public struct SessionStore: Sendable {
    public let folder: URL
    public init(folder: URL) { self.folder = folder }

    public struct Entry: Sendable, Equatable, Identifiable {
        public let id: String
        public let url: URL
        public let createdAt: Date
        public let bytes: Int
    }

    @discardableResult
    public func save(_ record: SessionRecord) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("\(record.id).json")
        try record.encoded().write(to: url, options: [.atomic])
        return url
    }

    /// Newest first.
    public func list() -> [Entry] {
        let keys: [URLResourceKey] = [.creationDateKey, .fileSizeKey]
        let urls = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys)) ?? []
        return urls.filter { $0.pathExtension == "json" }.map { url in
            let values = try? url.resourceValues(forKeys: Set(keys))
            return Entry(id: url.deletingPathExtension().lastPathComponent, url: url,
                         createdAt: values?.creationDate ?? .distantPast, bytes: values?.fileSize ?? 0)
        }.sorted { $0.createdAt > $1.createdAt }
    }

    public func load(_ id: String) throws -> SessionRecord {
        try SessionRecord.decode(Data(contentsOf: folder.appendingPathComponent("\(id).json")))
    }

    public func delete(_ id: String) throws {
        try FileManager.default.removeItem(at: folder.appendingPathComponent("\(id).json"))
    }
}
