import Foundation

/// Where the first setup looks – updatable data (catalog `setup-places`), not code.
struct SetupPlaces: Decodable, Sendable {
    /// Folder names that hint at a game collection
    var folderHints: [String]
    /// Below the home folder, looked at first
    var homeFolders: [String]
    /// Desktop/Documents/Downloads: only when nothing else was found (macOS asks once for each)
    var protectedRoots: [String]
    var protectedFolders: [String]
    /// On external drives (last fallback)
    var volumeFolders: [String]
    /// BIOS folders below the home folder
    var biosFolders: [String]
    /// BIOS folder names next to or inside a game folder
    var biosNextToGames: [String]

    static var current: SetupPlaces { CatalogStore.load("setup-places", as: SetupPlaces.self) ?? fallback }

    static let fallback = SetupPlaces(
        folderHints: ["rom", "game", "emul", "retro"], homeFolders: ["ROMs", "roms", "Games"],
        protectedRoots: ["Desktop", "Documents", "Downloads"], protectedFolders: ["ROMs", "Games"],
        volumeFolders: ["ROMs", "roms", "Games"], biosFolders: ["Library/Application Support/RetroArch/system", "BIOS"],
        biosNextToGames: ["BIOS", "bios", "system"])
}

/// First launch without questions: finds game folders and BIOS files on this Mac by itself.
/// Only looks at a few likely places (fast, a couple of folder levels), never copies anything.
/// Order: usual places in the home folder → Desktop/Documents/Downloads → external drives (each only if the one
/// before found nothing, so macOS asks for as few folders as possible).
enum AutoSetup {
    /// Folders with games, most likely first.
    static func suggestFolders(systems: [SystemConfig], ignoreFolders: [String], places: SetupPlaces = .current,
                               home: URL = FileManager.default.homeDirectoryForCurrentUser,
                               volumes: (() -> [URL])? = nil) -> [String] {
        let matcher = LibraryScanner.Matcher(systems: systems, ignoreFolders: ignoreFolders)
        let hints = places.folderHints
        var direct = places.homeFolders.map { home.appendingPathComponent($0, isDirectory: true) }
        direct += hinted(in: home, hints: hints)
        var found = pick(direct, matcher: matcher)
        if found.isEmpty {
            var protected: [URL] = []
            for name in places.protectedRoots {
                let base = home.appendingPathComponent(name, isDirectory: true)
                protected += places.protectedFolders.map { base.appendingPathComponent($0, isDirectory: true) }
                let named = hinted(in: base, hints: hints)
                protected += named
                // one level deeper (e.g. Desktop/Retro-Emulator/ROMs)
                for folder in named { protected += hinted(in: folder, hints: hints) }
            }
            found = pick(protected, matcher: matcher)
        }
        if found.isEmpty {
            let drives = (volumes ?? externalVolumes)()
            found = pick(drives.flatMap { candidates(onVolume: $0, places: places) }, matcher: matcher)
        }
        return found.map { $0.path.abbreviatingTilde }
    }

    /// Mounted local drives other than the system disk (USB, Thunderbolt, SD cards, disk images).
    static func externalVolumes() -> [URL] {
        let keys: Set<URLResourceKey> = [.volumeIsRootFileSystemKey, .volumeIsLocalKey, .volumeIsBrowsableKey]
        let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: Array(keys), options: [.skipHiddenVolumes]) ?? []
        return urls.filter { url in
            let values = try? url.resourceValues(forKeys: keys)
            return url.path.hasPrefix("/Volumes/") && values?.volumeIsRootFileSystem != true
                && values?.volumeIsLocal != false && values?.volumeIsBrowsable != false
        }
    }

    /// The drive itself when its name hints at games, its usual folders, and hinted folders two levels down.
    static func candidates(onVolume volume: URL, places: SetupPlaces) -> [URL] {
        let hints = places.folderHints
        var result: [URL] = []
        let name = volume.lastPathComponent.normalizedKey
        if hints.contains(where: { name.contains($0) }) { result.append(volume) }
        result += places.volumeFolders.map { volume.appendingPathComponent($0, isDirectory: true) }
        let named = hinted(in: volume, hints: hints)
        result += named
        for folder in named { result += hinted(in: folder, hints: hints) }
        return result
    }

    /// True for a folder on an external drive (for the wording in the setup).
    static func isOnExternalDrive(_ path: String) -> Bool { path.expandingTilde.hasPrefix("/Volumes/") }

    /// Subfolders whose names hint at games
    private static func hinted(in dir: URL, hints: [String]) -> [URL] {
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
            url = onDisk(url.standardizedFileURL)
            // macOS disks ignore case: “ROMs” and “roms” are the same folder
            let key = url.path.lowercased()
            if result.contains(where: { key == $0.path.lowercased() || key.hasPrefix($0.path.lowercased() + "/") }) { continue }
            result.removeAll { $0.path.lowercased().hasPrefix(key + "/") }
            result.append(url)
        }
        return result
    }

    /// The folder name as it is written on disk (a catalog entry “ROMs” may really be “roms”).
    private static func onDisk(_ url: URL) -> URL {
        let parent = url.deletingLastPathComponent()
        let name = url.lastPathComponent
        guard let items = try? FileManager.default.contentsOfDirectory(atPath: parent.path), !items.contains(name),
              let real = items.first(where: { $0.lowercased() == name.lowercased() }) else { return url }
        return parent.appendingPathComponent(real, isDirectory: true)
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
    static func suggestBiosDir(libraryFolders: [String], places: SetupPlaces = .current) -> String? {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        var candidates = places.biosFolders.map { home.appendingPathComponent($0).path }
        for folder in libraryFolders {
            let url = URL(fileURLWithPath: folder.expandingTilde)
            for name in places.biosNextToGames {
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

    /// BIOS state of the systems that have games: how many known BIOS sets are there, which are missing,
    /// and which of the missing ones really stop games (no built-in stand-in).
    struct BiosSummary: Sendable, Equatable {
        var found = 0
        var total = 0
        /// System names whose games won't start without the BIOS
        var blocking: [String] = []
        var missing: Int { total - found }
    }

    static func biosSummary(config: AppConfig, systemsWithGames: Set<String>) -> BiosSummary {
        var summary = BiosSummary()
        var blocking: Set<String> = []
        for result in BiosCheck.run(config: config) where systemsWithGames.contains(result.group.system) {
            summary.total += 1
            if result.status != .missing { summary.found += 1; continue }
            if result.group.required && BiosFallback.replacement(for: result.group.system) == nil {
                blocking.insert(config.systems.first { $0.id == result.group.system }?.name ?? result.group.system)
            }
        }
        summary.blocking = blocking.sorted()
        return summary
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
