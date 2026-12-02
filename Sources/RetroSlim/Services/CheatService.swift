import Foundation

/// Ein Cheat aus der libretro-Datenbank (Index = Position in der .cht-Datei, so zählt auch RetroArch).
struct CheatEntry: Hashable, Sendable, Identifiable {
    let index: Int
    let title: String
    let category: CheatCategory
    var id: Int { index }

    init(index: Int, title: String) {
        self.index = index
        self.title = title
        self.category = CheatCategory.of(title)
    }
}

/// Grobe Einordnung nach Stichwörtern im Namen – macht lange Cheat-Listen überschaubar.
enum CheatCategory: String, CaseIterable, Sendable, Identifiable {
    case health, items, money, look, progress, gameplay, master, other
    var id: String { rawValue }

    var label: String {
        switch self {
        case .health: return "Leben & Energie"
        case .items: return "Items & Waffen"
        case .money: return "Geld & Punkte"
        case .look: return "Aussehen & Figuren"
        case .progress: return "Level & Freischalten"
        case .gameplay: return "Spielwerte"
        case .master: return "Master-Codes"
        case .other: return "Sonstiges"
        }
    }

    var icon: String {
        switch self {
        case .health: return "heart.fill"
        case .items: return "shippingbox.fill"
        case .money: return "dollarsign.circle.fill"
        case .look: return "person.crop.circle.fill"
        case .progress: return "flag.checkered"
        case .gameplay: return "slider.horizontal.3"
        case .master: return "key.fill"
        case .other: return "ellipsis.circle.fill"
        }
    }

    /// Reihenfolge der Prüfung: spezifische Begriffe zuerst.
    private static let rules: [(CheatCategory, [String])] = [
        (.master, ["master code", "must be on", "enable code", "(m)", "master"]),
        (.health, [" live", "lives", "life", "health", "energy", " hp", "invinc", "invuln", "god mode", "damage", "hit point", "heart", "vitality",
                   "leben", "energie", "unverwundbar", "continue", "oxygen", " air "]),
        (.money, ["money", "gold", "coin", "cash", "rupee", " ring", "score", "point", "gil", "zenny", "dollar", " exp ", "experience", " xp", "credit",
                  "geld", "punkte", "munze", "münze"]),
        (.items, ["item", "weapon", "ammo", "inventory", "key", "armor", "armour", "bomb", "potion", "power", "missile", "bullet",
                  "grenade", "magic", " mp ", "card", "have all", "have ", "equip", "shield", "sword", "spell", " star ", "stars"]),
        (.look, ["play as", "looking", "giant", "tiny", " big ", "small", "color", "colour", "costume", " hat", "model", "size",
                 "invisible", "outfit", "palette", "texture", "wireframe", "metal", "head", "body", "appearance", "skin", "clothes",
                 "aussehen", "farbe", "figur"]),
        (.progress, ["level", "stage", "world", "unlock", "select", "start on", "start at", "start in", "debug", "area", "map", "mode",
                     "chapter", "round", "mission", "course", "track", "character", "ending", "boss", "clear", "warp"]),
        (.gameplay, ["time", "timer", "speed", "jump", "gravity", "always", "walk", "moon", "fly", "fast", "slow", "stat", "strength",
                     "agility", "luck", "attack", "defen", "max ", "infinite", "unlimited", "no ", "camera", "music", "sound",
                     "fps", "widescreen", "anywhere", "physics", "ai ", "enemy", "enemies", "cpu", "difficulty", "frame", "resolution"]),
    ]

    static func of(_ title: String) -> CheatCategory {
        let text = " " + title.lowercased() + " "
        for (category, words) in rules where words.contains(where: { text.contains($0) }) {
            return category
        }
        return .other
    }
}

/// Inhalt einer .cht-Datei (RetroArch-Format): Kopf „cheats = N“ und Schlüssel „cheatN_…“.
struct CheatFile: Sendable {
    struct Field: Sendable {
        let key: String
        let value: String
    }
    /// Pro Cheat alle Schlüssel (ohne Präfix „cheatN_“) mit ihrem Rohwert
    var entries: [[Field]]

    var cheats: [CheatEntry] {
        entries.enumerated().map { i, fields in
            let raw = fields.first { $0.key == "desc" }?.value ?? ""
            let title = CheatFile.unquote(raw).trimmingCharacters(in: .whitespaces)
            return CheatEntry(index: i, title: title.isEmpty ? "Cheat \(i + 1)" : title)
        }
    }

