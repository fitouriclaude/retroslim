import Foundation

enum ArtKind: String, Sendable {
    case boxart = "Named_Boxarts"
    case snap = "Named_Snaps"
    case title = "Named_Titles"
}

/// Lädt Cover/Screenshots aus mehreren Quellen und cached sie unter ~/Library/Caches/RetroSlim.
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
        if covers.sources.contains("local"), let local = Self.localCover(for: game) { return local }
        return await cached(game: game, kind: .boxart) {
            await Self.fetchCover(game: game, system: system, covers: covers)
        }
    }

    /// Screenshot oder Titelbild (libretro-Thumbnails).
    func artURL(for game: Game, system: SystemConfig, kind: ArtKind) async -> URL? {
        await cached(game: game, kind: kind) {
            do { return (try await Self.libretro(game: game, system: system, kind: kind), false) } catch { return (nil, true) }
        }
    }

    private func cached(game: Game, kind: ArtKind, fetch: @escaping @Sendable () async -> (Data?, Bool)) async -> URL? {
        let file = Self.cacheFile(for: game, kind: kind)
        let miss = file.appendingPathExtension("miss")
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
            // Nur als „nicht gefunden“ merken, wenn das Netz funktioniert hat
            if !networkFailed { fm.createFile(atPath: miss.path, contents: Data()) }
            return nil
        }
        inFlight[key] = task
        let result = await task.value
        inFlight[key] = nil
        return result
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

    /// Bild mit gleichem Namen neben der ROM oder im Unterordner "covers"/"boxart".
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

    private static func fetchCover(game: Game, system: SystemConfig, covers: CoverConfig) async -> (Data?, Bool) {
        var networkFailed = false
        for source in covers.sources {
            do {
                let data: Data?
                switch source {
                case "libretro": data = try await libretro(game: game, system: system, kind: .boxart)
                case "steamgriddb": data = try await steamGridDB(game: game, key: covers.steamGridDBKey)
                case "screenscraper": data = try await screenScraper(game: game, system: system, cfg: covers.screenScraper)
                default: data = nil
                }
                if let data, isImage(data) { return (data, false) }
            } catch is URLError {
                networkFailed = true
            } catch {
                continue
            }
        }
        return (nil, networkFailed)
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

    /// libretro-thumbnails verwendet No-Intro/Redump-Namen; &*/:`<>?\| werden zu _.
    static func libretroName(_ stem: String) -> String {
        var name = stem
        for ch in ["&", "*", "/", ":", "`", "<", ">", "?", "\\", "|"] { name = name.replacingOccurrences(of: ch, with: "_") }
        return name
    }

    static func libretro(game: Game, system: SystemConfig, kind: ArtKind) async throws -> Data? {
        guard let repo = system.libretroName else { return nil }
        // 1. Treffer aus dem Archiv-Verzeichnis (tolerant gegenüber Region/Version), auch über den Titel
        var names = await ThumbnailService.shared.candidates(for: game.stem, libretroName: repo)
        if names.isEmpty, game.title != game.stem {
            names = await ThumbnailService.shared.candidates(for: game.title, libretroName: repo)
        }
        // 2. Ohne Verzeichnis: naheliegende Dateinamen direkt probieren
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
                    if code == 200, isImage(data) { return data }
                    if code == 200 || code == 404 { break } // Datei gibt es nicht – Ersatzserver nicht nötig
                } catch {
                    networkError = error
                }
            }
        }
        if let networkError { throw networkError }
        return nil
    }

    /// Alte „nicht gefunden“-Markierungen löschen (z. B. nach Serverausfall), damit neu gesucht wird.
    static func clearMisses() {
        let fm = FileManager.default
        guard let en = fm.enumerator(at: cacheRoot, includingPropertiesForKeys: nil) else { return }
        for case let url as URL in en where url.pathExtension == "miss" { try? fm.removeItem(at: url) }
    }

    private struct SGDBSearch: Decodable { let data: [Item]; struct Item: Decodable { let id: Int } }
    private struct SGDBGrids: Decodable { let data: [Item]; struct Item: Decodable { let url: String } }

    private static func steamGridDB(game: Game, key: String) async throws -> Data? {
        guard !key.isEmpty else { return nil }
        let auth = ["Authorization": "Bearer \(key)"]
        guard let searchURL = URL(string: "https://www.steamgriddb.com/api/v2/search/autocomplete/\(encode(game.title))") else { return nil }
        let (searchData, code) = try await get(searchURL, headers: auth)
        guard code == 200, let id = try JSONDecoder().decode(SGDBSearch.self, from: searchData).data.first?.id,
              let gridURL = URL(string: "https://www.steamgriddb.com/api/v2/grids/game/\(id)?dimensions=600x900,342x482,660x930&types=static")
        else { return nil }
        let (gridData, gridCode) = try await get(gridURL, headers: auth)
        guard gridCode == 200, let imageString = try JSONDecoder().decode(SGDBGrids.self, from: gridData).data.first?.url,
              let imageURL = URL(string: imageString) else { return nil }
        let (image, imageCode) = try await get(imageURL)
        return imageCode == 200 ? image : nil
    }

    private static func screenScraper(game: Game, system: SystemConfig, cfg: ScreenScraperConfig) async throws -> Data? {
        guard !cfg.devId.isEmpty, let systemId = system.screenScraperId,
              var comps = URLComponents(string: "https://api.screenscraper.fr/api2/jeuInfos.php") else { return nil }
        comps.queryItems = [
            .init(name: "devid", value: cfg.devId), .init(name: "devpassword", value: cfg.devPassword),
            .init(name: "softname", value: "RetroLauncher"), .init(name: "output", value: "json"),
            .init(name: "ssid", value: cfg.user), .init(name: "sspassword", value: cfg.password),
            .init(name: "systemeid", value: String(systemId)), .init(name: "romtype", value: "rom"),
            .init(name: "romnom", value: game.fileName),
        ]
        guard let url = comps.url else { return nil }
        let (data, code) = try await get(url)
        guard code == 200,
              let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let response = root["response"] as? [String: Any],
              let jeu = response["jeu"] as? [String: Any],
              let medias = jeu["medias"] as? [[String: Any]] else { return nil }
        let boxes = medias.filter { ($0["type"] as? String) == "box-2D" }
        let regionOrder = ["de", "eu", "wor", "us", "ss", "jp"]
        let best = boxes.min { a, b in
            (regionOrder.firstIndex(of: a["region"] as? String ?? "") ?? 99) < (regionOrder.firstIndex(of: b["region"] as? String ?? "") ?? 99)
        }
        guard let urlString = best?["url"] as? String, let imageURL = URL(string: urlString) else { return nil }
        let (image, imageCode) = try await get(imageURL)
        return imageCode == 200 ? image : nil
    }

    static func isImage(_ data: Data) -> Bool {
        let b = [UInt8](data.prefix(12))
        guard b.count >= 4 else { return false }
        if b[0] == 0x89, b[1] == 0x50, b[2] == 0x4E, b[3] == 0x47 { return true }               // PNG
        if b[0] == 0xFF, b[1] == 0xD8 { return true }                                               // JPEG
        if b.count >= 12, b[0] == 0x52, b[1] == 0x49, b[8] == 0x57, b[9] == 0x45 { return true }   // WEBP
        if b[0] == 0x47, b[1] == 0x49, b[2] == 0x46 { return true }                                 // GIF
        if b[0] == 0x42, b[1] == 0x4D { return true }                                               // BMP (Homebrew-Screenshots)
        return false
    }
}
