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
                    Text("Version \(note.version)")  // the release's own version, not the app's current one.font(.caption.monospacedDigit()).foregroundStyle(Theme.ink3)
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
