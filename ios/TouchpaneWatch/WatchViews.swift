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
                    connectionLine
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
                    ResetButton().padding(.top, 8)
                }
            }
        }
        .navigationTitle("Touchpane")
    }

    /// "Connected to Ash's MacBook Pro", in the same words as the Mac and iPhone.
    private var connectionLine: some View {
        let status = link.currentReport.status(now: .now)
        let colour: Color = switch status.tone {
        case .good: .green
        case .warning: .orange
        case .idle: .secondary
        case .bad: .red
        }
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Circle().fill(colour).frame(width: 8, height: 8)
                Text(status.title).font(.headline)
            }
            Text(link.macName.map { "Mac: \($0)" } ?? "Mac").font(.footnote).foregroundStyle(.secondary)
            if link.phase == .streaming { runtimeLine }
        }
        .accessibilityElement(children: .combine)
    }

    /// Whether the stream survives the screen turning off (D13).
    @ViewBuilder private var runtimeLine: some View {
        switch link.runtimeState {
        case .starting:
            Text("Starting screen-off streaming…").font(.footnote).foregroundStyle(.secondary)
        case .running:
            Text("Keeps streaming with the screen off, up to 1 hour").font(.footnote).foregroundStyle(.secondary)
        case .expiring:
            Text("Screen-off streaming ends in a moment. Raise your wrist to continue.").font(.footnote).foregroundStyle(.orange)
        case let .ended(why):
            Text("Streams only with the screen on. \(why) Raise your wrist to restart.").font(.footnote).foregroundStyle(.orange)
        case .off:
            Text("Streams only with the screen on").font(.footnote).foregroundStyle(.orange)
        }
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

/// The way out of any stuck state while paired (watchOS can't force-quit apps): stops everything and forgets the Mac,
/// after a confirmation, landing on the Pair screen. Not on the Pair screen itself: there it looked as if Reset had
/// done nothing (12 Nov), and a stuck pairing has its own Cancel.
struct ResetButton: View {
    @Environment(WatchLink.self) private var link
    @State private var confirming = false

    var body: some View {
        Button("Reset Touchpane", role: .destructive) { confirming = true }
            .font(.footnote)
            .confirmationDialog("Reset Touchpane?", isPresented: $confirming) {
                Button("Reset", role: .destructive) { link.reset() }
            } message: {
                Text("Stops the stream and forgets the Mac. Pair again from the Mac afterwards.")
            }
    }
}

/// What pairing is doing, over whichever screen is up: a scan from the iPhone always shows here.
struct PairingStatusView: View {
    @Environment(WatchLink.self) private var link

    var body: some View {
        switch link.pairingState {
        case .none:
            EmptyView()
        case let .pairing(step):
            card {
                ProgressView()
                Text("Pairing").font(.headline)
                Text(step).font(.footnote).foregroundStyle(.secondary)
                Button("Cancel", role: .cancel) { link.cancelPairing() }
            }
        case .paired:
            card {
                Image(systemName: "checkmark.circle.fill").font(.title).foregroundStyle(.green)
                Text("Paired").font(.headline)
                Text("Press Start stream to send motion.").font(.footnote).foregroundStyle(.secondary)
                Button("OK") { link.dismissPairingState() }.buttonStyle(.borderedProminent)
            }
        case let .failed(message):
            card {
                Image(systemName: "exclamationmark.triangle.fill").font(.title).foregroundStyle(.red)
                Text(message).font(.footnote).multilineTextAlignment(.center)
                Button("OK") { link.dismissPairingState() }.buttonStyle(.borderedProminent)
            }
        }
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        ScrollView {
            VStack(spacing: 8) { content() }.padding().frame(maxWidth: .infinity)
        }
        .background(.black)
    }
}
