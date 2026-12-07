import AppKit
import SwiftUI

/// Homebrew for Master System and Game Gear from SMS Power! – the authors publish their games there and the site
/// hosts the downloads. The list is read from the site's homebrew index; details (download, picture, text) per game.
struct SMSPowerGame: Identifiable, Hashable, Codable, Sendable {
    var id: String          // page name, e.g. "DragonBlaster-SMS"
    var title: String
    var platform: String    // "SMS" or "GG"
    var author: String?
    var year: String?
    var thumb: String?      // absolute URL
    var systemId: String { platform == "GG" ? "gamegear" : "mastersystem" }
    var pageURL: URL? { URL(string: "https://www.smspower.org/Homebrew/\(id)") }
}

struct SMSPowerDetail: Codable, Sendable {
    var zip: String
    var shot: String?
    var summary: String?
}

@MainActor @Observable
final class SMSPowerHomebrew {
    static let shared = SMSPowerHomebrew()
    enum State: Equatable { case idle, loading, failed(String) }

    private(set) var games: [SMSPowerGame] = []
    private(set) var isLoading = false
    private(set) var states: [String: State] = [:]
    private(set) var details: [String: SMSPowerDetail] = [:]
    private(set) var revision = 0
    @ObservationIgnored var knownFolders: [String: URL] = [:]
    @ObservationIgnored private var loaded = false

    private static var cacheFile: JSONFileStore<Cache> { .cache("smspower-v3.json") }
    private struct Cache: Codable { var updated: Date; var games: [SMSPowerGame]; var details: [String: SMSPowerDetail] }

    private init() {}

    func loadIfNeeded() {
        guard !loaded else { return }
        loaded = true
        if let cache = Self.cacheFile.load() {
            games = cache.games
            details = cache.details
            if Date().timeIntervalSince(cache.updated) < 14 * 86_400 { return }
        }
        refresh()
    }

    func refresh() {
        guard !isLoading else { return }
        isLoading = true
        Task {
            async let sms = Self.list("SMS")
            async let gg = Self.list("GG")
            let found = (await sms) + (await gg)
            if !found.isEmpty {
                // Site order = newest release first (SMS first, then Game Gear)
                games = found
                save()
            }
            isLoading = false
        }
    }

    private func save() {
        Self.cacheFile.save(Cache(updated: Date(), games: games, details: details))
    }

    // MARK: Parsing (tolerant: links, pictures and dates of the index page)

    nonisolated static func list(_ platform: String) async -> [SMSPowerGame] {
        guard let url = URL(string: "https://www.smspower.org/Homebrew/Index?q=$:Platform=\(platform)%20$:Type=Game%20order=-$:Released"),
              let reply = try? await CoverService.get(url), reply.1 == 200,
              let html = String(data: reply.0, encoding: .utf8) ?? String(data: reply.0, encoding: .isoLatin1) else { return [] }
        return parseIndex(html, platform: platform)
    }

    nonisolated static func parseIndex(_ html: String, platform: String) -> [SMSPowerGame] {
        let ns = html as NSString
        guard let anchor = try? NSRegularExpression(pattern: "<a[^>]*href=['\"][^'\"]*?Homebrew/([A-Za-z0-9_]+-\(platform))['\"][^>]*>(.*?)</a>",
                                                    options: [.dotMatchesLineSeparators, .caseInsensitive]),
              let imgRE = try? NSRegularExpression(pattern: "<img[^>]*src=['\"]([^'\"]+)['\"]", options: .caseInsensitive),
              let yearRE = try? NSRegularExpression(pattern: "\\b\\d{1,2}\\s+(?:Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[a-z]*\\s+((?:19|20)\\d\\d)\\b") else { return [] }
        var order: [String] = []
        var titles: [String: String] = [:]
        var thumbs: [String: String] = [:]
        var years: [String: String] = [:]
        let matches = anchor.matches(in: html, range: NSRange(location: 0, length: ns.length))
        for (i, m) in matches.enumerated() {
            let name = ns.substring(with: m.range(at: 1))
            let inner = ns.substring(with: m.range(at: 2))
            if !order.contains(name) { order.append(name) }
            if let img = imgRE.firstMatch(in: inner, range: NSRange(location: 0, length: (inner as NSString).length)) {
                var src = (inner as NSString).substring(with: img.range(at: 1))
                if src.hasPrefix("/") { src = "https://www.smspower.org" + src }
                thumbs[name] = src
            } else {
                let text = ArchiveGames.plain(inner).trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty, titles[name] == nil { titles[name] = text }
            }
            // The date follows the entry, before the next link
            let start = m.range.location + m.range.length
            let end = i + 1 < matches.count ? matches[i + 1].range.location : min(ns.length, start + 600)
            if end > start, years[name] == nil,
               let y = yearRE.firstMatch(in: html, range: NSRange(location: start, length: min(end - start, 600))) {
                years[name] = ns.substring(with: y.range(at: 1))
            }
        }
        return order.map { name in
            var title = titles[name] ?? spaced(String(name.dropLast(platform.count + 1)))
            var author: String?
            // “2048 [Sanqui]” → title “2048”, author “Sanqui”
            if title.hasSuffix("]"), let r = title.range(of: " [", options: .backwards) {
                author = String(title[r.upperBound...].dropLast())
                title = String(title[..<r.lowerBound])
            }
            return SMSPowerGame(id: name, title: title, platform: platform, author: author, year: nil, thumb: thumbs[name])
        }
    }

