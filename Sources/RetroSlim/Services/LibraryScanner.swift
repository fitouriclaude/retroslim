import Foundation
import Observation

/// Scans any folder structure and assigns files to systems automatically:
/// 1. A folder in the path is named like a system (aliases, e.g. “PS2”, “Nintendo - Super Nintendo Entertainment System”).
/// 2. Otherwise: the file extension belongs to exactly one system (e.g. .sfc, .gba, .cdi).
enum LibraryScanner {
    struct Matcher {
        let systems: [SystemConfig]
        let aliases: [(key: String, system: SystemConfig)]
        let uniqueExtensions: [String: SystemConfig]
        let ignore: [String]

        init(systems: [SystemConfig], ignoreFolders: [String]) {
            self.systems = systems
            var aliasList: [(String, SystemConfig)] = []
            for system in systems {
                let names = (system.aliases ?? []) + [system.id, system.folder, system.name]
                for name in Set(names.map(\.normalizedKey)) where !name.isEmpty { aliasList.append((name, system)) }
            }
            aliases = aliasList.sorted { $0.0.count > $1.0.count }.map { (key: $0.0, system: $0.1) }

            var owners: [String: [SystemConfig]] = [:]
            for system in systems {
                for ext in Set(system.extensions.map { $0.lowercased() }) { owners[ext, default: []].append(system) }
            }
            uniqueExtensions = owners.compactMapValues { $0.count == 1 ? $0[0] : nil }
            ignore = ignoreFolders.map(\.normalizedKey)
        }

        /// System for a folder name. Short aliases must match exactly, long ones may be contained.
        func system(forFolder name: String) -> SystemConfig? {
            let key = name.normalizedKey
            guard !key.isEmpty else { return nil }
            for alias in aliases {
                if alias.key == key { return alias.system }
            }
            for alias in aliases where alias.key.count >= 6 && key.contains(alias.key) {
                return alias.system
            }
            return nil
        }

        func isIgnored(folder name: String) -> Bool {
            let key = name.normalizedKey
            return ignore.contains(key) || key.contains("bios")
        }
    }

    static func defaultFolderURL(for system: SystemConfig, libraryFolders: [String]) -> URL? {
        guard let root = libraryFolders.first else { return nil }
        return URL(fileURLWithPath: root.expandingTilde, isDirectory: true).appendingPathComponent(system.folder, isDirectory: true)
    }

