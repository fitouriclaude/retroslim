import Foundation

struct Game: Identifiable, Hashable, Sendable, Codable {
    let id: String          // absolute path
    let url: URL
    let title: String
    let fileName: String
    let stem: String        // file name without extension (for the cover search)
    let systemId: String
    let size: Int64
    /// Folder that contains the game (file or game folder).
    let baseDir: URL
}

/// Info about a game (from Wikidata/Wikipedia), stored locally.
struct GameInfo: Codable, Equatable, Sendable {
    var title: String?
    var summary: String?
    var year: String?
    var developer: String?
    var publisher: String?
    var genre: String?
    var players: String?
    var wikipediaURL: String?
    /// Trivia from Wikipedia (older records: plain sentences)
    var facts: [String]?
    /// Backstory from Wikipedia: the most telling sentences per topic (schema 4+)
    var stories: [GameStory]?
    /// More details from Wikidata, e.g. composer, director, series
    var credits: [GameCredit]?
    var wikidataId: String?
    /// Version of the record – older ones are completed automatically
    var schema: Int?
}

/// One telling sentence about a game, with its topic (“Making of”, “Legacy” …).
struct GameStory: Codable, Equatable, Sendable, Hashable {
    var topic: String
    var text: String
}

struct GameCredit: Codable, Equatable, Sendable, Hashable {
    var label: String
    var value: String
}

/// World records from speedrun.com
struct SpeedrunInfo: Codable, Equatable, Sendable {
    var gameName: String
    var link: String?
    var records: [SpeedrunRecord]
}

struct SpeedrunRecord: Codable, Equatable, Sendable, Hashable {
    var category: String
    var seconds: Double
    var runner: String
    var date: String?
    var link: String?
}

/// Personal data per game.
struct GameStats: Codable, Equatable {
    var favorite = false
    var lastPlayed: Date?
    var playCount = 0
    var playSeconds: Double = 0
}

/// Result of a library scan.
struct ScanResult: Sendable {
    var games: [String: [Game]] = [:]
    var unassigned = 0
}
