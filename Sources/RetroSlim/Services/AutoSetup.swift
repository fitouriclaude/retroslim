import Foundation

/// First launch without questions: finds game folders and BIOS files on this Mac by itself.
/// Only looks at a few likely places (fast, a couple of folder levels), never copies anything.
enum AutoSetup {
    /// Folder names that hint at a game collection
    static let hints = ["rom", "game", "spiel", "emul", "retro", "sammlung", "collection", "arcade", "konsole", "console"]

    /// Folders with games, most likely first. Desktop/Documents/Downloads only when nothing else was found
    /// (macOS asks once for those folders).
    static func suggestFolders(systems: [SystemConfig], ignoreFolders: [String]) -> [String] {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        let matcher = LibraryScanner.Matcher(systems: systems, ignoreFolders: ignoreFolders)
        var direct = ["ROMs", "roms", "Games", "Emulation/roms", "Emulation/ROMs", "ES-DE/ROMs", "RetroArch/roms", "RetroArch/downloads"]
            .map { home.appendingPathComponent($0, isDirectory: true) }
        direct += hinted(in: home)
        var found = pick(direct, matcher: matcher)
        if found.isEmpty {
            var protected: [URL] = []
            for name in ["Desktop", "Documents", "Downloads"] {
                let base = home.appendingPathComponent(name, isDirectory: true)
                protected += [base.appendingPathComponent("ROMs"), base.appendingPathComponent("Games")]
                protected += hinted(in: base)
                // one level deeper (e.g. Desktop/Retro-Emulator/ROMs)
                for folder in hinted(in: base) { protected += hinted(in: folder) }
            }
            found = pick(protected, matcher: matcher)
        }
        if let volumes = try? fm.contentsOfDirectory(at: URL(fileURLWithPath: "/Volumes"), includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
            found += pick(volumes.flatMap { hinted(in: $0) }, matcher: matcher)
        }
        return found.map { $0.path.abbreviatingTilde }
    }

    /// Subfolders whose names hint at games
    private static func hinted(in dir: URL) -> [URL] {
        let items = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey],
                                                                 options: [.skipsHiddenFiles, .skipsPackageDescendants])) ?? []
        return items.filter { url in
            guard (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { return false }
            let key = url.lastPathComponent.normalizedKey
            return !key.contains("bios") && hints.contains { key.contains($0) }
        }
    }

    /// Keeps folders with games; narrows a folder down to its only subfolder with games; drops nested duplicates.
    private static func pick(_ candidates: [URL], matcher: LibraryScanner.Matcher) -> [URL] {
        var result: [URL] = []
        for candidate in candidates {
            guard var url = narrowed(candidate, matcher: matcher) else { continue }
            url = url.standardizedFileURL
            if result.contains(where: { url.path == $0.path || url.path.hasPrefix($0.path + "/") }) { continue }
            result.removeAll { $0.path.hasPrefix(url.path + "/") }
            result.append(url)
        }
        return result
    }

    private static func narrowed(_ dir: URL, matcher: LibraryScanner.Matcher) -> URL? {
        guard hits(dir, matcher: matcher, depth: 0) > 0 else { return nil }
        // If all games sit in exactly one subfolder (e.g. Retro-Emulator/ROMs), take that one
        let subs = subfolders(dir, matcher: matcher)
        let withGames = subs.filter { hits($0, matcher: matcher, depth: 1) > 0 }
        if withGames.count == 1, matcher.system(forFolder: withGames[0].lastPathComponent) == nil,
           hits(dir, matcher: matcher, depth: 0, filesOnly: true) == 0 {
            return narrowed(withGames[0], matcher: matcher) ?? withGames[0]
        }
        return dir
    }

    private static func subfolders(_ dir: URL, matcher: LibraryScanner.Matcher) -> [URL] {
        let items = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey],
                                                                 options: [.skipsHiddenFiles])) ?? []
        return items.filter { url in
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
            return values?.isDirectory == true && values?.isPackage != true && !matcher.isIgnored(folder: url.lastPathComponent)
        }
    }

    /// Rough score: system folders and game files with a unique extension within two levels.
    private static func hits(_ dir: URL, matcher: LibraryScanner.Matcher, depth: Int, filesOnly: Bool = false) -> Int {
        let items = ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey],
                                                                  options: [.skipsHiddenFiles])) ?? []).prefix(400)
        var score = 0
        for url in items {
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
            if values?.isDirectory == true, values?.isPackage != true {
                if filesOnly || matcher.isIgnored(folder: url.lastPathComponent) { continue }
                if matcher.system(forFolder: url.lastPathComponent) != nil, hasContent(url) { score += 10 }
                else if depth < 2 { score += hits(url, matcher: matcher, depth: depth + 1) }
            } else if matcher.uniqueExtensions[url.pathExtension.lowercased()] != nil {
                score += 1
            }
            if score > 50 { break }
        }
        return score
    }

    private static func hasContent(_ url: URL) -> Bool {
        !((try? FileManager.default.contentsOfDirectory(atPath: url.path))?.filter { !$0.hasPrefix(".") }.isEmpty ?? true)
    }

    /// A folder with known BIOS files (RetroArch, OpenEmu, next to the games …) – nil if none was found.
    static func suggestBiosDir(libraryFolders: [String]) -> String? {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        var candidates = ["Library/Application Support/RetroArch/system", "Documents/RetroArch/system",
                          "Library/Application Support/OpenEmu/BIOS", "ES-DE/BIOS", "BIOS", "bios", "Emulation/bios",
                          "Desktop/BIOS", "Desktop/Retro-Emulator/BIOS"]
            .map { home.appendingPathComponent($0).path }
        for folder in libraryFolders {
            let url = URL(fileURLWithPath: folder.expandingTilde)
            for name in ["BIOS", "bios", "system"] {
                candidates.append(url.appendingPathComponent(name).path)
                candidates.append(url.deletingLastPathComponent().appendingPathComponent(name).path)
            }
        }
        let known = Set(BiosCheck.groups.flatMap { $0.options.map { $0.file.lowercased() } })
        var best: (path: String, count: Int)?
        for path in candidates where fm.fileExists(atPath: path) {
            let count = BiosCheck.index([path]).keys.filter { known.contains($0) }.count
            if count > (best?.count ?? 0) { best = (path, count) }
        }
        return best.map { $0.path.abbreviatingTilde }
    }

    /// Systems that are switched off but have games in the folders (e.g. 3DS, Wii U) – switched on during the first setup.
    static func disabledSystemsWithGames(folders: [String], systems: [SystemConfig], ignoreFolders: [String]) -> [String] {
        let off = Set(systems.filter { !$0.enabled }.map(\.id))
        guard !off.isEmpty else { return [] }
        let all = systems.map { system -> SystemConfig in var s = system; s.enabled = true; return s }
        let result = LibraryScanner.scan(folders: folders, systems: all, ignoreFolders: ignoreFolders)
        return result.games.filter { off.contains($0.key) && !$0.value.isEmpty }.map(\.key).sorted()
    }
}