    static func scan(folders: [String], systems: [SystemConfig], ignoreFolders: [String]) -> ScanResult {
        let matcher = Matcher(systems: systems.filter(\.enabled), ignoreFolders: ignoreFolders)
        var result = ScanResult()
        var seen = Set<String>()
        var playlistRefs = Set<String>()
        var collected: [Game] = []
        let arcadeTitles = ArcadeNames.load()
        let exoSystems = Set(systems.filter { $0.enabled && $0.exo != nil }.map(\.id))

        for folder in folders {
            var root = URL(fileURLWithPath: folder.expandingTilde, isDirectory: true).standardizedFileURL
            // An eXo collection (or a folder inside one, e.g. “eXo/eXoDOS”): its catalogue makes the games
            if let collection = ExoCollection.root(containing: root) {
                if seen.insert(collection.path).inserted {
                    collected += ExoLibrary.games(root: collection, enabledSystems: exoSystems)
                }
                continue
            }
            root = root.standardizedFileURL
            scanRoot(root, matcher: matcher, arcadeTitles: arcadeTitles, seen: &seen, playlistRefs: &playlistRefs,
                     games: &collected, unassigned: &result.unassigned, exoSystems: exoSystems)
        }

        for game in collected where !playlistRefs.contains(game.url.standardizedFileURL.path) {
            result.games[game.systemId, default: []].append(game)
        }
        for key in result.games.keys {
            result.games[key]?.sort { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        }
        return result
    }

    private static func scanRoot(_ root: URL, matcher: Matcher, arcadeTitles: [String: String], seen: inout Set<String>, playlistRefs: inout Set<String>,
                                 games: inout [Game], unassigned: inout Int, exoSystems: Set<String>) {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.isDirectoryKey, .fileSizeKey, .isPackageKey]
        guard let enumerator = fm.enumerator(at: root, includingPropertiesForKeys: keys,
                                             options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return }
        let rootSystem = matcher.system(forFolder: root.lastPathComponent)
        let rootDepth = root.pathComponents.count
        // Cache the assignment per folder
        var folderCache: [String: SystemConfig?] = [:]

        func systemFor(directory: URL) -> SystemConfig? {
            if let cached = folderCache[directory.path] { return cached }
            var found: SystemConfig?
            if directory.pathComponents.count > rootDepth {
                found = matcher.system(forFolder: directory.lastPathComponent) ?? systemFor(directory: directory.deletingLastPathComponent())
            } else {
                found = rootSystem
            }
            folderCache[directory.path] = found
            return found
        }

        for case let url as URL in enumerator {
            let values = try? url.resourceValues(forKeys: Set(keys))
            if values?.isDirectory == true {
                if values?.isPackage == true { enumerator.skipDescendants(); continue }
                if matcher.isIgnored(folder: url.lastPathComponent) { enumerator.skipDescendants(); continue }
                // eXo collection inside a library folder: read its catalogue, don't walk its 100,000 files
                if ExoCollection.isRoot(url) {
                    if seen.insert(url.path).inserted { games += ExoLibrary.games(root: url, enabledSystems: exoSystems) }
                    enumerator.skipDescendants()
                    continue
                }
                if let system = systemFor(directory: url), system.gameFolders == true,
                   matcher.system(forFolder: url.lastPathComponent)?.id != system.id, containsFiles(url) {
                    let name = url.lastPathComponent
                    if seen.insert(url.path).inserted {
                        games.append(Game(id: url.path, url: url, title: cleanTitle(name), fileName: name,
                                          stem: name, systemId: system.id, size: 0, baseDir: url.deletingLastPathComponent()))
                    }
                    enumerator.skipDescendants()
                    continue
                }
                if let system = systemFor(directory: url), let marker = system.directoryMarker {
                    let markerURL = url.appendingPathComponent(marker)
                    if fm.fileExists(atPath: markerURL.path) {
                        let name = url.lastPathComponent
                        if seen.insert(markerURL.path).inserted {
                            games.append(Game(id: markerURL.path, url: markerURL, title: cleanTitle(name), fileName: name,
                                              stem: name, systemId: system.id, size: 0, baseDir: url.deletingLastPathComponent()))
                        }
                        enumerator.skipDescendants()
                    }
                }
                continue
            }

            let ext = url.pathExtension.lowercased()
            guard !ext.isEmpty else { continue }
            let folderSystem = systemFor(directory: url.deletingLastPathComponent())
            let system: SystemConfig?
            if let folderSystem {
                system = folderSystem.extensions.contains(where: { $0.lowercased() == ext }) ? folderSystem : nil
            } else {
                system = matcher.uniqueExtensions[ext]
            }
            guard let system else {
                if isLikelyGameFile(ext) { unassigned += 1 }
                continue
            }
            guard seen.insert(url.path).inserted else { continue }

            if ext == "m3u", let text = try? String(contentsOf: url, encoding: .utf8) {
                for line in text.components(separatedBy: .newlines) {
                    let entry = line.trimmingCharacters(in: .whitespaces)
                    guard !entry.isEmpty, !entry.hasPrefix("#") else { continue }
                    let ref = entry.hasPrefix("/") ? URL(fileURLWithPath: entry)
                                                   : url.deletingLastPathComponent().appendingPathComponent(entry)
                    playlistRefs.insert(ref.standardizedFileURL.path)
                }
            }
            let stem = url.deletingPathExtension().lastPathComponent
            // Arcade: short name (“sf2”) → real title from the FBNeo database
            // Homebrew Hub downloads keep short file names (“tobudx.gb”) → the catalogue's real title
            let homebrewTitle: String? = url.deletingLastPathComponent().lastPathComponent == "Homebrew"
                ? HomebrewArtIndex.title(forFile: url.lastPathComponent) : nil
            let named = system.id == "arcade" ? (arcadeTitles[stem.lowercased()] ?? stem) : namedStem(stem, url: url, system: system)
            let title = homebrewTitle ?? cleanTitle(named)
            games.append(Game(id: url.path, url: url, title: title, fileName: url.lastPathComponent, stem: stem,
                              systemId: system.id, size: Int64(values?.fileSize ?? 0), baseDir: url.deletingLastPathComponent()))
        }
    }