    static func parse(_ text: String) -> CheatFile? {
        var count = 0
        var fields: [Int: [Field]] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: "=", maxSplits: 1)
            guard parts.count == 2 else { continue }
            let key = parts[0].trimmingCharacters(in: .whitespaces)
            let value = parts[1].trimmingCharacters(in: .whitespaces)
            if key == "cheats" {
                count = Int(unquote(value)) ?? 0
                continue
            }
            guard key.hasPrefix("cheat"), let underscore = key.firstIndex(of: "_"),
                  let index = Int(key[key.index(key.startIndex, offsetBy: 5)..<underscore]) else { continue }
            fields[index, default: []].append(Field(key: String(key[key.index(after: underscore)...]), value: value))
        }
        guard count > 0 else { return nil }
        let entries = (0..<count).map { fields[$0] ?? [] }
        return CheatFile(entries: entries)
    }

    /// Datei für RetroArch schreiben – die gewünschten Cheats sind eingeschaltet.
    func render(enabled: Set<Int>) -> String {
        var lines = ["cheats = \(entries.count)", ""]
        for (i, fields) in entries.enumerated() {
            var hasEnable = false
            for field in fields {
                if field.key == "enable" {
                    hasEnable = true
                    lines.append("cheat\(i)_enable = \(enabled.contains(i) ? "true" : "false")")
                } else {
                    lines.append("cheat\(i)_\(field.key) = \(field.value)")
                }
            }
            if !hasEnable { lines.append("cheat\(i)_enable = \(enabled.contains(i) ? "true" : "false")") }
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }

    static func unquote(_ s: String) -> String {
        var t = s
        if t.hasPrefix("\""), t.hasSuffix("\""), t.count >= 2 { t = String(t.dropFirst().dropLast()) }
        return t
    }
}

