import TouchpaneLogic
import SwiftUI

/// The first screen. Opens What's new once per version, so every install shows its release note.
struct HomeView: View {
    @State private var showWhatsNew = ReleaseNote.isUnseenUpdate

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                Eyebrow("Version \(ReleaseNote.appVersion)")
                Text("Touchpane").font(.screenTitle).foregroundStyle(Theme.ink)
                Spacer()
                SecondaryButton(title: "What's new", id: "openWhatsNew") { showWhatsNew = true }
            }
            .padding(Theme.margin)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.bg.ignoresSafeArea())
        }
        .sheet(isPresented: $showWhatsNew) { WhatsNewView() }
    }
}