    /// Homebrew often ships as “game.dol” or “boot.elf” in a folder named after the game – then the folder names it.
    static let genericStems: Set<String> = ["game", "boot", "main", "default", "start", "program", "homebrew", "release"]

    static func namedStem(_ stem: String, url: URL, system: SystemConfig) -> String {
        guard genericStems.contains(stem.lowercased()) else { return stem }
        let parent = url.deletingLastPathComponent().lastPathComponent
        let lower = parent.lowercased()
        if lower == "homebrew" || lower == system.folder.lowercased() || (system.aliases ?? []).contains(lower) { return stem }
        return parent
    }

    /// Folder holds at least one regular (non-hidden) file – group folders with only subfolders don't count.
    private static func containsFiles(_ url: URL) -> Bool {
        let items = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isDirectoryKey],
                                                                 options: [.skipsHiddenFiles])) ?? []
        return items.contains { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == false }
    }

    private static let nonGameExtensions: Set<String> = [
        "txt", "nfo", "jpg", "jpeg", "png", "gif", "webp", "dds", "pdf", "xml", "dat", "json", "ini", "cfg",
        "db", "sav", "srm", "state", "log", "md", "html", "htm", "url", "plist", "ds_store", "mec", "nvm",
    ]
    private static func isLikelyGameFile(_ ext: String) -> Bool { !nonGameExtensions.contains(ext) }

    /// "Super Mario World (USA) [!]" -> "Super Mario World", "Legend of Zelda, The - X" -> "The Legend of Zelda - X"
    static func cleanTitle(_ stem: String) -> String {
        var cleaned = stem
            .replacingOccurrences(of: #"\s*[\(\[][^\)\]]*[\)\]]"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: "_", with: " ")
            .trimmingCharacters(in: .whitespaces)
        for article in ["The", "A", "An", "Die", "Der", "Das"] {
            let suffix = ", \(article)"
            if let range = cleaned.range(of: suffix + " - ") {
                cleaned = "\(article) " + cleaned.replacingCharacters(in: range, with: " - ")
                break
            }
            if cleaned.hasSuffix(suffix) {
                cleaned = "\(article) " + String(cleaned.dropLast(suffix.count))
                break
            }
        }
        return cleaned.isEmpty ? stem : cleaned
    }
}

@MainActor @Observable
final class LibraryStore {
    /// Games shown per system – language versions of the same game are merged into one entry
    var games: [String: [Game]] = [:] { didSet { allCache = nil; version &+= 1 } }
    /// Counts every change of `games` (cache key for derived lists)
    @ObservationIgnored private(set) var version = 0
    @ObservationIgnored private var allCache: [Game]?
    var unassigned = 0
    var isScanning = false
    var hasScanned = false
    var coverReloadToken = 0
    @ObservationIgnored var onScanFinished: (() -> Void)?
    /// Main entry ID → all files (only games with several versions)
    private(set) var files: [String: [Game]] = [:]
    /// File ID → main entry ID
    private(set) var primaryOf: [String: String] = [:]
    /// File ID → detected languages
    private(set) var fileLanguages: [String: [String]] = [:]
    /// Chosen language per game (main entry ID → language code)
    private(set) var languageChoice: [String: String] = GameSettingsStore.current.romLanguages

    /// All games in one list – built once per library change (Home asks for it many times per update).
    var allGames: [Game] {
        let current = games   // reading `games` keeps views observing the library
        if let allCache { return allCache }
        let flat: [Game] = current.values.flatMap { $0 }
        allCache = flat
        return flat
    }
    /// Something to show: the last library from disk, or a finished scan
    var isReady: Bool { hasScanned || !games.isEmpty }

    init() {
        // Last library from disk – the window shows your games at once, the real scan follows in the background
        if let snapshot = LibrarySnapshot.load() {
            games = snapshot.games
            files = snapshot.files
            primaryOf = snapshot.primaryOf
            fileLanguages = snapshot.languages
            unassigned = snapshot.unassigned
        }
    }

    var totalCount: Int { games.values.reduce(0) { $0 + $1.count } }

    func game(id: String) -> Game? {
        let wanted = primaryOf[id] ?? id
        for list in games.values { if let g = list.first(where: { $0.id == wanted }) { return g } }
        return nil
    }

