import Foundation

/// Per-game choices the user made – in one file, Application Support/RetroSlim/game-settings.json
/// (Foundation 2026; before that they were spread over UserDefaults):
/// - `overrides`: shader / internal resolution chosen in the game bar (was `gameOverrides`)
/// - `romLanguages`: chosen language version of a merged game (was `romLanguages`)
/// - `adventureLanguages`: language of a free adventure (was `adventureLang.<id>`)
///
/// Read and written under one lock; writes go out in the background (`JSONFileStore`).
/// The old UserDefaults values are moved over once and only removed after the file was written.
struct PerGameSettings: Codable, Equatable {
    struct Override: Codable, Equatable {
        var shader: String?
        var factor: Int?
    }

    var version: Int = PerGameSettings.currentVersion
    var overrides: [String: Override] = [:]
    var romLanguages: [String: String] = [:]
    var adventureLanguages: [String: String] = [:]

    static let currentVersion = 1

    init() {}

    // Tolerant: a missing group is just empty (future versions may add more)
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        overrides = try c.decodeIfPresent([String: Override].self, forKey: .overrides) ?? [:]
        romLanguages = try c.decodeIfPresent([String: String].self, forKey: .romLanguages) ?? [:]
        adventureLanguages = try c.decodeIfPresent([String: String].self, forKey: .adventureLanguages) ?? [:]
    }
}

enum GameSettingsStore {
    static let fileName = "game-settings.json"
    static var file: JSONFileStore<PerGameSettings> { .support(fileName) }

    /// UserDefaults keys of the old storage
    static let legacyOverridesKey = "gameOverrides"
    static let legacyLanguagesKey = "romLanguages"
    static let legacyAdventurePrefix = "adventureLang."

    private static let lock = NSLock()
    nonisolated(unsafe) private static var cached: PerGameSettings?

    /// Current state (loaded and migrated on first use).
    static var current: PerGameSettings {
        lock.lock(); defer { lock.unlock() }
        return loaded()
    }

    /// Change and store.
    static func update(_ change: (inout PerGameSettings) -> Void) {
        lock.lock(); defer { lock.unlock() }
        var settings = loaded()
        change(&settings)
        guard settings != cached else { return }
        cached = settings
        file.save(settings)
    }

    /// Forget the loaded state (after a restore/reset the file is read again).
    static func reset() {
        lock.lock(); defer { lock.unlock() }
        cached = nil
    }

    private static func loaded() -> PerGameSettings {
        if let cached { return cached }
        var settings = file.load() ?? PerGameSettings()
        migrate(into: &settings, defaults: .standard, store: file)
        cached = settings
        return settings
    }

    /// Moves the old UserDefaults values into the file. Old values win over the file's for the same game
    /// (they can only be there again if an older settings backup was restored). Removed only once the
    /// file is on disk and readable – nothing is lost if writing fails.
    static func migrate(into settings: inout PerGameSettings, defaults: UserDefaults, store: JSONFileStore<PerGameSettings>) {
        let legacy = legacyValues(defaults)
        guard !legacy.keys.isEmpty else { return }
        for (id, entry) in legacy.overrides {
            var merged = settings.overrides[id] ?? PerGameSettings.Override()
            if let shader = entry.shader { merged.shader = shader }
            if let factor = entry.factor { merged.factor = factor }
            settings.overrides[id] = merged
        }
        settings.romLanguages.merge(legacy.romLanguages) { _, old in old }
        settings.adventureLanguages.merge(legacy.adventureLanguages) { _, old in old }
        store.saveNow(settings)
        guard let written = store.load(), written == settings else { return }
        for key in legacy.keys { defaults.removeObject(forKey: key) }
    }

    static func legacyValues(_ defaults: UserDefaults) -> (overrides: [String: PerGameSettings.Override], romLanguages: [String: String],
                                                           adventureLanguages: [String: String], keys: [String]) {
        var keys: [String] = []
        var overrides: [String: PerGameSettings.Override] = [:]
        if let all = defaults.dictionary(forKey: legacyOverridesKey) {
            keys.append(legacyOverridesKey)
            for (id, value) in all {
                guard let entry = value as? [String: Any] else { continue }
                let shader = entry["shader"] as? String
                let factor = (entry["factor"] as? Int) ?? (entry["factor"] as? NSNumber)?.intValue
                if shader != nil || factor != nil { overrides[id] = PerGameSettings.Override(shader: shader, factor: factor) }
            }
        }
        var languages: [String: String] = [:]
        if let stored = defaults.dictionary(forKey: legacyLanguagesKey) {
            keys.append(legacyLanguagesKey)
            for (id, value) in stored { if let code = value as? String { languages[id] = code } }
        }
        var adventures: [String: String] = [:]
        for (key, value) in defaults.dictionaryRepresentation() where key.hasPrefix(legacyAdventurePrefix) {
            guard let code = value as? String else { continue }
            keys.append(key)
            adventures[String(key.dropFirst(legacyAdventurePrefix.count))] = code
        }
        return (overrides, languages, adventures, keys)
    }
}
