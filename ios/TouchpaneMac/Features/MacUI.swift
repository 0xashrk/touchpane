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
    enum Tone {
        case good, warning, waiting, bad

        init(_ tone: LinkStatus.Tone) {
            switch tone {
            case .good: self = .good
            case .warning: self = .warning
            case .idle: self = .waiting
            case .bad: self = .bad
            }
        }
    }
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
        case .warning: "exclamationmark.triangle.fill"
        case .waiting: "circle.dashed"
        case .bad: "exclamationmark.circle.fill"
        }
    }

    private var colour: Color {
        switch tone {
        case .good: Theme.good
        case .warning: Theme.warn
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
    var watchDisplayName: String { watchName ?? "Apple Watch" }
}

extension StatusLabel {
    init(_ status: LinkStatus, showDetail: Bool = true) {
        self.init(text: status.title, detail: showDetail ? status.detail : nil, tone: Tone(status.tone))
    }
}

/// The Watch's connection as a capsule in the window toolbar, like Xcode's activity view: always visible, one click
/// to the numbers.
struct ConnectionBadge: View {
    @Environment(LinkModel.self) private var link
    @Environment(MacNavigation.self) private var nav

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let status = link.status
            Button { nav.screen = .diagnostics } label: {
                HStack(spacing: 6) {
                    Circle().fill(dot(status.tone)).frame(width: 8, height: 8)
                    Image(systemName: "applewatch").foregroundStyle(.secondary)
                    Text(link.isPaired ? "\(link.watchDisplayName): \(status.title)" : status.title)
                        .lineLimit(1)
                }
                .font(.callout)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
            }
            .buttonStyle(.plain)
            .help(status.detail ?? status.title)
            .accessibilityLabel("Watch, \(status.title)")
        }
    }

    private func dot(_ tone: LinkStatus.Tone) -> Color {
        switch tone {
        case .good: Theme.good
        case .warning: Theme.warn
        case .idle: Theme.ink3
        case .bad: Theme.bad
        }
    }
}

/// The Watch as a device, the way System Settings shows a connected device: its symbol, its name, one status word,
/// and the numbers underneath.
struct WatchDeviceCard: View {
    @Environment(LinkModel.self) private var link
    @Environment(MacNavigation.self) private var nav

    var body: some View {
        let status = link.status
        HStack(spacing: 14) {
            Image(systemName: link.isPaired ? "applewatch.radiowaves.left.and.right" : "applewatch.slash")
                .font(.system(size: 30)).foregroundStyle(Color(StatusLabel.Tone(status.tone) == .good ? Theme.accent : Theme.ink3))
                .frame(width: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(link.isPaired ? link.watchDisplayName : "No Watch paired").font(.title3.weight(.semibold))
                StatusLabel(status).font(.callout)
            }
            Spacer()
            Button(link.isPaired ? "Pair Again…" : "Pair…") { nav.showPairing = true }
                .prominent(!link.isPaired)
        }
        .padding(.vertical, 6)
    }
}

extension View {
    /// The one next action on a screen gets the prominent style; the rest stay bordered.
    @ViewBuilder func prominent(_ on: Bool) -> some View {
        if on { buttonStyle(.borderedProminent) } else { buttonStyle(.bordered) }
    }
}

/// Opens the recentre screen (D14): one centre target lines this Watch stream up with the calibration.
struct RecentreButton: View {
    @Environment(LinkModel.self) private var link
    @Environment(ControlModel.self) private var control
    @Environment(CalibrationWindow.self) private var stageWindow

    var body: some View {
        Button("Recentre…") {
            guard let screen = Displays.builtIn, let profile = control.profile else { return }
            stageWindow.openRecentre(link: link, screen: screen, profile: profile, control: control) {}
        }
        .disabled(!link.streaming || stageWindow.isOpen)
    }
}