    /// Main entry for a file (for playtime and favorites)
    func primaryId(for id: String) -> String { primaryOf[id] ?? id }

    /// A game's language versions – preferred languages first, the best file per language.
    func variants(for game: Game) -> [LanguageVariant] {
        let members = files[game.id] ?? [game]
        var codes: [String] = []
        for member in members {
            for code in fileLanguages[member.id] ?? [] where !codes.contains(code) { codes.append(code) }
        }
        let preferred = RomLanguage.preferred
        codes.sort { a, b in
            let ia = preferred.firstIndex(of: a) ?? Int.max, ib = preferred.firstIndex(of: b) ?? Int.max
            return ia != ib ? ia < ib : RomLanguage.name(a) < RomLanguage.name(b)
        }
        return codes.compactMap { code in
            let matching = members.filter { fileLanguages[$0.id]?.contains(code) == true }
            return GroupedLibrary.best(matching).map { LanguageVariant(language: code, game: $0) }
        }
    }

    /// Currently chosen language (stored, otherwise the main entry's language)
    func chosenLanguage(for game: Game) -> String? {
        let list = variants(for: game)
        if let stored = languageChoice[game.id], list.contains(where: { $0.language == stored }) { return stored }
        return list.first { $0.game.id == game.id }?.language ?? list.first?.language
    }

    func choose(language: String, for game: Game) {
        languageChoice[game.id] = language
        GameSettingsStore.update { $0.romLanguages[game.id] = language }
    }

    /// File that's launched when playing (chosen language version)
    func effective(_ game: Game) -> Game {
        guard files[game.id] != nil, let lang = chosenLanguage(for: game) else { return game }
        return variants(for: game).first { $0.language == lang }?.game ?? game
    }

    func scan(config: AppConfig) {
        isScanning = true
        let folders = config.libraryFolders
        let systems = config.systems
        let ignore = config.ignoreFolders
        let scummvm = config.emulators["scummvm"].flatMap { LaunchPlanner.executable(inApp: $0.path) }
        ExoKind.configure(systems)
        Task {
            let (result, grouped) = await Task.detached(priority: .userInitiated) { () -> (ScanResult, GroupedLibrary) in
                var result = LibraryScanner.scan(folders: folders, systems: systems, ignoreFolders: ignore)
                ScummVMDetect.retitle(&result, scummvm: scummvm)
                return (result, GroupedLibrary.build(result.games))
            }.value
            self.games = grouped.games
            self.files = grouped.files
            self.primaryOf = grouped.primaryOf
            self.fileLanguages = grouped.languages
            self.unassigned = result.unassigned
            self.isScanning = false
            self.hasScanned = true
            self.onScanFinished?()
            let snapshot = LibrarySnapshot(games: grouped.games, files: grouped.files, primaryOf: grouped.primaryOf,
                                           languages: grouped.languages, unassigned: result.unassigned)
            Task.detached(priority: .utility) { snapshot.save() }
        }
    }
}

/// The scanned library on disk, so the next start doesn't wait for a scan.
struct LibrarySnapshot: Codable, Sendable {
    static let version = 1
    var version = LibrarySnapshot.version
    var games: [String: [Game]]
    var files: [String: [Game]]
    var primaryOf: [String: String]
    var languages: [String: [String]]
    var unassigned: Int

    init(games: [String: [Game]], files: [String: [Game]], primaryOf: [String: String], languages: [String: [String]], unassigned: Int) {
        self.games = games
        self.files = files
        self.primaryOf = primaryOf
        self.languages = languages
        self.unassigned = unassigned
    }

    static var url: URL { AppPaths.caches.appendingPathComponent("library-snapshot.plist") }

    static func load() -> LibrarySnapshot? {
        guard let data = try? Data(contentsOf: url),
              let snapshot = try? PropertyListDecoder().decode(LibrarySnapshot.self, from: data),
              snapshot.version == version else { return nil }
        return snapshot
    }

    func save() {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        guard let data = try? encoder.encode(self) else { return }
        try? FileManager.default.createDirectory(at: AppPaths.caches, withIntermediateDirectories: true)
        try? data.write(to: Self.url, options: .atomic)
    }
}
