import AppKit
import SwiftUI

/// Homebrew for Super Nintendo, Mega Drive and Atari 2600 from the Retrobrews collection on GitHub
/// (github.com/retrobrews). Every game there was approved by its maker for sharing in that project; the app only
/// downloads it from there for the player. Hand-picked list: ports and fan games of other companies' games
/// (Tetris, Rick Dangerous, Donkey Kong, Halo …) are left out on purpose – only the makers' own games.
struct RetrobrewsGame: Identifiable, Hashable, Codable, Sendable {
    var id: String { repo + "/" + stem }
    var repo: String         // "snes-games"
    var stem: String         // file name without extension
    var romFile: String      // "astrohawk.smc"
    var title: String
    var developer: String?
    var year: String?
    var summary: String?
    var shot: String?        // file name of the picture

    var platform: String { Retrobrews.platform(repo) }
    var systemId: String { Retrobrews.systemId(repo) }
    func fileURL(_ name: String) -> URL? {
        URL(string: "https://raw.githubusercontent.com/retrobrews/\(repo)/master/\(name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? name)")
    }
    var shotURL: URL? { shot.flatMap(fileURL) }
    /// The maker's own text file (details and licence)
    var infoURL: URL? { URL(string: "https://github.com/retrobrews/\(repo)/blob/master/\(stem).txt") }
}

@MainActor @Observable
final class Retrobrews {
    static let shared = Retrobrews()
    enum State: Equatable { case idle, loading, failed(String) }

    /// Curated per collection (file stems). Left out: ports/clones of other companies' games and parodies of their
    /// brands, duplicates of games we already get elsewhere (Mega Cheril Perils → Internet Archive).
    nonisolated static let curated: [(repo: String, stems: [String])] =
        (CatalogStore.load("free-curated", as: FreeCuratedCatalog.self)?.retrobrews ?? []).map { ($0.repo, $0.stems) }

    /// Games of the curated list that the collection's gamelist.xml doesn't describe (file, title, maker, year).
    nonisolated static let missingFromList: [String: [String: (rom: String, title: String, developer: String, year: String?)]] =
        (CatalogStore.load("free-curated", as: FreeCuratedCatalog.self)?.retrobrewsMissing ?? [:])
            .mapValues { games in games.mapValues { ($0.rom, $0.title, $0.developer, $0.year) } }

    nonisolated static func platform(_ repo: String) -> String {
        switch repo { case "snes-games": return "SNES"; case "md-games": return "MD"; default: return "2600" }
    }
    nonisolated static func systemId(_ repo: String) -> String {
        switch repo { case "snes-games": return "snes"; case "md-games": return "megadrive"; default: return "atari2600" }
    }

    private(set) var games: [RetrobrewsGame] = []
    private(set) var isLoading = false
    private(set) var states: [String: State] = [:]
    private(set) var revision = 0
    @ObservationIgnored var knownFolders: [String: URL] = [:]
    @ObservationIgnored private var loaded = false