/// Cheats aus der offiziellen libretro-Datenbank (github.com/libretro/libretro-database, Ordner „cht“).
/// Geladen wird nur bei Bedarf (Details öffnen, Spiel starten) und danach dauerhaft im Cache gehalten.
actor CheatService {
    static let shared = CheatService()

    /// Systeme mit Cheat-Ordner in der Datenbank (gleich dem libretro-Systemnamen)
    static let databaseFolders: Set<String> = [
        "Atari - 2600", "Atari - 7800", "Atari - Lynx", "Bandai - WonderSwan", "Bandai - WonderSwan Color",
        "FBNeo - Arcade Games", "NEC - PC Engine - TurboGrafx 16", "NEC - PC Engine CD - TurboGrafx-CD",
        "Nintendo - Game Boy", "Nintendo - Game Boy Advance", "Nintendo - Game Boy Color", "Nintendo - Nintendo 64",
        "Nintendo - Nintendo DS", "Nintendo - Nintendo Entertainment System", "Nintendo - Super Nintendo Entertainment System",
        "Nintendo - Virtual Boy", "SNK - Neo Geo Pocket", "SNK - Neo Geo Pocket Color", "Sega - 32X", "Sega - Dreamcast",
        "Sega - Game Gear", "Sega - Master System - Mark III", "Sega - Mega Drive - Genesis", "Sega - Mega-CD - Sega CD",
        "Sega - Saturn", "Sega - SG-1000", "Sony - PlayStation", "Sony - PlayStation Portable",
    ]

    /// Cheats gibt es für Systeme, die über RetroArch laufen (dort lassen sie sich im Spiel schalten).
    static func isSupported(_ system: SystemConfig, config: AppConfig) -> Bool {
        guard let name = system.libretroName, databaseFolders.contains(name) else { return false }
        return config.emulators[system.emulator]?.control == "retroarch"
    }

    /// Ordner, den RetroArch beim Start nach Cheats durchsucht (wird pro Start neu befüllt).
    static var activeFolder: URL { AppPaths.support.appendingPathComponent("cheats-active", isDirectory: true) }
    static var cacheFolder: URL { AppPaths.caches.appendingPathComponent("cheats", isDirectory: true) }
    private static var selectionFile: URL { AppPaths.support.appendingPathComponent("cheats-enabled.json") }

    private var indexes: [String: [String]] = [:]
    private var inFlight: [String: Task<CheatFile?, Never>] = [:]

    // MARK: Laden

    static func cacheFile(for game: Game) -> URL {
        let safe = game.stem.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: ":", with: "_")
        return cacheFolder.appendingPathComponent(game.systemId, isDirectory: true).appendingPathComponent(safe + ".cht")
    }

    /// Bereits geladene Cheats (ohne Netz).
    static func cached(for game: Game) -> CheatFile? {
        guard let text = try? String(contentsOf: cacheFile(for: game), encoding: .utf8) else { return nil }
        return CheatFile.parse(text)
    }

    /// Wurde schon gesucht und nichts gefunden?
    static func knownMissing(_ game: Game) -> Bool {
        FileManager.default.fileExists(atPath: cacheFile(for: game).appendingPathExtension("miss").path)
    }

    /// Cheats eines Spiels – aus dem Cache oder einmalig aus der Datenbank.
    func cheats(for game: Game, system: SystemConfig, force: Bool = false) async -> CheatFile? {
        let file = Self.cacheFile(for: game)
        let miss = file.appendingPathExtension("miss")
        if force {
            try? FileManager.default.removeItem(at: file)
            try? FileManager.default.removeItem(at: miss)
        }
        if let found = Self.cached(for: game) { return found }
        if FileManager.default.fileExists(atPath: miss.path) { return nil }
        guard let folder = system.libretroName, Self.databaseFolders.contains(folder) else { return nil }
        if let running = inFlight[game.id] { return await running.value }
        let task = Task<CheatFile?, Never> { await self.fetch(game: game, folder: folder, file: file, miss: miss) }
        inFlight[game.id] = task
        let result = await task.value
        inFlight[game.id] = nil
        return result
    }

    private func fetch(game: Game, folder: String, file: URL, miss: URL) async -> CheatFile? {
        guard let names = await index(folder) else { return nil }   // Netz nicht erreichbar: später erneut versuchen
        let fm = FileManager.default
        try? fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        var candidates = Self.match(stem: game.stem, in: names)
        if candidates.isEmpty, game.title != game.stem { candidates = Self.match(stem: game.title, in: names) }
        for name in candidates.prefix(3) {
            guard let url = URL(string: "https://raw.githubusercontent.com/libretro/libretro-database/master/cht/\(CoverService.encode(folder))/\(CoverService.encode(name)).cht"),
                  let response = try? await CoverService.get(url), response.1 == 200 else { continue }
            let text = String(decoding: response.0, as: UTF8.self)
            if let parsed = CheatFile.parse(text), !parsed.entries.isEmpty {
                try? text.write(to: file, atomically: true, encoding: .utf8)
                return parsed
            }
        }
        fm.createFile(atPath: miss.path, contents: Data())
        return nil
    }

    /// Passende Dateinamen: exakter Name zuerst, sonst gleicher Titel (Region aus dem ROM-Namen bevorzugt).
    static func match(stem: String, in names: [String]) -> [String] {
        let exact = CoverService.libretroName(stem)
        if names.contains(exact) { return [exact] }
        let key = ThumbnailService.key(stem)
        guard !key.isEmpty else { return [] }
        let regions = ["(USA)", "(USA, Europe)", "(World)", "(Europe)", "(Germany)", "(Japan, USA)", "(Japan)"]
        let romRegion = regions.first { stem.contains($0) }
        return names.filter { ThumbnailService.key($0) == key }.sorted { a, b in
            func score(_ n: String) -> Int {
                if let r = romRegion, n.contains(r) { return -10 }
                return regions.firstIndex { n.contains($0) } ?? 50
            }
            let (sa, sb) = (score(a), score(b))
            return sa != sb ? sa < sb : a.count < b.count
        }
    }

    /// Dateinamen (ohne .cht) eines Systemordners – einmal über die GitHub-API, dann dauerhaft gespeichert.
    private func index(_ folder: String) async -> [String]? {
        if let known = indexes[folder] { return known }
        let file = AppPaths.caches.appendingPathComponent("cheat-index", isDirectory: true)
            .appendingPathComponent(folder.replacingOccurrences(of: " ", with: "_") + ".json")
        if let data = try? Data(contentsOf: file), let names = try? JSONDecoder().decode([String].self, from: data) {
            indexes[folder] = names
            return names
        }
        guard let names = try? await Self.fetchIndex(folder) else { return nil }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(names).write(to: file, options: .atomic)
        indexes[folder] = names
        return names
    }

    private struct Tree: Decodable {
        let tree: [Entry]
        struct Entry: Decodable { let path: String; let type: String; let sha: String }
    }

    private static func fetchIndex(_ folder: String) async throws -> [String] {
        let headers = ["Accept": "application/vnd.github+json"]
        func tree(_ ref: String) async throws -> Tree {
            guard let url = URL(string: "https://api.github.com/repos/libretro/libretro-database/git/trees/\(ref)") else { throw SimpleError("URL") }
            let (data, code) = try await CoverService.get(url, headers: headers)
            guard code == 200 else { throw SimpleError("GitHub \(code)") }
            return try JSONDecoder().decode(Tree.self, from: data)
        }
        let root = try await tree("master")
        guard let cht = root.tree.first(where: { $0.path == "cht" && $0.type == "tree" }) else { return [] }
        let systems = try await tree(cht.sha)
        guard let sub = systems.tree.first(where: { $0.path == folder && $0.type == "tree" }) else { return [] }
        let list = try await tree(sub.sha)
        return list.tree.compactMap { $0.path.lowercased().hasSuffix(".cht") ? String($0.path.dropLast(4)) : nil }
    }

    // MARK: Auswahl (welche Cheats beim Start aktiv sind)

    static func enabled(for game: Game) -> Set<Int> {
        guard let data = try? Data(contentsOf: selectionFile),
              let all = try? JSONDecoder().decode([String: [Int]].self, from: data) else { return [] }
        return Set(all[game.id] ?? [])
    }

    static func setEnabled(_ indices: Set<Int>, for game: Game) {
        var all: [String: [Int]] = [:]
        if let data = try? Data(contentsOf: selectionFile),
           let stored = try? JSONDecoder().decode([String: [Int]].self, from: data) { all = stored }
        all[game.id] = indices.isEmpty ? nil : indices.sorted()
        try? FileManager.default.createDirectory(at: selectionFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(all).write(to: selectionFile, options: .atomic)
    }

    // MARK: Start

    /// Vor dem Start: Cheat-Datei dort ablegen, wo RetroArch sie sucht
    /// (`<cheat_database_path>/<Core-Name>/<ROM-Name>.cht`). Liefert die geladenen Cheats.
    static func prepareLaunch(game: Game, system: SystemConfig, emulator: EmulatorConfig) -> CheatFile? {
        let fm = FileManager.default
        clearActive()
        guard let core = system.core, let file = cached(for: game) else { return nil }
        // Alle aus: Die gewählten schaltet die Spielleiste ein, sobald das Spiel läuft
        let text = file.render(enabled: [])
        let romName = game.url.deletingPathExtension().lastPathComponent
        for name in coreNames(core: core, emulator: emulator) {
            let dir = activeFolder.appendingPathComponent(name, isDirectory: true)
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            try? text.write(to: dir.appendingPathComponent(romName + ".cht"), atomically: true, encoding: .utf8)
        }
        return file
    }

    /// Ordner leeren, damit keine Cheats eines anderen Spiels geladen werden.
    static func clearActive() {
        try? FileManager.default.removeItem(at: activeFolder)
        try? FileManager.default.createDirectory(at: activeFolder, withIntermediateDirectories: true)
    }

    /// Anzeigename des Cores (so benennt RetroArch den Unterordner) – aus der .info-Datei, sonst bekannte Namen.
    static func coreNames(core: String, emulator: EmulatorConfig) -> [String] {
        var names: [String] = []
        let coresDir = URL(fileURLWithPath: (emulator.coresDir ?? "~/Library/Application Support/RetroArch/cores").expandingTilde, isDirectory: true)
        let infoDirs = [coresDir.deletingLastPathComponent().appendingPathComponent("info"), coresDir]
        for dir in infoDirs {
            let info = dir.appendingPathComponent("\(core)_libretro.info")
            guard let text = try? String(contentsOf: info, encoding: .utf8) else { continue }
            for line in text.split(whereSeparator: \.isNewline) {
                let parts = line.split(separator: "=", maxSplits: 1)
                if parts.count == 2, parts[0].trimmingCharacters(in: .whitespaces) == "corename" {
                    let value = CheatFile.unquote(parts[1].trimmingCharacters(in: .whitespaces))
                    if !value.isEmpty { names.append(value) }
                }
            }
        }
        if let known = knownCoreNames[core] { names.append(contentsOf: known) }
        var seen = Set<String>()
        return names.filter { !$0.contains("/") && seen.insert($0).inserted }
    }

    static let knownCoreNames: [String: [String]] = [
        "snes9x": ["Snes9x"], "mesen": ["Mesen"], "nestopia": ["Nestopia"], "fceumm": ["FCEUmm"],
        "gambatte": ["Gambatte"], "mgba": ["mGBA"], "genesis_plus_gx": ["Genesis Plus GX"], "picodrive": ["PicoDrive"],
        "mupen64plus_next": ["Mupen64Plus-Next", "Mupen64Plus-Next OpenGL"], "parallel_n64": ["ParaLLEl N64"],
        "swanstation": ["SwanStation"], "mednafen_psx_hw": ["Beetle PSX HW"], "mednafen_psx": ["Beetle PSX"],
        "pcsx_rearmed": ["PCSX-ReARMed"], "mednafen_saturn": ["Beetle Saturn"], "yabasanshiro": ["YabaSanshiro"],
        "flycast": ["Flycast"], "ppsspp": ["PPSSPP"], "melonds": ["melonDS"], "melondsds": ["melonDS DS"], "desmume": ["DeSmuME"],
        "mednafen_pce_fast": ["Beetle PCE Fast"], "mednafen_pce": ["Beetle PCE"], "stella": ["Stella"], "stella2014": ["Stella 2014"],
        "fbneo": ["FinalBurn Neo"], "handy": ["Handy"], "prosystem": ["ProSystem"], "mednafen_wswan": ["Beetle WonderSwan"],
        "mednafen_ngp": ["Beetle NeoPop"], "mednafen_vb": ["Beetle VB"],
    ]
}
