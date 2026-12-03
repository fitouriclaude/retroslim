import CryptoKit
import Foundation
import Observation

// MARK: - Models

struct RAAchievement: Identifiable, Hashable {
    let id: Int
    let title: String
    let description: String
    let points: Int
    let badge: String
    let numAwarded: Int
    let earned: Date?
    let earnedHardcore: Date?
    let order: Int
    let type: String?

    var unlocked: Bool { earned != nil || earnedHardcore != nil }
    var badgeURL: URL? { URL(string: "https://media.retroachievements.org/Badge/\(badge)\(unlocked ? "" : "_lock").png") }
}

struct RAGameProgress {
    let gameID: Int
    let title: String
    let players: Int
    let achievements: [RAAchievement]
    var unlocked: Int { achievements.filter(\.unlocked).count }
    var total: Int { achievements.count }
    var points: Int { achievements.reduce(0) { $0 + $1.points } }
    var earnedPoints: Int { achievements.filter(\.unlocked).reduce(0) { $0 + $1.points } }
    /// Share of players who unlocked an achievement (0…1)
    func rarity(_ a: RAAchievement) -> Double { players > 0 ? Double(a.numAwarded) / Double(players) : 0 }
}

struct RAProfile: Codable, Equatable {
    var user: String
    var points: Int
    var softcorePoints: Int
    var rank: Int?
    var totalRanked: Int?
    var pic: String?
    var motto: String?
    var picURL: URL? { pic.flatMap { URL(string: "https://media.retroachievements.org" + $0) } }
}

struct RARecent: Identifiable, Codable, Hashable {
    var id: String { "\(gameID)-\(achievementID)" }
    var achievementID: Int
    var title: String
    var description: String
    var points: Int
    var badge: String
    var gameTitle: String
    var gameID: Int
    var console: String
    var date: Date?
    var hardcore: Bool
    var badgeURL: URL? { URL(string: "https://media.retroachievements.org/Badge/\(badge).png") }
}

// MARK: - Service

/// RetroAchievements: profile, achievements per game (matched by ROM hash like RetroArch, otherwise by title),
/// progress badges, RetroArch login (token only – the password is never stored).
@MainActor @Observable
final class AchievementService {
    static let shared = AchievementService()

    var profile: RAProfile?
    var recent: [RARecent] = []
    /// RA game ID → (unlocked, total) for games with progress
    var completion: [Int: (Int, Int)] = [:]
    /// Local game ID → RA game ID (0 = no match)
    var matches: [String: Int] = [:]
    var loginError: String?
    var busy = false
    /// Bumps when a play session unlocked something (views reload)
    var revision = 0

    @ObservationIgnored private var progressCache: [Int: RAGameProgress] = [:]
    @ObservationIgnored private var lists: [Int: [[String: Any]]] = [:]
    @ObservationIgnored private var matching = false

    static let consoles: [String: Int] = [
        "megadrive": 1, "n64": 2, "snes": 3, "gb": 4, "gba": 5, "gbc": 6, "nes": 7, "pcengine": 8,
        "sega32x": 10, "mastersystem": 11, "psx": 12, "gamegear": 15, "gc": 16, "nds": 18, "ps2": 21,
        "atari2600": 25, "arcade": 27, "saturn": 39, "dreamcast": 40, "psp": 41,
    ]
    /// Systems hashed like RetroArch (whole file / without header)
    static let hashed: Set<String> = ["nes", "snes", "n64", "gb", "gbc", "gba", "megadrive", "mastersystem",
                                      "gamegear", "sega32x", "pcengine", "atari2600", "arcade"]

    private init() {
        matches = (try? JSONDecoder().decode([String: Int].self, from: Data(contentsOf: Self.matchFile))) ?? [:]
        if let data = try? Data(contentsOf: Self.profileFile) { profile = try? JSONDecoder().decode(RAProfile.self, from: data) }
    }

    // MARK: Settings

    static var key: String { LocalSecrets.retroAchievementsKey }
    /// Account: the RetroArch login if set, otherwise the user from local-secrets.json
    static var user: String {
        let login = UserDefaults.standard.string(forKey: "raUser") ?? ""
        return login.isEmpty ? LocalSecrets.retroAchievementsUser : login
    }
    static var enabled: Bool { !key.isEmpty && !user.isEmpty }
    static var token: String { UserDefaults.standard.string(forKey: "raToken") ?? "" }
    static var loggedIn: Bool { !token.isEmpty }
    static var hardcore: Bool { UserDefaults.standard.bool(forKey: "raHardcore") }

