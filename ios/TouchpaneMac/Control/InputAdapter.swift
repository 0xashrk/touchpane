import AppKit
import ApplicationServices
import CoreGraphics
import TouchpaneLogic

/// Posts pointer moves, clicks, scrolling and zoom shortcuts as Core Graphics events (spec section 4: "issue mouse
/// movement, clicks, scroll events or supported zoom shortcuts through an input adapter"). Positions are converted
/// from (u, v) on the profile's display into global logical points, top-left origin, the CGEvent convention.
@MainActor
final class InputAdapter {
    /// Posting events needs the Accessibility permission (System Settings > Privacy & Security > Accessibility).
    static var hasPermission: Bool { AXIsProcessTrusted() }

    /// Shows the system prompt that leads to the setting.
    static func requestPermission() {
        let options = ["AXTrustedCheckOptionPrompt" as CFString: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    private let source = CGEventSource(stateID: .hidSystemState)
    private var scrollRemainder = 0.0
    /// Click ids already posted: a repeated id never clicks twice.
    private var posted: [Int] = []

    func point(_ p: ScreenPoint, on display: DisplayInfo) -> CGPoint {
        let (x, y) = p.points(inX: display.x, y: display.y, width: display.width, height: display.height)
        // Keep inside the display: the right and bottom edges are one point short of the bounds.
        return CGPoint(x: min(max(x, display.x), display.x + display.width - 1),
                       y: min(max(y, display.y), display.y + display.height - 1))
    }

    func move(to p: ScreenPoint, on display: DisplayInfo) {
        CGEvent(mouseEventSource: source, mouseType: .mouseMoved, mouseCursorPosition: point(p, on: display),
                mouseButton: .left)?.post(tap: .cghidEventTap)
    }

    /// One mouse-down and mouse-up pair at the frozen position. False if this id was already posted.
    @discardableResult
    func click(id: Int, at p: ScreenPoint, on display: DisplayInfo) -> Bool {
        guard !posted.contains(id) else { return false }
        posted.append(id)
        if posted.count > 64 { posted.removeFirst(posted.count - 64) }
        let at = point(p, on: display)
        for type in [CGEventType.mouseMoved, .leftMouseDown, .leftMouseUp] {
            let e = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: at, mouseButton: .left)
            e?.setIntegerValueField(.mouseEventClickState, value: 1)
            e?.post(tap: .cghidEventTap)
        }
        return true
    }

    /// Pixel scrolling; fractions carry over so slow tilts still scroll smoothly.
    func scroll(points: Double) {
        scrollRemainder += points
        let whole = scrollRemainder.rounded(.towardZero)
        guard whole != 0 else { return }
        scrollRemainder -= whole
        CGEvent(scrollWheelEvent2Source: source, units: .pixel, wheelCount: 1, wheel1: Int32(whole), wheel2: 0, wheel3: 0)?
            .post(tap: .cghidEventTap)
    }

    /// Command-plus or Command-minus: the zoom shortcut most Mac apps support.
    func zoom(in inward: Bool) {
        let key: CGKeyCode = inward ? 24 : 27  // "=" (with Command: zoom in), "-"
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: down)
            e?.flags = .maskCommand
            e?.post(tap: .cghidEventTap)
        }
    }

    func reset() { scrollRemainder = 0 }
}
