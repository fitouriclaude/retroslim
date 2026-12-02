import Foundation

/// Kuratierte RetroArch-Shader (Slang). Pfade relativ zu …/RetroArch/shaders/shaders_slang.
/// Nicht installierte Shader werden automatisch ausgeblendet.
struct ShaderPreset: Identifiable, Hashable {
    let id: String
    let name: String
    let detail: String
    let path: String?          // nil = kein Shader
    let group: Kind

    enum Kind: String, CaseIterable {
        case none = "Ohne"
        case crt = "Röhrenfernseher"
        case lcd = "Handheld-Display"
        case smooth = "HD-Glättung"
    }

    static let all: [ShaderPreset] = [
        ShaderPreset(id: "none", name: "Aus", detail: "Scharfe, unbearbeitete Pixel", path: nil, group: .none),
        ShaderPreset(id: "crt-guest", name: "CRT Guest Advanced", detail: "Sehr realistischer Röhren-Look – Empfehlung",
                     path: "crt/crt-guest-advanced.slangp", group: .crt),
        ShaderPreset(id: "crt-royale", name: "CRT Royale", detail: "Aufwendige Lochmaske mit Leuchten",
                     path: "crt/crt-royale.slangp", group: .crt),
        ShaderPreset(id: "crt-geom", name: "CRT Geom", detail: "Gewölbte Röhre, wie OpenEmu",
                     path: "crt/crt-geom.slangp", group: .crt),
        ShaderPreset(id: "crt-lottes", name: "CRT Lottes", detail: "Klare Scanlines, kräftige Farben",
                     path: "crt/crt-lottes.slangp", group: .crt),
        ShaderPreset(id: "crt-easymode", name: "CRT Easymode", detail: "Dezente Scanlines, sehr scharf",
                     path: "crt/crt-easymode.slangp", group: .crt),
        ShaderPreset(id: "zfast-crt", name: "zfast CRT", detail: "Leichter Röhren-Look, sehr sparsam",
                     path: "crt/zfast-crt.slangp", group: .crt),
        ShaderPreset(id: "lcd-grid", name: "LCD-Raster", detail: "Pixelraster wie ein Handheld-Display",
                     path: "handheld/lcd-grid-v2.slangp", group: .lcd),
        ShaderPreset(id: "gb-pocket", name: "Game Boy Pocket", detail: "Original-Display mit Punktmatrix",
                     path: "handheld/gameboy-pocket.slangp", group: .lcd),
        ShaderPreset(id: "gba-dot", name: "GBA Punktmatrix", detail: "Game-Boy-Advance-Display",
                     path: "handheld/gameboy-advance-dot-matrix.slangp", group: .lcd),
        ShaderPreset(id: "nds-grid", name: "DS-Display", detail: "LCD-Raster für Nintendo DS",
                     path: "handheld/nds-lcd-grid-v2.slangp", group: .lcd),
        ShaderPreset(id: "scalefx", name: "ScaleFX", detail: "Glatte Kanten, bleibt detailreich",
                     path: "edge-smoothing/scalefx/scalefx.slangp", group: .smooth),
        ShaderPreset(id: "xbrz", name: "xBRZ", detail: "Weich gezeichnete Pixel-Art",
                     path: "edge-smoothing/xbrz/xbrz-freescale.slangp", group: .smooth),
    ]

    static func find(_ id: String?) -> ShaderPreset? { all.first { $0.id == id } }

    /// Empfohlener Shader pro System (wenn der Nutzer nichts gewählt hat).
    static func recommended(for systemId: String, fallback: String) -> String {
        switch systemId {
        case "gb": return "gb-pocket"
        case "gbc", "gamegear": return "lcd-grid"
        case "gba": return "gba-dot"
        case "nds": return "nds-grid"
        case "n64", "psx", "saturn", "dreamcast", "psp": return "none"   // 3D: interne Auflösung statt Shader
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
    /// Gewählter Shader eines Systems (System-Einstellung → Empfehlung → Standard).
    func shaderID(for system: SystemConfig) -> String {
        system.shader ?? ShaderPreset.recommended(for: system.id, fallback: gameWindow.defaultShader)
    }

    func factor(for system: SystemConfig) -> Int {
        max(1, system.factor ?? upscaling.factor)
    }
}
