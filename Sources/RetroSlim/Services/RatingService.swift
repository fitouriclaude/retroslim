import Foundation

/// Star rating (0–5 in half steps) for the game page. The source is never shown on the page – it is listed under About.
///
/// Order (first hit wins), both free and without a key:
/// 1. Wikidata review scores (P444) – Metacritic / OpenCritic, otherwise the mean of at least two critic scores.
/// 2. LaunchBox Games Database – community rating (at least 3 votes), from the local index (huge retro coverage).
/// (MobyGames would be the largest retro source, but its API is paid.)
actor RatingService {
    static let shared = RatingService()

    /// Sources shown under Settings → About.
    static let sources: [(name: String, note: String)] = [
        ("Wikidata", "Metacritic, OpenCritic and GameRankings scores"),
        ("LaunchBox Games Database", "community rating")
    ]

    private struct Entry: Codable {
        /// 0–5, nil = nothing found
        var value: Double?
        var source: String?
        var date: Date
        /// Wikidata item that was checked (a later, better match is checked again)
        var wikidata: String?
    }

    private var entries: [String: Entry]?

    private static var file: JSONFileStore<[String: Entry]> { .cache("ratings.json") }
    private static let keepFound: TimeInterval = 60 * 24 * 3600
    private static let keepMissing: TimeInterval = 10 * 24 * 3600

    /// Rounded to half stars.
    static func halfSteps(_ value: Double) -> Double { min(max((value * 2).rounded() / 2, 0), 5) }

    /// Cached value without any network (for the first frame).
    func cached(_ game: Game) -> Double? {
        load()
        return entries?[game.id]?.value
    }

    func rating(for game: Game, system: SystemConfig, wikidataId: String?) async -> Double? {
        load()
        let now = Date()
        if let entry = entries?[game.id] {
            let age = now.timeIntervalSince(entry.date)
            let stale: Bool = age > (entry.value == nil ? Self.keepMissing : Self.keepFound)
            let newWikidata: Bool = wikidataId != nil && entry.wikidata != wikidataId
            if !stale && !newWikidata { return entry.value }
        }
        var value: Double?
        var source: String?
        if let wikidataId, let score = await wikidata(wikidataId) { value = score; source = "wikidata" }
        // eXo collections carry LaunchBox's community rating in their own catalogue (offline)
        if value == nil, let exo = ExoLibrary.shared.match(for: game)?.entry.rating, exo > 0 { value = exo; source = "exo" }
        if value == nil, let platform = system.launchBoxPlatform,
           let community = await LaunchBoxIndex.shared.rating(game: game, platform: platform), community.votes >= 3 {
            value = community.value; source = "launchbox"
        }
        let rounded: Double? = value.map(Self.halfSteps)
        entries?[game.id] = Entry(value: rounded, source: source, date: now, wikidata: wikidataId)
        save()
        return rounded
    }

    // MARK: Wikidata

    /// Review aggregators (Metacritic, OpenCritic); other critics count as single reviews.
    private static let aggregators: Set<String> = ["Q150248", "Q21039459"]

    private func wikidata(_ id: String) async -> Double? {
        var comps = URLComponents(string: "https://www.wikidata.org/w/api.php")
        comps?.queryItems = [URLQueryItem(name: "action", value: "wbgetclaims"), URLQueryItem(name: "entity", value: id),
                             URLQueryItem(name: "property", value: "P444"), URLQueryItem(name: "format", value: "json")]
        guard let url = comps?.url, let result = try? await CoverService.get(url), result.1 == 200,
              let object = try? JSONSerialization.jsonObject(with: result.0) as? [String: Any],
              let claims = (object["claims"] as? [String: Any])?["P444"] as? [[String: Any]] else { return nil }
        var aggregated: [Double] = []
        var critics: [Double] = []
        for claim in claims {
            let snak = claim["mainsnak"] as? [String: Any]
            guard let raw = (snak?["datavalue"] as? [String: Any])?["value"] as? String,
                  let score = Self.normalize(raw) else { continue }
            let qualifiers = claim["qualifiers"] as? [String: Any]
            let by: [String] = ((qualifiers?["P447"] as? [[String: Any]]) ?? []).compactMap {
                (($0["datavalue"] as? [String: Any])?["value"] as? [String: Any])?["id"] as? String
            }
            if by.contains(where: { Self.aggregators.contains($0) }) { aggregated.append(score) } else { critics.append(score) }
        }
        if let first = aggregated.first { return first * 5 }
        if critics.count >= 2 { return critics.reduce(0, +) / Double(critics.count) * 5 }
        return nil
    }

    /// "92/100", "8.5/10", "4/5", "81%", "★★★★" → 0…1. Letter grades and the like are skipped.
    static func normalize(_ raw: String) -> Double? {
        let text = raw.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        let stars = text.filter { $0 == "★" }.count
        if stars > 0 {
            let empty = text.filter { $0 == "☆" }.count
            let half: Double = text.contains("½") ? 0.5 : 0
            let total = Double(stars + empty) + half
            return (Double(stars) + half) / max(total > 0 && empty > 0 ? total : 5, 1)
        }
        if text.hasSuffix("%"), let v = Double(text.dropLast().trimmingCharacters(in: .whitespaces)) { return min(max(v / 100, 0), 1) }
        let parts = text.split(separator: "/").map { $0.trimmingCharacters(in: .whitespaces) }
        if parts.count == 2, let a = Double(parts[0]), let b = Double(parts[1]), b > 0 { return min(max(a / b, 0), 1) }
        return nil
    }

    // MARK: Cache

    private func load() {
        guard entries == nil else { return }
        entries = Self.file.load() ?? [:]
    }

    private func save() {
        guard let entries else { return }
        Self.file.save(entries)
    }
}
