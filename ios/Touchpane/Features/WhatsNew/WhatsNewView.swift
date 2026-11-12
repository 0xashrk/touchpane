import TouchpaneLogic
import SwiftUI

extension ReleaseNote {
    /// Bundled notes (Resources/whats-new.json), newest first; validated by ReleaseNotesTests.
    static let all: [ReleaseNote] = {
        guard let url = Bundle.main.url(forResource: "whats-new", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [] }
        return (try? ReleaseNote.decode(data)) ?? []
    }()
    static var appVersion: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?" }
    /// Shown once automatically per version.
    static let seenKey = "whatsNewSeenVersion"
    static var isUnseenUpdate: Bool { UserDefaults.standard.string(forKey: seenKey) != appVersion }
    static func markSeen() { UserDefaults.standard.set(appVersion, forKey: seenKey) }

    var fullDate: String { day?.formatted(.dateTime.day().month(.wide).year()) ?? date }
    /// "Today", "Yesterday", "26 October".
    var dayLabel: String {
        guard let day else { return date }
        let cal = Calendar.current
        if cal.isDateInToday(day) { return "Today" }
        if cal.isDateInYesterday(day) { return "Yesterday" }
        return day.formatted(.dateTime.day().month(.wide))
    }
}

/// What's new: the newest release as a hero card, earlier ones as cards grouped by day, each opening its full notes.
/// Opens by itself once per version (see HomeView). Adapt the look to DESIGN.md; keep the structure.
struct WhatsNewView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    private let notes = ReleaseNote.all

    /// Two columns normally, one at accessibility text sizes so titles never clip.
    private var columns: [GridItem] {
        typeSize.isAccessibilitySize ? [GridItem(.flexible())] : [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    Text("What's new").font(.screenTitle).foregroundStyle(Theme.ink)
                    if let latest = notes.first {
                        NavigationLink(value: latest) { HeroCard(note: latest) }.buttonStyle(PressStyle())
                    }
                    ForEach(groups, id: \.label) { group in
                        VStack(alignment: .leading, spacing: 12) {
                            Eyebrow(group.label)
                            LazyVGrid(columns: columns, spacing: 12) {
                                ForEach(group.notes) { note in
                                    NavigationLink(value: note) { CompactCard(note: note) }.buttonStyle(PressStyle())
                                }
                            }
                        }
                    }
                }
                .padding(Theme.margin)
            }
            .background(Theme.bg.ignoresSafeArea())
            .navigationDestination(for: ReleaseNote.self) { ReleaseDetail(note: $0) }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                        .foregroundStyle(Theme.ink2).accessibilityLabel("Close").accessibilityIdentifier("whatsNewClose")
                }
            }
        }
        #if os(macOS)
        // A Mac sheet blocks its window until closed: always give it a visible Close that Escape also triggers.
        .safeAreaInset(edge: .bottom) {
            HStack {
                Spacer()
                Button("Close") { dismiss() }.keyboardShortcut(.cancelAction).accessibilityIdentifier("whatsNewCloseMac")
            }
            .padding(12)
        }
        #endif
        .onAppear { ReleaseNote.markSeen() }
    }

    /// Earlier releases by day; a day shared with the newest reads "Earlier today".
    private var groups: [(label: String, notes: [ReleaseNote])] {
        var out: [(label: String, notes: [ReleaseNote])] = []
        for note in notes.dropFirst() {
            let label = note.date == notes.first?.date ? "Earlier \(note.dayLabel.lowercased())" : note.dayLabel
            if out.last?.label == label { out[out.count - 1].notes.append(note) } else { out.append((label, [note])) }
        }
        return out
    }
}

private struct HeroCard: View {
    let note: ReleaseNote
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ReleaseVisualView(note: note).frame(height: 120)
            Text(note.title).font(.title2.weight(.semibold)).foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text(note.summary).font(.callout).foregroundStyle(Theme.ink2)
            ForEach(note.highlights, id: \.text) { h in
                Label { Text(h.text).foregroundStyle(Theme.ink) } icon: {
                    Image(systemName: h.symbol).foregroundStyle(Theme.accent).frame(width: 26)
                }
                .font(.callout)
            }
            HStack {
                Text("\(note.version) · \(note.fullDate)").font(.caption.monospacedDigit()).foregroundStyle(Theme.ink3)
                Spacer()
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Theme.ink3)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens the full release notes")
    }
}

private struct CompactCard: View {
    let note: ReleaseNote
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ReleaseVisualView(note: note, hero: false).frame(height: 44)
            Text(note.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            Text(note.version).font(.caption.monospacedDigit()).foregroundStyle(Theme.ink3)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 110, alignment: .topLeading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

private struct ReleaseDetail: View {
    let note: ReleaseNote
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Eyebrow("\(note.version) · \(note.fullDate)")
                Text(note.title).font(.title.weight(.semibold)).foregroundStyle(Theme.ink)
                Text(note.summary).foregroundStyle(Theme.ink2)
                ForEach(note.changes, id: \.self) { change in
                    Label { Text(change).foregroundStyle(Theme.ink) } icon: { Image(systemName: "circle.fill").font(.system(size: 5)) }
                        .foregroundStyle(Theme.ink3)
                }
            }
            .padding(Theme.margin)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Theme.bg.ignoresSafeArea())
    }
}
