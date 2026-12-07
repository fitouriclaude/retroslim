import Foundation

/// Version numbers of emulators, as apps and release pages write them (Settings → Updates).
/// “v1.22.2” → 1.22.2 · “0.83.1-8888e” → 0.83.1 · “2609b” → 2609 · “1_19_3” → 1.19.3
enum EmulatorVersion {
    /// The first run of numbers, nil if there is none.
    nonisolated static func numbers(_ text: String) -> [Int]? {
        let cleaned = text.replacingOccurrences(of: "_", with: ".")
        guard let range = cleaned.range(of: #"\d+(\.\d+)*"#, options: .regularExpression) else { return nil }
        let parts = cleaned[range].split(separator: ".").compactMap { Int($0) }
        return parts.isEmpty ? nil : parts
    }

    /// “1.22.2” – for display; the raw text if it has no number.
    nonisolated static func display(_ text: String) -> String {
        numbers(text).map { $0.map(String.init).joined(separator: ".") } ?? text
    }

    /// true = `latest` is newer, false = not newer, nil = the two can't be compared (different schemes,
    /// e.g. a build number against a version, or no number at all) – then nothing is offered as “newer”.
    nonisolated static func isNewer(_ latest: String, than installed: String) -> Bool? {
        guard let a = numbers(latest), let b = numbers(installed),
              String(a[0]).count == String(b[0]).count else { return nil }
        for index in 0..<max(a.count, b.count) {
            let x = index < a.count ? a[index] : 0
            let y = index < b.count ? b[index] : 0
            if x != y { return x > y }
        }
        return false
    }

    /// Version inside a download link: the pattern's first group, else the first number in the link's path.
    nonisolated static func fromLink(_ url: URL, pattern: String?) -> String? {
        if let pattern, let found = EmulatorInstaller.matches(pattern, in: url.absoluteString, group: 1).first {
            return display(found)
        }
        return numbers(url.path).map { $0.map(String.init).joined(separator: ".") }
    }
}

/// The newest release of an emulator: where to get it and which version it is (nil = rolling build without one).
struct EmulatorRelease: Equatable, Sendable {
    var url: URL
    var version: String?
}

/// Rollback: before an update replaces an emulator, the old app is kept – one version back, per emulator, in
/// Application Support/RetroSlim/Emulators/Previous/<key>/. An app outside ~/Applications (e.g. installed by
/// the user in /Applications) stays where it is; only its path is remembered. “Previous version” swaps the two,
/// so a second click goes forward again.
enum EmulatorRollback {
    struct Kept: Codable, Equatable {
        /// Where the kept app is now
        var path: String
        var version: String?
        /// true: RetroSlim moved it into its own folder (and may move it back); false: it stays where the user put it
        var owned: Bool
        var date: Date
    }

    nonisolated static var root: URL { AppPaths.support.appendingPathComponent("Emulators/Previous", isDirectory: true) }

    nonisolated static func folder(_ key: String, root: URL = root) -> URL { root.appendingPathComponent(key, isDirectory: true) }

    nonisolated static func record(_ key: String, root: URL = root) -> Kept? {
        guard let data = try? Data(contentsOf: folder(key, root: root).appendingPathComponent("previous.json")),
              let kept = try? decoder.decode(Kept.self, from: data),
              FileManager.default.fileExists(atPath: kept.path.expandingTilde) else { return nil }
        return kept
    }

    /// Apps RetroSlim installs live in ~/Applications – those may be moved; everything else only gets remembered.
    nonisolated static func isOwned(_ path: String, applications: URL = AppPaths.userApplications) -> Bool {
        let full = URL(fileURLWithPath: path.expandingTilde).standardizedFileURL.path
        return full.hasPrefix(applications.standardizedFileURL.path + "/")
    }

