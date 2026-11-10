import SwiftUI
import TouchpaneLogic

/// Sidebar of the Mac app's screens. Calibration and sessions arrive in the next slices.
struct ContentView: View {
    enum Screen: String, CaseIterable, Identifiable {
        case connection = "Connection"
        var id: String { rawValue }
        var symbol: String {
            switch self {
            case .connection: "applewatch.radiowaves.left.and.right"
            }
        }
    }

    @State private var screen: Screen? = .connection
    @State private var showWhatsNew = ReleaseNote.isUnseenUpdate

    var body: some View {
        NavigationSplitView {
            List(Screen.allCases, selection: $screen) { s in Label(s.rawValue, systemImage: s.symbol).tag(s) }
                .navigationSplitViewColumnWidth(190)
                .safeAreaInset(edge: .bottom) {
                    Button("What's new") { showWhatsNew = true }.buttonStyle(.link).padding(12)
                        .accessibilityIdentifier("openWhatsNew")
                }
        } detail: {
            switch screen ?? .connection {
            case .connection: ConnectionView()
            }
        }
        .sheet(isPresented: $showWhatsNew) { WhatsNewView().frame(minWidth: 520, minHeight: 560) }
    }
}
