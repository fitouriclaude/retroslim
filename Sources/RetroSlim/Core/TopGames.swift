import Foundation

/// Editorial top list: 100 classics that keep landing at the top of critic and fan rankings.
struct TopGame: Identifiable, Hashable, Decodable {
    let rank: Int
    let title: String
    let system: String
    let year: Int
    /// Name as used in ROM sets and the cover archive (if different).
    var match: String?

    var id: Int { rank }
    var matchKey: String { ThumbnailService.key(match ?? title) }

    /// Placeholder “game” to load covers for titles that aren't in the collection.
    var pseudoGame: Game {
        let name = match ?? title
        let base = AppPaths.caches.appendingPathComponent("top", isDirectory: true)
        return Game(id: "top:\(system):\(rank)", url: base.appendingPathComponent(name), title: title, fileName: name,
                    stem: name, systemId: system, size: 0, baseDir: base)
    }
}

enum TopGames {
    /// From the catalog “top-games” (Support/Catalogs/top-games.json, updatable)
    static let all: [TopGame] = CatalogStore.load("top-games", as: [TopGame].self) ?? []

    /// Maps each entry to a game from the collection (same system, same title).
    static func owned(in games: [String: [Game]]) -> [Int: Game] {
        var result: [Int: Game] = [:]
        var lookup: [String: [String: Game]] = [:]
        for (system, list) in games {
            var map: [String: Game] = [:]
            for game in list {
                let key = ThumbnailService.key(game.title)
                if map[key] == nil { map[key] = game }
            }
            lookup[system] = map
        }
        for entry in all {
            if let game = lookup[entry.system]?[entry.matchKey] ?? lookup[entry.system]?[ThumbnailService.key(entry.title)] {
                result[entry.rank] = game
            }
        }
        return result
    }
}
