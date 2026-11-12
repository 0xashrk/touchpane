import SwiftUI

/// Touchpane on the Watch: pairs with the Mac, then streams wrist motion while the app is in front (decision D9).
@main
struct TouchpaneWatchApp: App {
    @State private var link: WatchLink
    private let invites: PhoneInvites

    init() {
        let link = WatchLink()
        _link = State(initialValue: link)
        invites = PhoneInvites { invite in Task { await link.accept(invite) } }
    }

    var body: some Scene {
        WindowGroup {
            NavigationStack {
                if link.isPaired { RunView() } else { PairView() }
            }
            .environment(link)
        }
    }
}
