import Foundation

struct Game: Identifiable, Hashable, Sendable {
    let id: String          // absoluter Pfad
    let url: URL
    let title: String
    let fileName: String
    let stem: String        // Dateiname ohne Endung (für Cover-Suche)
    let systemId: String
    let size: Int64
    /// Ordner, in dem das Spiel (Datei oder Spielordner) liegt.
    let baseDir: URL
}

/// Infos zu einem Spiel (aus Wikidata/Wikipedia), lokal gespeichert.
struct GameInfo: Codable, Equatable, Sendable {
    var title: String?
    var summary: String?
    var year: String?
    var developer: String?
    var publisher: String?
    var genre: String?
    var players: String?
    var wikipediaURL: String?
    /// Wissenswertes aus Wikipedia (Entwicklung, Rezeption, Nachwirkung …)
    var facts: [String]?
    /// Weitere Angaben aus Wikidata, z. B. Komponist, Regie, Reihe
    var credits: [GameCredit]?
    var wikidataId: String?
    /// Version des Datensatzes – ältere werden automatisch ergänzt
    var schema: Int?
}

struct GameCredit: Codable, Equatable, Sendable, Hashable {
    var label: String
    var value: String
}

/// Weltrekorde von speedrun.com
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

/// Persönliche Daten pro Spiel.
struct GameStats: Codable, Equatable {
    var favorite = false
    var lastPlayed: Date?
    var playCount = 0
    var playSeconds: Double = 0
}

/// Ergebnis eines Bibliotheks-Scans.
struct ScanResult: Sendable {
    var games: [String: [Game]] = [:]
    var unassigned = 0
}
