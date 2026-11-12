import Foundation
import WatchKit

/// Keeps Touchpane running with the Watch screen off while the stream is on (decision D13, replacing D9): a
/// WatchKit extended runtime session of the physical-therapy kind (`WKBackgroundModes` = physical-therapy), which
/// watchOS allows for up to an hour and which may read motion in the background. Without it watchOS paused the app
/// seconds after the screen turned off, and the screen turns off whenever the wrist points at the Mac (12 Nov).
@MainActor
final class RuntimeSession: NSObject {
    enum State: Equatable {
        case off
        case running
        /// watchOS is about to end it (the hour is nearly up).
        case expiring
        /// watchOS ended it; the words say why.
        case ended(String)
    }

    private(set) var state = State.off {
        didSet { onChange?(state) }
    }
    var onChange: ((State) -> Void)?
    private var session: WKExtendedRuntimeSession?

    /// Starts a session if none is running. Only works while the app is in front (Start stream, or raising the wrist).
    func start() {
        if let session, session.state == .running || session.state == .scheduled { return }
        let session = WKExtendedRuntimeSession()
        session.delegate = self
    /// Starts a session if none is current. Only works while the app is in front (Start stream, or raising the
    /// wrist). Any session not yet ended counts, including one still starting: a second would be refused
    /// (`sessionInProgress`) and report the stream as ended.
    func start() {
        if let session, session.state != .invalid { return }
    }

    func stop() {
        session?.invalidate()
        session = nil
        state = .off
    }
}

extension RuntimeSession: WKExtendedRuntimeSessionDelegate {
    /// Only the current session may change the state: a late callback from an ended one must not touch a newer one.
    private func isCurrent(_ id: ObjectIdentifier) -> Bool { session.map(ObjectIdentifier.init) == id }

    nonisolated func extendedRuntimeSessionDidStart(_ extendedRuntimeSession: WKExtendedRuntimeSession) {
        let id = ObjectIdentifier(extendedRuntimeSession)
        Task { @MainActor in
            guard self.isCurrent(id) else { return }
            self.state = .running
        }
    }

    nonisolated func extendedRuntimeSessionWillExpire(_ extendedRuntimeSession: WKExtendedRuntimeSession) {
        let id = ObjectIdentifier(extendedRuntimeSession)
        Task { @MainActor in
            guard self.isCurrent(id) else { return }
            WKInterfaceDevice.current().play(.notification)
            self.state = .expiring
        }
    }

    nonisolated func extendedRuntimeSession(_ extendedRuntimeSession: WKExtendedRuntimeSession,
                                            didInvalidateWith reason: WKExtendedRuntimeSessionInvalidationReason,
                                            error: (any Error)?) {
        let words: String = switch reason {
        case .none: ""
        case .sessionInProgress: "Another app is already running a session."
        case .expired: "The hour is up."
        case .resignedFrontmost: "Another app came to the front."
        case .suppressedBySystem: "watchOS stopped it (low battery or Low Power Mode?)."
        case .error: "watchOS reported an error (\((error as NSError?)?.code ?? 0))."
        @unknown default: "watchOS ended it."
        }
        let id = ObjectIdentifier(extendedRuntimeSession)
        Task { @MainActor in
            // Our own stop() already cleared it; an old session's late notice doesn't apply.
            guard self.isCurrent(id) else { return }
            self.session = nil
            self.state = words.isEmpty ? .off : .ended(words)
        }
    }
}
