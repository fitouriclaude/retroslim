import Foundation

/// Curated RetroArch shaders (Slang). Paths relative to …/RetroArch/shaders/shaders_slang.
/// Shaders that aren't installed are hidden automatically.
struct ShaderPreset: Identifiable, Hashable, Decodable {
    let id: String
    let name: String
    let detail: String
    let path: String?          // nil = no shader
    let group: Kind

    enum Kind: String, CaseIterable, Decodable {
        case none = "None"
        case crt = "CRT TV"
        case lcd = "Handheld display"
        case smooth = "HD smoothing"

        /// In the catalog by case name (“crt”), not by label
        init(from decoder: Decoder) throws {
            let key = try decoder.singleValueContainer().decode(String.self)
            switch key {
            case "none": self = .none
            case "crt": self = .crt
            case "lcd": self = .lcd
            case "smooth": self = .smooth
            default: throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Unknown shader group \(key)"))
            }
        }
    }

    /// From the catalog “shaders” (Support/Catalogs/shaders.json, updatable)
    static let all: [ShaderPreset] = CatalogStore.load("shaders", as: [ShaderPreset].self) ?? []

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
