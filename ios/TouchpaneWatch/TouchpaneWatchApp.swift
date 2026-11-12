import SwiftUI

/// Touchpane on the Watch: pairs with the Mac, then streams wrist motion while the app is in front (decision D9).
@main
struct TouchpaneWatchApp: App {
    @State private var link: WatchLink
    private let invites: PhoneInvites

    init() {
        let link = WatchLink()
        _link = State(initialValue: link)
        invites = PhoneInvites { invite, report in await link.accept(invite, report: report) }
    }

    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            NavigationStack {
                if link.isPaired { RunView() } else { PairView() }
            }
            .overlay { PairingStatusView() }
            .environment(link)
        }
        .onChange(of: scenePhase) { _, phase in if phase == .active { link.becameActive() } }
    }
}
