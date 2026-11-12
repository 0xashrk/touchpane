import TouchpaneLogic
import SwiftUI

/// The iPhone's view of Touchpane, the way Apple lists connected devices: an Apple Watch row (is Touchpane open on
/// it), a Mac row (the Watch's link to the Mac, from the Watch's own reports), and pairing. Opens What's new once per
/// version, so every install shows its release note.
struct HomeView: View {
    @State private var showWhatsNew = ReleaseNote.isUnseenUpdate
    @State private var sender = WatchSender()
    @State private var scanning = false

    var body: some View {
        NavigationStack {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                List {
                    Section {
                        DeviceRow(symbol: "applewatch", name: "Apple Watch", status: sender.watchStatus)
                        DeviceRow(symbol: "laptopcomputer", name: sender.report?.macName ?? "Mac", status: macStatus(context.date))
                    } footer: {
                        Text("Touchpane uses your Apple Watch to control your Mac. This iPhone pairs them.")
                    }
                    Section {
                        Button {
                            sender.reset()
                            scanning = true
                        } label: {
                            Label(sender.report?.paired == true ? "Pair Again" : "Pair with Your Mac", systemImage: "qrcode.viewfinder")
                        }
                        .disabled(!ScannerView.isAvailable)
                        .accessibilityIdentifier("scan")
                        pairingResult
                    } footer: {
                        if ScannerView.isAvailable {
                            Text("On the Mac, open Touchpane and choose Pair, then scan the code it shows.")
                        } else {
                            Text("The camera isn't available to Touchpane. Allow it in Settings.").foregroundStyle(Theme.bad)
                        }
                    }
                    Section {
                        Button("What's New") { showWhatsNew = true }.accessibilityIdentifier("openWhatsNew")
                    } footer: {
                        Text("Version \(ReleaseNote.appVersion)")
                    }
                }
                .navigationTitle("Touchpane")
            }
        }
        .sheet(isPresented: $showWhatsNew) { WhatsNewView() }
        .fullScreenCover(isPresented: $scanning) {
            ZStack(alignment: .topTrailing) {
                ScannerView { invite in
                    sender.send(invite)
                    scanning = false
                }
                .ignoresSafeArea()
                Button("Cancel") { scanning = false }.buttonStyle(.borderedProminent).padding()
            }
        }
    }

    private func macStatus(_ now: Date) -> LinkStatus {
        sender.report?.status(now: now)
            ?? LinkStatus(title: "Not paired", detail: "Scan the code on your Mac to pair.", tone: .idle)
    }

    @ViewBuilder private var pairingResult: some View {
        switch sender.status {
        case .idle: EmptyView()
        case .pairing:
            Label("Your Watch is pairing…", systemImage: "hourglass").foregroundStyle(Theme.ink2)
        case .paired:
            Label("Paired. Press Start stream on the Watch.", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.good)
        case .waiting:
            Label("Open Touchpane on your Watch to finish pairing.", systemImage: "applewatch").foregroundStyle(Theme.ink2)
        case let .failed(reason):
            Label(reason, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Theme.bad)
        }
    }
}

/// One device: its symbol, its name, a status dot with a word, and the detail under it.
struct DeviceRow: View {
    let symbol: String
    let name: String
    let status: LinkStatus

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.title2).foregroundStyle(Theme.accent).frame(width: 34)
            VStack(alignment: .leading, spacing: 3) {
                Text(name).font(.headline).foregroundStyle(Theme.ink)
                HStack(spacing: 6) {
                    Circle().fill(colour).frame(width: 8, height: 8)
                    Text(status.title).foregroundStyle(Theme.ink2)
                }
                .font(.subheadline)
                if let detail = status.detail {
                    Text(detail).font(.footnote).foregroundStyle(Theme.ink3).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private var colour: Color {
        switch status.tone {
        case .good: Theme.good
        case .warning: Theme.warn
        case .idle: Theme.ink3
        case .bad: Theme.bad
        }
    }
}
