import AppKit
import Foundation
import NaturalLanguage

/// One game from the curated Internet Archive list. Only items uploaded by their makers (or with the makers'
/// blessing) are listed – no open search: the archive's licence field is unreliable for other uploads.
struct ArchiveGame: Identifiable, Hashable, Codable, Sendable {
    var id: String              // archive.org identifier
    var systemId: String
    var title: String
    var creator: String
    var year: String?
    var summary: String?
    var license: String?        // licence URL from the item's metadata
    var romFile: String
    var coverFile: String?

    var pageURL: URL? { URL(string: "https://archive.org/details/\(id)") }
    func fileURL(_ name: String) -> URL? {
        URL(string: "https://archive.org/download/\(id)/\(name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? name)")
    }
    var coverURL: URL? { fileURL(coverFile ?? "__ia_thumb.jpg") }

    /// Short licence name for the card (“CC BY-NC-SA 3.0”)
    var licenseName: String? {
        guard let license, let url = URL(string: license) else { return nil }
        let parts = url.path.split(separator: "/").map(String.init)
        if let i = parts.firstIndex(of: "licenses"), parts.count > i + 2 {
            return "CC " + parts[i + 1].uppercased() + " " + parts[i + 2]
        }
        if parts.contains("publicdomain") { return "Public domain" }
        return url.host
    }
}

@MainActor @Observable
final class ArchiveGames {
    static let shared = ArchiveGames()

    /// Curated: free releases uploaded by MicroZX for the authors (Mojon Twins, Kitmaker …). An item only shows up
    /// if its metadata carries a licence – everything else is dropped automatically.
    nonisolated static let curated: [(id: String, system: String)] =
        (CatalogStore.load("free-curated", as: FreeCuratedCatalog.self)?.archive ?? []).map { ($0.id, $0.system) }

    enum State: Equatable { case idle, loading, failed(String) }

    private(set) var games: [ArchiveGame] = []
    private(set) var isLoading = false
    private(set) var states: [String: State] = [:]
    private(set) var revision = 0
    /// Real system folders found by the scan (set together with HomebrewService.knownFolders)
    @ObservationIgnored var knownFolders: [String: URL] = [:]
    @ObservationIgnored private var loaded = false

    private static var cacheFile: JSONFileStore<Cache> { .cache("archive-games-v2.json") }
    private struct Cache: Codable { var updated: Date; var games: [ArchiveGame] }

    private init() {}

    func loadIfNeeded() {
        guard !loaded else { return }
        loaded = true
        if let cache = Self.cacheFile.load() {
            games = cache.games
            if Date().timeIntervalSince(cache.updated) < 30 * 86_400 { return }
        }
        refresh()
    }

    func refresh() {
        guard !isLoading else { return }
        isLoading = true
        Task {
            let found: [ArchiveGame] = await withTaskGroup(of: ArchiveGame?.self) { group in
                for entry in Self.curated {
                    group.addTask { await Self.fetch(entry.id, system: entry.system) }
                }
                var list: [ArchiveGame] = []
                for await game in group { if let game { list.append(game) } }
                return list
            }
            let order = Dictionary(uniqueKeysWithValues: Self.curated.enumerated().map { ($1.id, $0) })
            let sorted = found.sorted { (order[$0.id] ?? 0) < (order[$1.id] ?? 0) }
            if !sorted.isEmpty {
                games = sorted
                Self.cacheFile.save(Cache(updated: Date(), games: sorted))
            }
            isLoading = false
        }
    }

