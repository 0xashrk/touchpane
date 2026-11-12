import SwiftUI
import TouchpaneLogic

/// The full-screen Test stage: one target, no pointer of any kind, then the result.
struct TestCanvas: View {
    let model: TestModel
    @Environment(LinkModel.self) private var link

    var body: some View {
        GeometryReader { geo in
            TimelineView(.periodic(from: .now, by: 0.25)) { _ in
                ZStack(alignment: .topLeading) {
                    Theme.bg
                    if let target = model.currentTarget {
                        let p = CGPoint(x: target.u * geo.size.width, y: target.v * geo.size.height)
                        TargetRing(feedback: model.feedback, judging: model.judging).position(p)
                        VStack(spacing: 6) {
                            if let f = model.feedback, !model.paused {
                                Text(f.text).font(.system(size: 17, weight: .semibold)).foregroundStyle(f.good ? Theme.good : Theme.bad)
                            }
                            Text(model.instruction).font(.system(size: 15)).foregroundStyle(Theme.ink2)
                        }
                        .multilineTextAlignment(.center).frame(width: 420)
                        .position(x: min(max(p.x, 230), geo.size.width - 230), y: p.y > geo.size.height * 0.75 ? p.y - 70 : p.y + 70)
                    } else {
                        result.frame(width: geo.size.width, height: geo.size.height)
                    }
                    StreamBadge(stale: link.isStale, rate: link.rate, synced: link.clock.offset != nil).padding(16)
                }
            }
        }
        .ignoresSafeArea()
    }

    private var result: some View {
        VStack(spacing: 12) {
            Text("Test result").font(.system(size: 28, weight: .semibold)).foregroundStyle(Theme.ink)
            if let r = model.report {
                Text(String(format: "%.0f%% of touches within %.0f points (goal %.0f%%)", r.within * 100,
                            HeldOutTest.goodWithin, HeldOutTest.goal * 100))
                    .font(.system(size: 17, weight: .semibold)).foregroundStyle(r.meetsGoal ? Theme.good : Theme.bad)
                Text(String(format: "Median %.0f pt (%.1f%% of the diagonal), 95th percentile %.0f pt (%.1f%%)",
                            r.median, r.medianShare * 100, r.p95, r.p95Share * 100))
                    .font(.system(size: 15).monospacedDigit()).foregroundStyle(Theme.ink)
                Text("\(r.count) touches on 20 targets calibration never used; \(model.rejected) asked again for movement.")
                    .font(.system(size: 13)).foregroundStyle(Theme.ink2)
            }
            if let problem = model.saveProblem { Text(problem).foregroundStyle(Theme.bad) }
            Text(model.instruction).font(.system(size: 13)).foregroundStyle(Theme.ink3)
        }
    }
}