    private static var cacheFile: JSONFileStore<Cache> { .cache("retrobrews-v1.json") }
    private struct Cache: Codable { var updated: Date; var games: [RetrobrewsGame] }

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
            var found: [RetrobrewsGame] = []
            for entry in Self.curated {
                guard let url = URL(string: "https://raw.githubusercontent.com/retrobrews/\(entry.repo)/master/gamelist.xml"),
                      let reply = try? await CoverService.get(url), reply.1 == 200,
                      let xml = String(data: reply.0, encoding: .utf8) ?? String(data: reply.0, encoding: .isoLatin1) else { continue }
                found += Self.parse(xml, repo: entry.repo, allowed: entry.stems)
            }
            if !found.isEmpty {
                games = found
                Self.cacheFile.save(Cache(updated: Date(), games: found))
            }
            isLoading = false
        }
    }

    /// EmulationStation gamelist.xml → games of the curated list (in list order).
    nonisolated static func parse(_ xml: String, repo: String, allowed: [String]) -> [RetrobrewsGame] {
        let ns = xml as NSString
        guard let block = try? NSRegularExpression(pattern: "<game>(.*?)</game>", options: [.dotMatchesLineSeparators]) else { return [] }
        func tag(_ name: String, _ text: String) -> String? {
            guard let re = try? NSRegularExpression(pattern: "<\(name)>(.*?)</\(name)>", options: [.dotMatchesLineSeparators]),
                  let m = re.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) else { return nil }
            let value = ArchiveGames.plain((text as NSString).substring(with: m.range(at: 1)))
                .replacingOccurrences(of: "&apos;", with: "'").replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">")
            return value.isEmpty ? nil : value
        }
        func file(_ path: String?) -> String? {
            guard var p = path else { return nil }
            if p.hasPrefix("./") { p.removeFirst(2) }
            return p.isEmpty ? nil : p
        }
        var byStem: [String: RetrobrewsGame] = [:]
        for m in block.matches(in: xml, range: NSRange(location: 0, length: ns.length)) {
            let text = ns.substring(with: m.range(at: 1))
            guard let rom = file(tag("path", text)) else { continue }
            let stem = (rom as NSString).deletingPathExtension
            guard allowed.contains(stem), byStem[stem] == nil else { continue }
            let year = tag("releasedate", text).map { String($0.prefix(4)) }.flatMap { y -> String? in (Int(y) ?? 0) > 1970 ? y : nil }
            let developer = tag("developer", text).flatMap { $0.uppercased() == "HOMEBREW ROM" ? nil : $0 }
            byStem[stem] = RetrobrewsGame(repo: repo, stem: stem, romFile: rom, title: tag("name", text) ?? stem,
                                          developer: developer, year: year, summary: tag("desc", text), shot: file(tag("image", text)))
        }
        for stem in allowed where byStem[stem] == nil {
            guard let known = missingFromList[repo]?[stem] else { continue }
            byStem[stem] = RetrobrewsGame(repo: repo, stem: stem, romFile: known.rom, title: known.title, developer: known.developer,
                                          year: known.year, summary: nil, shot: stem + ".png")
        }
        return allowed.compactMap { byStem[$0] }
    }

    // MARK: Install

    func destination(for game: RetrobrewsGame, config: AppConfig) -> URL? {
        guard let system = config.systems.first(where: { $0.id == game.systemId }),
              let folder = knownFolders[game.systemId] ?? LibraryScanner.defaultFolderURL(for: system, libraryFolders: config.libraryFolders)
        else { return nil }
        let safe = game.title.components(separatedBy: CharacterSet(charactersIn: "/:\\?%*|\"<>")).joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
        var ext = (game.romFile as NSString).pathExtension.lowercased()
        if game.repo == "atari2600-games" && ext == "bin" { ext = "a26" }   // unique extension: never mistaken for another system
        return folder.appendingPathComponent("Homebrew", isDirectory: true).appendingPathComponent("\(safe).\(ext)")
    }

    func isInstalled(_ game: RetrobrewsGame, config: AppConfig) -> Bool {
        _ = revision
        return destination(for: game, config: config).map { FileManager.default.fileExists(atPath: $0.path) } ?? false
    }

    func libraryGame(for game: RetrobrewsGame, library: LibraryStore, config: AppConfig) -> Game? {
        guard let target = destination(for: game, config: config) else { return nil }
        let path = target.resolvingSymlinksInPath().path
        return library.allGames.first { $0.systemId == game.systemId && $0.url.resolvingSymlinksInPath().path == path }
    }

    func standIn(for game: RetrobrewsGame, config: AppConfig) -> Game? {
        guard let target = destination(for: game, config: config) else { return nil }
        return Game(id: target.path, url: target, title: game.title, fileName: target.lastPathComponent,
                    stem: target.deletingPathExtension().lastPathComponent, systemId: game.systemId, size: 0,
                    baseDir: target.deletingLastPathComponent())
    }

    func install(_ game: RetrobrewsGame, config: AppConfig, onDone: @escaping () -> Void) {
        guard states[game.id] != .loading else { return }
        guard let target = destination(for: game, config: config), let source = game.fileURL(game.romFile),
              let standIn = standIn(for: game, config: config) else {
            states[game.id] = .failed("No ROM folder set up for this system.")
            return
        }
        states[game.id] = .loading
        Task {
            do {
                let downloaded = try await EmulatorInstaller.download(source, meterKey: "rb-" + game.id)
                defer { try? FileManager.default.removeItem(at: downloaded.deletingLastPathComponent()) }
                try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                if FileManager.default.fileExists(atPath: target.path) { try FileManager.default.removeItem(at: target) }
                try FileManager.default.moveItem(at: downloaded, to: target)
                if let cover = await Self.coverData(game) { try? ManualCover.set(cover, for: standIn) }
                states[game.id] = .idle
                revision += 1
                onDone()
            } catch {
                states[game.id] = .failed(error.localizedDescription)
            }
        }
    }

    func remove(_ game: RetrobrewsGame, config: AppConfig) {
        guard let target = destination(for: game, config: config) else { return }
        try? FileManager.default.trashItem(at: target, resultingItemURL: nil)
        revision += 1
    }

    /// Box front built from the game's picture (same “Homebrew Edition” look as the other homebrew sources).
    nonisolated static func coverData(_ game: RetrobrewsGame) async -> Data? {
        let file = AppPaths.caches.appendingPathComponent("retrobrews-covers", isDirectory: true)
            .appendingPathComponent(game.repo + "-" + game.stem + "-v2.png")
        if let cached = try? Data(contentsOf: file) { return cached }
        var shot: CGImage?
        if let url = game.shotURL, let reply = try? await CoverService.get(url), reply.1 == 200 {
            shot = NSBitmapImageRep(data: reply.0)?.cgImage
        }
        let stand = HomebrewGame(slug: game.id, title: game.title, platform: game.platform, developer: game.developer ?? "",
                                 description: nil, date: game.year, tags: [], license: nil, website: nil, file: nil,
                                 screenshots: [], baserepo: "")
        // picture failed: no cover, try again next time
        guard shot != nil || game.shotURL == nil, let data = HomebrewCoverMaker.render(stand, shot: shot) else { return nil }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
        return data
    }
}

