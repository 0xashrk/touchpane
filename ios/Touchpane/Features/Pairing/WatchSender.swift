import Foundation
import TouchpaneLogic
import WatchConnectivity

/// Hands a scanned pairing invite to the Watch (D11): at once if the Watch app is open, otherwise it waits in the
/// application context until the Watch app next runs.
@MainActor @Observable
final class WatchSender: NSObject {
    enum Status: Equatable {
        case idle
        case sent(reachable: Bool)
        case failed(String)
    }

    private(set) var status = Status.idle
    private(set) var watchAppInstalled = false
    private let relay = Relay()

    override init() {
        super.init()
        relay.onState = { [weak self] installed in Task { @MainActor in self?.watchAppInstalled = installed } }
        relay.activate()
    }

    func send(_ invite: PairingInvite) {
        let session = WCSession.default
        guard session.activationState == .activated else {
            status = .failed("The iPhone isn't connected to your Watch yet. Try again in a moment.")
            return
        }
        guard session.isWatchAppInstalled else {
            status = .failed("Touchpane isn't on your Watch. Install it from the Watch app on this iPhone.")
            return
        }
        let payload = ["invite": invite.url]
        do {
            try session.updateApplicationContext(payload)
        } catch {
            status = .failed("Couldn't hand the code to the Watch: \(error.localizedDescription)")
            return
        }
        if session.isReachable { session.sendMessage(payload, replyHandler: nil) }
        status = .sent(reachable: session.isReachable)
    }

    func reset() { status = .idle }

    /// The WatchConnectivity delegate lives off the main actor.
    private final class Relay: NSObject, WCSessionDelegate, @unchecked Sendable {
        var onState: (@Sendable (Bool) -> Void)?

        func activate() {
            guard WCSession.isSupported() else { return }
            WCSession.default.delegate = self
            WCSession.default.activate()
        }

        func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
            onState?(session.isWatchAppInstalled)
        }
        func sessionWatchStateDidChange(_ session: WCSession) { onState?(session.isWatchAppInstalled) }
        func sessionDidBecomeInactive(_ session: WCSession) {}
        func sessionDidDeactivate(_ session: WCSession) { session.activate() }
    }
}
