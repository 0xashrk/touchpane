import SwiftUI
import TouchpaneLogic

@main
struct TouchpaneMacApp: App {
    @State private var link: LinkModel
    @State private var calibration = CalibrationWindow()
    @State private var control: ControlModel

    init() {
        let link = LinkModel()
        _link = State(initialValue: link)
        _control = State(initialValue: ControlModel(link: link))
    }

    var body: some Scene {
        WindowGroup("Touchpane") {
            ContentView()
                .environment(link)
                .environment(calibration)
                .environment(control)
                .frame(minWidth: 760, minHeight: 520)
                .task {
                    link.start()
                    #if DEBUG
                    // Diagnostic: `-tpOpenPairing` opens pairing at launch (the code is printed) for the test client.
                    if ProcessInfo.processInfo.arguments.contains("-tpOpenPairing") { link.openPairing() }
                    #endif
                }
                .onChange(of: calibration.isOpen) { _, open in
                    // A new calibration replaces the profile; calibrating and controlling never overlap.
                    if open { control.stop(.user) } else { control.reloadProfile() }
                }
        }
        MenuBarExtra {
            ControlMenu().environment(control)
        } label: {
            Image(systemName: control.armed ? "cursorarrow.motionlines" : "applewatch")
        }
    }
}