    /// “DragonBlaster” → “Dragon Blaster”
    nonisolated static func spaced(_ s: String) -> String {
        var out = ""
        for (i, c) in s.enumerated() {
            if i > 0, c.isUppercase, let last = out.last, last.isLowercase { out.append(" ") }
            out.append(c)
        }
        return out
    }

    /// Download link, picture and text of one game (loaded when it's opened or fetched).
    func detail(for game: SMSPowerGame) async -> SMSPowerDetail? {
        if let known = details[game.id] { return known }
        guard let url = game.pageURL, let reply = try? await CoverService.get(url), reply.1 == 200,
              let html = String(data: reply.0, encoding: .utf8) ?? String(data: reply.0, encoding: .isoLatin1) else { return nil }
        guard let found = Self.parseDetail(html) else { return nil }
        details[game.id] = found
        save()
        return found
    }

    nonisolated static func parseDetail(_ html: String) -> SMSPowerDetail? {
        let ns = html as NSString
        func all(_ pattern: String) -> [String] {
            guard let re = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return [] }
            return re.matches(in: html, range: NSRange(location: 0, length: ns.length)).map { ns.substring(with: $0.range(at: 1)) }
        }
        func absolute(_ s: String) -> String { s.hasPrefix("/") ? "https://www.smspower.org" + s : s }
        let zips = all("href=['\"]([^'\"]*uploads/Homebrew/[^'\"]+\\.zip)['\"]").filter { !$0.lowercased().contains("-src") }
        guard let zip = zips.first else { return nil }
        let shots = all("src=['\"]([^'\"]*uploads/Homebrew/[^'\"]+\\.(?:png|gif|jpg))['\"]")
        var summary: String?
        if let meta = all("<meta[^>]*name=['\"]description['\"][^>]*content=['\"]([^'\"]{40,})['\"]").first {
            summary = ArchiveGames.plain(meta)
        } else {
            let paragraphs = all("<p[^>]*>(.*?)</p>").map(ArchiveGames.plain).filter { $0.count > 60 }
            if let first = paragraphs.first { summary = first }
        }
        return SMSPowerDetail(zip: absolute(zip), shot: shots.first.map(absolute), summary: summary)
    }

    // MARK: Install

    func destination(for game: SMSPowerGame, config: AppConfig, ext: String? = nil) -> URL? {
        guard let system = config.systems.first(where: { $0.id == game.systemId }),
              let folder = knownFolders[game.systemId] ?? LibraryScanner.defaultFolderURL(for: system, libraryFolders: config.libraryFolders)
        else { return nil }
        let safe = game.title.components(separatedBy: CharacterSet(charactersIn: "/:\\?%*|\"<>")).joined(separator: " ")
        return folder.appendingPathComponent("Homebrew", isDirectory: true)
            .appendingPathComponent("\(safe).\(ext ?? (game.platform == "GG" ? "gg" : "sms"))")
    }

    func isInstalled(_ game: SMSPowerGame, config: AppConfig) -> Bool {
        _ = revision
        return destination(for: game, config: config).map { FileManager.default.fileExists(atPath: $0.path) } ?? false
    }

    func libraryGame(for game: SMSPowerGame, library: LibraryStore, config: AppConfig) -> Game? {
        guard let target = destination(for: game, config: config) else { return nil }
        let path = target.resolvingSymlinksInPath().path
        return library.allGames.first { $0.systemId == game.systemId && $0.url.resolvingSymlinksInPath().path == path }
    }

    func standIn(for game: SMSPowerGame, config: AppConfig) -> Game? {
        guard let target = destination(for: game, config: config) else { return nil }
        return Game(id: target.path, url: target, title: game.title, fileName: target.lastPathComponent,
                    stem: target.deletingPathExtension().lastPathComponent, systemId: game.systemId, size: 0,
                    baseDir: target.deletingLastPathComponent())
    }

    func install(_ game: SMSPowerGame, config: AppConfig, onDone: @escaping () -> Void) {
        guard states[game.id] != .loading else { return }
        guard let target = destination(for: game, config: config), let standIn = standIn(for: game, config: config) else {
            states[game.id] = .failed("No ROM folder set up for this system.")
            return
        }
        states[game.id] = .loading
        Task {
            do {
                guard let detail = await detail(for: game), let source = URL(string: detail.zip) else {
                    throw SimpleError("No download found on SMS Power!.")
                }
                let downloaded = try await EmulatorInstaller.download(source, meterKey: "smsp-" + game.id)
                let temp = downloaded.deletingLastPathComponent()
                defer { try? FileManager.default.removeItem(at: temp) }
                let unpacked = temp.appendingPathComponent("unpacked", isDirectory: true)
                try FileManager.default.createDirectory(at: unpacked, withIntermediateDirectories: true)
                // Unpacking runs off the main thread (ditto is waited for)
                let files: [URL] = try await Task.detached(priority: .userInitiated) {
                    try FreeAdventures.extract(downloaded, into: unpacked)
                    return (FileManager.default.enumerator(at: unpacked, includingPropertiesForKeys: nil)?.allObjects as? [URL]) ?? []
                }.value
                let wanted: Set<String> = game.platform == "GG" ? ["gg", "sms"] : ["sms", "sg"]
                guard let rom = files.first(where: { wanted.contains($0.pathExtension.lowercased()) }) else {
                    throw SimpleError("The download has no \(game.platform) file.")
                }
                try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                if FileManager.default.fileExists(atPath: target.path) { try FileManager.default.removeItem(at: target) }
                try FileManager.default.moveItem(at: rom, to: target)
                if let cover = await Self.coverData(game, detail: detail) { try? ManualCover.set(cover, for: standIn) }
                states[game.id] = .idle
                revision += 1
                onDone()
            } catch {
                states[game.id] = .failed(error.localizedDescription)
            }
        }
    }

    func remove(_ game: SMSPowerGame, config: AppConfig) {
        guard let target = destination(for: game, config: config) else { return }
        try? FileManager.default.trashItem(at: target, resultingItemURL: nil)
        revision += 1
    }

    /// Box front built from the game's picture (same look as the Homebrew Hub covers).
    nonisolated static func coverData(_ game: SMSPowerGame, detail: SMSPowerDetail?) async -> Data? {
        let file = AppPaths.caches.appendingPathComponent("smspower-covers", isDirectory: true).appendingPathComponent(game.id + "-v4.png")
        if let cached = try? Data(contentsOf: file) { return cached }
        var shot: CGImage?
        for string in [detail?.shot, game.thumb].compactMap({ $0 }) {
            if let url = URL(string: string), let reply = try? await CoverService.get(url), reply.1 == 200,
               let image = NSBitmapImageRep(data: reply.0)?.cgImage {
                shot = image
                break
            }
        }
        let stand = HomebrewGame(slug: game.id, title: game.title, platform: game.platform, developer: game.author ?? "",
                                 description: nil, date: game.year, tags: [], license: nil, website: nil, file: nil,
                                 screenshots: [], baserepo: "")
        // no picture yet (site slow or down): no cover, try again next time
        guard shot != nil, let data = HomebrewCoverMaker.render(stand, shot: shot) else { return nil }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
        return data
    }
}

// MARK: - Views

/// Cover built from the game's picture, on the system's 3D box.
struct SMSPowerCover: View {
    @Environment(ConfigStore.self) private var store
    let game: SMSPowerGame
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
        guard let data = await SMSPowerHomebrew.coverData(game, detail: SMSPowerHomebrew.shared.details[game.id]),
              let made = NSImage(data: data), !Task.isCancelled else { return }
        if Theme.boxes3D, let cg = NSBitmapImageRep(data: data)?.cgImage {
            let name: String = store.system(game.systemId)?.name ?? game.platform
            let art = BoxArtwork(id: "smsp-\(game.id)", front: cg, back: nil, spine: nil, form: BoxForm.form(for: game.systemId),
                                 title: game.title, systemName: name, plastic: nil, hasCover: true, stamp: "smsp4-\(game.id)", systemId: game.systemId)
            if let rendered = await BoxSnapshotter.shared.image(for: art, systemId: game.systemId, gameId: "smsp-\(game.id)") {
                boxed = true
                withAnimation(.easeOut(duration: 0.25)) { image = rendered }
                return
            }
        }
        withAnimation(.easeOut(duration: 0.25)) { image = made }
    }
}
