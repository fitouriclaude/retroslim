import Foundation

/// Per-game settings (shader and internal resolution) chosen in the game bar.
/// They take precedence over the system settings.
enum GameOverrides {
    private static let key = "gameOverrides"

    static func get(_ gameId: String) -> (shader: String?, factor: Int?) {
        let all = UserDefaults.standard.dictionary(forKey: key) ?? [:]
        let entry = all[gameId] as? [String: Any] ?? [:]
        return (entry["shader"] as? String, entry["factor"] as? Int)
    }

    static func set(_ gameId: String, shader: String? = nil, factor: Int? = nil) {
        var all = UserDefaults.standard.dictionary(forKey: key) ?? [:]
        var entry = all[gameId] as? [String: Any] ?? [:]
        if let shader { entry["shader"] = shader }
        if let factor { entry["factor"] = factor }
        all[gameId] = entry
        UserDefaults.standard.set(all, forKey: key)
    }

    static func clear(_ gameId: String) {
        var all = UserDefaults.standard.dictionary(forKey: key) ?? [:]
        all.removeValue(forKey: gameId)
        UserDefaults.standard.set(all, forKey: key)
    }

    static func has(_ gameId: String) -> Bool {
        let o = get(gameId)
        return o.shader != nil || o.factor != nil
    }

    /// System with this game's own settings applied.
    static func apply(to system: SystemConfig, game: Game) -> SystemConfig {
        let o = get(game.id)
        var copy = system
        if let shader = o.shader { copy.shader = shader }
        if let factor = o.factor { copy.factor = factor }
        return copy
    }
}

/// Systems light enough for RetroArch's rewind buffer.
enum Rewind {
    static let systems: Set<String> = ["nes", "snes", "gb", "gbc", "gba", "megadrive", "mastersystem", "gamegear", "pcengine", "atari2600", "sega32x"]
}
