import Foundation
import TouchpaneLogic
import WatchConnectivity

/// Hands a scanned pairing invite to the Watch (D11): at once if the Watch app is open, otherwise it waits in the
/// application context until the Watch app next runs.
@MainActor @Observable
final class WatchSender: NSObject {
    enum Status: Equatable {
        case idle
        /// Handed to the Watch app, which is open and pairing now.
        case pairing
        case paired
        /// Waiting on the Watch: Touchpane isn't open there, so it pairs the next time it opens.
        case waiting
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
        let log = DiagnosticLog()
        log.add("send: installed \(session.isWatchAppInstalled) reachable \(session.isReachable)")
        let payload = ["invite": invite.url]
        do {
            try session.updateApplicationContext(payload)
        } catch {
            log.add("send: context failed \((error as NSError).code)")
            status = .failed("Couldn't hand the code to the Watch: \(error.localizedDescription)")
            return
        }
        guard session.isReachable else {
            status = .waiting
            return
        }
        status = .pairing
        // The Watch answers once it has tried: the status shows what really happened, not just that it was sent.
        session.sendMessage(payload, replyHandler: { reply in
            let problem = reply["problem"] as? String
            Task { @MainActor [weak self] in
                log.add("send: watch replied \(problem == nil ? "paired" : "problem")")
                self?.status = problem.map { .failed($0) } ?? .paired
            }
        }, errorHandler: { error in
            let code = (error as NSError).code
            Task { @MainActor [weak self] in
                log.add("send: message failed \(code)")
                // The application context still gets there when the Watch app next opens.
                self?.status = .waiting
            }
        })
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
