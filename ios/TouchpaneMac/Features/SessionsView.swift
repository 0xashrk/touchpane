import AppKit
import SwiftUI
import TouchpaneLogic

/// Saved calibration sessions: what each holds, export a copy, delete (spec section 4: "Provide export and delete").
struct SessionsView: View {
    @Environment(CalibrationWindow.self) private var calibration
    @State private var entries: [SessionStore.Entry] = []
    @State private var summaries: [String: String] = [:]
    @State private var pendingDelete: SessionStore.Entry?
    @State private var problem: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Sessions").font(.system(size: 28, weight: .semibold))
                Text("Stored on this Mac only, in \(Storage.sessions.folder.path).")
                    .font(.system(size: 13)).foregroundStyle(Theme.ink3).textSelection(.enabled)
                if let problem { Text(problem).font(.system(size: 13)).foregroundStyle(Theme.bad) }
                if entries.isEmpty {
                    Text("No sessions yet. Calibrate to record one.").font(.system(size: 15)).foregroundStyle(Theme.ink2)
                }
                ForEach(entries) { entry in row(entry) }
            }
            .padding(Theme.margin)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Theme.bg)
        .task { reload() }
        .onChange(of: calibration.isOpen) { _, open in if !open { reload() } }
        .confirmationDialog("Delete session \(pendingDelete?.id ?? "")?", isPresented: .init(
            get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } })) {
            Button("Delete", role: .destructive) { if let e = pendingDelete { delete(e) } }
        } message: {
            Text("Its motion and labels are removed from this Mac. The active profile stays.")
        }
    }

    private func row(_ entry: SessionStore.Entry) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(entry.id).font(.system(size: 15, weight: .semibold).monospacedDigit()).foregroundStyle(Theme.ink)
                Text(summaries[entry.id] ?? ByteCountFormatter.string(fromByteCount: Int64(entry.bytes), countStyle: .file))
                    .font(.system(size: 13).monospacedDigit()).foregroundStyle(Theme.ink2)
            }
            Spacer()
            Button("Export…") { export(entry) }.accessibilityIdentifier("export-\(entry.id)")
            Button("Delete…", role: .destructive) { pendingDelete = entry }.accessibilityIdentifier("delete-\(entry.id)")
        }
        .padding(12)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func reload() {
        entries = Storage.sessions.list()
        Task.detached(priority: .utility) {
            var s: [String: String] = [:]
            for e in Storage.sessions.list() {
                guard let r = try? Storage.sessions.load(e.id) else { continue }
                let accepted = r.points.filter(\.accepted).count, traced = r.traces.filter(\.accepted).count
                let size = ByteCountFormatter.string(fromByteCount: Int64(e.bytes), countStyle: .file)
                s[e.id] = "\(r.samples.count) samples, \(accepted)/\(r.points.count) touches and \(traced)/\(r.traces.count)"
                    + " traces accepted, \(size). \(r.notes)"
            }
            await MainActor.run { summaries = s }
        }
    }

    private func export(_ entry: SessionStore.Entry) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "touchpane-\(entry.id).json"
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
            try FileManager.default.copyItem(at: entry.url, to: url)
            problem = nil
        } catch {
            problem = "Couldn't export: \(error.localizedDescription)"
        }
    }

    private func delete(_ entry: SessionStore.Entry) {
        do {
            try Storage.sessions.delete(entry.id)
            problem = nil
        } catch {
            problem = "Couldn't delete: \(error.localizedDescription)"
        }
        pendingDelete = nil
        reload()
    }
}
