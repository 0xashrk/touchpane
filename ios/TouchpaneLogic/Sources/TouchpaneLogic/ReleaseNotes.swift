import Foundation

/// One release in `ios/Touchpane/Resources/whats-new.json`, newest first. Rules: `guidelines/release.md`.
public struct ReleaseNote: Decodable, Identifiable, Hashable, Sendable {
    public struct Highlight: Decodable, Hashable, Sendable {
        public let symbol: String
        public let text: String
    }

    public var id: String { version }
    public let version: String
    public let date: String
    public let title: String
    public let summary: String
    /// Which native illustration the What's new card draws (`ReleaseVisual`).
    public let visual: ReleaseVisual
    public let highlights: [Highlight]
    public let changes: [String]

    public var day: Date? { Self.dayFormatter.date(from: date) }

    static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .iso8601)
        f.locale = Locale(identifier: "en_GB_POSIX")
        f.timeZone = TimeZone(identifier: "Europe/London")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    public static func decode(_ data: Data) throws -> [ReleaseNote] {
        try JSONDecoder().decode([ReleaseNote].self, from: data)
    }

    /// Everything wrong with a notes file. Empty means good.
    public static func problems(_ notes: [ReleaseNote], appVersion: String) -> [String] {
        var out: [String] = []
        if notes.first?.version != appVersion {
            out.append("newest note is \(notes.first?.version ?? "none"), app is \(appVersion): add a note for this version")
        }
        var seen = Set<String>()
        for (i, n) in notes.enumerated() {
            let at = n.version
            if !seen.insert(n.version).inserted { out.append("\(at): duplicate version") }
            if n.day == nil { out.append("\(at): date must be yyyy-MM-dd") }
            if n.title.isEmpty || n.title.count > 40 { out.append("\(at): title must be 1 to 40 characters") }
            if n.summary.isEmpty || n.summary.count > 140 { out.append("\(at): summary must be 1 to 140 characters") }
            if !(1...3).contains(n.highlights.count) { out.append("\(at): 1 to 3 highlights") }
            for h in n.highlights where h.text.isEmpty || h.text.count > 48 || h.symbol.isEmpty {
                out.append("\(at): highlight '\(h.text)' needs a symbol and 1 to 48 characters")
            }
            if n.changes.isEmpty { out.append("\(at): changes can't be empty") }
            let text = ([n.title, n.summary] + n.highlights.map(\.text) + n.changes).joined()
            if text.contains("\u{2014}") || text.contains("\u{2013}") { out.append("\(at): no em or en dashes") }
            if i > 0 {
                let prev = notes[i - 1]
                if compare(prev.version, n.version) != .orderedDescending { out.append("\(at): versions must be newest first") }
                if let a = prev.day, let b = n.day, a < b { out.append("\(at): dates must be newest first") }
            }
        }
        return out
    }

    /// Numeric semantic-version comparison ("0.10.0" > "0.9.1").
    public static func compare(_ a: String, _ b: String) -> ComparisonResult {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }, y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l < r ? .orderedAscending : .orderedDescending }
        }
        return .orderedSame
    }
}

/// Native illustrations for release cards, drawn in SwiftUI from the app's own components and real data (never
/// baked images), so they follow dark mode, Dynamic Type and Reduce Motion. Add a case for each new kind of picture,
/// with its drawing in `ReleaseVisualView`, in the same change as the release that needs it.
public enum ReleaseVisual: String, Decodable, CaseIterable, Sendable {
    case firstBuild  // the app's name and version, set like a title card
    case fix         // small fixes: a single check mark
    case pointer     // live control: a calibration target with the pointer resting on it
}
