import Foundation

/// Weltrekorde von speedrun.com (öffentliche API, ohne Schlüssel).
/// Einmal geladen, dauerhaft gespeichert – neu geladen wird nur auf Wunsch (einzeln oder komplett).
actor SpeedrunService {
    static let shared = SpeedrunService()
    private var inFlight: [String: Task<SpeedrunInfo?, Never>] = [:]

    static var root: URL { AppPaths.support.appendingPathComponent("speedruns", isDirectory: true) }

    static func file(for game: Game) -> URL {
        let safe = game.stem.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: ":", with: "_")
        return root.appendingPathComponent(game.systemId, isDirectory: true).appendingPathComponent(safe + ".json")
    }

    func info(for game: Game, force: Bool = false) async -> SpeedrunInfo? {
        let file = Self.file(for: game)
        let miss = file.appendingPathExtension("miss")
        if !force {
            if let stored = Self.stored(for: game) { return stored }
            if FileManager.default.fileExists(atPath: miss.path) { return nil }
        }
        if let running = inFlight[game.id] { return await running.value }
        let task = Task<SpeedrunInfo?, Never> {
            do {
                let info = try await Self.lookup(title: game.title)
                try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                if let info, let data = try? JSONEncoder().encode(info) {
                    try? data.write(to: file, options: .atomic)
                    try? FileManager.default.removeItem(at: miss)
                } else {
                    FileManager.default.createFile(atPath: miss.path, contents: Data())
                }
                return info
            } catch {
                // Netzfehler: alten Stand zeigen, falls vorhanden
                guard let data = try? Data(contentsOf: file) else { return nil }
                return try? JSONDecoder().decode(SpeedrunInfo.self, from: data)
            }
        }
        inFlight[game.id] = task
        let result = await task.value
        inFlight[game.id] = nil
        return result
    }

    static func stored(for game: Game) -> SpeedrunInfo? {
        guard let data = try? Data(contentsOf: file(for: game)) else { return nil }
        return try? JSONDecoder().decode(SpeedrunInfo.self, from: data)
    }

    /// Schon einmal gesucht (Treffer oder „gibt es nicht“)?
    static func isKnown(_ game: Game) -> Bool {
        let url = Self.file(for: game)
        return FileManager.default.fileExists(atPath: url.path) || FileManager.default.fileExists(atPath: url.appendingPathExtension("miss").path)
    }

    func invalidate(_ game: Game) {
        let file = Self.file(for: game)
        try? FileManager.default.removeItem(at: file)
        try? FileManager.default.removeItem(at: file.appendingPathExtension("miss"))
    }

    func clearAll() { try? FileManager.default.removeItem(at: Self.root) }

    /// speedrun.com erlaubt rund 100 Anfragen pro Minute – Abstand halten, bei Überlastung kurz warten.
    private static let throttle = RequestThrottle(interval: 0.7)

    private static func json(_ url: URL) async throws -> [String: Any] {
        for attempt in 0..<2 {
            await throttle.wait()
            let (data, code) = try await CoverService.get(url)
            if (code == 420 || code == 429) && attempt == 0 {
                try await Task.sleep(for: .seconds(60))
                continue
            }
            guard code == 200, let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw SimpleError("speedrun.com HTTP \(code)")
            }
            return object
        }
        throw SimpleError("speedrun.com überlastet")
    }

    static func lookup(title: String) async throws -> SpeedrunInfo? {
        var search = URLComponents(string: "https://www.speedrun.com/api/v1/games")
        search?.queryItems = [.init(name: "name", value: title), .init(name: "max", value: "5")]
        guard let searchURL = search?.url else { return nil }
        let games = (try await json(searchURL)["data"] as? [[String: Any]]) ?? []
        guard !games.isEmpty else { return nil }

        // exakten Namen bevorzugen, sonst bestes Suchergebnis
        let key = ThumbnailService.key(title)
        func name(_ game: [String: Any]) -> String {
            ((game["names"] as? [String: Any])?["international"] as? String) ?? ""
        }
        let chosen = games.first { ThumbnailService.key(name($0)) == key } ?? games[0]
        // Ergebnis verwerfen, wenn der Name gar nicht passt
        let chosenKey = ThumbnailService.key(name(chosen))
        guard chosenKey == key || chosenKey.hasPrefix(key) || key.hasPrefix(chosenKey) else { return nil }
        guard let id = chosen["id"] as? String,
              let recordsURL = URL(string: "https://www.speedrun.com/api/v1/games/\(id)/records?top=1&scope=full-game&skip-empty=true&max=12&embed=category,players")
        else { return nil }

        let boards = (try await json(recordsURL)["data"] as? [[String: Any]]) ?? []
        var records: [SpeedrunRecord] = []
        for board in boards {
            guard let category = ((board["category"] as? [String: Any])?["data"] as? [String: Any])?["name"] as? String,
                  let runs = board["runs"] as? [[String: Any]],
                  let first = runs.first?["run"] as? [String: Any],
                  let seconds = (first["times"] as? [String: Any])?["primary_t"] as? Double else { continue }
            let players = ((board["players"] as? [String: Any])?["data"] as? [[String: Any]]) ?? []
            let runner = players.first.map { player -> String in
                ((player["names"] as? [String: Any])?["international"] as? String) ?? (player["name"] as? String) ?? "Unbekannt"
            } ?? "Unbekannt"
            records.append(SpeedrunRecord(category: category, seconds: seconds, runner: runner,
                                          date: first["date"] as? String, link: first["weblink"] as? String))
        }
        guard !records.isEmpty else { return nil }
        return SpeedrunInfo(gameName: name(chosen), link: chosen["weblink"] as? String, records: records)
    }

    static func format(_ seconds: Double) -> String {
        let total = Int(seconds)
        let ms = Int(((seconds - Double(total)) * 1000).rounded())
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        let base = h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
        return ms > 0 ? base + String(format: ",%03d", ms) : base
    }
}

/// Sorgt für einen Mindestabstand zwischen Anfragen an denselben Dienst.
actor RequestThrottle {
    private let interval: TimeInterval
    private var next = Date.distantPast

    init(interval: TimeInterval) { self.interval = interval }

    func wait() async {
        let now = Date()
        let start = max(now, next)
        next = start.addingTimeInterval(interval)
        let delay = start.timeIntervalSince(now)
        if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
    }
}