    /// Lines for RetroArch's appendconfig (only when logged in).
    nonisolated static func retroArchLines() -> [String] {
        let defaults = UserDefaults.standard
        let token = defaults.string(forKey: "raToken") ?? ""
        let user = defaults.string(forKey: "raUser") ?? ""
        guard !token.isEmpty, !user.isEmpty else { return ["cheevos_enable = \"false\""] }
        let hard = defaults.bool(forKey: "raHardcore")
        return ["cheevos_enable = \"true\"", "cheevos_username = \"\(user)\"", "cheevos_token = \"\(token)\"",
                "cheevos_password = \"\"", "cheevos_hardcore_mode_enable = \"\(hard)\"",
                "cheevos_visibility_unlock = \"true\"", "cheevos_visibility_mastery = \"true\"",
                "cheevos_badges_enable = \"true\"", "cheevos_richpresence_enable = \"true\""]
    }

    nonisolated static var hardcoreActive: Bool {
        let d = UserDefaults.standard
        return d.bool(forKey: "raHardcore") && !(d.string(forKey: "raToken") ?? "").isEmpty
    }

    private static var folder: URL {
        let url = AppPaths.caches.appendingPathComponent("retroachievements", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
    private static var matchFile: URL { folder.appendingPathComponent("matches.json") }
    private static var profileFile: URL { folder.appendingPathComponent("profile.json") }

    // MARK: Login (RetroArch)

    /// Exchanges the password once for a token; only the token is kept.
    func login(user: String, password: String) async -> Bool {
        loginError = nil
        busy = true
        defer { busy = false }
        var request = URLRequest(url: URL(string: "https://retroachievements.org/dorequest.php")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("RetroSlim/6.1", forHTTPHeaderField: "User-Agent")
        func enc(_ v: String) -> String { v.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "" }
        request.httpBody = "r=login2&u=\(enc(user))&p=\(enc(password))".data(using: .utf8)
        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            loginError = "RetroAchievements is not reachable."
            return false
        }
        guard json["Success"] as? Bool == true, let token = json["Token"] as? String, !token.isEmpty else {
            loginError = (json["Error"] as? String) ?? "Login failed."
            return false
        }
        UserDefaults.standard.set((json["User"] as? String) ?? user, forKey: "raUser")
        UserDefaults.standard.set(token, forKey: "raToken")
        await refreshProfile()
        return true
    }

    func logout() {
        UserDefaults.standard.removeObject(forKey: "raToken")
        UserDefaults.standard.removeObject(forKey: "raUser")
        revision += 1
    }

    // MARK: Web API

    private func api(_ endpoint: String, _ params: [String: String]) async -> Any? {
        guard Self.enabled else { return nil }
        var c = URLComponents(string: "https://retroachievements.org/API/\(endpoint).php")!
        c.queryItems = params.map { URLQueryItem(name: $0.key, value: $0.value) } + [URLQueryItem(name: "y", value: Self.key)]
        guard let url = c.url else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue("RetroSlim/6.1", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONSerialization.jsonObject(with: data)
    }

    /// Profile card, recently unlocked achievements and progress badges.
    func refreshProfile() async {
        guard Self.enabled else { return }
        let user = Self.user
        if let s = await api("API_GetUserSummary", ["u": user, "g": "0", "a": "0"]) as? [String: Any] {
            let fresh = RAProfile(user: (s["User"] as? String) ?? user, points: int(s["TotalPoints"]),
                                  softcorePoints: int(s["TotalSoftcorePoints"]),
                                  rank: s["Rank"].map { int($0) }, totalRanked: s["TotalRanked"].map { int($0) },
                                  pic: s["UserPic"] as? String, motto: s["Motto"] as? String)
            profile = fresh
            try? JSONEncoder().encode(fresh).write(to: Self.profileFile)
        }
        if let list = await api("API_GetUserRecentAchievements", ["u": user, "m": "43200"]) as? [[String: Any]] {
            recent = list.map { a in
                RARecent(achievementID: int(a["AchievementID"]), title: str(a["Title"]), description: str(a["Description"]),
                         points: int(a["Points"]), badge: str(a["BadgeName"]), gameTitle: str(a["GameTitle"]),
                         gameID: int(a["GameID"]), console: str(a["ConsoleName"]), date: date(a["Date"]),
                         hardcore: int(a["HardcoreMode"]) == 1)
            }
        }
        if let c = await api("API_GetUserCompletionProgress", ["u": user, "c": "500"]) as? [String: Any],
           let results = c["Results"] as? [[String: Any]] {
            var map: [Int: (Int, Int)] = [:]
            for r in results {
                let got = max(int(r["NumAwarded"]), int(r["NumAwardedHardcore"]))
                map[int(r["GameID"])] = (got, int(r["MaxPossible"]))
            }
            completion = map
        }
    }

    /// Achievements of a game with the user's progress (cached for the session).
    func progress(for game: Game, force: Bool = false) async -> RAGameProgress? {
        guard Self.enabled, let raID = await match(game), raID > 0 else { return nil }
        if !force, let cached = progressCache[raID] { return cached }
        guard let g = await api("API_GetGameInfoAndUserProgress", ["g": String(raID), "u": Self.user]) as? [String: Any] else { return nil }
        let raw = (g["Achievements"] as? [String: Any]) ?? [:]
        let list: [RAAchievement] = raw.values.compactMap { $0 as? [String: Any] }.map { a in
            RAAchievement(id: int(a["ID"]), title: str(a["Title"]), description: str(a["Description"]),
                          points: int(a["Points"]), badge: str(a["BadgeName"]), numAwarded: int(a["NumAwarded"]),
                          earned: date(a["DateEarned"]), earnedHardcore: date(a["DateEarnedHardcore"]),
                          order: int(a["DisplayOrder"]), type: a["type"] as? String)
        }.sorted { ($0.order, $0.id) < ($1.order, $1.id) }
        let result = RAGameProgress(gameID: raID, title: str(g["Title"]), players: int(g["NumDistinctPlayers"]), achievements: list)
        progressCache[raID] = result
        if result.total > 0 { completion[raID] = (result.unlocked, result.total) }
        return result
    }

    /// Progress for a tile badge (only for matched games with progress).
    func badge(for game: Game) -> (Int, Int)? {
        guard let id = matches[game.id], id > 0 else { return nil }
        return completion[id]
    }

    /// After a play session: reload and report new unlocks.
    func sessionEnded(_ game: Game) async -> Int {
        guard Self.enabled, let id = matches[game.id], id > 0 else { return 0 }
        let before = progressCache[id]?.unlocked ?? completion[id]?.0 ?? 0
        guard let fresh = await progress(for: game, force: true) else { return 0 }
        revision += 1
        Task { await refreshProfile() }
        return max(0, fresh.unlocked - before)
    }

    // MARK: Matching

    /// RA game ID for a game: hash like RetroArch for cartridges and arcade, otherwise title. Remembered.
    func match(_ game: Game) async -> Int? {
        if let known = matches[game.id], known > 0 { return known }
        guard let console = Self.consoles[game.systemId] else { return nil }
        guard let list = await gameList(console) else { return nil }
        let system = game.systemId
        let url = game.url
        let hash: String? = Self.hashed.contains(system)
            ? await Task.detached(priority: .utility) { Self.hash(url, system: system) }.value : nil
        let id = Self.find(in: list, hash: hash, title: game.title)
        matches[game.id] = id ?? 0
        saveMatches()
        return id
    }

    /// Matches the whole library once in the background (hash for cartridges, title for discs).
    func matchLibrary(_ games: [Game]) {
        guard Self.enabled, !matching else { return }
        let open = games.filter { matches[$0.id] == nil && Self.consoles[$0.systemId] != nil }
        guard !open.isEmpty else { Task { await refreshProfile() }; return }
        matching = true
        Task {
            await refreshProfile()
            for game in open { _ = await match(game) }
            matching = false
        }
    }

    private func saveMatches() {
        try? JSONEncoder().encode(matches).write(to: Self.matchFile)
    }

    private func gameList(_ console: Int) async -> [[String: Any]]? {
        if let list = lists[console] { return list }
        let file = Self.folder.appendingPathComponent("games-\(console).json")
        let age = (try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate).map { -$0.timeIntervalSinceNow } ?? .infinity
        if age < 7 * 86_400, let data = try? Data(contentsOf: file),
           let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
            lists[console] = list
            return list
        }
        guard let list = await api("API_GetGameList", ["i": String(console), "h": "1", "f": "1"]) as? [[String: Any]] else { return nil }
        if let data = try? JSONSerialization.data(withJSONObject: list) { try? data.write(to: file) }
        lists[console] = list
        return list
    }

    nonisolated static func find(in list: [[String: Any]], hash: String?, title: String) -> Int? {
        if let hash {
            for g in list where ((g["Hashes"] as? [String]) ?? []).contains(where: { $0.lowercased() == hash }) {
                return intValue(g["ID"])
            }
        }
        let wanted = normalize(title)
        guard !wanted.isEmpty else { return nil }
        for g in list {
            let t = (g["Title"] as? String) ?? ""
            if t.hasPrefix("~") || t.contains("[Subset") { continue }
            if normalize(t) == wanted { return intValue(g["ID"]) }
        }
        return nil
    }

    /// "Legend of Zelda, The: A Link to the Past (USA)" → "legendofzeldaalinktothepast"
    nonisolated static func normalize(_ title: String) -> String {
        var t = title.lowercased()
        t = t.replacingOccurrences(of: "\\s*[\\(\\[][^\\)\\]]*[\\)\\]]", with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: ", the", with: "")
        if t.hasPrefix("the ") { t.removeFirst(4) }
        t = t.replacingOccurrences(of: "&", with: "and")
        return String(t.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(Character.init))
    }

    // MARK: Hashing (like rcheevos)

    nonisolated static func hash(_ url: URL, system: String) -> String? {
        if system == "arcade" {
            return md5(Data(url.deletingPathExtension().lastPathComponent.utf8))
        }
        guard var data = romData(url) else { return nil }
        return hashROM(&data, system: system)
    }

    nonisolated static func hashROM(_ data: inout Data, system: String) -> String? {
        switch system {
        case "nes":
            if data.count > 16, data.prefix(4) == Data([0x4E, 0x45, 0x53, 0x1A]) || data.prefix(4) == Data([0x46, 0x44, 0x53, 0x1A]) {
                data = data.dropFirst(16)
            }
        case "snes":
            if data.count % 8192 == 512 { data = data.dropFirst(512) }
        case "pcengine":
            if data.count % 131_072 == 512 { data = data.dropFirst(512) }
        case "n64":
            data = n64BigEndian(data)
        default: break
        }
        return md5(data)
    }

    /// Reads the ROM (first file of a zip), at most 64 MB.
    nonisolated private static func romData(_ url: URL) -> Data? {
        if url.pathExtension.lowercased() == "zip" {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
            p.arguments = ["-p", url.path]
            let pipe = Pipe()
            p.standardOutput = pipe
            p.standardError = FileHandle.nullDevice
            guard (try? p.run()) != nil else { return nil }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            return data.isEmpty || data.count > 64 << 20 ? nil : data
        }
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard size > 0, size <= 64 << 20 else { return nil }
        return try? Data(contentsOf: url)
    }

    nonisolated static func n64BigEndian(_ data: Data) -> Data {
        guard data.count >= 4 else { return data }
        var bytes = [UInt8](data)
        switch (bytes[0], bytes[1]) {
        case (0x37, 0x80):   // .v64 – 16-bit swapped
            var i = 0
            while i + 1 < bytes.count { bytes.swapAt(i, i + 1); i += 2 }
        case (0x40, 0x12):   // .n64 – 32-bit little endian
            var i = 0
            while i + 3 < bytes.count { bytes.swapAt(i, i + 3); bytes.swapAt(i + 1, i + 2); i += 4 }
        default: return data
        }
        return Data(bytes)
    }

    nonisolated static func md5(_ data: Data) -> String {
        Insecure.MD5.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    nonisolated static func intValue(_ any: Any?) -> Int {
        if let i = any as? Int { return i }
        if let s = any as? String { return Int(s) ?? 0 }
        if let d = any as? Double { return Int(d) }
        return 0
    }
}

private func int(_ any: Any?) -> Int { AchievementService.intValue(any) }
private func str(_ any: Any?) -> String { (any as? String) ?? "" }
private let raDateFormatter: DateFormatter = {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = TimeZone(identifier: "UTC")
    f.dateFormat = "yyyy-MM-dd HH:mm:ss"
    return f
}()
private func date(_ any: Any?) -> Date? {
    guard let s = any as? String, !s.isEmpty else { return nil }
    return raDateFormatter.date(from: s)
}
