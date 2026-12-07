import Foundation
import AppKit

enum ArtKind: String, Sendable {
    case boxart = "Named_Boxarts"
    case snap = "Named_Snaps"
    case title = "Named_Titles"
}

/// Loads covers/screenshots from several sources and caches them in ~/Library/Caches/RetroSlim.
actor CoverService {
    static let shared = CoverService()

    private var inFlight: [String: Task<URL?, Never>] = [:]

    static var cacheRoot: URL { AppPaths.caches.appendingPathComponent("covers", isDirectory: true) }

    static func cacheFile(for game: Game, kind: ArtKind = .boxart) -> URL {
        let safe = game.stem.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: ":", with: "_")
        let suffix = kind == .boxart ? "" : "-\(kind.rawValue)"
        return cacheRoot.appendingPathComponent(game.systemId, isDirectory: true).appendingPathComponent(safe + suffix + ".img")
    }

    func coverURL(for game: Game, system: SystemConfig, covers: CoverConfig) async -> URL? {
        if let manual = ManualCover.url(for: game) { return manual }   // chosen by the user: always wins
        if Self.hasOwnArt(game) { Self.refreshHomebrewCache(game) }
        if covers.sources.contains("local"), let local = Self.localCover(for: game) { return local }
        return await cached(game: game, kind: .boxart) {
            await Self.fetchCover(game: game, system: system, covers: covers)
        }
    }

    /// Screenshot or title screen (libretro thumbnails).
    func artURL(for game: Game, system: SystemConfig, kind: ArtKind) async -> URL? {
        await cached(game: game, kind: kind) {
            await Self.fetchArt(game: game, system: system, kind: kind)
        }
    }

    private func cached(game: Game, kind: ArtKind, fetch: @escaping @Sendable () async -> (Data?, Bool)) async -> URL? {
        let file = Self.cacheFile(for: game, kind: kind)
        // Games with their own pictures (Homebrew Hub, free catalogues) keep their “not found” apart: misses
        // remembered before their catalogue was known must not hide them.
        let miss = file.appendingPathExtension(Self.hasOwnArt(game) ? "ownmiss" : "miss")
        let fm = FileManager.default
        if fm.fileExists(atPath: file.path) { return file }
        if fm.fileExists(atPath: miss.path) { return nil }
        let key = "\(game.id)#\(kind.rawValue)"
        if let running = inFlight[key] { return await running.value }

        let task = Task<URL?, Never> {
            let (data, networkFailed) = await fetch()
            let fm = FileManager.default
            try? fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            if let data, Self.isImage(data) {
                do { try data.write(to: file, options: .atomic); return file } catch { return nil }
            }
            // Only remember as “not found” if the network worked
            if !networkFailed { fm.createFile(atPath: miss.path, contents: Data()) }
            return nil
        }
        inFlight[key] = task
        let result = await task.value
        inFlight[key] = nil
        return result
    }

    /// Homebrew games cached before generated covers existed (screenshot or “not found”): look again once.
    private static func refreshHomebrewCache(_ game: Game) {
        let file = cacheFile(for: game)
        let marker = file.appendingPathExtension("own7")
        let fm = FileManager.default
        guard !fm.fileExists(atPath: marker.path) else { return }
        try? fm.removeItem(at: file)
        try? fm.removeItem(at: file.appendingPathExtension("miss"))
        try? fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        fm.createFile(atPath: marker.path, contents: Data())
    }

    func invalidate(_ game: Game) {
        for kind in [ArtKind.boxart, .snap, .title] {
            let file = Self.cacheFile(for: game, kind: kind)
            try? FileManager.default.removeItem(at: file)
            try? FileManager.default.removeItem(at: file.appendingPathExtension("miss"))
        }
    }

    func clearAll() {
        try? FileManager.default.removeItem(at: Self.cacheRoot)
        try? FileManager.default.removeItem(at: GalleryService.root)
    }

    static func cacheSize() -> Int64 {
        guard let en = FileManager.default.enumerator(at: AppPaths.caches, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        var total: Int64 = 0
        for case let url as URL in en { total += Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
        return total
    }

    // MARK: - Quellen

    /// Image with the same name next to the ROM or in the subfolder "covers"/"boxart".
    static func localCover(for game: Game) -> URL? {
        let dir = game.baseDir
        for folder in [dir, dir.appendingPathComponent("covers"), dir.appendingPathComponent("boxart")] {
            for ext in ["png", "jpg", "jpeg", "webp"] {
                let candidate = folder.appendingPathComponent("\(game.stem).\(ext)")
                if FileManager.default.fileExists(atPath: candidate.path) { return candidate }
            }
        }
        return nil
    }

    /// Cover: every source in the set order, then (as a last resort) a title screen or screenshot from libretro.
    private static func fetchCover(game: Game, system: SystemConfig, covers: CoverConfig) async -> (Data?, Bool) {
        // Homebrew: a cover built from the game's own Homebrew Hub screenshot (before name searches,
        // which would find commercial games with similar titles)
        // eXo collections bring their own box scans
        if let local = ExoMedia.image(for: game, types: ExoMedia.coverTypes), let data = try? Data(contentsOf: local) {
            return (data, false)
        }
        if let entry = HomebrewArtIndex.entry(for: game) {
            // no picture right now: don't remember a miss and don't search by name either
            return (await HomebrewCoverMaker.data(for: entry), true)
        }
        // Free games from other sources (SMS Power!, Retrobrews, Internet Archive): their own art
        if let entry = FreeArtIndex.entry(for: game) {
            return (await entry.cover(), true)
        }
        var networkFailed = false
        for source in covers.sources where source != "local" {
            let (data, failed) = await firstImage(from: source, game: game, system: system, kind: .boxart, covers: covers)
            if failed { networkFailed = true }
            if let data { return (data, false) }
        }
        if covers.sources.contains("libretro") {
            for kind in [ArtKind.title, .snap] {
                let (data, failed) = await firstImage(from: "libretro", game: game, system: system, kind: kind, covers: covers)
                if failed { networkFailed = true }
                if let data { return (data, false) }
            }
        }
        return (nil, networkFailed)
    }

    /// Screenshot / title screen: libretro first, LaunchBox only when its index already exists (never starts a download here).
    static func hasOwnArt(_ game: Game) -> Bool {
        HomebrewArtIndex.entry(for: game) != nil || FreeArtIndex.entry(for: game) != nil
            || ExoMedia.image(for: game, types: ExoMedia.shotTypes) != nil
    }

    /// In-game picture of a homebrew or free game from its own catalogue entry.
    private static func ownShot(game: Game, kind: ArtKind) async -> Data? {
        if kind != .boxart, let local = ExoMedia.image(for: game, types: kind == .title ? ExoMedia.titleTypes : ExoMedia.shotTypes),
           let data = try? Data(contentsOf: local) {
            return data
        }
        if let entry = HomebrewArtIndex.entry(for: game) {
            if kind == .title, let url = entry.screenshotURLs.first, let (data, code) = try? await get(url), code == 200, isImage(data) {
                return data
            }
            guard let best = await HomebrewCoverMaker.shots(for: entry).first else { return nil }
            let rep = NSBitmapImageRep(cgImage: best)
            return rep.representation(using: .png, properties: [:])
        }
        if let url = FreeArtIndex.entry(for: game)?.shot, let (data, code) = try? await get(url), code == 200, isImage(data) {
            return data
        }
        return nil
    }

    private static func fetchArt(game: Game, system: SystemConfig, kind: ArtKind) async -> (Data?, Bool) {
        if let own = await ownShot(game: game, kind: kind) { return (own, false) }
        let covers = CoverConfig(sources: [], steamGridDBKey: "")
        var networkFailed = false
        var ids = ["libretro"]
        if await LaunchBoxIndex.shared.isReady { ids.append("launchbox") }
        for id in ids {
            let (data, failed) = await firstImage(from: id, game: game, system: system, kind: kind, covers: covers)
            if failed { networkFailed = true }
            if let data { return (data, false) }
        }
        return (nil, networkFailed)
    }

    /// First usable image of one source. Second value: the network failed (so “not found” must not be remembered).
    private static func firstImage(from id: String, game: Game, system: SystemConfig, kind: ArtKind, covers: CoverConfig) async -> (Data?, Bool) {
        guard let provider = ArtworkRegistry.provider(id) else { return (nil, false) }
        var networkFailed = false
        do {
            for candidate in try await provider.candidates(for: game, system: system, kind: kind, config: covers).prefix(3) {
                if let data = candidate.data, isImage(data) { return (data, false) }
                do {
                    let (data, code) = try await get(candidate.url)
                    if code == 200, isImage(data) { return (data, false) }
                } catch is URLError {
                    networkFailed = true
                } catch {
                    continue
                }
            }
        } catch is URLError {
            networkFailed = true
        } catch {
            return (nil, false)
        }
        return (nil, networkFailed)
    }

    /// All box art options from the enabled sources (for “Choose from sources…”).
    func variants(for game: Game, system: SystemConfig, covers: CoverConfig) async -> [ArtworkCandidate] {
        var result: [ArtworkCandidate] = []
        var seen = Set<URL>()
        for source in covers.sources where source != "local" {
            guard let provider = ArtworkRegistry.provider(source) else { continue }
            let found = (try? await provider.candidates(for: game, system: system, kind: .boxart, config: covers)) ?? []
            for candidate in found where seen.insert(candidate.url).inserted { result.append(candidate) }
        }
        return result
    }

    /// Once after the source list changed: forget old “not found” marks so the new sources get a chance.
    @discardableResult
    static func migrateSourcesIfNeeded() -> Bool {
        let key = "artworkSourcesVersion"
        guard UserDefaults.standard.integer(forKey: key) < 2 else { return false }
        clearMisses()
        EnrichmentService.attemptedFile.remove()
        UserDefaults.standard.set(2, forKey: key)
        return true
    }

    static func get(_ url: URL, headers: [String: String] = [:]) async throws -> (Data, Int) {
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue("RetroSlim/5.2 (https://github.com/fitouriclaude/retroslim; personal game launcher)", forHTTPHeaderField: "User-Agent")
        for (k, v) in headers { request.setValue(v, forHTTPHeaderField: k) }
        let (data, response) = try await URLSession.shared.data(for: request)
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    private static let pathAllowed: CharacterSet = {
        var set = CharacterSet.urlPathAllowed
        set.remove(charactersIn: "/?#&+;=")
        return set
    }()

    static func encode(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: pathAllowed) ?? s }

    /// libretro-thumbnails uses No-Intro/Redump names; &*/:`<>?\| become _.
    static func libretroName(_ stem: String) -> String {
        var name = stem
        for ch in ["&", "*", "/", ":", "`", "<", ">", "?", "\\", "|"] { name = name.replacingOccurrences(of: ch, with: "_") }
        return name
    }

    static func libretro(game: Game, system: SystemConfig, kind: ArtKind) async throws -> Data? {
        try await libretroFetch(game: game, system: system, kind: kind)?.data
    }

    static func libretroFetch(game: Game, system: SystemConfig, kind: ArtKind) async throws -> (data: Data, url: URL)? {
        guard let repo = system.libretroName else { return nil }
        // 1. Hit from the archive index (tolerant of region/version), also via the title
        var names = await ThumbnailService.shared.candidates(for: game.stem, libretroName: repo)
        if names.isEmpty, game.title != game.stem {
            names = await ThumbnailService.shared.candidates(for: game.title, libretroName: repo)
        }
        // 2. Without an index: try obvious file names directly
        if names.isEmpty {
            let base = libretroName(game.stem)
            names = [base]
            let noDisc = base.replacingOccurrences(of: #"\s*\((Disc|CD) ?\d+( of \d+)?\)"#, with: "", options: .regularExpression)
            if noDisc != base { names.append(noDisc) }
            if !base.contains("(") { names += ["(USA)", "(Europe)", "(World)"].map { "\(base) \($0)" } }
        }
        var networkError: Error?
        for name in names.prefix(4) {
            for url in [ThumbnailService.rawURL(repo: repo, kind: kind, name: name), ThumbnailService.legacyURL(repo: repo, kind: kind, name: name)].compactMap({ $0 }) {
                do {
                    let (data, code) = try await get(url)
                    if code == 200, isImage(data) { return (data, url) }
                    if code == 200 || code == 404 { break } // the file doesn't exist – no fallback server needed
                } catch {
                    networkError = error
                }
            }
        }
        if let networkError { throw networkError }
        return nil
    }

    /// Delete old “not found” markers (e.g. after a server outage) so the search runs again.
    static func clearMisses() {
        let fm = FileManager.default
        guard let en = fm.enumerator(at: cacheRoot, includingPropertiesForKeys: nil) else { return }
        for case let url as URL in en where url.pathExtension == "miss" { try? fm.removeItem(at: url) }
    }

    static func isImage(_ data: Data) -> Bool {
        let b = [UInt8](data.prefix(12))
        guard b.count >= 4 else { return false }
        if b[0] == 0x89, b[1] == 0x50, b[2] == 0x4E, b[3] == 0x47 { return true }               // PNG
        if b[0] == 0xFF, b[1] == 0xD8 { return true }                                               // JPEG
        if b.count >= 12, b[0] == 0x52, b[1] == 0x49, b[8] == 0x57, b[9] == 0x45 { return true }   // WEBP
        if b[0] == 0x47, b[1] == 0x49, b[2] == 0x46 { return true }                                 // GIF
        if b[0] == 0x42, b[1] == 0x4D { return true }                                               // BMP (homebrew screenshots)
        return false
    }
}
