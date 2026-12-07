import Foundation

/// Game info without an API key: Wikidata (year, developer, publisher, genre, game mode) + Wikipedia summary.
/// Results are stored permanently in Application Support/RetroSlim/metadata.
actor MetadataService {
    static let shared = MetadataService()

    private var inFlight: [String: Task<GameInfo?, Never>] = [:]

    static var root: URL { AppPaths.support.appendingPathComponent("metadata", isDirectory: true) }

    static func file(for game: Game) -> URL {
        let safe = game.stem.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: ":", with: "_")
        return root.appendingPathComponent(game.systemId, isDirectory: true).appendingPathComponent(safe + ".json")
    }

    private final class Box { let info: GameInfo; init(_ info: GameInfo) { self.info = info } }
    private static let memo = NSCache<NSString, Box>()
    /// Games without stored info – saves repeated file access while scrolling
    private static let absent = NSCache<NSString, NSNumber>()

    /// Only from local storage (instant, no network), with an in-memory cache.
    /// The app is English only: texts from other Wikipedias (older entries) are hidden until reloaded.
    static func englishOnly(_ info: GameInfo) -> GameInfo {
        guard let url = info.wikipediaURL, !url.contains("://en.") else { return info }
        var clean = info
        clean.summary = nil
        clean.facts = []
        clean.stories = []
        clean.wikipediaURL = nil
        return clean
    }

    /// Stored info, completed with the eXo catalogue for games from an eXo collection (offline, always there).
    static func stored(for game: Game) -> GameInfo? {
        ExoLibrary.merged(storedOnline(for: game), for: game)
    }

    private static func storedOnline(for game: Game) -> GameInfo? {
        if let hit = memo.object(forKey: game.id as NSString) { return hit.info }
        if absent.object(forKey: game.id as NSString) != nil { return nil }
        guard var info = JSONFileStore<GameInfo>(file(for: game)).load() else {
            absent.setObject(1, forKey: game.id as NSString)
            return nil
        }
        info = englishOnly(info)
        memo.setObject(Box(info), forKey: game.id as NSString)
        return info
    }

    /// Newest record layout (4: backstory per topic)
    static let schema = 4

    func info(for game: Game, system: SystemConfig, language: String, minSchema: Int = 2) async -> GameInfo? {
        let file = Self.file(for: game)
        let miss = file.appendingPathExtension("miss")
        if let stored = Self.stored(for: game), (stored.schema ?? 1) >= minSchema { return stored }
        if FileManager.default.fileExists(atPath: miss.path) { return nil }
        if let running = inFlight[game.id] { return await running.value }

        let task = Task<GameInfo?, Never> {
            do {
                let info = try await Self.lookup(game: game, system: system, language: language)
                try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                if let info {
                    JSONFileStore<GameInfo>(file).saveNow(info)
                    Self.memo.setObject(Box(info), forKey: game.id as NSString)
                    Self.absent.removeObject(forKey: game.id as NSString)
                } else {
                    FileManager.default.createFile(atPath: miss.path, contents: Data())
                }
                return info
            } catch {
                return Self.stored(for: game) // network error: keep existing info, try again later
            }
        }
        inFlight[game.id] = task
        let result = await task.value
        inFlight[game.id] = nil
        return ExoLibrary.merged(result, for: game)
    }

    func invalidate(_ game: Game) {
        Self.memo.removeObject(forKey: game.id as NSString)
        Self.absent.removeObject(forKey: game.id as NSString)
        let file = Self.file(for: game)
        try? FileManager.default.removeItem(at: file)
        try? FileManager.default.removeItem(at: file.appendingPathExtension("miss"))
    }

    /// Delete “nothing found” markers so the search runs again.
    static func clearMisses() {
        let fm = FileManager.default
        guard let en = fm.enumerator(at: root, includingPropertiesForKeys: nil) else { return }
        for case let url as URL in en where url.pathExtension == "miss" { try? fm.removeItem(at: url) }
    }

    func clearAll() {
        Self.memo.removeAllObjects()
        Self.absent.removeAllObjects()
        try? FileManager.default.removeItem(at: Self.root)
    }

    // MARK: - Abfrage

    private static let videoGameClasses: Set<String> = ["Q7889", "Q4393107", "Q1755420", "Q21125433"]

    static func searchTerm(_ game: Game) -> String {
        (game.title.isEmpty ? LibraryScanner.cleanTitle(game.stem) : game.title)
            .replacingOccurrences(of: " - ", with: ": ")
            .trimmingCharacters(in: .whitespaces)
    }

    static func lookup(game: Game, system: SystemConfig, language: String) async throws -> GameInfo? {
        let term = searchTerm(game)
        guard !term.isEmpty else { return nil }

        // 1. Find candidates
        var ids: [String] = []
        for query in [term, term.components(separatedBy: ":").first ?? term] where !query.isEmpty {
            ids += try await search(query, language: "en")
            if ids.count >= 3 { break }
        }
        ids = Array(NSOrderedSet(array: ids).compactMap { $0 as? String }.prefix(10))
        guard !ids.isEmpty else { return nil }

        // 2. Take the first video game, preferably with a matching platform
        let candidates = try await entities(ids, props: "claims|sitelinks|labels", language: language)
        var best: (id: String, entity: [String: Any], score: Int)?
        for (index, id) in ids.enumerated() {
            guard let entity = candidates[id], let claims = entity["claims"] as? [String: Any] else { continue }
            let classes = Set(itemIds(claims["P31"]))
            guard !classes.isDisjoint(with: videoGameClasses) else { continue }
            var score = 100 - index
            if let platform = system.wikidataPlatform, itemIds(claims["P400"]).contains(platform) { score += 1000 }
            if best == nil || score > best!.score { best = (id, entity, score) }
        }
        guard let chosen = best, let claims = chosen.entity["claims"] as? [String: Any] else { return nil }

        // 3. Read fields, load labels
        let developers = Array(itemIds(claims["P178"]).prefix(2))
        let publishers = Array(itemIds(claims["P123"]).prefix(2))
        let genres = Array(itemIds(claims["P136"]).prefix(2))
        let modes = Array(itemIds(claims["P404"]).prefix(2))
        // Credits and connections for “Trivia”
        let creditProps: [(String, String, String)] = [
            ("P57", "Director", "Director"), ("P287", "Design", "Designer"), ("P162", "Production", "Producer"),
            ("P86", "Music", "Composer"), ("P179", "Series", "Series"), ("P408", "Engine", "Engine"),
            ("P155", "Predecessor", "Preceded by"), ("P156", "Successor", "Followed by"), ("P166", "Awards", "Awards"),
        ]
        var creditIds: [(String, [String])] = []
        for (prop, de, en) in creditProps {
            let values = Array(itemIds(claims[prop]).prefix(3))
            if !values.isEmpty { creditIds.append((language == "de" ? de : en, values)) }
        }
        let labelIds = Array(Set(developers + publishers + genres + modes + creditIds.flatMap { $0.1 }))
        var labels: [String: String] = [:]
        // at most 50 IDs per request (Wikidata limit)
        var start = 0
        while start < labelIds.count {
            let chunk = Array(labelIds[start..<min(start + 50, labelIds.count)])
            let labelEntities = try await entities(chunk, props: "labels", language: language)
            for (id, entity) in labelEntities { labels[id] = label(of: entity, language: language) }
            start += 50
        }
        func names(_ list: [String]) -> String? {
            let values = list.compactMap { labels[$0] }
            return values.isEmpty ? nil : values.joined(separator: ", ")
        }

        var info = GameInfo()
        info.title = label(of: chosen.entity, language: language)
        info.year = years(claims["P577"]).min()
        info.developer = names(developers)
        info.publisher = names(publishers)
        info.genre = names(genres)?.capitalizedFirst
        info.players = names(modes)?.capitalizedFirst
        info.wikidataId = chosen.id
        info.schema = Self.schema
        info.credits = creditIds.compactMap { entry in names(entry.1).map { GameCredit(label: entry.0, value: $0) } }

        // 4. Summary from the English Wikipedia
        if let sitelinks = chosen.entity["sitelinks"] as? [String: Any] {
            for lang in ["en"] {
                guard let link = sitelinks["\(lang)wiki"] as? [String: Any], let title = link["title"] as? String else { continue }
                if let summary = try? await wikipediaSummary(title: title, language: lang), !summary.extract.isEmpty {
                    info.summary = summary.extract
                    info.wikipediaURL = summary.url
                    break
                }
            }
            // 5. Backstory: the most telling sentences of the article, by topic
            for lang in ["en"] {
                guard let link = sitelinks["\(lang)wiki"] as? [String: Any], let title = link["title"] as? String else { continue }
                if let stories = try? await wikipediaStories(title: title, language: lang), !stories.isEmpty {
                    info.stories = stories
                    break
                }
            }
        }
        if info.stories == nil { info.stories = [] }
        return info
    }

    private static func api(_ params: [String: String]) -> URL? {
        var comps = URLComponents(string: "https://www.wikidata.org/w/api.php")
        comps?.queryItems = (params.merging(["format": "json"]) { a, _ in a }).map { URLQueryItem(name: $0.key, value: $0.value) }
        return comps?.url
    }

    private static func json(_ url: URL) async throws -> [String: Any] {
        let (data, code) = try await CoverService.get(url)
        guard code == 200, let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw SimpleError("HTTP \(code)")
        }
        return object
    }

    private static func search(_ query: String, language: String) async throws -> [String] {
        guard let url = api(["action": "wbsearchentities", "search": query, "language": language, "type": "item", "limit": "7"]) else { return [] }
        let result = try await json(url)
        return (result["search"] as? [[String: Any]])?.compactMap { $0["id"] as? String } ?? []
    }

    private static func entities(_ ids: [String], props: String, language: String) async throws -> [String: [String: Any]] {
        guard let url = api(["action": "wbgetentities", "ids": ids.joined(separator: "|"), "props": props,
                             "languages": "\(language)|en", "sitefilter": "\(language)wiki|enwiki"]) else { return [:] }
        let result = try await json(url)
        return result["entities"] as? [String: [String: Any]] ?? [:]
    }

    private static func itemIds(_ claim: Any?) -> [String] {
        guard let statements = claim as? [[String: Any]] else { return [] }
        return statements.compactMap { statement in
            let snak = statement["mainsnak"] as? [String: Any]
            let value = (snak?["datavalue"] as? [String: Any])?["value"] as? [String: Any]
            return value?["id"] as? String
        }
    }

    private static func years(_ claim: Any?) -> [String] {
        guard let statements = claim as? [[String: Any]] else { return [] }
        return statements.compactMap { statement in
            let snak = statement["mainsnak"] as? [String: Any]
            let value = (snak?["datavalue"] as? [String: Any])?["value"] as? [String: Any]
            guard let time = value?["time"] as? String, time.count >= 5 else { return nil }
            return String(time.dropFirst().prefix(4))
        }
    }

    private static func label(of entity: [String: Any], language: String) -> String? {
        guard let labels = entity["labels"] as? [String: Any] else { return nil }
        for lang in [language, "en"] {
            if let entry = labels[lang] as? [String: Any], let value = entry["value"] as? String { return value }
        }
        return nil
    }

    struct Summary { let extract: String; let url: String? }

    static func wikipediaSummary(title: String, language: String) async throws -> Summary? {
        let encoded = CoverService.encode(title.replacingOccurrences(of: " ", with: "_"))
        guard let url = URL(string: "https://\(language).wikipedia.org/api/rest_v1/page/summary/\(encoded)") else { return nil }
        let result = try await json(url)
        let extract = result["extract"] as? String ?? ""
        let pageURL = ((result["content_urls"] as? [String: Any])?["desktop"] as? [String: Any])?["page"] as? String
        return Summary(extract: extract, url: pageURL)
    }

    /// The article's most telling sentences, by topic.
    static func wikipediaStories(title: String, language: String) async throws -> [GameStory] {
        var comps = URLComponents(string: "https://\(language).wikipedia.org/w/api.php")
        comps?.queryItems = [
            .init(name: "action", value: "query"), .init(name: "prop", value: "extracts"),
            .init(name: "explaintext", value: "1"), .init(name: "exsectionformat", value: "wiki"),
            .init(name: "redirects", value: "1"), .init(name: "format", value: "json"), .init(name: "titles", value: title),
        ]
        guard let url = comps?.url else { return [] }
        let result = try await json(url)
        guard let pages = (result["query"] as? [String: Any])?["pages"] as? [String: Any],
              let page = pages.values.first as? [String: Any], let text = page["extract"] as? String else { return [] }
        return extractStories(from: text)
    }

    /// Topics of the backstory and the section headings that feed them (in reading order).
    nonisolated static let storyTopics: [(topic: String, keys: [String])] = [
        ("Making of", ["development", "production", "design", "conception", "history", "origin", "creation", "programming", "technical"]),
        ("Music", ["music", "soundtrack", "audio", "sound"]),
        ("Release", ["release", "marketing", "promotion", "localization", "localisation", "regional", "censorship", "ports", "versions", "re-release"]),
        ("Did you know", ["trivia", "easter egg", "secret", "glitch", "speedrun", "record", "unused", "cut content", "controversy"]),
        ("Reception", ["reception", "sales", "commercial", "critical", "accolades", "awards"]),
        ("Legacy", ["legacy", "impact", "influence", "sequel", "remake", "adaptation", "cancelled", "fan", "homebrew", "preservation"]),
    ]

    /// Picks only sentences with substance – numbers, firsts, surprises, people, things that were cut –
    /// and leaves out the routine ones (“received positive reviews”, “was released in”). Nothing good, nothing shown.
    static func extractStories(from text: String) -> [GameStory] {
        var byTopic: [String: [(String, Int)]] = [:]
        var heading = ""
        var buffer = ""
        func flush() {
            defer { buffer = "" }
            let lower: String = heading.lowercased()
            guard !heading.isEmpty, let topic = storyTopics.first(where: { entry in entry.keys.contains { lower.contains($0) } })?.topic else { return }
            for sentence in splitSentences(buffer) where sentence.count >= 60 && sentence.count <= 300 {
                let score: Int = interest(sentence)
                if score >= 3 { byTopic[topic, default: []].append((sentence, score)) }
            }
        }
        for line in text.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("==") && trimmed.hasSuffix("==") {
                flush()
                heading = trimmed.trimmingCharacters(in: CharacterSet(charactersIn: "= "))
            } else if !trimmed.isEmpty {
                buffer += trimmed + " "
            }
        }
        flush()
        var result: [GameStory] = []
        var seen = Set<String>()
        for entry in storyTopics {
            let best = (byTopic[entry.topic] ?? []).sorted { $0.1 > $1.1 }.prefix(2)
            for (sentence, _) in best where seen.insert(sentence).inserted {
                result.append(GameStory(topic: entry.topic, text: sentence))
            }
        }
        return Array(result.prefix(9))
    }

    /// How much a sentence tells (higher = more interesting).
    static func interest(_ sentence: String) -> Int {
        let s: String = sentence.lowercased()
        var score = 0
        let strong: [String] = ["first ", "only ", "originally", "never ", "cancel", "scrapped", "secret", "hidden", "unused", "prototype",
                                "inspired by", "based on", "named after", "easter egg", "banned", "censor", "glitch", "bug ", "rushed",
                                "record", "world's", "best-selling", "best selling", "million", "copies", "sold ", "budget", "team of",
                                "in just", "only took", "weeks", "months", "years later", "rewrote", "removed", "cut from", "leaked",
                                "lawsuit", "sued", "rival", "accidentally", "surprisingly", "despite", "although", "instead of",
                                "porting", "ported", "hardware limitation", "memory", "kilobyte", "chip", "cartridge", "favorite", "favourite"]
        for word in strong where s.contains(word) { score += 2 }
        if sentence.range(of: "[0-9]", options: .regularExpression) != nil { score += 1 }
        if sentence.range(of: "\"[^\"]{8,}\"|“[^”]{8,}”", options: .regularExpression) != nil { score += 2 }
        // Names of people (two capitalised words in a row, not at the start)
        if sentence.dropFirst(3).range(of: "[A-Z][a-z]+ [A-Z][a-z]+", options: .regularExpression) != nil { score += 1 }
        let routine: [String] = ["received generally", "received positive", "received mixed", "received negative", "critical acclaim",
                                 "was praised", "were praised", "praised the", "criticized the", "criticised the", "reviewers",
                                 "metacritic", "gamerankings", "out of 10", "out of five", "out of 5", "gave the game", "gave it",
                                 "scored", "rated", "review aggregator", "was released for", "was released on", "was released in",
                                 "is a ", "the game is", "the player", "players can", "the gameplay", "it was announced",
                                 "was also released", "was re-released", "virtual console", "nintendo switch online", "is available"]
        for phrase in routine where s.contains(phrase) { score -= 3 }
        if s.hasPrefix("it ") || s.hasPrefix("this ") || s.hasPrefix("the game ") { score -= 1 }
        return score
    }

    static func splitSentences(_ text: String) -> [String] {
        var sentences: [String] = []
        var current = ""
        let characters = Array(text)
        for (i, ch) in characters.enumerated() {
            current.append(ch)
            if ".!?".contains(ch), i + 2 < characters.count, characters[i + 1] == " ", characters[i + 2].isUppercase {
                // no split after abbreviations like “e.g.” or “No.”
                let lastWord = current.split(separator: " ").last.map(String.init) ?? ""
                if lastWord.count > 3 || lastWord.hasSuffix("!") || lastWord.hasSuffix("?") {
                    sentences.append(current.trimmingCharacters(in: .whitespaces))
                    current = ""
                }
            }
        }
        let rest = current.trimmingCharacters(in: .whitespaces)
        if !rest.isEmpty { sentences.append(rest) }
        return sentences
    }

    /// Official logo of a console (Wikidata property P154, rendered via Wikimedia Commons), cached.
    static func systemLogo(wikidataId: String) async -> URL? {
        let file = AppPaths.caches.appendingPathComponent("systems", isDirectory: true).appendingPathComponent("logo-\(wikidataId).img")
        if FileManager.default.fileExists(atPath: file.path) { return file }
        do {
            guard let url = api(["action": "wbgetclaims", "entity": wikidataId, "property": "P154"]) else { return nil }
            let result = try await json(url)
            guard let claims = (result["claims"] as? [String: Any])?["P154"] as? [[String: Any]] else { return nil }
            // take the preferred or first entry
            let preferred = claims.first { ($0["rank"] as? String) == "preferred" } ?? claims.first
            let snak = preferred?["mainsnak"] as? [String: Any]
            guard let fileName = (snak?["datavalue"] as? [String: Any])?["value"] as? String,
                  let imageURL = URL(string: "https://commons.wikimedia.org/wiki/Special:FilePath/\(CoverService.encode(fileName))?width=800") else { return nil }
            let (data, code) = try await CoverService.get(imageURL)
            guard code == 200, CoverService.isImage(data) else { return nil }
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: file, options: .atomic)
            return file
        } catch {
            return nil
        }
    }

    /// Logo monochrome and cut out (white with transparency, edges trimmed) – tinted light or dark
    /// in the app depending on the appearance. Created once, permanently cached.
    /// The system's own Commons files (`logoFiles`) come first, otherwise the Wikidata logo.
    static func systemLogoMono(for system: SystemConfig) async -> URL? {
        // Own drawing bundled with the app (already white on transparent) wins
        if let own = Bundle.main.url(forResource: system.id, withExtension: "png", subdirectory: "logos") { return own }
        let dir = AppPaths.caches.appendingPathComponent("systems", isDirectory: true)
        let light = system.logoInk == "light"
        let file = dir.appendingPathComponent("logo-\(system.id)-mono6\(light ? "l2" : "").png")
        if FileManager.default.fileExists(atPath: file.path) { return file }
        // remove earlier versions
        for old in ["mono3", "mono4", "mono5"] {
            try? FileManager.default.removeItem(at: dir.appendingPathComponent("logo-\(system.id)-\(old).png"))
        }
        if let id = system.wikidataPlatform {
            for old in ["logo-\(id)-mono1.png", "logo-\(id)-mono2.png"] {
                try? FileManager.default.removeItem(at: dir.appendingPathComponent(old))
            }
        }
        var raw: URL?
        for name in system.logoFiles ?? [] {
            if let found = await commonsFile(name) { raw = found; break }
        }
        // Own file unreachable: use the Wikidata logo only provisionally and try again on the next launch
        let provisional = raw == nil && !(system.logoFiles ?? []).isEmpty
        if raw == nil, let id = system.wikidataPlatform { raw = await systemLogo(wikidataId: id) }
        guard let raw else { return nil }
        let target = provisional ? dir.appendingPathComponent("logo-\(system.id)-provisional.png") : file
        let ok = await Task.detached(priority: .utility) { LogoProcessor.monochrome(from: raw, to: target, lightInk: light) }.value
        return ok ? target : nil
    }

    /// File from Wikimedia Commons or the English Wikipedia (many logos live there), SVG rendered as PNG, cached.
    static func commonsFile(_ name: String) async -> URL? {
        let safe = name.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: " ", with: "_")
        let file = AppPaths.caches.appendingPathComponent("systems", isDirectory: true).appendingPathComponent("commons-\(safe).img")
        if FileManager.default.fileExists(atPath: file.path) { return file }
        guard let url = URL(string: "https://en.wikipedia.org/wiki/Special:FilePath/\(CoverService.encode(name))?width=1280") else { return nil }
        do {
            let (data, code) = try await CoverService.get(url)
            guard code == 200, CoverService.isImage(data) else { return nil }
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: file, options: .atomic)
            return file
        } catch {
            return nil
        }
    }

    /// Main image of a Wikipedia article (e.g. console photo), cached.
    static func wikipediaImage(title: String) async -> URL? {
        let file = AppPaths.caches.appendingPathComponent("systems", isDirectory: true).appendingPathComponent(title + ".img")
        if FileManager.default.fileExists(atPath: file.path) { return file }
        do {
            let encoded = CoverService.encode(title)
            guard let url = URL(string: "https://en.wikipedia.org/api/rest_v1/page/summary/\(encoded)") else { return nil }
            let result = try await json(url)
            let image = (result["originalimage"] as? [String: Any])?["source"] as? String
                ?? (result["thumbnail"] as? [String: Any])?["source"] as? String
            guard let source = image, let imageURL = URL(string: source) else { return nil }
            let (data, code) = try await CoverService.get(imageURL)
            guard code == 200, CoverService.isImage(data) else { return nil }
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: file, options: .atomic)
            return file
        } catch {
            return nil
        }
    }
}

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
