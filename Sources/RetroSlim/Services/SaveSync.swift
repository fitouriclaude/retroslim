import Foundation

/// Keeps RetroArch save data and save states in iCloud Drive (folder “RetroSlim/Saves”), so they follow you to other Macs.
/// Before a game starts, newer cloud files are copied in; after it ends, newer local files are copied out.
enum SaveSync {
    static let enabledKey = "iCloudSaveSync"

    static var enabled: Bool { UserDefaults.standard.bool(forKey: enabledKey) }

    static var iCloudDrive: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
    }

    static var available: Bool { FileManager.default.fileExists(atPath: iCloudDrive.path) }

    static func folder(for system: SystemConfig) -> URL {
        iCloudDrive.appendingPathComponent("RetroSlim/Saves/\(system.id)", isDirectory: true)
    }

    static func supports(_ emulator: EmulatorConfig?) -> Bool { emulator?.control == "retroarch" }

    private static func modified(_ url: URL) -> Date {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
    }

    private static func copy(_ source: URL, to target: URL) {
        let fm = FileManager.default
        try? fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: target.path) { try? fm.removeItem(at: target) }
        do {
            try fm.copyItem(at: source, to: target)
            try? fm.setAttributes([.modificationDate: modified(source)], ofItemAtPath: target.path)
        } catch {}
    }

    /// Local → iCloud (only files that are newer locally).
    static func push(game: Game, system: SystemConfig, emulator: EmulatorConfig) {
        guard enabled, available, supports(emulator) else { return }
        let cloud = folder(for: system)
        for file in SaveStateService.find(for: game, system: system, emulator: emulator) {
            let target = cloud.appendingPathComponent(file.url.lastPathComponent)
            if modified(file.url) > modified(target).addingTimeInterval(1) { copy(file.url, to: target) }
        }
    }

    /// iCloud → local (only files that are newer in iCloud).
    static func pull(game: Game, system: SystemConfig, emulator: EmulatorConfig) {
        guard enabled, available, supports(emulator) else { return }
        let fm = FileManager.default
        let cloud = folder(for: system)
        let stem = game.url.deletingPathExtension().lastPathComponent
        guard let files = try? fm.contentsOfDirectory(at: cloud, includingPropertiesForKeys: [.contentModificationDateKey]) else { return }
        for file in files where file.lastPathComponent.hasPrefix(stem + ".") {
            guard let suffix = SaveStateService.suffix(of: file.lastPathComponent) else { continue }
            let isState = suffix.hasPrefix("state")
            let local = SaveStateService.targetFolder(for: game, system: system, emulator: emulator, states: isState)
                .appendingPathComponent(file.lastPathComponent)
            if modified(file) > modified(local).addingTimeInterval(1) { copy(file, to: local) }
        }
    }
}