    /// Keeps the current app before an update overwrites it. Returns the kept record (nil: nothing to keep).
    @discardableResult
    nonisolated static func keep(_ key: String, currentApp: String, root: URL = root,
                                 applications: URL = AppPaths.userApplications) throws -> Kept? {
        let fm = FileManager.default
        let current = URL(fileURLWithPath: currentApp.expandingTilde)
        guard fm.fileExists(atPath: current.path) else { return nil }
        let dir = folder(key, root: root)
        let version = EmulatorHistory.version(ofApp: current.path)
        // Make room: an older kept copy of ours goes (only one step back is kept)
        if let old = record(key, root: root), old.owned { try? fm.removeItem(atPath: old.path.expandingTilde) }
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let kept: Kept
        if isOwned(current.path, applications: applications) {
            let target = dir.appendingPathComponent(current.lastPathComponent)
            if fm.fileExists(atPath: target.path) { try fm.removeItem(at: target) }
            try fm.moveItem(at: current, to: target)
            kept = Kept(path: target.path, version: version, owned: true, date: Date())
        } else {
            kept = Kept(path: current.path, version: version, owned: false, date: Date())
        }
        try save(kept, key: key, root: root)
        return kept
    }

    /// Swaps the current app with the kept one. Returns the path of the app that is active now.
    nonisolated static func swap(_ key: String, currentApp: String, root: URL = root,
                                 applications: URL = AppPaths.userApplications) throws -> String {
        let fm = FileManager.default
        guard let previous = record(key, root: root) else { throw SimpleError("There’s no earlier version to go back to.") }
        let dir = folder(key, root: root)
        let current = URL(fileURLWithPath: currentApp.expandingTilde)
        let currentExists = fm.fileExists(atPath: current.path)
        let currentVersion = currentExists ? EmulatorHistory.version(ofApp: current.path) : nil

        // 1. Park the current app (only ours moves)
        var parked: URL?
        if currentExists && isOwned(current.path, applications: applications) {
            let staging = dir.appendingPathComponent("incoming", isDirectory: true)
            try? fm.removeItem(at: staging)
            try fm.createDirectory(at: staging, withIntermediateDirectories: true)
            let target = staging.appendingPathComponent(current.lastPathComponent)
            try fm.moveItem(at: current, to: target)
            parked = target
        }
        // 2. Bring the kept app back
        let restored: URL
        do {
            if previous.owned {
                let source = URL(fileURLWithPath: previous.path.expandingTilde)
                try fm.createDirectory(at: applications, withIntermediateDirectories: true)
                let target = applications.appendingPathComponent(source.lastPathComponent)
                if fm.fileExists(atPath: target.path) { throw SimpleError("\(target.lastPathComponent) is in the way in ~/Applications.") }
                try fm.moveItem(at: source, to: target)
                restored = target
            } else {
                restored = URL(fileURLWithPath: previous.path.expandingTilde)
            }
        } catch {
            // Put the current app back where it was – nothing changed
            if let parked { try? fm.moveItem(at: parked, to: current) }
            throw error
        }
        // 3. The app that was current becomes the kept one (so the next click goes forward again)
        if let parked {
            let target = dir.appendingPathComponent(parked.lastPathComponent)
            if fm.fileExists(atPath: target.path) { try? fm.removeItem(at: target) }
            try fm.moveItem(at: parked, to: target)
            try save(Kept(path: target.path, version: currentVersion, owned: true, date: Date()), key: key, root: root)
        } else if currentExists {
            try save(Kept(path: current.path, version: currentVersion, owned: false, date: Date()), key: key, root: root)
        } else {
            try? fm.removeItem(at: dir.appendingPathComponent("previous.json"))
        }
        try? fm.removeItem(at: dir.appendingPathComponent("incoming", isDirectory: true))
        return restored.path
    }

    private nonisolated static func save(_ kept: Kept, key: String, root: URL) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        var stored = kept
        stored.path = kept.path.abbreviatingTilde
        try encoder.encode(stored).write(to: folder(key, root: root).appendingPathComponent("previous.json"), options: .atomic)
    }

    private nonisolated static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
