import Foundation

/// A short trail of what pairing and the link did, kept in the app's defaults so it can be read off a device with
/// `devicectl device copy from` (the Watch has no console to watch). Steps, addresses and error codes only: never a
/// code, secret, key or fingerprint.
/// `@unchecked Sendable`: UserDefaults is thread-safe but not marked Sendable.
public struct DiagnosticLog: @unchecked Sendable {
    public static let key = "diagnosticLog"
    public static let limit = 60

    public let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    public var lines: [String] { defaults.stringArray(forKey: Self.key) ?? [] }

    /// Appends `line` with the time; keeps the newest `limit` lines.
    public func add(_ line: String, at date: Date = .now) {
        let stamp = date.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false))
        var all = lines
        all.append("\(stamp) \(line)")
        if all.count > Self.limit { all.removeFirst(all.count - Self.limit) }
        defaults.set(all, forKey: Self.key)
    }
}
