import SwiftUI
import TouchpaneLogic

/// Start a calibration on the built-in display and see the active profile.
struct CalibrateView: View {
    @Environment(LinkModel.self) private var link
    @Environment(CalibrationWindow.self) private var calibration
    @Environment(ControlModel.self) private var control
    @Environment(MacNavigation.self) private var nav
    @AppStorage("postureNotes") private var notes = "Left wrist, seated, lid at the usual angle"

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { _ in
            Form {
                Section {
                    step("1", "Touch nine targets, each twice", "Touch each with your left fingertip, then press Space with "
                         + "your right hand. Hold still: if you moved, it asks again.")
                    step("2", "Check the fit", "The error on visits the fit didn't see, with a live test pointer.")
                    step("3", "Follow eight moving markers", "Keep your fingertip on the marker. Press R if you lose it.")
                } header: {
                    Text("How it works")
                } footer: {
                    Text("Esc pauses at any time. The calibration fills the built-in screen.")
                }
                Section("Before you start") {
                    TextField("Wrist and posture notes", text: $notes, prompt: Text("Strap position, seating, lid angle"))
                    if let screen = Displays.builtIn {
                        let d = Displays.info(screen)
                        LabeledContent("Display", value: String(format: "Built-in, %.0f × %.0f points", d.width, d.height))
                    }
                    LabeledContent("Watch") { StatusLabel(text: link.watchSummary.text, tone: link.watchSummary.tone) }
                    HStack {
                        if !link.isPaired {
                            Button("Pair a Watch…") { nav.showPairing = true }
                        }
                        Spacer()
                        Button("Start calibration") {
                            if let screen = Displays.builtIn { calibration.open(link: link, screen: screen, notes: notes) {} }
                        }
                        .buttonStyle(.borderedProminent).controlSize(.large)
                        .disabled(!link.streaming || calibration.isOpen || Displays.builtIn == nil)
                    }
                    if Displays.builtIn == nil {
                        StatusLabel(text: "No built-in display found", detail: "Touchpane calibrates the MacBook's own screen.",
                                    tone: .bad)
                    }
                }
                Section("Active profile") {
                    if let p = control.profile {
                        LabeledContent("Calibrated", value: p.createdAt.formatted(date: .abbreviated, time: .shortened))
                        LabeledContent("Held-out median error",
                                       value: p.medianShare.map { String(format: "%.1f%% of the diagonal", $0 * 100) } ?? "Not checked")
                        LabeledContent("Click gesture", value: p.thrust == nil ? "Not taught: clicks off" : "Taught")
                        LabeledContent("Session", value: p.sessionID)
                    } else {
                        Text("None yet. Calibrate to make one.").foregroundStyle(.secondary)
                    }
                }
            }
            .formStyle(.grouped)
        }
        .navigationTitle("Calibrate")
    }

    private func step(_ n: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(n).font(.callout.weight(.semibold).monospacedDigit()).foregroundStyle(.secondary).frame(width: 14)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
