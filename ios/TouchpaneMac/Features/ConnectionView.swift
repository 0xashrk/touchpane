import SwiftUI
import TouchpaneLogic

/// Pair the Watch and watch the motion stream: the spike's numbers (rate, delay, round trip, gaps) live here.
struct ConnectionView: View {
    @Environment(LinkModel.self) private var link

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { _ in
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Text("Connection").font(.screenTitle).foregroundStyle(Theme.ink)
                    status
                    pairing
                    if link.isPaired { stats }
                }
                .padding(32)
                .frame(maxWidth: 640, alignment: .leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.bg)
        }
    }

    private var status: some View {
        let streaming = link.isPaired && !link.isStale
        return Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(streaming ? "Watch streaming" : link.isPaired ? "Watch paired, not streaming" : "No Watch paired")
                    .font(.headline).foregroundStyle(Theme.ink)
                Text(link.listenerState).font(.callout).foregroundStyle(Theme.ink2)
            }
        } icon: {
            Image(systemName: streaming ? "dot.radiowaves.left.and.right" : "applewatch.slash")
                .foregroundStyle(streaming ? Theme.good : Theme.ink3)
        }
    }

    @ViewBuilder private var pairing: some View {
        VStack(alignment: .leading, spacing: 12) {
            Eyebrow("Pairing")
            if let code = link.pairingCode, let until = link.pairingUntil, until > .now {
                Text("On the Watch, open Touchpane and enter:").foregroundStyle(Theme.ink2)
                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                    GridRow {
                        Text("Mac address").foregroundStyle(Theme.ink2)
                        Text(link.addresses.first ?? "no network").font(.title3.monospacedDigit()).textSelection(.enabled)
                    }
                    GridRow {
                        Text("Code").foregroundStyle(Theme.ink2)
                        Text(code).font(.system(size: 34, weight: .semibold, design: .monospaced)).textSelection(.enabled)
                    }
                }
                Text("Open for \(Int(until.timeIntervalSinceNow)) s. It closes after one Watch pairs or five wrong codes.")
                    .font(.footnote).foregroundStyle(Theme.ink3)
                SecondaryButton(title: "Cancel", id: "cancelPairing") { link.closePairing() }.frame(maxWidth: 200)
            } else {
                HStack(spacing: 12) {
                    PrimaryButton(title: link.isPaired ? "Pair a different Watch" : "Pair a Watch", id: "openPairing") {
                        link.openPairing()
                    }
                    .frame(maxWidth: 260)
                    if link.isPaired {
                        SecondaryButton(title: "Forget Watch", id: "forgetWatch") { link.forgetWatch() }.frame(maxWidth: 200)
                    }
                }
            }
        }
    }

    private var stats: some View {
        VStack(alignment: .leading, spacing: 12) {
            Eyebrow("Motion stream")
            Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 8) {
                row("Samples per second", String(format: "%.1f", link.rate), target: "50")
                row("Delay, median", ms(link.delayP50), target: "under 100 ms at the 95th percentile")
                row("Delay, 95th percentile", ms(link.delayP95), target: "")
                row("Round trip, 95th percentile", ms(link.clock.roundTripPercentile(0.95).map { $0 * 1000 }), target: "")
                row("Clock offset uncertainty", ms(link.clock.uncertainty.map { $0 * 1000 }), target: "")
                row("Missed samples", "\(link.gaps)", target: "0")
                row("Rejected requests", "\(link.rejected)", target: "0")
                row("Received", "\(link.received)", target: "")
            }
            .font(.body.monospacedDigit())
            if link.isStale && link.lastBatchAt != nil {
                Label("No motion for over 250 ms", systemImage: "exclamationmark.triangle").foregroundStyle(Theme.bad)
            }
        }
    }

    private func row(_ name: String, _ value: String, target: String) -> some View {
        GridRow {
            Text(name).foregroundStyle(Theme.ink2)
            Text(value).foregroundStyle(Theme.ink)
            Text(target).font(.caption).foregroundStyle(Theme.ink3)
        }
    }

    private func ms(_ value: Double?) -> String { value.map { String(format: "%.0f ms", $0) } ?? "-" }
}
