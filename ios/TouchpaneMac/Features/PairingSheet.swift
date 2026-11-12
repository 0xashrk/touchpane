import SwiftUI
import TouchpaneLogic

/// Pairing (D11): a QR code for the iPhone to scan; the Watch pairs on its own. Typing the address and code on the
/// Watch is the fallback (motion only, never control: D8).
struct PairingSheet: View {
    @Environment(LinkModel.self) private var link
    @Environment(\.dismiss) private var dismiss
    @State private var openedAt = Date.now

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            VStack(spacing: 20) {
                if let paired = link.pairedAt, paired > openedAt {
                    success
                } else if let invite = link.invite, let until = link.pairingUntil, until > .now {
                    open(invite, until: until)
                } else {
                    closed
                }
            }
            .padding(28)
            .frame(width: 440)
        }
        .onAppear {
            openedAt = .now
            link.openPairing()
        }
        .onDisappear { link.closePairing() }
    }

    private func open(_ invite: PairingInvite, until: Date) -> some View {
        VStack(spacing: 18) {
            VStack(spacing: 6) {
                Text("Pair your Apple Watch").font(.title2.weight(.semibold))
                Text("Open Touchpane on your iPhone and scan this code. Your Watch pairs on its own.")
                    .multilineTextAlignment(.center).foregroundStyle(.secondary)
            }
            QRCodeImage(text: invite.url)
                .padding(14)
                .background(.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .frame(width: 240, height: 240)
            Text("Expires in \(Int(until.timeIntervalSinceNow)) s").font(.callout.monospacedDigit()).foregroundStyle(.secondary)
            Text("Watch says it can't reach the Mac? Allow Touchpane in System Settings > Network > Firewall > Options.")
                .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
            DisclosureGroup("No iPhone nearby?") {
                VStack(alignment: .leading, spacing: 8) {
                    Text("On the Watch, open Touchpane, choose Type it instead, and enter:").font(.callout)
                    LabeledContent("Mac address") {
                        Text(link.addresses.first ?? "No network").font(.body.monospaced()).textSelection(.enabled)
                    }
                    LabeledContent("Code") {
                        Text(link.pairingCode ?? "").font(.title3.monospaced().weight(.semibold)).textSelection(.enabled)
                    }
                    Text("A typed code streams motion for calibration but can't control the Mac.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .padding(.top, 6)
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
    }

    private var success: some View {
        VStack(spacing: 14) {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 44)).foregroundStyle(Theme.good)
            Text("Watch paired").font(.title2.weight(.semibold))
            Text(link.pairedByInvite ? "Press Start stream on the Watch to send motion."
                 : "Paired with the typed code: motion only. Scan the QR code to use control.")
                .multilineTextAlignment(.center).foregroundStyle(.secondary)
            Button("Done") { dismiss() }.keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
        }
    }

    private var closed: some View {
        VStack(spacing: 14) {
            Text(link.fingerprint == nil ? "The Mac can't pair yet" : "The pairing code expired").font(.title3.weight(.semibold))
            Text(link.fingerprint == nil ? link.listenerState : "Show a new code to try again.")
                .multilineTextAlignment(.center).foregroundStyle(.secondary)
            HStack {
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Show a new code") {
                    openedAt = .now
                    link.openPairing()
                }
                .keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent).disabled(link.fingerprint == nil)
            }
        }
    }
}
