import TouchpaneLogic
import SwiftUI

/// The iPhone's one job: scan the Mac's pairing code and hand it to the Watch (D11). Opens What's new once per version.
struct HomeView: View {
    @State private var showWhatsNew = ReleaseNote.isUnseenUpdate
    @State private var sender = WatchSender()
    @State private var scanning = false

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 20) {
                Eyebrow("Version \(ReleaseNote.appVersion)")
                Text("Touchpane").font(.screenTitle).foregroundStyle(Theme.ink)
                VStack(alignment: .leading, spacing: 8) {
                    Text("Pair your Watch with the Mac").font(.headline).foregroundStyle(Theme.ink)
                    Text("On the Mac, open Touchpane and choose Pair a Watch. Scan the code it shows; your Watch pairs "
                         + "on its own.")
                        .foregroundStyle(Theme.ink2)
                }
                statusView
                Spacer()
                PrimaryButton(title: "Scan the Mac's code", id: "scan") {
                    sender.reset()
                    scanning = true
                }
                .disabled(!ScannerView.isAvailable)
                if !ScannerView.isAvailable {
                    Text("The camera isn't available to Touchpane. Allow it in Settings.").font(.footnote)
                        .foregroundStyle(Theme.bad)
                }
                SecondaryButton(title: "What's new", id: "openWhatsNew") { showWhatsNew = true }
            }
            .padding(Theme.margin)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.bg.ignoresSafeArea())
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

    @ViewBuilder private var statusView: some View {
        switch sender.status {
        case .idle: EmptyView()
        case .pairing:
            Label("Your Watch is pairing…", systemImage: "applewatch.radiowaves.left.and.right").foregroundStyle(Theme.ink2)
        case .paired:
            Label("Watch paired. Press Start stream on the Watch.", systemImage: "checkmark.circle.fill")
                .foregroundStyle(Theme.good)
        case .waiting:
            Label("Open Touchpane on your Watch to finish pairing.", systemImage: "applewatch").foregroundStyle(Theme.ink2)
        case let .failed(reason):
            Label(reason, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Theme.bad)
        }
    }
}
