import SwiftUI
import TouchpaneLogic

/// The full-screen calibration surface: one target (or the moving marker) on a plain background, what to do under it,
/// and the connection state in a corner (DESIGN.md "Calibration target").
struct CalibrationCanvas: View {
    let model: CalibrationModel
    @Environment(LinkModel.self) private var link

    var body: some View {
        GeometryReader { geo in
            TimelineView(.animation) { context in
                let now = LinkModel.now
                ZStack(alignment: .topLeading) {
                    Theme.bg
                    if model.stage == .check || model.stage == .done {
                        CheckOverlay(model: model, size: geo.size)
                    }
                    if let target = model.currentTarget {
                        TargetRing(feedback: model.feedback, judging: model.judging)
                            .position(place(target, geo.size))
                        instruction(below: place(target, geo.size), size: geo.size)
                    } else if let marker = model.marker(at: now) {
                        TargetRing(feedback: nil, judging: false).position(place(marker, geo.size))
                        instruction(below: place(marker, geo.size), size: geo.size)
                    } else {
                        instruction(below: CGPoint(x: geo.size.width / 2, y: geo.size.height * 0.08), size: geo.size)
                    }
                    StreamBadge(stale: link.isStale, rate: link.rate, synced: link.clock.offset != nil)
                        .padding(16)
                    let _ = context.date
                }
            }
        }
        .ignoresSafeArea()
    }

    private func place(_ p: ScreenPoint, _ size: CGSize) -> CGPoint { CGPoint(x: p.u * size.width, y: p.v * size.height) }

    /// Under the target, flipped above it near the bottom edge so it stays on screen.
    private func instruction(below p: CGPoint, size: CGSize) -> some View {
        VStack(spacing: 6) {
            if let f = model.feedback, !model.paused {
                Text(f.text).font(.system(size: 17, weight: .semibold)).foregroundStyle(f.good ? Theme.good : Theme.bad)
            }
            Text(model.instruction).font(.system(size: 15)).foregroundStyle(Theme.ink2)
        }
        .multilineTextAlignment(.center)
        .frame(width: 420)
        .position(x: min(max(p.x, 230), size.width - 230), y: p.y > size.height * 0.75 ? p.y - 70 : p.y + 70)
    }
}

/// 44 pt ring with a 6 pt centre dot in accent; green when accepted, red when retrying.
struct TargetRing: View {
    let feedback: CalibrationModel.Feedback?
    let judging: Bool

    var body: some View {
        let colour = judging ? Theme.accent : feedback.map { $0.good ? Theme.good : Theme.bad } ?? Theme.accent
        ZStack {
            Circle().stroke(colour, lineWidth: 3).frame(width: 44, height: 44)
            Circle().fill(colour).frame(width: 6, height: 6)
        }
        .accessibilityLabel("Target")
    }
}

/// Connected or not, the sample rate, and whether the clocks are synced: always visible (PRODUCT.md principle 2).
struct StreamBadge: View {
    let stale: Bool
    let rate: Double
    let synced: Bool

    var body: some View {
        let ok = !stale && synced
        Label {
            Text(stale ? "Watch not streaming" : synced ? String(format: "Watch streaming, %.0f samples/s", rate)
                 : "Clocks not synced yet")
                .font(.system(size: 13).monospacedDigit())
        } icon: {
            Image(systemName: ok ? "dot.radiowaves.left.and.right" : "applewatch.slash")
        }
        .foregroundStyle(ok ? Theme.ink3 : Theme.bad)
    }
}

/// After stage 1, and at the end: one result card with the verdict, the reason in plain words, what to try, and
/// the two keys, over faint markers of the nine spots. Replaced a grid of red rings with numbers everywhere, which
/// looked like more targets to touch and buried the one instruction (12 Nov). The blue + is the fit's live estimate,
/// drawn here; the system pointer is untouched.
struct CheckOverlay: View {
    let model: CalibrationModel
    let size: CGSize

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let report = model.report {
                ForEach(CalibrationTargets.nine, id: \.self) { t in
                    let unstable = report.unstable.contains(t)
                    VStack(spacing: 3) {
                        Circle().fill(unstable ? Theme.warn : Theme.hairline).frame(width: 8, height: 8)
                        let errors = report.errors.filter { $0.target == t }.map(\.error)
                        Text(errors.map { String(format: "%.0f", $0) }.joined(separator: " · "))
                            .font(.system(size: 11).monospacedDigit()).foregroundStyle(Theme.ink3)
                    }
                    .position(x: t.u * size.width, y: t.v * size.height)
                    .accessibilityHidden(true)
                }
                ResultCard(model: model, report: report)
                    .frame(width: 520)
                    .position(x: size.width / 2, y: size.height * 0.30)
            }
            if model.stage == .check, let e = model.estimate {
                Image(systemName: "plus.circle").font(.system(size: 28)).foregroundStyle(Theme.accent)
                    .position(x: min(max(e.u, 0), 1) * size.width, y: min(max(e.v, 0), 1) * size.height)
                    .accessibilityLabel("Estimated pointer")
            }
        }
    }
}

