import AppKit
import SwiftUI

/// Settings → Backup: export/import everything, automatic backups, factory reset.
struct BackupSettings: View {
    @State private var backups: [SettingsBackup.Info] = []
    @State private var message: String?
    @State private var working = false
    @State private var confirmReset = false
    @State private var resetPersonal = false
    @State private var pendingRestore: URL?

    private static let dateFormat: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        return f
    }()

    var body: some View {
        Form {
            Section {
                HStack {
                    Button("Export all settings …") { export() }
                    Button("Import settings …") { if let url = SettingsBackup.chooseArchive() { pendingRestore = url } }
                    Spacer()
                    if working { ProgressView().controlSize(.small) }
                }
                if let message { Text(message).font(.callout).foregroundStyle(.secondary).textSelection(.enabled) }
            } header: {
                Text("Export & import")
            } footer: {
                Text("One file with everything: settings, themes, page layout, controller, emulator choices, favorites, play time, saved articles and your own covers. Games, BIOS files and caches are not included. Importing backs up the current state first and restarts RetroSlim.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                if backups.isEmpty {
                    Text("No automatic backups yet.").foregroundStyle(.secondary)
                }
                ForEach(backups) { backup in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(Self.dateFormat.string(from: backup.date))
                            Text("\(backup.reason.isEmpty ? "backup" : backup.reason) · \(ByteCountFormatter.string(fromByteCount: backup.size, countStyle: .file))")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Restore …") { pendingRestore = backup.url }
                    }
                }
                HStack {
                    Button("Back up now") { run("Backup saved.") { try await SettingsBackup.autoBackup(reason: "manual") } }
                    Button("Show in Finder") {
                        try? FileManager.default.createDirectory(at: SettingsBackup.folder, withIntermediateDirectories: true)
                        NSWorkspace.shared.open(SettingsBackup.folder)
                    }
                }
            } header: {
                Text("Automatic backups")
            } footer: {
                Text("Made automatically before every factory reset and every import – the exact state at that moment. The last \(SettingsBackup.keep) are kept.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                Toggle("Also remove favorites, play time, saved articles and own covers", isOn: $resetPersonal)
                HStack {
                    Spacer()
                    Button("Reset to factory settings …", role: .destructive) { confirmReset = true }
                }
            } header: {
                Text("Factory settings")
            } footer: {
                Text("RetroSlim starts like a fresh install and sets itself up again automatically. Your games, BIOS files and emulators stay untouched. A backup of the exact current state is made first, so you can go back anytime.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .task { backups = SettingsBackup.list() }
        .confirmationDialog("Reset RetroSlim to factory settings?", isPresented: $confirmReset) {
            Button("Back up and reset", role: .destructive) {
                run(nil) { try await SettingsBackup.factoryReset(includePersonal: resetPersonal) }
            }
        } message: {
            Text(resetPersonal
                 ? "All settings, favorites, play time, saved articles and own covers are reset. A backup is made first. RetroSlim restarts."
                 : "All settings are reset; favorites, play time, saved articles and own covers stay. A backup is made first. RetroSlim restarts.")
        }
        .confirmationDialog("Restore these settings?", isPresented: Binding(get: { pendingRestore != nil },
                                                                           set: { if !$0 { pendingRestore = nil } })) {
            Button("Back up current state and restore") {
                guard let url = pendingRestore else { return }
                run(nil) { try await SettingsBackup.restore(from: url) }
            }
        } message: {
            Text("The current state is backed up first. RetroSlim then restarts with the restored settings.")
        }
    }

    private func export() {
        run(nil) {
            if let url = try await SettingsBackup.exportAll() {
                message = "Exported to " + url.path.abbreviatingTilde
                NSWorkspace.shared.activateFileViewerSelecting([url])
            }
        }
    }

    /// Runs the work without blocking the window (copying and zipping happen in the background).
    private func run(_ success: String?, _ work: @escaping @MainActor () async throws -> Void) {
        guard !working else { return }
        working = true
        message = nil
        Task { @MainActor in
            defer { working = false; backups = SettingsBackup.list() }
            do {
                try await work()
                if let success { message = success }
            } catch {
                message = "Didn’t work: " + error.localizedDescription
            }
        }
    }
}