// MARK: - Views

/// Cover built from the game's picture, on the system's 3D box.
struct RetrobrewsCover: View {
    @Environment(ConfigStore.self) private var store
    let game: RetrobrewsGame
    @State private var image: NSImage?
    @State private var boxed = false

    var body: some View {
        ZStack {
            if let image {
                Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: boxed ? 0 : 6, style: .continuous))
                    .shadow(color: .black.opacity(boxed ? 0 : 0.35), radius: 10, y: 6)
                    .transition(.opacity)
            } else {
                CoverPlaceholderArt(title: game.title)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .task(id: game.id) { await load() }
    }

    private func load() async {
        guard let data = await Retrobrews.coverData(game), let made = NSImage(data: data), !Task.isCancelled else { return }
        let key = "rb-" + game.repo + "-" + game.stem
        if Theme.boxes3D, let cg = NSBitmapImageRep(data: data)?.cgImage {
            let name: String = store.system(game.systemId)?.name ?? game.platform
            let art = BoxArtwork(id: key, front: cg, back: nil, spine: nil, form: BoxForm.form(for: game.systemId),
                                 title: game.title, systemName: name, plastic: nil, hasCover: true, stamp: "rb2-" + key, systemId: game.systemId)
            if let rendered = await BoxSnapshotter.shared.image(for: art, systemId: game.systemId, gameId: key) {
                boxed = true
                withAnimation(.easeOut(duration: 0.25)) { image = rendered }
                return
            }
        }
        withAnimation(.easeOut(duration: 0.25)) { image = made }
    }
}
