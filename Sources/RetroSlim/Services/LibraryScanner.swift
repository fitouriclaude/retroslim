import Foundation
import Observation

/// Durchsucht beliebige Ordnerstrukturen und ordnet Dateien automatisch Systemen zu:
/// 1. Ein Ordner im Pfad heißt wie ein System (Aliase, z. B. „PS2“, „Nintendo - Super Nintendo Entertainment System“).
/// 2. Sonst: Die Dateiendung gehört eindeutig zu genau einem System (z. B. .sfc, .gba, .cdi).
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

        /// System zu einem Ordnernamen. Kurze Aliase müssen exakt passen, lange dürfen enthalten sein.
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

        for folder in folders {
            let root = URL(fileURLWithPath: folder.expandingTilde, isDirectory: true).standardizedFileURL
            scanRoot(root, matcher: matcher, arcadeTitles: arcadeTitles, seen: &seen, playlistRefs: &playlistRefs,
                     games: &collected, unassigned: &result.unassigned)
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
                                 games: inout [Game], unassigned: inout Int) {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.isDirectoryKey, .fileSizeKey, .isPackageKey]
        guard let enumerator = fm.enumerator(at: root, includingPropertiesForKeys: keys,
                                             options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return }
        let rootSystem = matcher.system(forFolder: root.lastPathComponent)
        let rootDepth = root.pathComponents.count
        // Zuordnung pro Ordner zwischenspeichern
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
            // Arcade: Kurzname („sf2“) → echter Titel aus der FBNeo-Datenbank
            let title = cleanTitle(system.id == "arcade" ? (arcadeTitles[stem.lowercased()] ?? stem) : stem)
            games.append(Game(id: url.path, url: url, title: title, fileName: url.lastPathComponent, stem: stem,
                              systemId: system.id, size: Int64(values?.fileSize ?? 0), baseDir: url.deletingLastPathComponent()))
        }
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
    /// Angezeigte Spiele je System – Sprachfassungen desselben Spiels sind zu einem Eintrag zusammengefasst
    var games: [String: [Game]] = [:]
    var unassigned = 0
    var isScanning = false
    var hasScanned = false
    var coverReloadToken = 0
    @ObservationIgnored var onScanFinished: (() -> Void)?
    /// Haupteintrag-ID → alle Dateien (nur Spiele mit mehreren Fassungen)
    private(set) var files: [String: [Game]] = [:]
    /// Datei-ID → Haupteintrag-ID
    private(set) var primaryOf: [String: String] = [:]
    /// Datei-ID → erkannte Sprachen
    private(set) var fileLanguages: [String: [String]] = [:]
    /// Gewählte Sprache je Spiel (Haupteintrag-ID → Sprachcode)
    private(set) var languageChoice: [String: String] = UserDefaults.standard.dictionary(forKey: "romLanguages") as? [String: String] ?? [:]

    var allGames: [Game] { games.values.flatMap { $0 } }
    var totalCount: Int { games.values.reduce(0) { $0 + $1.count } }

    func game(id: String) -> Game? {
        let wanted = primaryOf[id] ?? id
        for list in games.values { if let g = list.first(where: { $0.id == wanted }) { return g } }
        return nil
    }

    /// Haupteintrag zu einer Datei (für Spielzeit und Favoriten)
    func primaryId(for id: String) -> String { primaryOf[id] ?? id }

    /// Sprachfassungen eines Spiels – bevorzugte Sprachen zuerst, je Sprache die beste Datei.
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

    /// Aktuell gewählte Sprache (gespeichert, sonst die Sprache des Haupteintrags)
    func chosenLanguage(for game: Game) -> String? {
        let list = variants(for: game)
        if let stored = languageChoice[game.id], list.contains(where: { $0.language == stored }) { return stored }
        return list.first { $0.game.id == game.id }?.language ?? list.first?.language
    }

    func choose(language: String, for game: Game) {
        languageChoice[game.id] = language
        UserDefaults.standard.set(languageChoice, forKey: "romLanguages")
    }

    /// Datei, die beim Spielen gestartet wird (gewählte Sprachfassung)
    func effective(_ game: Game) -> Game {
        guard files[game.id] != nil, let lang = chosenLanguage(for: game) else { return game }
        return variants(for: game).first { $0.language == lang }?.game ?? game
    }

    func scan(config: AppConfig) {
        isScanning = true
        let folders = config.libraryFolders
        let systems = config.systems
        let ignore = config.ignoreFolders
        Task {
            let (result, grouped) = await Task.detached(priority: .userInitiated) { () -> (ScanResult, GroupedLibrary) in
                let result = LibraryScanner.scan(folders: folders, systems: systems, ignoreFolders: ignore)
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
        }
    }
}