/// The verdict, why, what to try, and the keys.
struct ResultCard: View {
    let model: CalibrationModel
    let report: FitCheck.Report

    var body: some View {
        let verdict = FitCheck.Verdict(report)
        VStack(alignment: .leading, spacing: 12) {
            Label {
                Text(title(verdict)).font(.system(size: 22, weight: .semibold)).foregroundStyle(Theme.ink)
            } icon: {
                Image(systemName: symbol(verdict)).foregroundStyle(colour(verdict))
            }
            Text(reason(verdict)).font(.system(size: 15)).foregroundStyle(Theme.ink2).fixedSize(horizontal: false, vertical: true)
            Text(String(format: "Off by %.0f pt typically (%.1f%% of the screen diagonal); 95%% of touches within %.0f pt. %d of 9 spots disagree.",
                        report.median, report.medianShare * 100, report.p95, report.unstable.count))
                .font(.system(size: 13).monospacedDigit()).foregroundStyle(Theme.ink3)
                .fixedSize(horizontal: false, vertical: true)
            if model.stage == .done { doneLines }
            HStack(spacing: 10) {
                if model.stage == .check {
                    KeyHint(key: "R", action: "Redo touches", primary: verdict == .poor)
                    // A failed check can't continue: Space would build markers and a profile on a fit that can't
                    // tell spots apart.
                    if verdict != .poor { KeyHint(key: "Space", action: "Continue to markers", primary: true) }
                } else {
                    KeyHint(key: "Space", action: "Close", primary: true)
                }
            }
            .padding(.top, 4)
        }
        .padding(22)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Theme.hairline))
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var doneLines: some View {
        if let c = model.choice, c.traceAssisted != nil {
            Text(c.useTraces ? String(format: "The moving markers helped: typical error %.0f → %.0f pt.", c.pointOnly.median, c.chosen.median)
                 : "The moving markers didn't help, so the fit uses your touches only.")
                .font(.system(size: 13)).foregroundStyle(Theme.ink2)
        }
        if let saved = model.savedAs {
            Text("Saved as \(saved) and made the active calibration.").font(.system(size: 13)).foregroundStyle(Theme.good)
        }
        if let problem = model.saveProblem { Text(problem).font(.system(size: 13)).foregroundStyle(Theme.bad) }
    }

    private func title(_ v: FitCheck.Verdict) -> String {
        switch v {
        case .good: "Calibration looks good"
        case .shaky: "Calibration is shaky"
        case .poor: "Calibration needs another try"
        }
    }

    private func reason(_ v: FitCheck.Verdict) -> String {
        switch v {
        case .good:
            "On touches it hadn't seen, the fit landed close to the target. The blue + follows your wrist: point around to try it."
        case .shaky:
            "It works roughly, but some spots came out differently each time you touched them. Redo if you moved or the lid shifted."
        case .poor:
            "Your two touches of the same spots looked different to the Watch, so the fit can't tell spots apart. "
                + "Keep your forearm still and aim by tilting your wrist, then press R."
        }
    }

    private func symbol(_ v: FitCheck.Verdict) -> String {
        switch v {
        case .good: "checkmark.circle.fill"
        case .shaky: "exclamationmark.triangle.fill"
        case .poor: "xmark.circle.fill"
        }
    }

    private func colour(_ v: FitCheck.Verdict) -> Color {
        switch v {
        case .good: Theme.good
        case .shaky: Theme.warn
        case .poor: Theme.bad
        }
    }
}

/// A key and what it does, drawn like a keycap so it reads as "press this", not as a button to click.
struct KeyHint: View {
    let key: String
    let action: String
    let primary: Bool

    var body: some View {
        HStack(spacing: 8) {
            Text(key).font(.system(size: 13, weight: .semibold, design: .rounded))
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(primary ? Theme.accent : Theme.hairline, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                .foregroundStyle(primary ? Theme.onAccent : Theme.ink)
            Text(action).font(.system(size: 14)).foregroundStyle(Theme.ink)
        }
    }
}
