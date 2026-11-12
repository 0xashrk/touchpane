import Foundation
import Testing
@testable import TouchpaneLogic

struct LinkStatusTests {
    @Test func theMacSaysWhatTheLinkIsDoing() {
        #expect(LinkStatus.mac(paired: false, sinceLastMotion: nil, synced: false, rate: 0, delayMedian: nil, delayP95: nil)
            .title == "Not paired")
        let lost = LinkStatus.mac(paired: true, sinceLastMotion: 30, synced: true, rate: 0, delayMedian: 40, delayP95: 60)
        #expect(lost.title == "Not connected" && lost.detail!.hasPrefix("Last motion 30 s ago."))
        #expect(LinkStatus.mac(paired: true, sinceLastMotion: 0.1, synced: false, rate: 50, delayMedian: nil, delayP95: nil)
            .title == "Connecting…")
        let good = LinkStatus.mac(paired: true, sinceLastMotion: 0.1, synced: true, rate: 50, delayMedian: 42, delayP95: 80)
        #expect(good == LinkStatus(title: "Connected", detail: "50 readings/s, 42 ms behind", tone: .good))
        #expect(LinkStatus.mac(paired: true, sinceLastMotion: 0.1, synced: true, rate: 50, delayMedian: 300, delayP95: 900)
            .tone == .warning)
    }

    @Test func anOldWatchReportReadsAsNotConnected() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        var report = WatchReport(paired: true, macName: "Mac", streaming: true, lastAck: now.addingTimeInterval(-0.5),
                                 roundTripMs: 40, rate: 50, controlArmed: false, problem: nil, sentAt: now.addingTimeInterval(-0.5))
        #expect(report.status(now: now).title == "Connected")
        report.sentAt = now.addingTimeInterval(-120)  // the Watch went quiet two minutes ago
        report.lastAck = report.sentAt
        #expect(report.status(now: now).title == "Not connected")
        report.paired = false
        #expect(report.status(now: now).title == "Not paired")
    }

    @Test func aRecentProblemIsShown() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let report = WatchReport(paired: true, macName: "Mac", streaming: true, lastAck: nil, roundTripMs: nil, rate: 0,
                                 controlArmed: false, problem: "Can't reach the Mac (-1004).", sentAt: now)
        #expect(report.status(now: now) == LinkStatus(title: "Can't reach the Mac", detail: "Can't reach the Mac (-1004).", tone: .bad))
    }
}
