import Foundation

/// Spielinfos ohne API-Key: Wikidata (Jahr, Entwickler, Publisher, Genre, Spielmodus) + Wikipedia-Kurzbeschreibung.
/// Ergebnisse werden dauerhaft unter Application Support/RetroSlim/metadata gespeichert.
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
    /// Spiele ohne gespeicherte Infos – erspart beim Scrollen wiederholte Dateizugriffe
    private static let absent = NSCache<NSString, NSNumber>()

    /// Nur aus dem lokalen Speicher (sofort, ohne Netz), mit Zwischenspeicher im Arbeitsspeicher.
    /// Die App ist nur deutsch: Texte aus der englischen Wikipedia (ältere Einträge) werden nicht gezeigt.
    static func germanOnly(_ info: GameInfo) -> GameInfo {
        guard let url = info.wikipediaURL, !url.contains("://de.") else { return info }
        var clean = info
        clean.summary = nil
        clean.facts = []
        clean.wikipediaURL = nil
        return clean
    }

    static func stored(for game: Game) -> GameInfo? {
        if let hit = memo.object(forKey: game.id as NSString) { return hit.info }
        if absent.object(forKey: game.id as NSString) != nil { return nil }
        guard let data = try? Data(contentsOf: file(for: game)),
              var info = try? JSONDecoder().decode(GameInfo.self, from: data) else {
            absent.setObject(1, forKey: game.id as NSString)
            return nil
        }
        info = germanOnly(info)
        memo.setObject(Box(info), forKey: game.id as NSString)
        return info
    }

    func info(for game: Game, system: SystemConfig, language: String) async -> GameInfo? {
        let file = Self.file(for: game)
        let miss = file.appendingPathExtension("miss")
        if let stored = Self.stored(for: game), (stored.schema ?? 1) >= 2 { return stored }
        if FileManager.default.fileExists(atPath: miss.path) { return nil }
        if let running = inFlight[game.id] { return await running.value }

        let task = Task<GameInfo?, Never> {
            do {
                let info = try await Self.lookup(game: game, system: system, language: language)
                try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                if let info, let data = try? JSONEncoder().encode(info) {
                    try? data.write(to: file, options: .atomic)
                    Self.memo.setObject(Box(info), forKey: game.id as NSString)
                    Self.absent.removeObject(forKey: game.id as NSString)
                } else {
                    FileManager.default.createFile(atPath: miss.path, contents: Data())
                }
                return info
            } catch {
                return Self.stored(for: game) // Netzfehler: vorhandene Infos behalten, später erneut versuchen
            }
        }
        inFlight[game.id] = task
        let result = await task.value
        inFlight[game.id] = nil
        return result
    }

    func invalidate(_ game: Game) {
        Self.memo.removeObject(forKey: game.id as NSString)
        Self.absent.removeObject(forKey: game.id as NSString)
        let file = Self.file(for: game)
        try? FileManager.default.removeItem(at: file)
        try? FileManager.default.removeItem(at: file.appendingPathExtension("miss"))
    }

    /// „Nichts gefunden“-Markierungen löschen, damit erneut gesucht wird.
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

        // 1. Kandidaten suchen
        var ids: [String] = []
        for query in [term, term.components(separatedBy: ":").first ?? term] where !query.isEmpty {
            ids += try await search(query, language: "en")
            if ids.count >= 3 { break }
        }
        ids = Array(NSOrderedSet(array: ids).compactMap { $0 as? String }.prefix(10))
        guard !ids.isEmpty else { return nil }

        // 2. Erstes Videospiel nehmen, bevorzugt mit passender Plattform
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

        // 3. Felder auslesen, Bezeichnungen nachladen
        let developers = Array(itemIds(claims["P178"]).prefix(2))
        let publishers = Array(itemIds(claims["P123"]).prefix(2))
        let genres = Array(itemIds(claims["P136"]).prefix(2))
        let modes = Array(itemIds(claims["P404"]).prefix(2))
        // Mitwirkende und Zusammenhänge für „Wissenswertes“
        let creditProps: [(String, String, String)] = [
            ("P57", "Regie", "Director"), ("P287", "Design", "Designer"), ("P162", "Produktion", "Producer"),
            ("P86", "Musik", "Composer"), ("P179", "Reihe", "Series"), ("P408", "Engine", "Engine"),
            ("P155", "Vorgänger", "Preceded by"), ("P156", "Nachfolger", "Followed by"), ("P166", "Auszeichnungen", "Awards"),
        ]
        var creditIds: [(String, [String])] = []
        for (prop, de, en) in creditProps {
            let values = Array(itemIds(claims[prop]).prefix(3))
            if !values.isEmpty { creditIds.append((language == "de" ? de : en, values)) }
        }
        let labelIds = Array(Set(developers + publishers + genres + modes + creditIds.flatMap { $0.1 }))
        var labels: [String: String] = [:]
        // höchstens 50 IDs pro Anfrage (Wikidata-Grenze)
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
        info.schema = 2
        info.credits = creditIds.compactMap { entry in names(entry.1).map { GameCredit(label: entry.0, value: $0) } }

        // 4. Kurzbeschreibung aus Wikipedia – nur Deutsch (App ist nur deutsch, kein englischer Ersatz)
        if let sitelinks = chosen.entity["sitelinks"] as? [String: Any] {
            for lang in ["de"] {
                guard let link = sitelinks["\(lang)wiki"] as? [String: Any], let title = link["title"] as? String else { continue }
                if let summary = try? await wikipediaSummary(title: title, language: lang), !summary.extract.isEmpty {
                    info.summary = summary.extract
                    info.wikipediaURL = summary.url
                    break
                }
            }
            // 5. Wissenswertes: Abschnitte zu Entwicklung, Rezeption, Nachwirkung – nur Deutsch
            for lang in ["de"] {
                guard let link = sitelinks["\(lang)wiki"] as? [String: Any], let title = link["title"] as? String else { continue }
                if let facts = try? await wikipediaFacts(title: title, language: lang), !facts.isEmpty {
                    info.facts = facts
                    break
                }
            }
        }
        if info.facts == nil { info.facts = [] }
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

    /// Interessante Sätze aus einem Wikipedia-Artikel (je Abschnitt die ersten Sätze).
    static func wikipediaFacts(title: String, language: String) async throws -> [String] {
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
        return extractFacts(from: text, language: language)
    }

    /// Wählt Abschnitte wie „Entwicklung“, „Rezeption“, „Trivia“ und nimmt daraus prägnante Sätze.
    static func extractFacts(from text: String, language: String) -> [String] {
        let keywords = ["trivia", "wissenswert", "entwicklung", "development", "produktion", "production", "rezeption", "reception",
                        "nachwirkung", "vermächtnis", "legacy", "erfolg", "verkauf", "sales", "musik", "music", "soundtrack",
                        "auszeichnung", "award", "rekord", "record", "speedrun", "easter egg", "kurios"]
        var facts: [String] = []
        var heading = ""
        var buffer = ""
        func flush() {
            let lower = heading.lowercased()
            guard !heading.isEmpty, keywords.contains(where: { lower.contains($0) }) else { buffer = ""; return }
            let sentences = splitSentences(buffer).filter { $0.count >= 50 && $0.count <= 320 }
            facts += sentences.prefix(lower.contains("trivia") || lower.contains("wissenswert") ? 4 : 2)
            buffer = ""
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
        var seen = Set<String>()
        return facts.filter { seen.insert($0).inserted }.prefix(8).map { $0 }
    }

    static func splitSentences(_ text: String) -> [String] {
        var sentences: [String] = []
        var current = ""
        let characters = Array(text)
        for (i, ch) in characters.enumerated() {
            current.append(ch)
            if ".!?".contains(ch), i + 2 < characters.count, characters[i + 1] == " ", characters[i + 2].isUppercase {
                // keine Trennung nach Abkürzungen wie „z. B.“ oder „Nr.“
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

    /// Offizielles Logo einer Konsole (Wikidata-Eigenschaft P154, Darstellung über Wikimedia Commons), im Cache.
    static func systemLogo(wikidataId: String) async -> URL? {
        let file = AppPaths.caches.appendingPathComponent("systems", isDirectory: true).appendingPathComponent("logo-\(wikidataId).img")
        if FileManager.default.fileExists(atPath: file.path) { return file }
        do {
            guard let url = api(["action": "wbgetclaims", "entity": wikidataId, "property": "P154"]) else { return nil }
            let result = try await json(url)
            guard let claims = (result["claims"] as? [String: Any])?["P154"] as? [[String: Any]] else { return nil }
            // bevorzugten bzw. ersten Eintrag nehmen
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

    /// Logo einfarbig und freigestellt (weiß mit Transparenz, Ränder beschnitten) – wird in der App
    /// je nach Erscheinungsbild hell oder dunkel eingefärbt. Einmal erzeugt, dauerhaft im Cache.
    /// Eigene Commons-Dateien des Systems (`logoFiles`) gehen vor, sonst das Wikidata-Logo.
    static func systemLogoMono(for system: SystemConfig) async -> URL? {
        let dir = AppPaths.caches.appendingPathComponent("systems", isDirectory: true)
        let file = dir.appendingPathComponent("logo-\(system.id)-mono6.png")
        if FileManager.default.fileExists(atPath: file.path) { return file }
        // frühere Fassungen entfernen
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
        // Eigene Datei nicht erreichbar: Wikidata-Logo nur vorläufig nutzen und beim nächsten Start erneut versuchen
        let provisional = raw == nil && !(system.logoFiles ?? []).isEmpty
        if raw == nil, let id = system.wikidataPlatform { raw = await systemLogo(wikidataId: id) }
        guard let raw else { return nil }
        let target = provisional ? dir.appendingPathComponent("logo-\(system.id)-provisional.png") : file
        let ok = await Task.detached(priority: .utility) { LogoProcessor.monochrome(from: raw, to: target) }.value
        return ok ? target : nil
    }

    /// Datei von Wikimedia Commons oder der englischen Wikipedia (dort liegen viele Logos), SVG als PNG gerendert, im Cache.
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

    /// Hauptbild eines Wikipedia-Artikels (z. B. Konsolenfoto), gespeichert im Cache.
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
