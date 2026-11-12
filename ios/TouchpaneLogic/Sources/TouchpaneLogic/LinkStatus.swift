import Foundation

/// The Watch-to-Mac connection in words, the same on the Mac, the iPhone and the Watch: a title ("Connected"), a
/// detail line with the numbers, and a tone for the dot. Apple's pattern for a connected device (AirPods, Continuity):
/// the device's name, one plain status word, and the specifics underneath.
public struct LinkStatus: Equatable, Sendable {
    public enum Tone: Sendable, Equatable { case good, warning, idle, bad }

    public let title: String
    public let detail: String?
    public let tone: Tone

    /// Motion stopped this long ago reads as "Not connected" (shorter gaps are normal batching).
    public static let lostAfter = 2.0
    /// A 95th-percentile delay above this (ms) reads as a slow connection: too slow for control (spec: under 100 ms).
    public static let slowAbove = 250.0

    public init(title: String, detail: String?, tone: Tone) {
        self.title = title
        self.detail = detail
        self.tone = tone
    }

    /// What the Mac knows. `sinceLastMotion`: seconds since the last batch, nil if none since launch. Delays in ms.
    public static func mac(paired: Bool, sinceLastMotion: Double?, synced: Bool, rate: Double, delayMedian: Double?,
                           delayP95: Double?) -> LinkStatus {
        guard paired else {
            return LinkStatus(title: "Not paired", detail: "Choose Pair and scan the code with your iPhone.", tone: .idle)
        }
        guard let since = sinceLastMotion, since <= lostAfter else {
            return LinkStatus(title: "Not connected",
                              detail: lastSeen(sinceLastMotion) + "Open Touchpane on the Watch and press Start stream.",
                              tone: .idle)
        }
        guard synced else { return LinkStatus(title: "Connecting…", detail: "Syncing clocks with the Watch", tone: .idle) }
        let numbers = numbersLine(rate: rate, behind: delayMedian)
        if let p95 = delayP95, p95 > slowAbove {
            return LinkStatus(title: "Connected, slow", detail: numbers, tone: .warning)
        }
        return LinkStatus(title: "Connected", detail: numbers, tone: .good)
    }

    static func numbersLine(rate: Double, behind: Double?) -> String {
        String(format: "%.0f readings/s", rate) + (behind.map { String(format: ", %.0f ms behind", $0) } ?? "")
    }

    static func lastSeen(_ seconds: Double?) -> String {
        guard let s = seconds else { return "" }
        if s < 60 { return "Last motion \(Int(s)) s ago. " }
        if s < 3600 { return "Last motion \(Int(s / 60)) min ago. " }
        return ""
    }
}

/// What the Watch tells the iPhone about its link to the Mac, through WatchConnectivity's application context, so the
/// iPhone can show it. Only names, states and numbers: never keys, codes or fingerprints.
public struct WatchReport: Codable, Sendable, Equatable {
    public static let contextKey = "watchReport"

    public var paired: Bool
    public var macName: String?
    public var streaming: Bool
    /// When the Mac last acknowledged motion.
    public var lastAck: Date?
    public var roundTripMs: Double?
    public var rate: Double
    public var controlArmed: Bool
    public var problem: String?
    public var sentAt: Date

    public init(paired: Bool, macName: String?, streaming: Bool, lastAck: Date?, roundTripMs: Double?, rate: Double,
                controlArmed: Bool, problem: String?, sentAt: Date) {
        self.paired = paired
        self.macName = macName
        self.streaming = streaming
        self.lastAck = lastAck
        self.roundTripMs = roundTripMs
        self.rate = rate
        self.controlArmed = controlArmed
        self.problem = problem
        self.sentAt = sentAt
    }

    /// The Mac row on the iPhone. `now` lets an old report read as old: the Watch stops reporting when it's put away.
    public func status(now: Date) -> LinkStatus {
        guard paired else {
            return LinkStatus(title: "Not paired", detail: "Scan the code on your Mac to pair.", tone: .idle)
        }
        let fresh = lastAck.map { now.timeIntervalSince($0) <= LinkStatus.lostAfter + now.timeIntervalSince(sentAt) } ?? false
        let reportAge = now.timeIntervalSince(sentAt)
        if streaming, fresh, reportAge < 10 {
            let rtt = roundTripMs.map { String(format: ", round trip %.0f ms", $0) } ?? ""
            let control = controlArmed ? "Controlling the Mac. " : ""
            if let r = roundTripMs, r > LinkStatus.slowAbove * 2 {
                return LinkStatus(title: "Connected, slow", detail: control + String(format: "%.0f readings/s", rate) + rtt,
                                  tone: .warning)
            }
            return LinkStatus(title: "Connected", detail: control + String(format: "%.0f readings/s", rate) + rtt, tone: .good)
        }
        if let problem, reportAge < 60 { return LinkStatus(title: "Can't reach the Mac", detail: problem, tone: .bad) }
        let seen = lastAck.map { "Last connected " + $0.formatted(.relative(presentation: .named)) + ". " } ?? ""
        return LinkStatus(title: "Not connected", detail: seen + "Press Start stream on the Watch.", tone: .idle)
    }
}
