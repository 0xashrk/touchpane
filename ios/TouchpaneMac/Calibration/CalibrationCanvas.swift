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

/// After stage 1: every target's held-out error, the summary as a share of the diagonal, unstable targets flagged, and
/// the fit's live estimate as a test pointer (drawn here; the system pointer is untouched).
struct CheckOverlay: View {
    let model: CalibrationModel
    let size: CGSize

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let report = model.report {
                ForEach(CalibrationTargets.nine, id: \.self) { t in
                    let errors = report.errors.filter { $0.target == t }.map(\.error)
                    let unstable = report.unstable.contains(t)
                    VStack(spacing: 4) {
                        Circle().stroke(unstable ? Theme.bad : Theme.hairline, lineWidth: 2).frame(width: 30, height: 30)
                        Text(errors.map { String(format: "%.0f", $0) }.joined(separator: " / ") + " pt")
                            .font(.system(size: 12).monospacedDigit()).foregroundStyle(Theme.ink3)
                        if unstable { Text("Visits disagree").font(.system(size: 12)).foregroundStyle(Theme.bad) }
                    }
                    .position(x: t.u * size.width, y: t.v * size.height + 14)
                }
                summary(report).position(x: size.width / 2, y: size.height * 0.30)
            }
            if model.stage == .check, let e = model.estimate {
                Image(systemName: "plus.circle").font(.system(size: 28)).foregroundStyle(Theme.accent)
                    .position(x: min(max(e.u, 0), 1) * size.width, y: min(max(e.v, 0), 1) * size.height)
                    .accessibilityLabel("Estimated pointer")
            }
        }
    }

    private func summary(_ r: FitCheck.Report) -> some View {
        let diagonal = model.display.diagonal
        return VStack(spacing: 6) {
            Text("Held-out error").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink2)
            Text(String(format: "median %.0f pt (%.1f%% of diagonal), 95th percentile %.0f pt (%.1f%%)",
                        r.median, r.medianShare * 100, r.p95, r.p95 / diagonal * 100))
                .font(.system(size: 15).monospacedDigit()).foregroundStyle(Theme.ink)
            if let c = model.choice, c.traceAssisted != nil {
                Text(c.useTraces
                     ? String(format: "Adding the traces cut the held-out median from %.0f to %.0f pt: they're in the fit",
                              c.pointOnly.median, c.chosen.median)
                     : "The traces didn't improve the held-out touches: the fit uses touches only")
                    .font(.system(size: 13)).foregroundStyle(Theme.ink2)
            }
            if let t = model.traceError {
                Text(String(format: "Traces: median %.0f pt, 95th percentile %.0f pt from the marker", t.median, t.p95))
                    .font(.system(size: 15).monospacedDigit()).foregroundStyle(Theme.ink)
            }
            if !r.unstable.isEmpty {
                Text("\(r.unstable.count) target(s) disagree between visits: posture or mapping unstable")
                    .font(.system(size: 13)).foregroundStyle(Theme.bad)
            }
            if let saved = model.savedAs { Text("Saved session \(saved) and made it the active profile")
                .font(.system(size: 13)).foregroundStyle(Theme.good) }
            if let problem = model.saveProblem { Text(problem).font(.system(size: 13)).foregroundStyle(Theme.bad) }
        }
        .multilineTextAlignment(.center)
    }
}
