import Foundation
import Observation

/// Ein frei verteiltes Homebrew-Spiel aus Homebrew Hub (gbdev / nesdev).
struct HomebrewGame: Codable, Identifiable, Hashable {
    var id: String { slug }
    var slug: String
    var title: String
    var platform: String
    var developer: String
    var description: String?
    var date: String?
    var tags: [String]
    var license: String?
    var website: String?
    /// Spieldatei (Dateiname im Eintrag)
    var file: String?
    var screenshots: [String]
    /// z. B. https://github.com/gbdev/database
    var baserepo: String

    /// Rohdaten-Adresse einer Datei dieses Eintrags auf GitHub
    func fileURL(_ name: String) -> URL? {
        guard let repo = URL(string: baserepo), repo.host == "github.com" else { return nil }
        let path = repo.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let encodedSlug = slug.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? slug
        let encodedName = name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? name
        return URL(string: "https://raw.githubusercontent.com/\(path)/master/entries/\(encodedSlug)/\(encodedName)")
    }

    var screenshotURLs: [URL] { screenshots.compactMap(fileURL) }
    /// Jahr aus Datumsangaben wie „2025-12-25“ oder „01-29-2016“
    var year: String? {
        guard let date, let range = date.range(of: "(19|20)[0-9]{2}", options: .regularExpression) else { return nil }
        return String(date[range])
    }

    /// Sortierschlüssel JJJJ-MM-TT, auch wenn das Datum anders geschrieben ist
    var sortDate: String {
        guard let date else { return "" }
        let parts = date.split(separator: "-").map(String.init)
        if parts.count == 3, parts[2].count == 4 { return "\(parts[2])-\(parts[0])-\(parts[1])" }
        return date
    }
}

/// Lädt den Homebrew-Katalog einmal, speichert ihn und holt Spiele per Klick in die Bibliothek.
@MainActor @Observable
final class HomebrewService {
    enum State: Equatable {
        case idle, loading
        case done(String)
        case failed(String)
    }

    private(set) var games: [HomebrewGame] = []
    private(set) var lastUpdate: Date?
    private(set) var isLoading = false
    private(set) var progress: Double = 0
    private(set) var error: String?
    /// Ergebnis der letzten Prüfung („3 neue Spiele“, „Alles aktuell“)
    private(set) var lastResult: String?
    /// Bei der letzten Prüfung neu hinzugekommene Spiele
    private(set) var newSlugs: [String] = []
    var states: [String: State] = [:]
    /// Erhöht sich nach jeder Installation (Ansichten prüfen neu)
    private(set) var revision = 0

    private static var cacheFile: URL { AppPaths.caches.appendingPathComponent("homebrew.json") }

    private struct Cache: Codable {
        var updated: Date
        var games: [HomebrewGame]
    }

    init() {
        if let data = try? Data(contentsOf: Self.cacheFile), let cache = try? JSONDecoder.news.decode(Cache.self, from: data) {
            games = cache.games
            lastUpdate = cache.updated
        }
    }

    // MARK: Katalog

    func loadIfNeeded(config: HomebrewConfig?) {
        guard let config, config.enabled, games.isEmpty else { return }
        refresh(config: config)
    }

    func refresh(config: HomebrewConfig?) {
        guard let config, config.enabled, !isLoading else { return }
        isLoading = true
        error = nil
        lastResult = nil
        progress = 0
        let known = Set(games.map(\.slug))
        Task {
            do {
                let first = try await Self.page(1, config: config)
                var all = first.games
                let total = max(1, first.pages)
                var done = 1
                progress = 1 / Double(total)
                // Weitere Seiten in Sechserpaketen parallel holen
                var next = 2
                while next <= total {
                    let batch = Array(next...min(next + 5, total))
                    next += 6
                    let results = await withTaskGroup(of: [HomebrewGame].self) { group -> [[HomebrewGame]] in
                        for page in batch {
                            group.addTask { (try? await Self.page(page, config: config).games) ?? [] }
                        }
                        var collected: [[HomebrewGame]] = []
                        for await games in group { collected.append(games) }
                        return collected
                    }
                    for games in results { all += games }
                    done += batch.count
                    progress = Double(done) / Double(total)
                }
                var seen = Set<String>()
                let fresh = all.filter { config.platforms[$0.platform] != nil && seen.insert($0.slug).inserted }
                guard !fresh.isEmpty else { throw SimpleError("keine Spiele erhalten") }
                games = fresh
                let added = known.isEmpty ? [] : fresh.filter { !known.contains($0.slug) }
                newSlugs = added.sorted { $0.sortDate > $1.sortDate }.map(\.slug)
                lastResult = known.isEmpty ? "\(fresh.count) Spiele geladen"
                    : (added.isEmpty ? "Alles aktuell" : (added.count == 1 ? "1 neues Spiel" : "\(added.count) neue Spiele"))
                lastUpdate = Date()
                save()
            } catch {
                self.error = "Homebrew Hub nicht erreichbar: \(error.localizedDescription)"
            }
            isLoading = false
        }
    }

    private func save() {
        guard let lastUpdate else { return }
        try? FileManager.default.createDirectory(at: AppPaths.caches, withIntermediateDirectories: true)
        if let data = try? JSONEncoder.news.encode(Cache(updated: lastUpdate, games: games)) {
            try? data.write(to: Self.cacheFile, options: .atomic)
        }
    }

