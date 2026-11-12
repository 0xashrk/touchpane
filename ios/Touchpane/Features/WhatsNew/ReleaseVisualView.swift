import TouchpaneLogic
import SwiftUI

/// The illustration on a release card, drawn natively from the app's tokens. Replace these starters with drawings of
/// the app's own components and real data as features arrive (Ace draws its orb, missions, lifts and readiness ring).
struct ReleaseVisualView: View {
    let note: ReleaseNote
    var hero = true

    var body: some View {
        Group {
            switch note.visual {
            case .firstBuild:
                VStack(spacing: 4) {
                    Text("Touchpane").font(hero ? .largeTitle.weight(.bold) : .title3.weight(.bold)).foregroundStyle(Theme.ink)
                    // The release's own version, not the app's current one.
                    Text("Version \(note.version)").font(.caption.monospacedDigit()).foregroundStyle(Theme.ink3)
                }
            case .pointer:
                // DESIGN.md's calibration target (44 pt ring, 6 pt dot in accent) with the system pointer on it.
                let scale: CGFloat = hero ? 1.6 : 0.9
                ZStack {
                    Circle().stroke(Theme.accent, lineWidth: 3).frame(width: 44 * scale, height: 44 * scale)
                    Circle().fill(Theme.accent).frame(width: 6 * scale, height: 6 * scale)
                    Image(systemName: "cursorarrow").font(.system(size: 26 * scale, weight: .regular))
                        .foregroundStyle(Theme.ink).offset(x: 12 * scale, y: 14 * scale)
                }
            case .fix:
                Image(systemName: "checkmark.seal").font(.system(size: hero ? 56 : 28, weight: .regular))
                    .foregroundStyle(Theme.accent)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)  // decorative: the card's title and summary say what it's about
    }
}
