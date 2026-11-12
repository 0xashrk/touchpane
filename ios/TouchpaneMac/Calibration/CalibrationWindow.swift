import AppKit
import SwiftUI
import TouchpaneLogic

/// What a full-screen stage does with its keys: Space confirms, R rejects or redoes, Esc pauses, Q quits when paused.
@MainActor
protocol StageKeys: AnyObject {
    func space()
    func reject()
    func escape()
    func quit()
    func stop()
    var onFinish: (() -> Void)? { get set }
}

extension CalibrationModel: StageKeys {}

/// A borderless window over the whole built-in display, above the menu bar, so targets map one to one onto the
/// display's logical points. Hosts the calibration (stage 1 and 2) or the Test stage; one at a time.
@MainActor @Observable
final class CalibrationWindow {
    private final class KeyWindow: NSWindow {
        override var canBecomeKey: Bool { true }
        override var canBecomeMain: Bool { true }
    }

    @ObservationIgnored private var window: NSWindow?
    @ObservationIgnored private var monitor: Any?
    @ObservationIgnored private var stage: StageKeys?
    @ObservationIgnored private var hidesCursor = false
    private(set) var isOpen = false

    func open(link: LinkModel, screen: NSScreen, notes: String, onClose: @escaping () -> Void) {
        let model = CalibrationModel(link: link, display: Displays.info(screen), notes: notes)
        present(model, on: screen, hideCursor: false, onClose: onClose) {
            CalibrationCanvas(model: model).environment(link)
        }
    }

    /// Spec section 6: the predicted cursor is hidden during the test, and so is the system pointer.
    func openTest(link: LinkModel, screen: NSScreen, profile: Profile, notes: String, streamSession: String,
                  alignment: HeadingAlignment, onClose: @escaping () -> Void) {
        let model = TestModel(link: link, profile: profile, display: Displays.info(screen), notes: notes,
                              streamSession: streamSession, alignment: alignment)
        present(model, on: screen, hideCursor: true, onClose: onClose) {
            TestCanvas(model: model).environment(link)
        }
    }

    /// One centre target: lines the current Watch stream's heading up with the profile (D14).
    func openRecentre(link: LinkModel, screen: NSScreen, profile: Profile, control: ControlModel,
                      onClose: @escaping () -> Void) {
        let model = RecentreModel(link: link, profile: profile, control: control)
        present(model, on: screen, hideCursor: false, onClose: onClose) {
            RecentreCanvas(model: model).environment(link)
        }
    }

    private func present<Content: View>(_ stage: StageKeys, on screen: NSScreen, hideCursor: Bool,
                                        onClose: @escaping () -> Void, @ViewBuilder content: () -> Content) {
        guard window == nil else { return }
        let window = KeyWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.level = .mainMenu + 1
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: content())
        window.setFrame(screen.frame, display: true)
        stage.onFinish = { [weak self] in
            self?.close()
            onClose()
        }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak stage] event in
            guard let stage else { return event }
            switch event.keyCode {
            case 49: stage.space()  // Space
            case 53: stage.escape()  // Esc
            default:
                switch event.charactersIgnoringModifiers?.lowercased() {
                case "r": stage.reject()
                case "q": stage.quit()
                default: return event
                }
            }
            return nil
        }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        if hideCursor { NSCursor.hide() }
        hidesCursor = hideCursor
        self.window = window
        self.stage = stage
        isOpen = true
    }

    func close() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if hidesCursor { NSCursor.unhide() }
        hidesCursor = false
        stage?.stop()
        stage = nil
        window?.orderOut(nil)
        window = nil
        isOpen = false
    }
}
