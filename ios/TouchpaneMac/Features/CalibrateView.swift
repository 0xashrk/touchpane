import SwiftUI
import TouchpaneLogic

/// Start a calibration on the built-in display and see the active profile.
struct CalibrateView: View {
    @Environment(LinkModel.self) private var link
    @Environment(CalibrationWindow.self) private var calibration
    @AppStorage("postureNotes") private var notes = "Left wrist, seated, lid at the usual angle"
    @State private var profile = Profile.load(from: Storage.profileURL)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("Calibrate").font(.system(size: 28, weight: .semibold))
                VStack(alignment: .leading, spacing: 8) {
                    Eyebrow("How it goes")
                    Text("""
                    1. Nine targets, each twice. Touch each with your left fingertip and press Space with your right hand. \
                    Hold still: a moving touch is asked again.
                    2. The fit is checked on the visits it didn't see.
                    3. Eight traces: follow a moving marker with the same fingertip. R drops a trace you lost.
                    Esc pauses at any time.
                    """)
                    .font(.system(size: 15)).foregroundStyle(Theme.ink2).fixedSize(horizontal: false, vertical: true)
                }
                VStack(alignment: .leading, spacing: 8) {
                    Eyebrow("Wrist and posture notes")
                    TextField("Strap position, seating, lid angle", text: $notes).textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 480)
                }
                start
                current
            }
            .padding(Theme.margin)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Theme.bg)
        .onChange(of: calibration.isOpen) { _, open in if !open { profile = Profile.load(from: Storage.profileURL) } }
    }

    @ViewBuilder private var start: some View {
        let streaming = link.isPaired && !link.isStale && link.clock.offset != nil
        VStack(alignment: .leading, spacing: 8) {
            if let screen = Displays.builtIn {
                let d = Displays.info(screen)
                Text(String(format: "Built-in display: %.0f × %.0f points at %.0f×", d.width, d.height, d.scale))
                    .font(.system(size: 13).monospacedDigit()).foregroundStyle(Theme.ink3)
                PrimaryButton(title: "Start calibration", id: "startCalibration") {
                    calibration.open(link: link, screen: screen, notes: notes) {}
                }
                .frame(maxWidth: 280)
                .disabled(!streaming || calibration.isOpen)
                .opacity(streaming ? 1 : 0.5)
                if !streaming {
                    Text("Start the stream on the Watch first: the Mac needs motion and synced clocks.")
                        .font(.system(size: 13)).foregroundStyle(Theme.bad)
                }
            } else {
                Text("No built-in display found. Touchpane calibrates the MacBook's own screen (D3).")
                    .font(.system(size: 15)).foregroundStyle(Theme.bad)
            }
        }
    }

    @ViewBuilder private var current: some View {
        VStack(alignment: .leading, spacing: 6) {
            Eyebrow("Active profile")
            if let profile {
                Text("From session \(profile.sessionID), \(profile.createdAt.formatted(date: .abbreviated, time: .shortened))")
                    .font(.system(size: 15)).foregroundStyle(Theme.ink)
                Text(profile.medianShare.map { String(format: "Held-out median error %.1f%% of the diagonal", $0 * 100) }
                     ?? "No held-out check")
                    .font(.system(size: 13).monospacedDigit()).foregroundStyle(Theme.ink2)
                Text(profile.thrust == nil ? "Click gesture: default" : "Click gesture: learned")
                    .font(.system(size: 13)).foregroundStyle(Theme.ink2)
            } else {
                Text("None yet. Calibrate to make one.").font(.system(size: 15)).foregroundStyle(Theme.ink2)
            }
        }
    }
}
