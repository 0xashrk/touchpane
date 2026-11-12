import AppKit
import TouchpaneLogic

/// The display Touchpane works on (D3: the MacBook's built-in screen) and where its files live.
enum Displays {
    static var builtIn: NSScreen? { NSScreen.screens.first { CGDisplayIsBuiltin($0.displayID) != 0 } }

    /// Core Graphics bounds: global logical points, top-left origin, the convention CGEvent uses.
    static func info(_ screen: NSScreen) -> DisplayInfo {
        let id = screen.displayID
        let b = CGDisplayBounds(id)
        return DisplayInfo(id: id, x: b.origin.x, y: b.origin.y, width: b.width, height: b.height,
                           scale: screen.backingScaleFactor)
    }

    static func screen(for display: DisplayInfo) -> NSScreen? { NSScreen.screens.first { $0.displayID == display.id } }

    /// The display still exists with the same bounds (spec: a changed display stops control).
    static func isUnchanged(_ display: DisplayInfo) -> Bool {
        guard let screen = screen(for: display) else { return false }
        let now = info(screen)
        return now.width == display.width && now.height == display.height && now.x == display.x && now.y == display.y
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }
}

enum Storage {
    static var root: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Touchpane", isDirectory: true)
    }
    static var sessions: SessionStore { SessionStore(folder: root.appendingPathComponent("Sessions", isDirectory: true)) }
    static var profileURL: URL { root.appendingPathComponent("profile.json") }
}