    /// Reads https://archive.org/metadata/<id>: title, maker, licence, the ROM and a cover picture.
    nonisolated static func fetch(_ id: String, system: String) async -> ArchiveGame? {
        guard let url = URL(string: "https://archive.org/metadata/\(id)"),
              let reply = try? await CoverService.get(url), reply.1 == 200,
              let json = try? JSONSerialization.jsonObject(with: reply.0) as? [String: Any],
              let meta = json["metadata"] as? [String: Any],
              let files = json["files"] as? [[String: Any]] else { return nil }
        func text(_ key: String) -> String? {
            if let s = meta[key] as? String { return s }
            if let a = meta[key] as? [String] { return a.first }
            return nil
        }
        // Legal check: no licence in the metadata → not listed
        guard let license = text("licenseurl"), !license.isEmpty else { return nil }
        let names = files.compactMap { $0["name"] as? String }
        let romExts = romExtensions[system] ?? []
        guard let rom = names.first(where: { romExts.contains(($0 as NSString).pathExtension.lowercased()) }) else { return nil }
        let images = names.filter { ["jpg", "jpeg", "png"].contains(($0 as NSString).pathExtension.lowercased()) && !$0.hasPrefix("__") }
        let cover = images.first { n in ["front", "portada", "box", "cover", "caratula"].contains { n.lowercased().contains($0) } }
        var title = text("title") ?? id
        if let bracket = title.range(of: " [", options: .backwards) { title = String(title[..<bracket.lowerBound]) }
        let year = (text("year") ?? text("date")).map { String($0.prefix(4)) }
        return ArchiveGame(id: id, systemId: system, title: title.trimmingCharacters(in: .whitespaces),
                           creator: text("creator") ?? "", year: year, summary: text("description").map { englishOnly(plain($0)) },
                           license: license, romFile: rom, coverFile: cover)
    }

    nonisolated static let romExtensions: [String: [String]] = [
        "nes": ["nes"], "megadrive": ["bin", "md", "gen", "smd"], "mastersystem": ["sms"],
        "gamegear": ["gg"], "gb": ["gb"], "gbc": ["gbc"], "gba": ["gba"]
    ]

