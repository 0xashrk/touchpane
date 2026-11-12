import SwiftUI
import TouchpaneLogic

/// Live control: whether it's running and why not, what it needs, the mode, the emergency pause, teaching the click.
struct ControlView: View {
    @Environment(ControlModel.self) private var control
    @Environment(LinkModel.self) private var link
    @Environment(MacNavigation.self) private var nav

    var body: some View {
        @Bindable var control = control
        TimelineView(.periodic(from: .now, by: 0.5)) { _ in
            Form {
                Section {
                    HStack {
                        StatusLabel(text: control.armed ? "Controlling the pointer" : "Paused",
                                    detail: control.armed ? "\(control.mode.rawValue.capitalized) mode, " + (control.clicksEnabled ? "\(control.clicks) clicks" : "clicks off until taught")
                                        : (control.reason ?? ""),
                                    tone: control.armed ? .good : .waiting)
                        Spacer()
                        if control.armed { Button("Pause") { control.stop(.user) }.controlSize(.large) }
                    }
                    Toggle(isOn: $control.allowed) {
                        Text("Allow the Watch to control this Mac")
                        Text("Then press Start control on the Watch. Control stops if motion stops for 250 ms, the "
                             + "display changes, or you pause.")
                    }
                    .toggleStyle(.switch)
                }
                Section("Needs") {
                    requirement(control.profile != nil, "Calibration profile", ok: "Ready", missing: "Calibrate first") {
                        Button("Calibrate…") { nav.screen = .calibrate }
                    }
                    requirement(control.profile == nil || !control.needsRecentre, "Lined up with this Watch stream",
                                ok: "Ready", missing: "The Watch started a new stream: point at the centre once") {
                        RecentreButton()
                    }
                    requirement(control.latestTest != nil, "Accuracy test", ok: control.mappingDescription ?? "",
                                missing: "Not run on this calibration") {
                        Button("Test…") { nav.screen = .test }
                    }
                    requirement(link.isPaired && link.pairedByInvite, "Watch paired by QR code",
                                ok: "Ready", missing: link.isPaired ? "Paired with a typed code" : "Not paired") {
                        Button("Pair…") { nav.showPairing = true }
                    }
                    requirement(control.hasPermission, "Accessibility permission", ok: "Granted",
                                missing: "Needed to move the pointer") {
                        Button("Grant…") { InputAdapter.requestPermission() }
                        Button("Check again") { control.refreshPermission() }
                    }
                    requirement(link.streaming, "Watch streaming", ok: link.status.detail ?? link.status.title,
                                missing: "Press Start stream on the Watch") { EmptyView() }
                    requirement(control.clicksEnabled, "Click gesture", ok: "Taught",
                                missing: "Not taught: the pointer moves but never clicks") { EmptyView() }
                }
                Section {
                    Picker("Mode", selection: Binding(get: { control.mode }, set: { control.setMode($0) })) {
                        Text("Pointer").tag(ControlEngine.Mode.pointer)
                        Text("Scroll").tag(ControlEngine.Mode.scroll)
                        Text("Zoom").tag(ControlEngine.Mode.zoom)
                    }
                    .pickerStyle(.segmented)
                    Picker("Emergency pause", selection: $control.shortcut) {
                        ForEach(EmergencyShortcut.allCases) { Text($0.title).tag($0) }
                    }
                } header: {
                    Text("Behaviour")
                } footer: {
                    Text(modeHelp + " The emergency pause works from any app; only Start control on the Watch resumes.")
                }
                TeachClickSection()
            }
            .formStyle(.grouped)
        }
        .navigationTitle("Control")
        .onAppear {
            control.refreshPermission()
            if !control.armed { control.reloadProfile() }
        }
    }

    private func requirement<Fix: View>(_ met: Bool, _ title: String, ok: String, missing: String,
                                        @ViewBuilder fix: () -> Fix) -> some View {
        LabeledContent {
            HStack {
                if !met { fix() }
            }
        } label: {
            StatusLabel(text: title, detail: met ? ok : missing, tone: met ? .good : .waiting)
        }
    }

    private var modeHelp: String {
        switch control.mode {
        case .pointer: "Point with your wrist; two quick forward pushes click where the pointer was."
        case .scroll: "Tilt your wrist up or down from where it was when Scroll was chosen; level it to stop."
        case .zoom: "Tilt up to zoom in, down to zoom out (Command-plus and Command-minus); hold to repeat."
        }
    }
}

/// Teach the click: three recorded double thrusts and, optionally, ordinary movement that must not click.
struct TeachClickSection: View {
    @Environment(ControlModel.self) private var control
    @State private var result: String?

    var body: some View {
        let teacher = control.teacher
        Section {
            LabeledContent("Double thrusts") {
                HStack {
                    Text("\(teacher.examples.count) of \(ThrustTeacher.examplesNeeded)").monospacedDigit().foregroundStyle(.secondary)
                    Button(teacher.recording == .example ? "Recording…" : "Record one") { teacher.recordExample() }
                        .disabled(teacher.recording != .none)
                }
            }
            LabeledContent("Ordinary movement") {
                HStack {
                    Text("\(teacher.negatives.count) recorded").monospacedDigit().foregroundStyle(.secondary)
                    Button(teacher.recording == .negative ? "Recording 10 s…" : "Record 10 s") { teacher.recordNegative() }
                        .disabled(teacher.recording != .none)
                }
            }
            HStack {
                if let result { Text(result).font(.callout).foregroundStyle(.secondary) }
                Spacer()
                Button("Discard") { teacher.clear() }.disabled(teacher.examples.isEmpty && teacher.negatives.isEmpty)
                Button("Save click gesture") {
                    result = control.saveLearnedThrust() ? "Saved to the profile." : "Couldn't learn from these recordings."
                }
                .buttonStyle(.borderedProminent)
                .disabled(!teacher.canLearn || control.profile == nil)
            }
        } header: {
            Text("Teach the click")
        } footer: {
            Text("Until both are recorded and saved, control moves the pointer but never clicks. For a double thrust, "
                 + "hold your arm as when pointing, away from the screen, press Record one, then push forward, come back and "
                 + "push again. For ordinary movement, move as you normally would at the desk for 10 s.")
        }
    }
}
