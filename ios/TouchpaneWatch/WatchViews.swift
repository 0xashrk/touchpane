import SwiftUI
import TouchpaneLogic

/// Pairing: scan the Mac's QR code with the iPhone (D11). Typing the address and code is the fallback.
struct PairView: View {
    @Environment(WatchLink.self) private var link
    @State private var code = ""
    @State private var typing = false

    var body: some View {
        @Bindable var link = link
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: "qrcode.viewfinder").font(.title2).foregroundStyle(.blue)
                Text("On the Mac, choose Pair a Watch. Scan the code with Touchpane on your iPhone.")
                    .font(.footnote)
                if link.busy { ProgressView("Pairing…") }
                if let problem = link.problem { Text(problem).font(.footnote).foregroundStyle(.red) }
                if typing {
                    TextField("Mac address", text: $link.host).textContentType(.URL)
                    TextField("Code", text: $code)
                    Button(link.busy ? "Pairing…" : "Pair") { Task { await link.pair(code: code) } }
                        .disabled(link.busy || link.host.isEmpty || code.count != 6)
                        .buttonStyle(.borderedProminent)
                    Text("A typed code streams motion but can't control the Mac.")
                        .font(.footnote).foregroundStyle(.secondary)
                } else {
                    Button("Type it instead") { typing = true }.font(.footnote)
                }
            }
        }
        .navigationTitle("Pair")
    }
}

/// Stream motion, and start or stop control with a mode.
struct RunView: View {
    @Environment(WatchLink.self) private var link

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    controlSection
                    Divider().padding(.vertical, 4)
                    Button { link.phase == .streaming ? link.pause() : link.start() } label: {
                        Label(link.phase == .streaming ? "Stop stream" : "Start stream",
                              systemImage: link.phase == .streaming ? "pause.fill" : "play.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .tint(.gray)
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

    @ViewBuilder private var controlSection: some View {
        let armed = link.control?.armed == true
        Button { armed ? link.stopControl() : link.startControl() } label: {
            Label(armed ? "Stop control" : "Start control", systemImage: armed ? "stop.fill" : "cursorarrow.motionlines")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .tint(armed ? .red : .blue)
        if let state = link.control {
            Text(armed ? "Controlling: \(state.mode.rawValue)" : (state.reason ?? "Paused"))
                .font(.footnote).foregroundStyle(armed ? .green : .secondary)
        }
        HStack(spacing: 4) {
            ForEach(ControlEngine.Mode.allCases, id: \.self) { mode in
                Button { link.setMode(mode) } label: {
                    Image(systemName: icon(mode)).frame(maxWidth: .infinity)
                }
                .tint(link.control?.mode == mode ? .blue : .gray)
                .accessibilityLabel(mode.rawValue.capitalized)
            }
        }
    }

    private func icon(_ mode: ControlEngine.Mode) -> String {
        switch mode {
        case .pointer: "cursorarrow"
        case .scroll: "arrow.up.and.down"
        case .zoom: "plus.magnifyingglass"
        }
    }

    private var statusLine: String {
        switch link.phase {
        case .idle: "Ready"
        case .paused: "Stream stopped"
        case .streaming:
            if let last = link.lastAckAt, Date.now.timeIntervalSince(last) < 1 { "Streaming" } else { "Connecting…" }
        }
    }
}
