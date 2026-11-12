import SwiftUI
import TouchpaneLogic

/// The Mac window: sidebar of screens with the live state at its foot, the pairing sheet over everything.
struct ContentView: View {
    @Environment(LinkModel.self) private var link
    @Environment(ControlModel.self) private var control
    @State private var nav = MacNavigation()

    var body: some View {
        @Bindable var nav = nav
        NavigationSplitView {
            List(MacNavigation.Screen.allCases, selection: $nav.screen) { s in
                Label(s.rawValue, systemImage: s.symbol).tag(s)
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: 210)
            .safeAreaInset(edge: .bottom) { footer }
        } detail: {
            switch nav.screen ?? .overview {
            case .overview: OverviewView()
            case .calibrate: CalibrateView()
            case .test: TestView()
            case .control: ControlView()
            case .sessions: SessionsView()
            case .diagnostics: DiagnosticsView()
            }
        }
        .toolbar { ToolbarItem(placement: .principal) { ConnectionBadge() } }
        .environment(nav)
        .sheet(item: $nav.sheet) { sheet in
            switch sheet {
            case .pairing: PairingSheet().environment(link)
            case .whatsNew: WhatsNewView().frame(minWidth: 520, minHeight: 560)
            }
        }
    }

    private var footer: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            VStack(alignment: .leading, spacing: 8) {
                StatusLabel(link.status, showDetail: false)
                StatusLabel(text: control.armed ? "Controlling" : "Control paused", tone: control.armed ? .good : .waiting)
                Button("What's new") { nav.sheet = .whatsNew }.buttonStyle(.link).accessibilityIdentifier("openWhatsNew")
            }
            .font(.callout)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
