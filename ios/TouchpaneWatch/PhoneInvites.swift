import Foundation
import TouchpaneLogic
import WatchConnectivity

/// Receives pairing invites the iPhone scanned from the Mac's QR code (D11) and pairs straight away.
final class PhoneInvites: NSObject, WCSessionDelegate, @unchecked Sendable {
    static let key = "invite"
    private let onInvite: @MainActor (PairingInvite) -> Void

    init(onInvite: @escaping @MainActor (PairingInvite) -> Void) {
        self.onInvite = onInvite
        super.init()
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        // An invite sent while the app wasn't running waits in the application context.
        deliver(session.receivedApplicationContext)
    }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) { deliver(message) }
    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) { deliver(userInfo) }
    func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) { deliver(context) }

    private func deliver(_ payload: [String: Any]) {
        guard let text = payload[Self.key] as? String,
              let invite = PairingInvite.parse(text, now: Date().timeIntervalSince1970) else { return }
        Task { @MainActor in onInvite(invite) }
    }
}
