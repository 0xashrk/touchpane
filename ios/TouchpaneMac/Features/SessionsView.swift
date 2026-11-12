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
        Form {
            Section {
                if entries.isEmpty {
                    Text("No sessions yet. Each calibration saves one.").foregroundStyle(.secondary)
                }
                ForEach(entries) { entry in row(entry) }
            } header: {
                Text("Saved on this Mac")
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    if let problem { Text(problem).foregroundStyle(Theme.bad) }
                    HStack(spacing: 4) {
                        Text("Stored only on this Mac.")
                        Button("Show in Finder") { NSWorkspace.shared.open(Storage.sessions.folder) }.buttonStyle(.link)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Sessions")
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
        LabeledContent {
            HStack {
                Button("Export…") { export(entry) }
                Button("Delete…", role: .destructive) { pendingDelete = entry }
            }
        } label: {
            Text(entry.createdAt.formatted(date: .abbreviated, time: .shortened))
            Text(summaries[entry.id] ?? ByteCountFormatter.string(fromByteCount: Int64(entry.bytes), countStyle: .file))
        }
    }

    private func reload() {
        entries = Storage.sessions.list()
        Task.detached(priority: .utility) {
            var s: [String: String] = [:]
            for e in Storage.sessions.list() {
                guard let r = try? Storage.sessions.load(e.id) else { continue }
                let accepted = r.points.filter(\.accepted).count, traced = r.traces.filter(\.accepted).count
                let size = ByteCountFormatter.string(fromByteCount: Int64(e.bytes), countStyle: .file)
                s[e.id] = "\(accepted) of \(r.points.count) touches, \(traced) of \(r.traces.count) traces accepted · "
                    + "\(r.samples.count) samples · \(size)" + (r.notes.isEmpty ? "" : " · \(r.notes)")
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
