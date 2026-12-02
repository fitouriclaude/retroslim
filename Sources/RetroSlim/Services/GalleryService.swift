import AppKit
import Foundation
import ImageIO

/// Bilder für die Spieldetails: bis zu fünf, vor allem Szenen aus dem Spiel, ohne Doppelte (Bild-Hash).
/// Quellen: libretro-Thumbnails (Snaps aller Fassungen), Wikimedia Commons (Wikidata-Bild, Suche),
/// SteamGridDB (Artwork). Titel- und Boxbild nur, wenn sonst nichts da ist. Einmal geladen, dauerhaft gecacht.
actor GalleryService {
    static let shared = GalleryService()
    static let limit = 5

    private var inFlight: [String: Task<[URL], Never>] = [:]

    static var root: URL { AppPaths.caches.appendingPathComponent("gallery-v3", isDirectory: true) }

    /// Alte Sammlungen einmal löschen (gallery-v2 enthielt Wikipedia-Bilder, die nicht gewünscht sind).
    private static let removeOld: Void = {
        try? FileManager.default.removeItem(at: AppPaths.caches.appendingPathComponent("gallery", isDirectory: true))
        try? FileManager.default.removeItem(at: AppPaths.caches.appendingPathComponent("gallery-v2", isDirectory: true))
    }()

    private static func folder(for game: Game) -> URL {
        let safe = game.stem.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: ":", with: "_")
        return root.appendingPathComponent(game.systemId, isDirectory: true).appendingPathComponent(safe, isDirectory: true)
    }

    /// Gespeicherte Bilder (ohne Netz) – `nil`, wenn noch nie gesucht wurde.
    static func stored(for game: Game) -> [URL]? {
        let index = folder(for: game).appendingPathComponent("index.json")
        guard let data = try? Data(contentsOf: index), let names = try? JSONDecoder().decode([String].self, from: data) else { return nil }
        let dir = folder(for: game)
        return names.map { dir.appendingPathComponent($0) }.filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    func images(for game: Game, system: SystemConfig, wikidataId: String?, sgdbKey: String) async -> [URL] {
        _ = Self.removeOld
        if let stored = Self.stored(for: game) { return stored }
        if let running = inFlight[game.id] { return await running.value }
        let task = Task<[URL], Never> {
            await Self.collect(game: game, system: system, wikidataId: wikidataId, sgdbKey: sgdbKey)
        }
        inFlight[game.id] = task
        let result = await task.value
        inFlight[game.id] = nil
        return result
    }

    func invalidate(_ game: Game) {
        try? FileManager.default.removeItem(at: Self.folder(for: game))
    }

    // MARK: Sammeln

    private static func collect(game: Game, system: SystemConfig, wikidataId: String?, sgdbKey: String) async -> [URL] {
        var kept: [(data: Data, hash: UInt64)] = []
        var networkOK = false

        func add(_ data: Data?) -> Bool {
            guard kept.count < limit, let data, CoverService.isImage(data), let hash = dHash(data) else { return false }
            if kept.contains(where: { hamming($0.hash, hash) <= 6 }) { return false }
            kept.append((data, hash))
            return true
        }

        // 1. Szenen aus dem Spiel: libretro-Snaps (auch anderer Fassungen/Regionen – oft andere Szenen)
        if let repo = system.libretroName {
            var names = await ThumbnailService.shared.candidates(for: game.stem, libretroName: repo)
            if names.isEmpty, game.title != game.stem {
                names = await ThumbnailService.shared.candidates(for: game.title, libretroName: repo)
            }
            if names.isEmpty { names = [CoverService.libretroName(game.stem)] }
            for name in names.prefix(6) where kept.count < limit {
                guard let url = ThumbnailService.rawURL(repo: repo, kind: .snap, name: name) else { continue }
                if let response = try? await CoverService.get(url) {
                    networkOK = true
                    if response.1 == 200 { _ = add(response.0) }
                }
            }
        }
        // 2. Wikimedia Commons: Bild des Wikidata-Eintrags, dann Screenshots per Suche
        if kept.count < limit, let id = wikidataId, let data = await wikidataImage(id) {
            networkOK = true
            _ = add(data)
        }
        if kept.count < limit {
            for data in await commonsScreenshots(title: game.title, max: limit - kept.count + 2) where kept.count < limit {
                networkOK = true
                _ = add(data)
            }
        }
        // 3. SteamGridDB-Artwork (breite Motive)
        if kept.count < limit, !sgdbKey.isEmpty {
            for data in await steamGridHeroes(title: game.title, key: sgdbKey) where kept.count < limit {
                networkOK = true
                _ = add(data)
            }
        }
        // 4. Nur wenn sonst nichts da ist: Titel- und Boxbild
        if kept.isEmpty {
            if let url = await CoverService.shared.artURL(for: game, system: system, kind: .title) { _ = add(try? Data(contentsOf: url)) }
            let box = CoverService.cacheFile(for: game)
            _ = add(try? Data(contentsOf: box))
        }

        let dir = folder(for: game)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var names: [String] = []
        for (i, item) in kept.enumerated() {
            let name = "bild-\(i + 1).img"
            if (try? item.data.write(to: dir.appendingPathComponent(name), options: .atomic)) != nil { names.append(name) }
        }
        // Ohne Netz nichts dauerhaft merken – dann wird beim nächsten Öffnen erneut gesucht
        if networkOK || !names.isEmpty, let json = try? JSONEncoder().encode(names) {
            try? json.write(to: dir.appendingPathComponent("index.json"), options: .atomic)
        }
        return names.map { dir.appendingPathComponent($0) }
    }

    private static func jsonObject(_ url: URL) async -> [String: Any]? {
        guard let response = try? await CoverService.get(url), response.1 == 200 else { return nil }
        return (try? JSONSerialization.jsonObject(with: response.0)) as? [String: Any]
    }

    /// Bild (P18) des Wikidata-Eintrags über Commons, verkleinert auf 1280 px.
    private static func wikidataImage(_ id: String) async -> Data? {
        var comps = URLComponents(string: "https://www.wikidata.org/w/api.php")
        comps?.queryItems = [.init(name: "action", value: "wbgetclaims"), .init(name: "entity", value: id),
                             .init(name: "property", value: "P18"), .init(name: "format", value: "json")]
        guard let url = comps?.url, let root = await jsonObject(url),
              let claims = (root["claims"] as? [String: Any])?["P18"] as? [[String: Any]],
              let snak = claims.first?["mainsnak"] as? [String: Any],
              let value = (snak["datavalue"] as? [String: Any])?["value"] as? String,
              let file = URL(string: "https://commons.wikimedia.org/wiki/Special:FilePath/\(CoverService.encode(value))?width=1280"),
              let response = try? await CoverService.get(file), response.1 == 200 else { return nil }
        return response.0
    }

    /// Screenshots auf Commons, deren Dateiname den Spieltitel enthält.
    private static func commonsScreenshots(title: String, max: Int) async -> [Data] {
        let key = title.normalizedKey
        guard key.count >= 3 else { return [] }
        var comps = URLComponents(string: "https://commons.wikimedia.org/w/api.php")
        comps?.queryItems = [
            .init(name: "action", value: "query"), .init(name: "format", value: "json"),
            .init(name: "generator", value: "search"), .init(name: "gsrnamespace", value: "6"),
            .init(name: "gsrsearch", value: "\"\(title)\" screenshot"), .init(name: "gsrlimit", value: "10"),
            .init(name: "prop", value: "imageinfo"), .init(name: "iiprop", value: "url|mime"), .init(name: "iiurlwidth", value: "1280"),
        ]
        guard let url = comps?.url, let root = await jsonObject(url),
              let pages = (root["query"] as? [String: Any])?["pages"] as? [String: Any] else { return [] }
        let sorted = pages.values.compactMap { $0 as? [String: Any] }
            .sorted { ($0["index"] as? Int ?? 99) < ($1["index"] as? Int ?? 99) }
        var result: [Data] = []
        for page in sorted where result.count < max {
            guard let name = page["title"] as? String, name.normalizedKey.contains(key),
                  let info = (page["imageinfo"] as? [[String: Any]])?.first,
                  (info["mime"] as? String ?? "").hasPrefix("image/"), !(info["mime"] as? String ?? "").contains("svg"),
                  let thumb = (info["thumburl"] as? String) ?? (info["url"] as? String),
                  let imageURL = URL(string: thumb),
                  let response = try? await CoverService.get(imageURL), response.1 == 200 else { continue }
            result.append(response.0)
        }
        return result
    }

    private struct SGDBSearch: Decodable { let data: [Item]; struct Item: Decodable { let id: Int } }
    private struct SGDBImages: Decodable { let data: [Item]; struct Item: Decodable { let url: String; let thumb: String? } }

    /// Breite Artwork-Motive („Heroes“) von SteamGridDB – höchstens zwei.
    private static func steamGridHeroes(title: String, key: String) async -> [Data] {
        let auth = ["Authorization": "Bearer \(key)"]
        guard let searchURL = URL(string: "https://www.steamgriddb.com/api/v2/search/autocomplete/\(CoverService.encode(title))"),
              let search = try? await CoverService.get(searchURL, headers: auth), search.1 == 200,
              let id = (try? JSONDecoder().decode(SGDBSearch.self, from: search.0))?.data.first?.id,
              let heroURL = URL(string: "https://www.steamgriddb.com/api/v2/heroes/game/\(id)?types=static&nsfw=false&humor=false"),
              let heroes = try? await CoverService.get(heroURL, headers: auth), heroes.1 == 200,
              let items = (try? JSONDecoder().decode(SGDBImages.self, from: heroes.0))?.data else { return [] }
        var result: [Data] = []
        for item in items.prefix(2) {
            guard let url = URL(string: item.thumb ?? item.url), let response = try? await CoverService.get(url), response.1 == 200 else { continue }
            result.append(response.0)
        }
        return result
    }

    // MARK: Bild-Hash

    /// Differenz-Hash (9×8 Graustufen): ähnliche Bilder (auch andere Größe/Kompression) ergeben fast gleiche Werte.
    static func dHash(_ data: Data) -> UInt64? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        let w = 9, h = 8
        var pixels = [UInt8](repeating: 0, count: w * h)
        let drawn: Bool = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return nil }
        var hash: UInt64 = 0
        var bit: UInt64 = 0
        for y in 0..<h {
            for x in 0..<(w - 1) {
                if pixels[y * w + x] > pixels[y * w + x + 1] { hash |= (1 << bit) }
                bit += 1
            }
        }
        return hash
    }

    static func hamming(_ a: UInt64, _ b: UInt64) -> Int { (a ^ b).nonzeroBitCount }

    /// Graustufen-Testbild mit kräftigem Verlauf (Selbsttest)
    static func testPattern(width: Int, height: Int) -> CGImage? {
        var pixels = [UInt8](repeating: 0, count: width * height)
        for y in 0..<height {
            for x in 0..<width {
                let v: Double = 128 + 120 * sin(Double(x) / Double(width) * 9.4 + Double(y) / Double(height) * 2.0)
                pixels[y * width + x] = UInt8(max(0, min(255, v)))
            }
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width,
                       space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    /// PNG-Daten eines Bildes (Selbsttest)
    static func pngData(_ image: CGImage, jpeg: Bool = false) -> Data? {
        let rep = NSBitmapImageRep(cgImage: image)
        return jpeg ? rep.representation(using: .jpeg, properties: [.compressionFactor: 0.5]) : rep.representation(using: .png, properties: [:])
    }
}
