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
    /// Paired with this iPhone at all.
    private(set) var watchPaired = false
    /// Touchpane is open on the Watch right now.
    private(set) var watchReachable = false
    /// The Watch's latest report on its link to the Mac.
    private(set) var report: WatchReport?
    private let relay = Relay()

    override init() {
        super.init()
        relay.onState = { [weak self] state in
            Task { @MainActor in
                self?.watchAppInstalled = state.installed
                self?.watchPaired = state.paired
                self?.watchReachable = state.reachable
            }
        }
        relay.onReport = { [weak self] report in Task { @MainActor in self?.report = report } }
        relay.activate()
    }

    /// The Apple Watch row: is the Watch there, and is Touchpane open on it.
    var watchStatus: LinkStatus {
        if !watchPaired { return LinkStatus(title: "No Apple Watch", detail: "Pair an Apple Watch with this iPhone first.", tone: .idle) }
        if !watchAppInstalled {
            return LinkStatus(title: "Touchpane not installed", detail: "Install it from the Watch app on this iPhone.", tone: .bad)
        }
        if watchReachable { return LinkStatus(title: "Touchpane open", detail: nil, tone: .good) }
        return LinkStatus(title: "Touchpane not open", detail: "Raise your wrist and open Touchpane.", tone: .idle)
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
                // Paired: the code has done its job; don't leave it waiting for the Watch's next launch.
                if problem == nil { try? WCSession.default.updateApplicationContext([:]) }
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
        struct State: Sendable { let installed, paired, reachable: Bool }
        var onState: (@Sendable (State) -> Void)?
        var onReport: (@Sendable (WatchReport) -> Void)?

        func activate() {
            guard WCSession.isSupported() else { return }
            WCSession.default.delegate = self
            WCSession.default.activate()
        }

        private func publish(_ session: WCSession) {
            onState?(State(installed: session.isWatchAppInstalled, paired: session.isPaired, reachable: session.isReachable))
        }

        private func read(_ context: [String: Any]) {
            guard let data = context[WatchReport.contextKey] as? Data,
                  let report = try? JSONDecoder().decode(WatchReport.self, from: data) else { return }
            onReport?(report)
        }

        func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
            publish(session)
            read(session.receivedApplicationContext)
        }
        func sessionWatchStateDidChange(_ session: WCSession) { publish(session) }
        func sessionReachabilityDidChange(_ session: WCSession) { publish(session) }
        func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) { read(context) }
        func sessionDidBecomeInactive(_ session: WCSession) {}
        func sessionDidDeactivate(_ session: WCSession) { session.activate() }
    }
}
