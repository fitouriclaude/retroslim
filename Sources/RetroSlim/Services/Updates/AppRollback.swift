import AppKit
import Foundation

/// RetroSlim keeps the version an update replaces – Settings → Updates “Back to 6.21.0”. Sparkle itself can't go
/// back, so the copy is taken right before Sparkle swaps the app, and going back swaps the two folders while
/// RetroSlim is closed (a small shell step waits for the process to end, swaps, opens the app again).
/// After going back, that newer version is held: it's never installed by itself again, only by hand.
enum AppRollback {
    struct Kept: Codable, Equatable {
        var version: String
        var date: Date
    }

    static let heldBackKey = "updates.heldBack"

    nonisolated static var folder: URL { AppPaths.support.appendingPathComponent("Previous", isDirectory: true) }

    nonisolated static func appURL(in folder: URL) -> URL { folder.appendingPathComponent("RetroSlim.app", isDirectory: true) }
    nonisolated private static func infoURL(in folder: URL) -> URL { folder.appendingPathComponent("previous.json") }

    nonisolated static func kept(in folder: URL = folder) -> Kept? {
        guard FileManager.default.fileExists(atPath: appURL(in: folder).path),
              let data = try? Data(contentsOf: infoURL(in: folder)) else { return nil }
        return try? JSONDecoder().decode(Kept.self, from: data)
    }

    /// Copies the running app (APFS clones it, so it's quick and small on disk). Nothing happens when this version
    /// is kept already.
    nonisolated static func keep(_ app: URL = Bundle.main.bundleURL, version: String, in folder: URL = folder) {
        if kept(in: folder)?.version == version { return }
        let fm = FileManager.default
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let target = appURL(in: folder)
        try? fm.removeItem(at: target)
        guard (try? fm.copyItem(at: app, to: target)) != nil else { return }
        write(Kept(version: version, date: Date()), in: folder)
    }

    nonisolated private static func write(_ kept: Kept, in folder: URL) {
        try? JSONEncoder().encode(kept).write(to: infoURL(in: folder), options: .atomic)
    }

    /// The version “Back to …” would bring – only an older one than the running app.
    nonisolated static func available(current: String, in folder: URL = folder) -> Kept? {
        guard let kept = kept(in: folder), EmulatorVersion.isNewer(current, than: kept.version) == true else { return nil }
        return kept
    }

    /// Held after going back: a background check leaves this version (and older ones) alone.
    nonisolated static func holds(_ version: String, held: String?) -> Bool {
        guard let held else { return false }
        return EmulatorVersion.isNewer(version, than: held) != true
    }

    /// Swaps in the kept version and restarts. The running version becomes the kept one, so it's one click forward again.
    @MainActor static func goBack(current: String) throws {
        guard available(current: current) != nil else { throw SimpleError("There’s no earlier RetroSlim to go back to.") }
        let live = Bundle.main.bundleURL
        guard FileManager.default.isWritableFile(atPath: live.deletingLastPathComponent().path) else {
            throw SimpleError("RetroSlim can’t write to \(live.deletingLastPathComponent().path). Move it to Applications and try again.")
        }
        let script = """
        while kill -0 "$1" 2>/dev/null; do sleep 0.2; done
        rm -rf "$4"
        if mv "$2" "$4"; then
          if mv "$3" "$2"; then mv "$4" "$3"; else mv "$4" "$2"; fi
        fi
        /usr/bin/xattr -dr com.apple.quarantine "$2" 2>/dev/null
        /usr/bin/open "$2"
        """
        let park = folder.appendingPathComponent("incoming.app", isDirectory: true)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", script, "sh", "\(ProcessInfo.processInfo.processIdentifier)", live.path, appURL(in: folder).path, park.path]
        try p.run()
        write(Kept(version: current, date: Date()), in: folder)
        UserDefaults.standard.set(current, forKey: heldBackKey)
        BackgroundWriter.flush()
        NSApp.terminate(nil)
    }
}
