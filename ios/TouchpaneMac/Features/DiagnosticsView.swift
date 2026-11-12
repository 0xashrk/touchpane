import SwiftUI
import TouchpaneLogic

/// The link's numbers (plan step 0, the spike): rate, delay, round trip, clock uncertainty, gaps, rejections.
struct DiagnosticsView: View {
    @Environment(LinkModel.self) private var link
    @Environment(MacNavigation.self) private var nav
    @State private var confirmForget = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { _ in
            Form {
                Section("Connection") {
                    LabeledContent("Watch") { StatusLabel(text: link.watchSummary.text, tone: link.watchSummary.tone) }
                    LabeledContent("Listener", value: link.listenerState)
                    LabeledContent("This Mac's addresses", value: link.addresses.isEmpty ? "No network" : link.addresses.joined(separator: ", "))
                    LabeledContent("Pairing") {
                        Text(link.isPaired ? (link.pairedByInvite ? "QR code (control allowed)" : "Typed code (motion only)") : "Not paired")
                    }
                    HStack {
                        Spacer()
                        if link.isPaired { Button("Forget Watch…", role: .destructive) { confirmForget = true } }
                        Button(link.isPaired ? "Pair again…" : "Pair…") { nav.showPairing = true }
                    }
                }
                Section {
                    row("Samples per second", String(format: "%.1f", link.rate), target: "50")
                    row("Delay, median", ms(link.delayP50), target: nil)
                    row("Delay, 95th percentile", ms(link.delayP95), target: "under 100 ms")
                    row("Round trip, 95th percentile", ms(link.clock.roundTripPercentile(0.95).map { $0 * 1000 }), target: nil)
                    row("Clock offset uncertainty", ms(link.clock.uncertainty.map { $0 * 1000 }), target: nil)
                    row("Missed samples", "\(link.gaps)", target: "0")
                    row("Rejected requests", "\(link.rejected)", target: "0")
                    row("Received", "\(link.received)", target: nil)
                } header: {
                    Text("Motion stream")
                } footer: {
                    if link.isStale && link.lastBatchAt != nil {
                        Label("No motion for over 250 ms", systemImage: "exclamationmark.triangle").foregroundStyle(Theme.bad)
                    }
                }
            }
            .formStyle(.grouped)
        }
        .navigationTitle("Diagnostics")
        .confirmationDialog("Forget this Watch?", isPresented: $confirmForget) {
            Button("Forget Watch", role: .destructive) { link.forgetWatch() }
        } message: {
            Text("It will need to pair again before it can stream.")
        }
    }

    private func row(_ name: String, _ value: String, target: String?) -> some View {
        LabeledContent {
            HStack(spacing: 8) {
                Text(value).monospacedDigit()
                if let target { Text("target \(target)").font(.caption).foregroundStyle(.tertiary) }
            }
        } label: {
            Text(name)
        }
    }

    private func ms(_ value: Double?) -> String { value.map { String(format: "%.0f ms", $0) } ?? "–" }
}
