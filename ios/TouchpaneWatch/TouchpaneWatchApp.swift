import SwiftUI

/// Touchpane on the Watch: pairs with the Mac, then streams wrist motion while the app is in front (decision D9).
@main
struct TouchpaneWatchApp: App {
    @State private var link = WatchLink()

    var body: some Scene {
        WindowGroup {
            NavigationStack {
                if link.isPaired { RunView() } else { PairView() }
            }
            .environment(link)
        }
    }
}
