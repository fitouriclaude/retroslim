import AppKit
import Foundation
import UniformTypeIdentifiers

/// Export, import and factory reset of all settings – with an automatic backup of the exact current state first.
/// A backup is one .zip: everything in Application Support/RetroSlim (configuration, favorites, play time, saved articles,
/// own covers …) plus all app preferences (theme, page layout, controller …). BIOS files and caches are not included.
@MainActor
enum SettingsBackup {
    struct Info: Identifiable {
        let url: URL
        let date: Date
        let size: Int64
        var id: URL { url }
        /// "before reset", "before import" …
        var reason: String {
            let name = url.deletingPathExtension().lastPathComponent
            return name.components(separatedBy: " - ").dropFirst().joined(separator: " - ")
        }
    }

    /// Next to the app's data (not inside it, so a reset never touches the backups)
    static var folder: URL { AppPaths.support.deletingLastPathComponent().appendingPathComponent("RetroSlim Backups", isDirectory: true) }
    static let keep = 10
    /// Blocks saving the configuration while a reset/restore is in progress
    static var isBusy = false

    /// Personal data – kept on a factory reset unless the user asks otherwise
    static let personalItems = ["userdata.json", "saved-news.json", "manual-covers", "cheats-enabled.json"]
    /// Never part of a backup: BIOS dumps (default BIOS folder lives here), generated launch files, temporary cheat files
    static let skippedItems: Set<String> = ["BIOS", "bios", "generated", "cheats-active", "Emulators", "Previous"]   // kept app copies: big, never part of a backup

    private static var bundleId: String { Bundle.main.bundleIdentifier ?? "local.retrolauncher.app" }

    // MARK: Backups

