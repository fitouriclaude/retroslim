import Foundation

/// Local index of the LaunchBox Games Database (free, no key).
/// The database is one daily-updated archive (Metadata.zip). It is downloaded once, streamed through an XML
/// parser and reduced to the systems RetroSlim knows: game name → database id → image file names.
/// The big XML is deleted right after parsing; only small per-system files stay in the cache.
actor LaunchBoxIndex {
    static let shared = LaunchBoxIndex()

    struct Entry: Codable, Sendable { let f: String; let t: String; let r: String }
    struct Platform: Codable, Sendable {
        var names: [String: Int] = [:]
        var images: [Int: [Entry]] = [:]
        /// Community rating (0–5) and number of votes per database id (index format 2).
        var ratings: [Int: [Double]]? = nil
    }
    /// Bumped when the stored index gains fields (2: community ratings) → rebuilt once.
    private static let format = "{\"v\":2}"

    private static let archive = "https://gamesdb.launchbox-app.com/Metadata.zip"
    private static let imageHost = "https://images.launchbox-app.com/"
    private static let maxAge: TimeInterval = 45 * 24 * 3600

    private var platforms: [String: Platform] = [:]
    private var building: Task<Bool, Error>?
    private var failedThisSession = false

    static var folder: URL { AppPaths.caches.appendingPathComponent("launchbox", isDirectory: true) }
    private static var readyFile: URL { folder.appendingPathComponent("ready.json") }

    /// True when the index exists (never starts a download).
    var isReady: Bool { Self.isFresh }

    private static var isFresh: Bool {
        guard let date = (try? FileManager.default.attributesOfItem(atPath: readyFile.path))?[.modificationDate] as? Date,
              (try? String(contentsOf: readyFile, encoding: .utf8)) == format else { return false }
        return Date().timeIntervalSince(date) < maxAge
    }

    private static func slug(_ platform: String) -> String { platform.normalizedKey }

    func clear() {
        platforms = [:]
        try? FileManager.default.removeItem(at: Self.folder)
    }

    // MARK: Lookup

    func images(game: Game, platform: String, kind: ArtKind) async throws -> [URL] {
        guard try await ensureReady(), let index = load(platform) else { return [] }
        var keys = [ThumbnailService.key(game.stem), ThumbnailService.key(game.title)]
        let noDisc = game.title.replacingOccurrences(of: #"\s*[\(\[]?(Disc|CD) ?\d+[\)\]]?"#, with: "", options: [.regularExpression, .caseInsensitive])
        keys.append(ThumbnailService.key(noDisc))
        for key in keys where !key.isEmpty {
            if let id = index.names[key] { return urls(for: id, in: index, kind: kind, romName: game.stem) }
        }
        return []
    }

    func images(databaseID: Int, platform: String, kind: ArtKind, romName: String) async throws -> [URL] {
        guard try await ensureReady(), let index = load(platform) else { return [] }
        return urls(for: databaseID, in: index, kind: kind, romName: romName)
    }

    /// Community rating (0–5) with its vote count. Builds the index once if it is missing or older than format 2.
    func rating(game: Game, platform: String) async -> (value: Double, votes: Int)? {
        guard (try? await ensureReady()) == true, let index = load(platform), let id = databaseID(game: game, in: index),
              let pair = index.ratings?[id], pair.count == 2 else { return nil }
        return (pair[0], Int(pair[1]))
    }

    private func databaseID(game: Game, in index: Platform) -> Int? {
        var keys = [ThumbnailService.key(game.stem), ThumbnailService.key(game.title)]
        let noDisc = game.title.replacingOccurrences(of: #"\s*[\(\[]?(Disc|CD) ?\d+[\)\]]?"#, with: "", options: [.regularExpression, .caseInsensitive])
        keys.append(ThumbnailService.key(noDisc))
        for key in keys where !key.isEmpty {
            if let id = index.names[key] { return id }
        }
        return nil
    }

    /// One image of a given type (e.g. "Box - Back", "Box - Spine"). Never starts the big download.
    func extraImage(game: Game, platform: String, type: String) -> URL? {
        guard Self.isFresh, let index = load(platform) else { return nil }
        var keys = [ThumbnailService.key(game.stem), ThumbnailService.key(game.title)]
        let noDisc = game.title.replacingOccurrences(of: #"\s*[\(\[]?(Disc|CD) ?\d+[\)\]]?"#, with: "", options: [.regularExpression, .caseInsensitive])
        keys.append(ThumbnailService.key(noDisc))
        for key in keys where !key.isEmpty {
            guard let id = index.names[key], let all = index.images[id] else { continue }
            var order = Self.regionOrder
            if game.stem.contains("Europe") { order.insert("Europe", at: 0) }
            if game.stem.contains("Japan") { order.insert("Japan", at: 0) }
            if game.stem.contains("USA") { order.insert("North America", at: 0) }
            let picked = all.filter { $0.t == type }.min { (order.firstIndex(of: $0.r) ?? 50) < (order.firstIndex(of: $1.r) ?? 50) }
            guard let entry = picked else { return nil }
            let path = entry.f.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? entry.f
            return URL(string: Self.imageHost + path)
        }
        return nil
    }

    private static let regionOrder = ["North America", "United States", "World", "Europe", "United Kingdom", "Germany", "Japan"]

    private func urls(for id: Int, in index: Platform, kind: ArtKind, romName: String) -> [URL] {
        guard let all = index.images[id] else { return [] }
        let types: [String]
        switch kind {
        case .boxart: types = ["Box - Front", "Box - Front - Reconstructed"]
        case .snap: types = ["Screenshot - Gameplay"]
        case .title: types = ["Screenshot - Game Title"]
        }
        // Region from the ROM name first, then the usual order
        var order = Self.regionOrder
        if romName.contains("Europe") { order.insert("Europe", at: 0) }
        if romName.contains("Japan") { order.insert("Japan", at: 0) }
        if romName.contains("USA") { order.insert("North America", at: 0) }
        func rank(_ entry: Entry) -> Int { (types.firstIndex(of: entry.t) ?? 9) * 100 + (order.firstIndex(of: entry.r) ?? 50) }
        let picked = all.filter { types.contains($0.t) }.sorted { rank($0) < rank($1) }
        return picked.prefix(6).compactMap { entry in
            let path = entry.f.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? entry.f
            return URL(string: Self.imageHost + path)
        }
    }

    private func load(_ platform: String) -> Platform? {
        if let cached = platforms[platform] { return cached }
        let file = Self.folder.appendingPathComponent(Self.slug(platform) + ".json")
        guard let index = JSONFileStore<Platform>(file).load() else { return nil }
        platforms[platform] = index
        return index
    }

    // MARK: Build

    /// Makes sure the index exists. The first call downloads and parses (a few minutes, once); later calls return at once.
    /// Network problems are thrown (no “not found” is remembered); other failures switch the source off for this session.
    private func ensureReady() async throws -> Bool {
        if Self.isFresh { return true }
        if failedThisSession { return false }
        if let running = building { return try await running.value }
        let task = Task<Bool, Error> { try await Self.build() }
        building = task
        defer { building = nil }
        do {
            let ok = try await task.value
            if ok { platforms = [:] } else { failedThisSession = true }
            return ok
        } catch let error as URLError {
            throw error
        } catch {
            failedThisSession = true
            return false
        }
    }

    private static func build() async throws -> Bool {
        let fm = FileManager.default
        guard let remote = URL(string: archive) else { return false }
        let work = fm.temporaryDirectory.appendingPathComponent("retroslim-launchbox", isDirectory: true)
        try? fm.removeItem(at: work)
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: work) }

        var request = URLRequest(url: remote, timeoutInterval: 180)
        request.setValue("RetroSlim (https://github.com/fitouriclaude/retroslim; personal game launcher)", forHTTPHeaderField: "User-Agent")
        let (downloaded, response) = try await URLSession.shared.download(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { return false }
        let zip = work.appendingPathComponent("Metadata.zip")
        try fm.moveItem(at: downloaded, to: zip)

        let wanted = Set(DefaultConfig.make().systems.compactMap { $0.launchBoxPlatform })
        let result: [String: Platform]? = await Task.detached(priority: .utility) { () -> [String: Platform]? in
            guard unzip(zip, into: work) else { return nil }
            let xml = work.appendingPathComponent("Metadata.xml")
            guard fm.fileExists(atPath: xml.path) else { return nil }
            return parse(xml, wanted: wanted)
        }.value
        guard let result, !result.isEmpty else { return false }

        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        for (platform, index) in result {
            try encoder.encode(index).write(to: folder.appendingPathComponent(slug(platform) + ".json"), options: .atomic)
        }
        try Data(format.utf8).write(to: readyFile, options: .atomic)
        return true
    }

    private static func unzip(_ zip: URL, into dir: URL) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        process.arguments = ["-o", "-q", zip.path, "Metadata.xml", "-d", dir.path]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return false }
        process.waitUntilExit()
        return process.terminationStatus == 0
    }

    private static func parse(_ xml: URL, wanted: Set<String>) -> [String: Platform] {
        let collector = Collector(wanted: wanted)
        for pass in 0..<2 {
            guard let stream = InputStream(url: xml) else { break }
            collector.imagesOnly = pass == 1
            if pass == 1 { collector.dropImages() }
            let parser = XMLParser(stream: stream)
            parser.delegate = collector
            parser.parse()
            // Single pass is enough when all games came before the first image (the usual file layout)
            if !collector.gameAfterImage { break }
        }
        return collector.result
    }

    /// Streams Metadata.xml: <Game>, <GameAlternateName> and <GameImage> records.
    private final class Collector: NSObject, XMLParserDelegate {
        let wanted: Set<String>
        var imagesOnly = false
        var gameAfterImage = false
        var result: [String: Platform] = [:]
        private var platformOfGame: [Int: String] = [:]
        private var seenImage = false

        private var record = ""
        private var field = ""
        private var text = ""
        private var values: [String: String] = [:]

        init(wanted: Set<String>) { self.wanted = wanted }

        /// Second pass re-reads all images, so forget those from the first pass.
        func dropImages() {
            for platform in Array(result.keys) { result[platform]?.images = [:] }
        }

        private static let records: Set<String> = ["Game", "GameAlternateName", "GameImage"]
        /// Only these fields are kept (the descriptions are long and not needed)
        private static let fields: Set<String> = ["Name", "Platform", "DatabaseID", "AlternateName", "FileName", "Type", "Region",
                                                       "CommunityRating", "CommunityRatingCount"]

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
            if Self.records.contains(name) {
                record = name
                values.removeAll(keepingCapacity: true)
            } else if !record.isEmpty {
                field = Self.fields.contains(name) ? name : ""
                text = ""
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if !field.isEmpty { text += string }
        }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            if name == record {
                finish(record)
                record = ""
                field = ""
            } else if name == field {
                if !record.isEmpty { values[field] = text }
                field = ""
            }
        }

        private func finish(_ kind: String) {
            switch kind {
            case "Game":
                if imagesOnly { return }
                if seenImage { gameAfterImage = true }
                guard let platform = values["Platform"], wanted.contains(platform),
                      let name = values["Name"], let id = Int(values["DatabaseID"] ?? "") else { return }
                platformOfGame[id] = platform
                if let rating = Double(values["CommunityRating"] ?? ""), rating > 0,
                   let votes = Double(values["CommunityRatingCount"] ?? ""), votes > 0 {
                    // mutate in place (a copy per game would make parsing quadratic)
                    if result[platform] == nil { result[platform] = Platform() }
                    if result[platform]!.ratings == nil { result[platform]!.ratings = [:] }
                    result[platform]!.ratings![id] = [rating, votes]
                }
                let key = ThumbnailService.key(name)
                if !key.isEmpty, result[platform, default: Platform()].names[key] == nil {
                    result[platform, default: Platform()].names[key] = id
                }
            case "GameAlternateName":
                if imagesOnly { return }
                guard let id = Int(values["DatabaseID"] ?? ""), let platform = platformOfGame[id],
                      let alt = values["AlternateName"] else { return }
                let key = ThumbnailService.key(alt)
                if !key.isEmpty, result[platform, default: Platform()].names[key] == nil {
                    result[platform, default: Platform()].names[key] = id
                }
            case "GameImage":
                seenImage = true
                guard let id = Int(values["DatabaseID"] ?? ""), let platform = platformOfGame[id],
                      let file = values["FileName"], let type = values["Type"] else { return }
                guard type.hasPrefix("Box - ") || type == "Screenshot - Gameplay" || type == "Screenshot - Game Title"
                    || type == "Cart - Front" || type == "Clear Logo" else { return }
                result[platform, default: Platform()].images[id, default: []].append(Entry(f: file, t: type, r: values["Region"] ?? ""))
            default:
                break
            }
        }
    }
}
