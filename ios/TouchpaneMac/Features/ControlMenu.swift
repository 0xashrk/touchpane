import SwiftUI
import TouchpaneLogic

/// The Mac menu for control (spec section 1: "Explicit control in the Watch app and Mac menu"): state, Pause, and
/// the Mac side of arming. Plain buttons only: a SwiftUI Toggle in a menu bar menu left the menu stuck open (12 Nov).
struct ControlMenu: View {
    @Environment(ControlModel.self) private var control

    var body: some View {
        Text(control.armed ? "Controlling (\(control.mode.rawValue))" : "Control paused")
        if control.armed {
            Button("Pause Control") { control.stop(.user) }
        }
        Button(control.allowed ? "Stop Allowing the Watch to Control" : "Allow the Watch to Control This Mac") {
            control.allowed.toggle()
        }
        Divider()
        Button("Open Touchpane") {
            NSApplication.shared.activate()
            NSApplication.shared.windows.first { $0.canBecomeMain }?.makeKeyAndOrderFront(nil)
        }
        Button("Quit Touchpane") { NSApplication.shared.terminate(nil) }.keyboardShortcut("q")
    }
}