    nonisolated static func page(_ number: Int, config: HomebrewConfig) async throws -> (games: [HomebrewGame], pages: Int) {
        guard var components = URLComponents(string: config.api) else { throw SimpleError("Ungültige Adresse") }
        components.queryItems = [URLQueryItem(name: "page_size", value: String(config.pageSize)),
                                 URLQueryItem(name: "page", value: String(number))]
        guard let url = components.url else { throw SimpleError("Ungültige Adresse") }
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.setValue("RetroSlim/1.0 (macOS)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw SimpleError("HTTP-Fehler") }
        return parse(data)
    }

    /// Liest eine Antwort von Homebrew Hub. Felder können unterschiedlich aussehen (Text, Objekt oder Liste).
    nonisolated static func parse(_ data: Data) -> (games: [HomebrewGame], pages: Int) {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return ([], 0) }
        let pages = object["page_total"] as? Int ?? 1
        let entries = object["entries"] as? [[String: Any]] ?? []
        let games: [HomebrewGame] = entries.compactMap { entry in
            guard let slug = entry["slug"] as? String, let title = entry["title"] as? String,
                  let platform = entry["platform"] as? String, let baserepo = entry["baserepo"] as? String,
                  (entry["typetag"] as? String ?? "game") == "game" else { return nil }
            let files = entry["files"] as? [[String: Any]] ?? []
            let playable = files.filter { ($0["playable"] as? Bool) ?? true && ($0["type"] as? String) != "manual" }
            let file = (playable.first { ($0["default"] as? Bool) == true } ?? playable.first)?["filename"] as? String
            guard let file, ["gb", "gbc", "gba", "nes", "zip"].contains((file as NSString).pathExtension.lowercased()) else { return nil }
            return HomebrewGame(slug: slug, title: title, platform: platform,
                                developer: names(entry["developer"]),
                                description: (entry["description"] as? String).map { HTMLText.plain($0, keepParagraphs: true) },
                                date: entry["date"] as? String,
                                tags: entry["tags"] as? [String] ?? [],
                                license: (entry["gameLicense"] as? String) ?? (entry["license"] as? String),
                                website: (entry["website"] as? String) ?? (entry["website"] as? [String])?.first,
                                file: file,
                                screenshots: entry["screenshots"] as? [String] ?? [],
                                baserepo: baserepo)
        }
        return (games, pages)
    }

    private nonisolated static func names(_ value: Any?) -> String {
        if let text = value as? String { return text }
        if let one = value as? [String: Any] { return one["name"] as? String ?? "" }
        if let many = value as? [Any] { return many.map { names($0) }.filter { !$0.isEmpty }.joined(separator: ", ") }
        return ""
    }

    // MARK: Auswahl

    func highlights(config: HomebrewConfig?) -> [HomebrewGame] {
        let wanted = config?.highlights ?? []
        let bySlug = Dictionary(games.map { ($0.slug, $0) }, uniquingKeysWith: { a, _ in a })
        return wanted.compactMap { bySlug[$0] }
    }

    /// Seit der letzten Prüfung neu im Katalog
    var newlyAdded: [HomebrewGame] {
        let bySlug = Dictionary(games.map { ($0.slug, $0) }, uniquingKeysWith: { a, _ in a })
        return newSlugs.compactMap { bySlug[$0] }
    }

    func newest(_ count: Int) -> [HomebrewGame] {
        Array(games.sorted { $0.sortDate > $1.sortDate }.prefix(count))
    }

    func games(platform: String, count: Int) -> [HomebrewGame] {
        Array(games.filter { $0.platform == platform }.sorted { $0.sortDate > $1.sortDate }.prefix(count))
    }

    // MARK: In die Bibliothek holen

    /// System-ID der App für ein Homebrew-Spiel (z. B. „GBC“ → „gbc“)
    func systemId(for game: HomebrewGame, config: AppConfig) -> String? { config.homebrew?.platforms[game.platform] }

    /// Ordner, in dem schon Spiele dieses Systems liegen (vom Bibliotheksscan) – sonst der Standardordner.
    var knownFolders: [String: URL] = [:]

    /// Zielordner: <ROM-Ordner des Systems>/Homebrew
    func destination(for game: HomebrewGame, config: AppConfig) -> URL? {
        guard let systemId = systemId(for: game, config: config),
              let system = config.systems.first(where: { $0.id == systemId }),
              let folder = knownFolders[systemId] ?? LibraryScanner.defaultFolderURL(for: system, libraryFolders: config.libraryFolders),
              let file = game.file else { return nil }
        return folder.appendingPathComponent("Homebrew", isDirectory: true).appendingPathComponent(file)
    }

    func isInstalled(_ game: HomebrewGame, config: AppConfig) -> Bool {
        _ = revision
        return destination(for: game, config: config).map { FileManager.default.fileExists(atPath: $0.path) } ?? false
    }

    func install(_ game: HomebrewGame, config: AppConfig, onDone: @escaping () -> Void) {
        guard states[game.slug] != .loading else { return }
        guard let target = destination(for: game, config: config), let file = game.file, let source = game.fileURL(file) else {
            states[game.slug] = .failed("Kein ROM-Ordner für dieses System eingerichtet.")
            return
        }
        states[game.slug] = .loading
        Task {
            do {
                let downloaded = try await EmulatorInstaller.download(source)
                defer { try? FileManager.default.removeItem(at: downloaded.deletingLastPathComponent()) }
                try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                if FileManager.default.fileExists(atPath: target.path) { try FileManager.default.removeItem(at: target) }
                try FileManager.default.moveItem(at: downloaded, to: target)
                states[game.slug] = .done("In deiner Bibliothek")
                revision += 1
                onDone()
            } catch {
                states[game.slug] = .failed(error.localizedDescription)
            }
        }
    }
}