    static func list() -> [Info] {
        let fm = FileManager.default
        let items = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey],
                                                 options: [.skipsHiddenFiles])) ?? []
        return items.filter { $0.pathExtension.lowercased() == "zip" }.map { url in
            let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
            return Info(url: url, date: values?.contentModificationDate ?? .distantPast, size: Int64(values?.fileSize ?? 0))
        }.sorted { $0.date > $1.date }
    }

    /// Automatic backup into the backup folder (keeps the last 10).
    @discardableResult
    static func autoBackup(reason: String) async throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let url = folder.appendingPathComponent("RetroSlim \(formatter.string(from: Date())) - \(reason).zip")
        try await makeArchive(at: url, reason: reason)
        for old in list().dropFirst(keep) { try? FileManager.default.removeItem(at: old.url) }
        return url
    }

    /// Writes the exact current state as a .zip (the copying and zipping run off the main thread).
    static func makeArchive(at destination: URL, reason: String) async throws {
        UserDefaults.standard.synchronize()
        let defaults = UserDefaults.standard.persistentDomain(forName: bundleId) ?? [:]
        let plist = try PropertyListSerialization.data(fromPropertyList: defaults, format: .xml, options: 0)
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let support = AppPaths.support
        let skipped = skippedItems
        try await Task.detached(priority: .userInitiated) {
            try writeArchive(to: destination, reason: reason, support: support, skipped: skipped, plist: plist, version: version)
        }.value
    }

    nonisolated private static func writeArchive(to destination: URL, reason: String, support: URL, skipped: Set<String>,
                                                 plist: Data, version: String) throws {
        let fm = FileManager.default
        let work = fm.temporaryDirectory.appendingPathComponent("retroslim-backup-\(UUID().uuidString)", isDirectory: true)
        let staging = work.appendingPathComponent("RetroSlim Settings", isDirectory: true)
        defer { try? fm.removeItem(at: work) }
        let data = staging.appendingPathComponent("Application Support", isDirectory: true)
        try fm.createDirectory(at: data, withIntermediateDirectories: true)

        for item in (try? fm.contentsOfDirectory(at: support, includingPropertiesForKeys: nil)) ?? []
        where !skipped.contains(item.lastPathComponent) && item.lastPathComponent != ".DS_Store" {
            try fm.copyItem(at: item, to: data.appendingPathComponent(item.lastPathComponent))
        }
        try plist.write(to: staging.appendingPathComponent("preferences.plist"))
        let manifest: [String: String] = ["app": "RetroSlim", "version": version, "reason": reason,
                                          "created": ISO8601DateFormatter().string(from: Date())]
        try JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted, .sortedKeys])
            .write(to: staging.appendingPathComponent("manifest.json"))

        try? fm.removeItem(at: destination)
        let output = try EmulatorInstaller.run("/usr/bin/ditto", ["-c", "-k", "--sequesterRsrc", "--keepParent", staging.path, destination.path],
                                               timeout: 120)
        guard fm.fileExists(atPath: destination.path) else { throw SimpleError("Backup could not be written. \(output)") }
    }

    // MARK: Export / import

    /// Save panel → archive. Returns the written file.
    static func exportAll() async throws -> URL? {
        let panel = NSSavePanel()
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        panel.nameFieldStringValue = "RetroSlim Settings \(formatter.string(from: Date())).zip"
        panel.allowedContentTypes = [.zip]
        panel.directoryURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
        panel.message = "All settings, favorites, play time, saved articles and own covers in one file"
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        try await makeArchive(at: url, reason: "export")
        return url
    }

    static func chooseArchive() -> URL? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.zip]
        panel.allowsMultipleSelection = false
        panel.directoryURL = folder
        panel.message = "Choose a RetroSlim settings file"
        return panel.runModal() == .OK ? panel.url : nil
    }

    /// Restores an archive: backs up the current state first, then replaces settings and data and restarts.
    static func restore(from archive: URL) async throws {
        let work = FileManager.default.temporaryDirectory.appendingPathComponent("retroslim-restore-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: work) }
        let root: URL? = try await Task.detached(priority: .userInitiated) {
            try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
            _ = try EmulatorInstaller.run("/usr/bin/ditto", ["-x", "-k", archive.path, work.path], timeout: 120)
            return findRoot(in: work)
        }.value
        guard let root else { throw SimpleError("This file is not a RetroSlim settings backup.") }

        try await autoBackup(reason: "before import")
        isBusy = true
        BackgroundWriter.flush()   // nothing pending may land on top of the restored files
        let support = AppPaths.support
        try await Task.detached(priority: .userInitiated) {
            let fm = FileManager.default
            let data = root.appendingPathComponent("Application Support", isDirectory: true)
            for item in (try? fm.contentsOfDirectory(at: data, includingPropertiesForKeys: nil)) ?? [] {
                let target = support.appendingPathComponent(item.lastPathComponent)
                try? fm.removeItem(at: target)
                try fm.copyItem(at: item, to: target)
            }
        }.value
        if let plist = try? Data(contentsOf: root.appendingPathComponent("preferences.plist")),
           let domain = try PropertyListSerialization.propertyList(from: plist, format: nil) as? [String: Any] {
            UserDefaults.standard.setPersistentDomain(domain, forName: bundleId)
            UserDefaults.standard.synchronize()
        }
        relaunch()
    }

    nonisolated private static func findRoot(in dir: URL) -> URL? {
        let fm = FileManager.default
        if fm.fileExists(atPath: dir.appendingPathComponent("manifest.json").path) { return dir }
        for item in (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? [] {
            if fm.fileExists(atPath: item.appendingPathComponent("manifest.json").path) { return item }
        }
        return nil
    }

    // MARK: Factory reset

    /// Back to the state of a fresh install. Games, BIOS files, emulators and caches stay untouched.
    static func factoryReset(includePersonal: Bool) async throws {
        try await autoBackup(reason: "before reset")
        isBusy = true
        BackgroundWriter.flush()   // nothing pending may bring removed files back
        let fm = FileManager.default
        let support = AppPaths.support
        // game-settings.json: per-game choices – lived in the preferences before, which a reset always cleared
        var remove = ["config.json", "generated", GameSettingsStore.fileName]
        if includePersonal { remove += personalItems }
        for name in remove { try? fm.removeItem(at: support.appendingPathComponent(name)) }
        UserDefaults.standard.removePersistentDomain(forName: bundleId)
        UserDefaults.standard.synchronize()
        relaunch()
    }

    /// Quits and opens the app again (after a short pause so the old process is gone).
    static func relaunch() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "sleep 1.2; /usr/bin/open \"$0\"", Bundle.main.bundlePath]
        try? p.run()
        NSApp.terminate(nil)
    }
}
