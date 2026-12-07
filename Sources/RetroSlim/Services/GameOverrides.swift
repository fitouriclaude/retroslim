import Foundation

/// Per-game settings (shader and internal resolution) chosen in the game bar.
/// They take precedence over the system settings.
enum GameOverrides {
    static func get(_ gameId: String) -> (shader: String?, factor: Int?) {
        let entry = GameSettingsStore.current.overrides[gameId]
        return (entry?.shader, entry?.factor)
    }

    static func set(_ gameId: String, shader: String? = nil, factor: Int? = nil) {
        GameSettingsStore.update { settings in
            var entry = settings.overrides[gameId] ?? PerGameSettings.Override()
            if let shader { entry.shader = shader }
            if let factor { entry.factor = factor }
            settings.overrides[gameId] = entry
        }
    }

    static func clear(_ gameId: String) {
        GameSettingsStore.update { $0.overrides[gameId] = nil }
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
