import Foundation
import TouchpaneLogic
import WatchConnectivity

/// Receives pairing invites the iPhone scanned from the Mac's QR code (D11) and pairs straight away. When the iPhone
/// is waiting on the line, the Watch answers with the outcome so the iPhone shows what really happened.
final class PhoneInvites: NSObject, WCSessionDelegate, @unchecked Sendable {
    static let key = "invite"
    /// Pairs and returns nil on success, or the problem in words. The flag is false for the copy replayed at launch.
    private let onInvite: @MainActor (PairingInvite, Bool) async -> String?
    private let log = DiagnosticLog()

    init(onInvite: @escaping @MainActor (PairingInvite, Bool) async -> String?) {
        self.onInvite = onInvite
        super.init()
        guard WCSession.isSupported() else {
            log.add("phone: WatchConnectivity not supported")
            return
        }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        log.add("phone: session activation \(state.rawValue)\(error.map { " error \(($0 as NSError).code)" } ?? "")")
        // An invite sent while the app wasn't running waits in the application context.
        deliver(session.receivedApplicationContext, via: "waiting context", reply: nil, report: false)
    }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        deliver(message, via: "message", reply: nil, report: true)
    }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any],
                 replyHandler: @escaping ([String: Any]) -> Void) {
        let reply = Reply(replyHandler)
        deliver(message, via: "message", reply: reply, report: true)
    }

    func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) {
        deliver(context, via: "context", reply: nil, report: true)
    }

    private func deliver(_ payload: [String: Any], via: String, reply: Reply?, report: Bool) {
        guard let text = payload[Self.key] as? String else { return }
        // Parsed without the expiry so an old code is reported, not silently ignored; `accept` checks the expiry.
        guard let invite = PairingInvite.parse(text, now: 0) else {
            log.add("phone: invite by \(via) didn't parse")
            guard report else { return }
            reply?.send(["problem": "The Watch couldn't read that code. Show a new one on the Mac and scan again."])
            return
        }
        log.add("phone: invite by \(via), \(invite.hosts.count) address(es)")
        let onInvite = onInvite
        Task { @MainActor in
            let problem = await onInvite(invite, report)
            reply?.send(problem.map { ["problem": $0] } ?? ["paired": true])
        }
    }

    /// The reply closure, carried to the main actor and called once.
    private final class Reply: @unchecked Sendable {
        private let handler: ([String: Any]) -> Void
        init(_ handler: @escaping ([String: Any]) -> Void) { self.handler = handler }
        func send(_ value: [String: Any]) { handler(value) }
    }

    func sessionReachabilityDidChange(_ session: WCSession) {
        log.add("phone: reachable \(session.isReachable)")
    }
}