    /// HTML description → plain text
    nonisolated static func plain(_ html: String) -> String {
        var s = html.replacingOccurrences(of: "<br />", with: "\n").replacingOccurrences(of: "<br>", with: "\n")
            .replacingOccurrences(of: "</p>", with: "\n\n")
        s = s.replacingOccurrences(of: "<hr[^>]*>", with: "\n\n", options: .regularExpression)
        while let r = s.range(of: "<[^>]+>", options: .regularExpression) { s.removeSubrange(r) }
        s = s.replacingOccurrences(of: "&amp;", with: "&").replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'").replacingOccurrences(of: "&nbsp;", with: " ")
        while s.contains("\n\n\n") { s = s.replacingOccurrences(of: "\n\n\n", with: "\n\n") }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Many uploads carry the text twice (Spanish first, then English). Keeps only the English part when there is
    /// one; otherwise the whole text stays and is translated on display (InEnglish). Also drops “Origen: <link>” lines,
    /// stray picture names and turns “Historia / Story” headings into their English half.
    nonisolated static func englishOnly(_ text: String) -> String {
        var lines: [String] = []
        for raw in text.components(separatedBy: "\n") {
            var line = raw.trimmingCharacters(in: .whitespaces)
            let lower = line.lowercased()
            if ["origen:", "source:", "fuente:"].contains(where: { lower.hasPrefix($0) }) && lower.contains("http") { continue }
            if !line.isEmpty, line.range(of: "^(\\S*\\d{9,}\\S*\\s*)+$", options: .regularExpression) != nil
                || line.range(of: "^(cart\\s+\\d{9,}\\s*)+$", options: .regularExpression) != nil
                || line.range(of: "^[a-z0-9]+[-_][0-9]{1,3}$", options: .regularExpression) != nil { continue }
            if line.count < 40, let slash = line.range(of: " / ") {
                line = String(line[slash.upperBound...]).trimmingCharacters(in: .whitespaces)
            }
            lines.append(line)
        }
        // Language per line: long lines are recognised, short ones (headings) follow the next long line
        var langs: [String?] = lines.map { line in
            guard line.count >= 12 else { return nil }
            let recognizer = NLLanguageRecognizer()
            recognizer.processString(line)
            guard let lang = recognizer.dominantLanguage else { return nil }
            if line.count >= 40 { return lang.rawValue }
            // Short lines only count when clearly not English (“¡A por todos, Cheril!”); headings follow their text
            let p = recognizer.languageHypotheses(withMaximum: 1)[lang] ?? 0
            return lang != .english && p >= 0.6 ? lang.rawValue : nil
        }
        var next: String?
        for i in langs.indices.reversed() {
            if lines[i].isEmpty { continue }
            if let lang = langs[i] { next = lang } else { langs[i] = next }
        }
        let englishChars = lines.indices.filter { langs[$0] == "en" }.reduce(0) { $0 + lines[$1].count }
        let kept: [String] = englishChars >= 120
            ? lines.indices.filter { lines[$0].isEmpty || langs[$0] == "en" }.map { lines[$0] }
            : lines
        var out = kept.joined(separator: "\n")
        while out.contains("\n\n\n") { out = out.replacingOccurrences(of: "\n\n\n", with: "\n\n") }
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: Install

    /// <system's ROM folder>/Homebrew/<Title>.<ext> – readable name in the library, same folder as Homebrew Hub games.
    func destination(for game: ArchiveGame, config: AppConfig) -> URL? {
        guard let system = config.systems.first(where: { $0.id == game.systemId }),
              let folder = knownFolders[game.systemId] ?? LibraryScanner.defaultFolderURL(for: system, libraryFolders: config.libraryFolders)
        else { return nil }
        let safe = game.title.components(separatedBy: CharacterSet(charactersIn: "/:\\?%*|\"<>")).joined(separator: " ")
        let ext = (game.romFile as NSString).pathExtension
        return folder.appendingPathComponent("Homebrew", isDirectory: true).appendingPathComponent("\(safe).\(ext)")
    }

    func standIn(for game: ArchiveGame, config: AppConfig) -> Game? {
        guard let target = destination(for: game, config: config) else { return nil }
        return Game(id: target.path, url: target, title: game.title, fileName: target.lastPathComponent,
                    stem: target.deletingPathExtension().lastPathComponent, systemId: game.systemId, size: 0,
                    baseDir: target.deletingLastPathComponent())
    }

    func isInstalled(_ game: ArchiveGame, config: AppConfig) -> Bool {
        _ = revision
        return destination(for: game, config: config).map { FileManager.default.fileExists(atPath: $0.path) } ?? false
    }

    func libraryGame(for game: ArchiveGame, library: LibraryStore, config: AppConfig) -> Game? {
        guard let target = destination(for: game, config: config) else { return nil }
        let path = target.resolvingSymlinksInPath().path
        return library.allGames.first { $0.systemId == game.systemId && $0.url.resolvingSymlinksInPath().path == path }
    }

    func install(_ game: ArchiveGame, config: AppConfig, onDone: @escaping () -> Void) {
        guard states[game.id] != .loading else { return }
        guard let target = destination(for: game, config: config), let source = game.fileURL(game.romFile),
              let standIn = standIn(for: game, config: config) else {
            states[game.id] = .failed("No ROM folder set up for this system.")
            return
        }
        states[game.id] = .loading
        Task {
            do {
                let downloaded = try await EmulatorInstaller.download(source, meterKey: "ia-" + game.id)
                defer { try? FileManager.default.removeItem(at: downloaded.deletingLastPathComponent()) }
                try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                if FileManager.default.fileExists(atPath: target.path) { try FileManager.default.removeItem(at: target) }
                try FileManager.default.moveItem(at: downloaded, to: target)
                // The item's own box art becomes the game's cover (no other source knows these games)
                if let coverURL = game.coverURL, let reply = try? await CoverService.get(coverURL), reply.1 == 200,
                   CoverService.isImage(reply.0) {
                    try? ManualCover.set(reply.0, for: standIn)
                }
                states[game.id] = .idle
                revision += 1
                onDone()
            } catch {
                states[game.id] = .failed(error.localizedDescription)
            }
        }
    }

    /// The item's box art (cached on disk).
    nonisolated static func coverData(_ game: ArchiveGame) async -> Data? {
        let file = AppPaths.caches.appendingPathComponent("archive-covers", isDirectory: true).appendingPathComponent(game.id + ".img")
        if let data = try? Data(contentsOf: file) { return data }
        guard let url = game.coverURL, let reply = try? await CoverService.get(url), reply.1 == 200, CoverService.isImage(reply.0) else { return nil }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? reply.0.write(to: file, options: .atomic)
        return reply.0
    }

    /// Moves the file to the Trash (cover stays, harmless).
    func remove(_ game: ArchiveGame, config: AppConfig) {
        guard let target = destination(for: game, config: config) else { return }
        try? FileManager.default.trashItem(at: target, resultingItemURL: nil)
        revision += 1
    }
}
