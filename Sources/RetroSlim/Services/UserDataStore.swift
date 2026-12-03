import Foundation
import Observation

/// Favorites, recently played, playtime – stored in Application Support/RetroSlim/userdata.json.
@MainActor @Observable
final class UserDataStore {
    var stats: [String: GameStats] = [:]
    private let url = AppPaths.support.appendingPathComponent("userdata.json")

    init() {
        if let data = try? Data(contentsOf: url) {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            stats = (try? decoder.decode([String: GameStats].self, from: data)) ?? [:]
        }
    }

    func stats(_ id: String) -> GameStats { stats[id] ?? GameStats() }
    func isFavorite(_ id: String) -> Bool { stats[id]?.favorite ?? false }

    func toggleFavorite(_ id: String) {
        var s = stats(id)
        s.favorite.toggle()
        stats[id] = s
        save()
    }

    func recordPlay(_ id: String, seconds: TimeInterval) {
        var s = stats(id)
        s.lastPlayed = Date()
        s.playCount += 1
        s.playSeconds += seconds
        stats[id] = s
        save()
    }

    /// Transfer playtime and favorites of former single files to the merged entry.
    func merge(primaryOf: [String: String]) {
        var changed = false
        for (fileId, primary) in primaryOf where fileId != primary {
            guard let old = stats[fileId] else { continue }
            var target = stats[primary] ?? GameStats()
            target.favorite = target.favorite || old.favorite
            target.playCount += old.playCount
            target.playSeconds += old.playSeconds
            if let last = old.lastPlayed, last > (target.lastPlayed ?? .distantPast) { target.lastPlayed = last }
            stats[primary] = target
            stats[fileId] = nil
            changed = true
        }
        if changed { save() }
    }

    func recent(from games: [Game], limit: Int = 12) -> [Game] {
        games.filter { stats[$0.id]?.lastPlayed != nil }
            .sorted { (stats[$0.id]?.lastPlayed ?? .distantPast) > (stats[$1.id]?.lastPlayed ?? .distantPast) }
            .prefix(limit).map { $0 }
    }

    func favorites(from games: [Game]) -> [Game] {
        games.filter { stats[$0.id]?.favorite == true }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    func persist() { save() }

    private func save() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? encoder.encode(stats).write(to: url, options: .atomic)
    }

    static func formatPlaytime(_ seconds: Double) -> String {
        let minutes = Int(seconds / 60)
        if minutes < 1 { return "under 1 min" }
        if minutes < 60 { return "\(minutes) min" }
        let hours = Double(minutes) / 60
        return String(format: "%.1f h", hours)
    }
}
