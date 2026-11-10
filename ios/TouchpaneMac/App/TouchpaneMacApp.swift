import SwiftUI
import TouchpaneLogic

@main
struct TouchpaneMacApp: App {
    @State private var link = LinkModel()

    var body: some Scene {
        WindowGroup("Touchpane") {
            ContentView()
                .environment(link)
                .frame(minWidth: 760, minHeight: 520)
                .task {
                    link.start()
                    #if DEBUG
                    // Diagnostic: `-tpOpenPairing` opens pairing at launch (the code is printed) for the test client.
                    if ProcessInfo.processInfo.arguments.contains("-tpOpenPairing") { link.openPairing() }
                    #endif
                }
        }
    }
}
