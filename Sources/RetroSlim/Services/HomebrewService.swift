import Foundation
import Observation

/// A freely distributed homebrew game from Homebrew Hub (gbdev / nesdev).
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
    /// Game file (file name in the entry)
    var file: String?
    var screenshots: [String]
    /// z. B. https://github.com/gbdev/database
    var baserepo: String

    /// Raw URL of a file of this entry on GitHub
    func fileURL(_ name: String) -> URL? {
        guard let repo = URL(string: baserepo), repo.host == "github.com" else { return nil }
        let path = repo.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let encodedSlug = slug.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? slug
        let encodedName = name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? name
        return URL(string: "https://raw.githubusercontent.com/\(path)/master/entries/\(encodedSlug)/\(encodedName)")
    }

    var screenshotURLs: [URL] { screenshots.compactMap(fileURL) }
    /// Year from dates like “2025-12-25” or “01-29-2016”
    var year: String? {
        guard let date, let range = date.range(of: "(19|20)[0-9]{2}", options: .regularExpression) else { return nil }
        return String(date[range])
    }

    /// Sort key YYYY-MM-DD, even if the date is written differently
    var sortDate: String {
        guard let date else { return "" }
        let parts = date.split(separator: "-").map(String.init)
        if parts.count == 3, parts[2].count == 4 { return "\(parts[2])-\(parts[0])-\(parts[1])" }
        return date
    }
}

/// Loads the homebrew catalog once, stores it and fetches games into the library with one click.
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
    /// Result of the last check (“3 new games”, “All up to date”)
    private(set) var lastResult: String?
    /// Games added in the last check
    private(set) var newSlugs: [String] = []
    var states: [String: State] = [:]
    /// Increases after every install (views check again)
    private(set) var revision = 0

    private static var cacheFile: JSONFileStore<Cache> { .cache("homebrew.json", dates: .iso8601) }

    private struct Cache: Codable {
        var updated: Date
        var games: [HomebrewGame]
    }

    init() {
        if let cache = Self.cacheFile.load() {
            games = cache.games
            lastUpdate = cache.updated
        }
        HomebrewArtIndex.register(games)
    }

    /// The game as it would lie in the library once installed (for covers and 3D boxes before installing).
    func libraryStandIn(for game: HomebrewGame, config: AppConfig) -> Game? {
        guard let target = destination(for: game, config: config), let systemId = systemId(for: game, config: config) else { return nil }
        return Game(id: target.path, url: target, title: game.title, fileName: target.lastPathComponent,
                    stem: target.deletingPathExtension().lastPathComponent, systemId: systemId, size: 0,
                    baseDir: target.deletingLastPathComponent())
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
                // Fetch further pages in parallel, six at a time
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
                guard !fresh.isEmpty else { throw SimpleError("no games received") }
                games = fresh
                HomebrewArtIndex.register(fresh)
                let added = known.isEmpty ? [] : fresh.filter { !known.contains($0.slug) }
                newSlugs = added.sorted { $0.sortDate > $1.sortDate }.map(\.slug)
                lastResult = known.isEmpty ? "\(fresh.count) games loaded"
                    : (added.isEmpty ? "All up to date" : (added.count == 1 ? "1 new game" : "\(added.count) new games"))
                lastUpdate = Date()
                save()
            } catch {
                self.error = "Homebrew Hub unreachable: \(error.localizedDescription)"
            }
            isLoading = false
        }
    }

    private func save() {
        guard let lastUpdate else { return }
        Self.cacheFile.save(Cache(updated: lastUpdate, games: games))
    }

    nonisolated static func page(_ number: Int, config: HomebrewConfig) async throws -> (games: [HomebrewGame], pages: Int) {
        guard var components = URLComponents(string: config.api) else { throw SimpleError("Invalid address") }
        components.queryItems = [URLQueryItem(name: "page_size", value: String(config.pageSize)),
                                 URLQueryItem(name: "page", value: String(number))]
        guard let url = components.url else { throw SimpleError("Invalid address") }
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.setValue("RetroSlim/1.0 (macOS)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw SimpleError("HTTP error") }
        return parse(data)
    }

    /// Reads a Homebrew Hub response. Fields can look different (text, object or list).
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

    func newest(_ count: Int) -> [HomebrewGame] {
        Array(games.sorted { $0.sortDate > $1.sortDate }.prefix(count))
    }

    func games(platform: String, count: Int) -> [HomebrewGame] {
        Array(games.filter { $0.platform == platform }.sorted { $0.sortDate > $1.sortDate }.prefix(count))
    }

    // MARK: Fetch into the library

    /// The app's system ID for a homebrew game (e.g. “GBC” → “gbc”)
    func systemId(for game: HomebrewGame, config: AppConfig) -> String? { config.homebrew?.platforms[game.platform] }

    /// Folder that already holds games of this system (from the library scan) – otherwise the default folder.
    var knownFolders: [String: URL] = [:]

    /// Target folder: <system's ROM folder>/Homebrew
    func destination(for game: HomebrewGame, config: AppConfig) -> URL? {
        guard let systemId = systemId(for: game, config: config),
              let system = config.systems.first(where: { $0.id == systemId }),
              let folder = knownFolders[systemId] ?? LibraryScanner.defaultFolderURL(for: system, libraryFolders: config.libraryFolders),
              let file = game.file else { return nil }
        // Some entries name their file with a folder (“files/orion-gb.gb”): the game lies flat in “Homebrew”,
        // unless an earlier version already put it in the subfolder.
        let base = folder.appendingPathComponent("Homebrew", isDirectory: true)
        let nested = base.appendingPathComponent(file)
        let flat = base.appendingPathComponent((file as NSString).lastPathComponent)
        return nested != flat && FileManager.default.fileExists(atPath: nested.path) ? nested : flat
    }

    func isInstalled(_ game: HomebrewGame, config: AppConfig) -> Bool {
        _ = revision
        return destination(for: game, config: config).map { FileManager.default.fileExists(atPath: $0.path) } ?? false
    }

    /// Moves the downloaded file to the Trash (saves and settings stay).
    func remove(_ game: HomebrewGame, config: AppConfig) {
        guard let target = destination(for: game, config: config) else { return }
        try? FileManager.default.trashItem(at: target, resultingItemURL: nil)
        states[game.slug] = nil
        revision += 1
    }

    func install(_ game: HomebrewGame, config: AppConfig, onDone: @escaping () -> Void) {
        guard states[game.slug] != .loading else { return }
        guard let target = destination(for: game, config: config), let file = game.file, let source = game.fileURL(file) else {
            states[game.slug] = .failed("No ROM folder set up for this system.")
            return
        }
        states[game.slug] = .loading
        Task {
            do {
                let downloaded = try await EmulatorInstaller.download(source, meterKey: "hb-" + game.slug)
                defer { try? FileManager.default.removeItem(at: downloaded.deletingLastPathComponent()) }
                try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                if FileManager.default.fileExists(atPath: target.path) { try FileManager.default.removeItem(at: target) }
                try FileManager.default.moveItem(at: downloaded, to: target)
                states[game.slug] = .done("In your library")
                revision += 1
                onDone()
            } catch {
                states[game.slug] = .failed(error.localizedDescription)
            }
        }
    }
}
