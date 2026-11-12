import SwiftUI
import TouchpaneLogic

/// The way through Touchpane: pair, stream, calibrate, control. Each step says where it stands and offers its one
/// next action.
struct OverviewView: View {
    @Environment(LinkModel.self) private var link
    @Environment(ControlModel.self) private var control
    @Environment(MacNavigation.self) private var nav

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { _ in
            Form {
                Section { WatchDeviceCard() }
                Section {
                    SetupStep(number: 1, title: "Pair your Watch",
                              status: link.isPaired
                                ? (link.pairedByInvite ? "Paired." : "Paired with a typed code: motion only. Pair again by QR code for control.")
                                : "Scan a code with your iPhone; the Watch pairs on its own.",
                              done: link.isPaired && link.pairedByInvite, enabled: true) {
                        Button(link.isPaired ? "Pair again…" : "Pair…") { nav.showPairing = true }
                            .prominent(!link.isPaired)
                    }
                    SetupStep(number: 2, title: "Start the stream on the Watch",
                              status: link.streaming ? (link.status.detail ?? link.status.title)
                                : "Raise your wrist, open Touchpane on the Watch and press Start stream.",
                              done: link.streaming, enabled: link.isPaired) { EmptyView() }
                    SetupStep(number: 3, title: "Calibrate",
                              status: calibrationStatus, done: control.profile != nil, enabled: link.streaming) {
                        Button(control.profile == nil ? "Calibrate…" : "Recalibrate…") { nav.screen = .calibrate }
                            .prominent(control.profile == nil && link.streaming)
                    }
                    SetupStep(number: 4, title: "Test",
                              status: control.mappingDescription
                                ?? "Touch 20 new targets three times each, with no pointer shown. About five minutes.",
                              done: control.latestTest != nil, enabled: control.profile != nil) {
                        Button("Test…") { nav.screen = .test }
                            .prominent(control.profile != nil && control.latestTest == nil && link.streaming)
                    }
                    SetupStep(number: 5, title: "Control the Mac",
                              status: control.armed ? "Controlling the pointer. Stop it from the Watch or press \(control.shortcut.title)."
                                : (control.blocker ?? "Ready. Press Start control on the Watch."),
                              done: control.armed, enabled: true) {
                        Button("Open Control") { nav.screen = .control }
                    }
                } header: {
                    Text("Set up")
                } footer: {
                    Text("Touchpane learns how your wrist points at this MacBook's screen, then moves the pointer as you point. "
                         + "Two quick forward pushes click.")
                }
            }
            .formStyle(.grouped)
        }
        .navigationTitle("Overview")
    }

    private var calibrationStatus: String {
        guard let p = control.profile else { return "Touch nine targets twice, then follow eight moving markers. About five minutes." }
        let share = p.medianShare.map { String(format: ", held-out median error %.1f%% of the screen diagonal", $0 * 100) } ?? ""
        return "Calibrated \(p.createdAt.formatted(.relative(presentation: .named)))\(share)."
    }
}
