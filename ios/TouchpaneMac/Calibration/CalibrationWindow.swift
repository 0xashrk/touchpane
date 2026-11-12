import AppKit
import SwiftUI
import TouchpaneLogic

/// A borderless window over the whole built-in display, above the menu bar, so targets map one to one onto the
/// display's logical points. Keys go to the model through a local monitor (Space, R, Esc, Q).
@MainActor @Observable
final class CalibrationWindow {
    private final class KeyWindow: NSWindow {
        override var canBecomeKey: Bool { true }
        override var canBecomeMain: Bool { true }
    }

    @ObservationIgnored private var window: NSWindow?
    @ObservationIgnored private var monitor: Any?
    private(set) var isOpen = false
    private(set) var model: CalibrationModel?

    func open(link: LinkModel, screen: NSScreen, notes: String, onClose: @escaping () -> Void) {
        guard window == nil else { return }
        let model = CalibrationModel(link: link, display: Displays.info(screen), notes: notes)
        let window = KeyWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.level = .mainMenu + 1
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: CalibrationCanvas(model: model).environment(link))
        window.setFrame(screen.frame, display: true)
        model.onFinish = { [weak self] in
            self?.close()
            onClose()
        }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak model] event in
            guard let model else { return event }
            switch event.keyCode {
            case 49: model.space()  // Space
            case 53: model.escape()  // Esc
            default:
                switch event.charactersIgnoringModifiers?.lowercased() {
                case "r": model.reject()
                case "q": model.quit()
                default: return event
                }
            }
            return nil
        }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        self.window = window
        self.model = model
        isOpen = true
    }

    func close() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        model?.stop()
        model = nil
        window?.orderOut(nil)
        window = nil
        isOpen = false
    }
}
