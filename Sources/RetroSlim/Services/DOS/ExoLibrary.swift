import Foundation

/// eXo collections as part of the normal library scan: a collection folder found anywhere in the library folders
/// becomes DOS / Windows 3.x games – one per catalogue entry whose zip (or unpacked folder) is on disk.
/// Also answers “which catalogue entry is this game?” for covers, infos and launching (thread-safe, loads lazily
/// after a cold start from the library snapshot).
final class ExoLibrary: @unchecked Sendable {
    static let shared = ExoLibrary()

    struct Match: Sendable {
        let root: URL
        let kind: ExoKind
        let entry: ExoEntry
    }

    private let lock = NSLock()
    /// root path + system → launch name / shortcode (normalized) → entry
    private var tables: [String: [String: ExoEntry]] = [:]
    /// game id → match (or known non-match), so scrolling never repeats the lookup
    private var matches: [String: Match?] = [:]

    // MARK: Scan

    /// Games of one collection folder (only kinds whose system is switched on).
    static func games(root: URL, enabledSystems: Set<String>) -> [Game] {
        var games: [Game] = []
        let fm = FileManager.default
        for kind in ExoCollection.kinds(at: root) where enabledSystems.contains(kind.systemId) {
            let entries = ExoCollection.entries(root: root, kind: kind)
            shared.store(entries, root: root, kind: kind)
            let folder = ExoCollection.gamesFolder(root: root, kind: kind)
            // One directory listing instead of two file checks per game (7,000+ games, often on an external drive)
            let present = Set(((try? fm.contentsOfDirectory(atPath: folder.path)) ?? []).map { $0.lowercased() })
            for entry in entries {
                let zipName = entry.launchName + ".zip"
                let url: URL
                var size: Int64 = 0
                if present.contains(zipName.lowercased()) {
                    url = folder.appendingPathComponent(zipName)
                    size = ExoCollection.size(url)
                } else if present.contains(entry.shortcode.lowercased()) {
                    url = folder.appendingPathComponent(entry.shortcode, isDirectory: true)
                } else {
                    continue // not on disk (eXo “Lite”) – RetroSlim doesn't download eXo games
                }
                games.append(Game(id: url.path, url: url, title: entry.title, fileName: url.lastPathComponent,
                                  stem: entry.launchName, systemId: kind.systemId, size: size, baseDir: folder))
            }
        }
        return games
    }

    // MARK: Lookup

    /// The catalogue entry behind a game (nil for games that aren't from an eXo collection).
    func match(for game: Game) -> Match? {
        lock.lock()
        let known = matches[game.id]
        lock.unlock()
        if let known { return known }
        let found = lookup(game)
        lock.lock()
        matches[game.id] = .some(found)
        lock.unlock()
        return found
    }

    private func lookup(_ game: Game) -> Match? {
        guard let kind = ExoKind.forSystem(game.systemId), game.baseDir.lastPathComponent == kind.folder,
              game.baseDir.deletingLastPathComponent().lastPathComponent == "eXo" else { return nil }
        let root = game.baseDir.deletingLastPathComponent().deletingLastPathComponent()
        let tableKey = Self.tableKey(root, kind)
        lock.lock()
        var table = tables[tableKey]
        lock.unlock()
        if table == nil {
            store(ExoCollection.entries(root: root, kind: kind), root: root, kind: kind)
            lock.lock()
            table = tables[tableKey]
            lock.unlock()
        }
        let name = game.url.pathExtension.lowercased() == "zip" ? game.stem : game.url.lastPathComponent
        guard let entry = table?[name.normalizedKey] ?? table?[game.stem.normalizedKey] else { return nil }
        return Match(root: root, kind: kind, entry: entry)
    }

    static func isExo(_ game: Game) -> Bool { shared.match(for: game) != nil }

    private func store(_ entries: [ExoEntry], root: URL, kind: ExoKind) {
        var table: [String: ExoEntry] = [:]
        for entry in entries {
            table[entry.launchName.normalizedKey] = entry
            if table[entry.shortcode.normalizedKey] == nil { table[entry.shortcode.normalizedKey] = entry }
        }
        lock.lock()
        tables[Self.tableKey(root, kind)] = table
        matches.removeAll()
        lock.unlock()
    }

    private static func tableKey(_ root: URL, _ kind: ExoKind) -> String { kind.systemId + "|" + root.standardizedFileURL.path }

    // MARK: Infos from the catalogue

    /// The catalogue's facts as game info – shown before (and alongside) anything found online.
    static func info(for game: Game) -> GameInfo? {
        guard let entry = shared.match(for: game)?.entry else { return nil }
        return GameInfo(title: entry.title, summary: entry.notes.map(cleanNotes), year: entry.year,
                        developer: entry.developer, publisher: entry.publisher, genre: entry.genre,
                        players: entry.players, wikipediaURL: nil, facts: nil, stories: nil,
                        credits: entry.series.map { [GameCredit(label: "Series", value: $0)] }, wikidataId: nil, schema: nil)
    }

    /// Online info completed with the catalogue (the catalogue wins for the summary: eXo's notes fit the DOS release).
    static func merged(_ online: GameInfo?, for game: Game) -> GameInfo? {
        guard let exo = info(for: game) else { return online }
        guard var merged = online else { return exo }
        if let summary = exo.summary, !summary.isEmpty { merged.summary = summary }
        merged.year = merged.year ?? exo.year
        merged.developer = merged.developer ?? exo.developer
        merged.publisher = merged.publisher ?? exo.publisher
        merged.genre = merged.genre ?? exo.genre
        merged.players = merged.players ?? exo.players
        if merged.credits?.isEmpty ?? true { merged.credits = exo.credits }
        return merged
    }

    /// LaunchBox notes carry Windows line breaks and the odd HTML entity.
    static func cleanNotes(_ notes: String) -> String {
        notes.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\u{201C}")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
