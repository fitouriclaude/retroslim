import Foundation

/// Curated RetroArch shaders (Slang). Paths relative to …/RetroArch/shaders/shaders_slang.
/// Shaders that aren't installed are hidden automatically.
struct ShaderPreset: Identifiable, Hashable {
    let id: String
    let name: String
    let detail: String
    let path: String?          // nil = no shader
    let group: Kind

    enum Kind: String, CaseIterable {
        case none = "None"
        case crt = "CRT TV"
        case lcd = "Handheld display"
        case smooth = "HD smoothing"
    }

    static let all: [ShaderPreset] = [
        ShaderPreset(id: "none", name: "Off", detail: "Sharp, unprocessed pixels", path: nil, group: .none),
        ShaderPreset(id: "crt-guest", name: "CRT Guest Advanced", detail: "Very realistic CRT look – recommended",
                     path: "crt/crt-guest-advanced.slangp", group: .crt),
        ShaderPreset(id: "crt-royale", name: "CRT Royale", detail: "Elaborate shadow mask with glow",
                     path: "crt/crt-royale.slangp", group: .crt),
        ShaderPreset(id: "crt-geom", name: "CRT Geom", detail: "Curved tube, like OpenEmu",
                     path: "crt/crt-geom.slangp", group: .crt),
        ShaderPreset(id: "crt-lottes", name: "CRT Lottes", detail: "Clear scanlines, vivid colors",
                     path: "crt/crt-lottes.slangp", group: .crt),
        ShaderPreset(id: "crt-easymode", name: "CRT Easymode", detail: "Subtle scanlines, very sharp",
                     path: "crt/crt-easymode.slangp", group: .crt),
        ShaderPreset(id: "zfast-crt", name: "zfast CRT", detail: "Light CRT look, very efficient",
                     path: "crt/zfast-crt.slangp", group: .crt),
        ShaderPreset(id: "lcd-grid", name: "LCD grid", detail: "Pixel grid like a handheld display",
                     path: "handheld/lcd-grid-v2.slangp", group: .lcd),
        ShaderPreset(id: "gb-pocket", name: "Game Boy Pocket", detail: "Original display with dot matrix",
                     path: "handheld/gameboy-pocket.slangp", group: .lcd),
        ShaderPreset(id: "gba-dot", name: "GBA dot matrix", detail: "Game Boy Advance display",
                     path: "handheld/gameboy-advance-dot-matrix.slangp", group: .lcd),
        ShaderPreset(id: "nds-grid", name: "DS-Display", detail: "LCD grid for Nintendo DS",
                     path: "handheld/nds-lcd-grid-v2.slangp", group: .lcd),
        ShaderPreset(id: "scalefx", name: "ScaleFX", detail: "Smooth edges, keeps detail",
                     path: "edge-smoothing/scalefx/scalefx.slangp", group: .smooth),
        ShaderPreset(id: "xbrz", name: "xBRZ", detail: "Softened pixel art",
                     path: "edge-smoothing/xbrz/xbrz-freescale.slangp", group: .smooth),
    ]

    static func find(_ id: String?) -> ShaderPreset? { all.first { $0.id == id } }

    /// Recommended shader per system (when the user hasn't chosen one).
    static func recommended(for systemId: String, fallback: String) -> String {
        switch systemId {
        case "gb": return "gb-pocket"
        case "gbc", "gamegear": return "lcd-grid"
        case "gba": return "gba-dot"
        case "nds": return "nds-grid"
        case "n64", "psx", "saturn", "dreamcast", "psp": return "none"   // 3D: internal resolution instead of a shader
        default: return fallback
        }
    }

    static var shaderRoot: String { "~/Library/Application Support/RetroArch/shaders/shaders_slang".expandingTilde }

    func fullPath(root: String = ShaderPreset.shaderRoot) -> String? {
        guard let path else { return nil }
        return (root as NSString).appendingPathComponent(path)
    }

    var isInstalled: Bool {
        guard let full = fullPath() else { return true }
        return FileManager.default.fileExists(atPath: full)
    }
}

extension AppConfig {
    /// A system's chosen shader (system setting → recommendation → default).
    func shaderID(for system: SystemConfig) -> String {
        system.shader ?? ShaderPreset.recommended(for: system.id, fallback: gameWindow.defaultShader)
    }

    func factor(for system: SystemConfig) -> Int {
        max(1, system.factor ?? upscaling.factor)
    }
}
