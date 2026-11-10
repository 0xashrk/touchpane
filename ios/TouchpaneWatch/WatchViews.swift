import SwiftUI

/// Enter the Mac's address and the code it shows.
struct PairView: View {
    @Environment(WatchLink.self) private var link
    @State private var code = ""

    var body: some View {
        @Bindable var link = link
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text("On the Mac, open Touchpane and choose Pair a Watch.").font(.footnote).foregroundStyle(.secondary)
                TextField("Mac address", text: $link.host).textContentType(.URL)
                TextField("Code", text: $code)
                Button(link.busy ? "Pairing…" : "Pair") { Task { await link.pair(code: code) } }
                    .disabled(link.busy || link.host.isEmpty || code.count != 6)
                    .buttonStyle(.borderedProminent)
                if let problem = link.problem { Text(problem).font(.footnote).foregroundStyle(.red) }
            }
        }
        .navigationTitle("Pair")
    }
}

/// Start or pause the stream, and see that it's flowing.
struct RunView: View {
    @Environment(WatchLink.self) private var link

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    Button { link.phase == .streaming ? link.pause() : link.start() } label: {
                        Label(link.phase == .streaming ? "Pause" : "Start",
                              systemImage: link.phase == .streaming ? "pause.fill" : "play.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(link.phase == .streaming ? .gray : .blue)
                    Text(statusLine).font(.headline)
                    Group {
                        Text(String(format: "%.0f samples/s", link.measuredRate))
                        Text("Queued \(link.queued), sent \(link.sent)")
                        if let rtt = link.lastRoundTripMs { Text(String(format: "Round trip %.0f ms", rtt)) }
                        if link.dropped > 0 { Text("Dropped \(link.dropped)").foregroundStyle(.red) }
                    }
                    .font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                    if let problem = link.problem { Text(problem).font(.footnote).foregroundStyle(.red) }
                    Button("Forget Mac", role: .destructive) { link.forgetMac() }.font(.footnote).padding(.top, 8)
                }
            }
        }
        .navigationTitle("Touchpane")
    }

    private var statusLine: String {
        switch link.phase {
        case .idle: "Ready"
        case .paused: "Paused"
        case .streaming:
            if let last = link.lastAckAt, Date.now.timeIntervalSince(last) < 1 { "Streaming" } else { "Connecting…" }
        }
    }
}
