import SwiftUI
import TouchpaneLogic

/// The Mac menu for control (spec section 1: "Explicit control in the Watch app and Mac menu"), as a Control menu in
/// the app's own menu bar. Replaced a menu bar extra that froze open twice (12 Nov) and couldn't be exercised here.
struct ControlCommands: Commands {
    let control: ControlModel

    var body: some Commands {
        CommandMenu("Control") {
            Button("Pause Control") { control.stop(.user) }
                .keyboardShortcut(".", modifiers: [.command])
            Button(control.allowed ? "Stop Allowing the Watch to Control" : "Allow the Watch to Control This Mac") {
                control.allowed.toggle()
            }
        }
    }
}
