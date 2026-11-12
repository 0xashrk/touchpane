import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI
import TouchpaneLogic

/// Which screen is showing, and the pairing sheet: shared so any screen can send Ash to the next step.
@MainActor @Observable
final class MacNavigation {
    enum Screen: String, CaseIterable, Identifiable {
        case overview = "Overview"
        case calibrate = "Calibrate"
        case test = "Test"
        case control = "Control"
        case sessions = "Sessions"
        case diagnostics = "Diagnostics"
        var id: String { rawValue }
        var symbol: String {
            switch self {
            case .overview: "checklist"
            case .calibrate: "scope"
            case .test: "target"
            case .control: "cursorarrow.motionlines"
            case .sessions: "tray.full"
            case .diagnostics: "waveform.path.ecg"
            }
        }
    }

    /// One sheet at a time (guidelines/swiftui.md: one `.sheet(item:)` per screen).
    enum Sheet: String, Identifiable {
        case pairing, whatsNew
        var id: String { rawValue }
    }

    var screen: Screen? = .overview
    /// What's new never opens by itself on the Mac: an automatic sheet blocked the window (12 Nov). The iPhone
    /// install shows the release note; here it's in the sidebar.
    var sheet: Sheet?

    /// Shows the pairing sheet (replacing What's new if it's up).
    var showPairing: Bool {
        get { sheet == .pairing }
        set { sheet = newValue ? .pairing : (sheet == .pairing ? nil : sheet) }
    }
}

/// A state in words with a coloured symbol; the words carry the meaning (DESIGN.md: never colour alone).
struct StatusLabel: View {
    enum Tone { case good, waiting, bad }
    let text: String
    var detail: String?
    let tone: Tone

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 1) {
                Text(text)
                if let detail { Text(detail).font(.caption).foregroundStyle(.secondary) }
            }
        } icon: {
            Image(systemName: symbol).foregroundStyle(colour)
        }
    }

    private var symbol: String {
        switch tone {
        case .good: "checkmark.circle.fill"
        case .waiting: "circle.dashed"
        case .bad: "exclamationmark.circle.fill"
        }
    }

    private var colour: Color {
        switch tone {
        case .good: Theme.good
        case .waiting: Theme.ink3
        case .bad: Theme.bad
        }
    }
}

/// One step of setup on the Overview: number, title, what it means now, and its one action.
struct SetupStep<Action: View>: View {
    let number: Int
    let title: String
    let status: String
    let done: Bool
    let enabled: Bool
    @ViewBuilder let action: () -> Action

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            ZStack {
                Circle().fill(done ? Theme.good : enabled ? Theme.accent : Theme.hairline).frame(width: 28, height: 28)
                if done {
                    Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.onAccent)
                } else {
                    Text("\(number)").font(.system(size: 13, weight: .semibold)).foregroundStyle(enabled ? Theme.onAccent : Theme.ink2)
                }
            }
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(status).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            action().disabled(!enabled)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Step \(number), \(title), \(done ? "done" : "to do"). \(status)")
    }
}

/// A crisp QR code for `text` (Core Image, nearest-neighbour scaled).
struct QRCodeImage: View {
    let text: String

    var body: some View {
        if let image = Self.render(text) {
            Image(nsImage: image).interpolation(.none).resizable().aspectRatio(1, contentMode: .fit)
                .accessibilityLabel("Pairing QR code")
        } else {
            Text("Couldn't draw the code").foregroundStyle(.secondary)
        }
    }

    static func render(_ text: String) -> NSImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage,
              let cg = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: output.extent.width, height: output.extent.height))
    }
}

extension LinkModel {
    var streaming: Bool { isPaired && !isStale && clock.offset != nil }

    /// The Watch's state in one line for the sidebar and Overview.
    var watchSummary: (text: String, tone: StatusLabel.Tone) {
        if !isPaired { return ("No Watch paired", .waiting) }
        if isStale { return ("Watch paired, not streaming", .waiting) }
        if clock.offset == nil { return ("Syncing clocks…", .waiting) }
        return (String(format: "Watch streaming, %.0f/s", rate), .good)
    }
}

extension View {
    /// The one next action on a screen gets the prominent style; the rest stay bordered.
    @ViewBuilder func prominent(_ on: Bool) -> some View {
        if on { buttonStyle(.borderedProminent) } else { buttonStyle(.bordered) }
    }
}
