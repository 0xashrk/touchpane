import SwiftUI
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

// Tokens and components from DESIGN.md. Screens use these, never raw colours, fonts or numbers. Replace the starter
// values with the app's own from DESIGN.md.

extension Color {
    /// Follows the system appearance (iPhone and Mac).
    init(dark: UInt32, light: UInt32) {
        func rgb(_ hex: UInt32) -> (CGFloat, CGFloat, CGFloat) {
            (CGFloat((hex >> 16) & 0xFF) / 255, CGFloat((hex >> 8) & 0xFF) / 255, CGFloat(hex & 0xFF) / 255)
        }
        #if canImport(UIKit)
        self.init(uiColor: UIColor { trait in
            let (r, g, b) = rgb(trait.userInterfaceStyle == .dark ? dark : light)
            return UIColor(red: r, green: g, blue: b, alpha: 1)
        })
        #else
        self.init(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let (r, g, b) = rgb(isDark ? dark : light)
            return NSColor(srgbRed: r, green: g, blue: b, alpha: 1)
        })
        #endif
    }
}

enum Theme {
    static let bg = Color(dark: 0x000000, light: 0xFFFFFF)
    static let surface = Color(dark: 0x1C1C1E, light: 0xF2F2F7)
    static let hairline = Color(dark: 0x38383A, light: 0xD1D1D6)
    static let ink = Color(dark: 0xF5F5F7, light: 0x1C1C1E)
    static let ink2 = Color(dark: 0xAEAEB2, light: 0x636366)
    static let ink3 = Color(dark: 0x8E8E93, light: 0x8E8E93)
    static let accent = Color(dark: 0x0A84FF, light: 0x007AFF)
    static let onAccent = Color(dark: 0xFFFFFF, light: 0xFFFFFF)
    /// An accepted capture.
    static let good = Color(dark: 0x30D158, light: 0x248A3D)
    /// A rejected capture or a lost connection.
    static let bad = Color(dark: 0xFF453A, light: 0xD70015)
    /// Working but not well enough: a slow connection.
    static let warn = Color(dark: 0xFF9F0A, light: 0xC93400)
    static let margin: CGFloat = 20
}

extension Font {
    static let screenTitle = Font.system(size: 34, weight: .semibold)
}

/// Small uppercase label over a section.
struct Eyebrow: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text.uppercased()).font(.caption.weight(.semibold)).tracking(1.2).foregroundStyle(Theme.ink2)
            .accessibilityAddTraits(.isHeader)
    }
}

/// The one thing to do next: full width, in the thumb zone.
struct PrimaryButton: View {
    let title: String
    var id: String
    let action: () -> Void
    /// Bumped on every tap: `sensoryFeedback` fires when its trigger changes.
    @State private var taps = 0
    var body: some View {
        Button {
            taps += 1
            action()
        } label: {
            Text(title).font(.headline).frame(maxWidth: .infinity, minHeight: 56)
                .foregroundStyle(Theme.onAccent).background(Theme.accent, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(PressStyle())
        .sensoryFeedback(.impact(weight: .light), trigger: taps)
        .accessibilityIdentifier(id)
    }
}

struct SecondaryButton: View {
    let title: String
    var id: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title).font(.headline).frame(maxWidth: .infinity, minHeight: 50).foregroundStyle(Theme.ink)
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Theme.hairline))
        }
        .buttonStyle(PressStyle())
        .accessibilityIdentifier(id)
    }
}

/// Pressed: slightly dimmed and smaller, quickly.
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.75 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}
