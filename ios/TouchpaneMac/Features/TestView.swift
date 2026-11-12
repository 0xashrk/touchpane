import SwiftUI
import TouchpaneLogic

/// The Test screen (spec section 1: Calibrate, Test and Control): run the held-out accuracy test on the active
/// profile and see past results.
struct TestView: View {
    @Environment(LinkModel.self) private var link
    @Environment(CalibrationWindow.self) private var stageWindow
    @Environment(ControlModel.self) private var control
    @Environment(MacNavigation.self) private var nav
    @AppStorage("postureNotes") private var notes = "Left wrist, seated, lid at the usual angle"
    @State private var runs: [HeldOutTest.Record] = []

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { _ in
            Form {
                Section {
                    Text("Twenty targets the calibration never used, each touched three times, with no pointer on screen. "
                         + "Each touch is scored against where the profile would have put the pointer.")
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    TextField("Wrist and posture notes", text: $notes,
                              prompt: Text("Change the posture between runs to see what holds up"))
                    LabeledContent(link.watchDisplayName) { StatusLabel(link.status, showDetail: false) }
                    HStack {
                        if control.profile == nil { Button("Calibrate first…") { nav.screen = .calibrate } }
                        if control.profile != nil, control.needsRecentre {
                            Text("New Watch stream: recentre first").font(.callout).foregroundStyle(.secondary)
                            RecentreButton()
                        }
                        Spacer()
                        Button("Start test") {
                            guard let screen = Displays.builtIn, let profile = control.profile, let session = link.session,
                                  let alignment = control.alignment(for: session) else { return }
                            control.stop(.user)
                            stageWindow.openTest(link: link, screen: screen, profile: profile, notes: notes,
                                                 streamSession: session, alignment: alignment) {}
                        }
                        .buttonStyle(.borderedProminent).controlSize(.large)
                        .disabled(!link.streaming || control.profile == nil || control.needsRecentre || stageWindow.isOpen
                                  || Displays.builtIn == nil)
                    }
                } header: {
                    Text("Accuracy test")
                } footer: {
                    Text("Goal: 90% of touches within 30 points. Repeat after five minutes, in another session, with a "
                         + "shifted elbow or seating, to see which postures work.")
                }
                Section("Results") {
                    if runs.isEmpty { Text("No test runs yet.").foregroundStyle(.secondary) }
                    ForEach(runs, id: \.id) { run in
                        LabeledContent {
                            if let r = run.report {
                                StatusLabel(text: String(format: "%.0f%% within 30 pt", r.within * 100),
                                            detail: String(format: "median %.0f pt (%.1f%%), 95th %.0f pt", r.median,
                                                           r.medianShare * 100, r.p95),
                                            tone: r.meetsGoal ? .good : .bad)
                            }
                        } label: {
                            Text(run.createdAt.formatted(date: .abbreviated, time: .shortened))
                            Text(run.notes.isEmpty ? "Profile \(run.profileSession)" : run.notes)
                        }
                    }
                }
            }
            .formStyle(.grouped)
        }
        .navigationTitle("Test")
        .task { runs = TestStore.all() }
        .onChange(of: stageWindow.isOpen) { _, open in if !open { runs = TestStore.all() } }
    }
}
