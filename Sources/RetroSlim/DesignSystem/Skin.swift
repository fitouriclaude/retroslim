import AppKit
import Observation
import SwiftUI
import UniformTypeIdentifiers

/// Ein Skin beschreibt Farben, Schrift und Formen des Launchers. Skins sind JSON-Dateien:
/// eingebaute liegen in Support/Skins, eigene in Application Support/RetroSlim/Skins
/// oder in einem Ordner „Skins“ neben dem ROM-Ordner.
struct Skin: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var description: String?
    var author: String?
    /// "light" | "dark" | "system"
    var appearance: String?
    /// "default" | "rounded" | "serif" | "monospaced"
    var font: String?
    var cornerRadius: Double?
    var shadowOpacity: Double?
    var colors: SkinColors
    var order: Int?
    /// Aufbau der Oberfläche: "classic" | "showcase" | "tv"
    var layout: String?
    /// Hintergrund-Effekt: "none" | "vaporwave" | "aurora" | "meta" (Punktfeld, Korn, Glasflächen)
    var effect: String?
    /// Großbuchstaben-Überschriften, Laufschrift-Kopf u. Ä. – siehe ThemeLayout
    var headline: String?
    /// Akzentfarbe in den Einstellungen frei wählbar (Farbregler)
    var accentAdjustable: Bool?
    /// Eigene Schrift nur für große Überschriften: "serif" | "rounded" | "monospaced" (sonst wie `font`)
    var headlineFont: String?

    var themeLayout: ThemeLayout { ThemeLayout(rawValue: layout ?? "") ?? .classic }
    var themeEffect: ThemeEffect { ThemeEffect(rawValue: effect ?? "") ?? .none }

    var fontDesign: Font.Design {
        switch font {
        case "rounded": return .rounded
        case "serif": return .serif
        case "monospaced": return .monospaced
        default: return .default
        }
    }

    var headlineDesign: Font.Design {
        switch headlineFont {
        case "serif": return .serif
        case "rounded": return .rounded
        case "monospaced": return .monospaced
        case "default": return .default
        default: return fontDesign
        }
    }

    var colorScheme: ColorScheme? {
        switch appearance {
        case "dark": return .dark
        case "light": return .light
        default: return nil
        }
    }
}

/// Grundaufbau der Oberfläche – ein Theme ist Aufbau + Farben + Effekt.
enum ThemeLayout: String, CaseIterable {
    case classic, showcase, tv
    var label: String {
        switch self {
        case .classic: return "Klassisch"
        case .showcase: return "Showcase"
        case .tv: return "TV"
        }
    }
}

enum ThemeEffect: String {
    case none, vaporwave, aurora, meta, liquid
}

struct SkinColors: Codable, Equatable {
    var page: SkinColor
    var card: SkinColor
    var sidebar: SkinColor?
    var text: SkinColor?
    var secondaryText: SkinColor
    var accent: SkinColor
    /// Zweite Akzentfarbe für Effekte (Verläufe, Glühen)
    var accent2: SkinColor?
}

/// Farbe als "#RRGGBB" oder { "light": "#…", "dark": "#…" }.
struct SkinColor: Codable, Equatable {
    var light: String
    var dark: String?

    init(light: String, dark: String? = nil) {
        self.light = light
        self.dark = dark
    }

    private enum CodingKeys: String, CodingKey { case light, dark }

    init(from decoder: Decoder) throws {
        if let single = try? decoder.singleValueContainer().decode(String.self) {
            light = single
            dark = nil
            return
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        light = try container.decode(String.self, forKey: .light)
        dark = try container.decodeIfPresent(String.self, forKey: .dark)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(light, forKey: .light)
        try container.encodeIfPresent(dark, forKey: .dark)
    }

    var color: Color {
        let lightColor = Self.nsColor(light)
        let darkColor = Self.nsColor(dark ?? light)
        return Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? darkColor : lightColor
        })
    }

    static func nsColor(_ hex: String) -> NSColor {
        var text = hex.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 6 || text.count == 8, let value = UInt64(text, radix: 16) else { return .gray }
        let hasAlpha = text.count == 8
        let r = Double((value >> (hasAlpha ? 24 : 16)) & 0xFF) / 255
        let g = Double((value >> (hasAlpha ? 16 : 8)) & 0xFF) / 255
        let b = Double((value >> (hasAlpha ? 8 : 0)) & 0xFF) / 255
        let a = hasAlpha ? Double(value & 0xFF) / 255 : 1
        return NSColor(srgbRed: r, green: g, blue: b, alpha: a)
    }
}

/// Eingebaute Skins (aus Support/Skins, beim Bauen eingebettet).
enum SkinCatalog {
    static let fallback = Skin(id: "classic", name: "Klassisch", colors: SkinColors(
        page: SkinColor(light: "#F5F5F7", dark: "#000000"), card: SkinColor(light: "#FFFFFF", dark: "#1C1C1E"),
        sidebar: nil, text: nil, secondaryText: SkinColor(light: "#6E6E73", dark: "#98989D"),
        accent: SkinColor(light: "#0071E3", dark: "#2997FF")))

    static let builtIn: [Skin] = BuiltInSkins.json.compactMap { try? JSONDecoder().decode(Skin.self, from: Data($0.utf8)) }
}

/// Aktiver Skin – global lesbar für das Design-System (`Theme`).
enum ActiveSkin {
    static var current: Skin = SkinCatalog.builtIn.first ?? SkinCatalog.fallback
    /// Selbst gewählte Akzentfarbe ("#RRGGBB") für Themes mit `accentAdjustable`
    static var accentOverride: String? = UserDefaults.standard.string(forKey: "customAccent")

    /// Wirksame Akzentfarbe des aktiven Themes
    static var accent: SkinColor {
        if current.accentAdjustable == true, let hex = accentOverride { return SkinColor(light: hex) }
        return current.colors.accent
    }
}

/// Lädt eingebaute und eigene Skins, merkt sich die Auswahl.
@MainActor @Observable
final class SkinManager {
    var skins: [Skin] = []
    var current: Skin
    /// Wird bei jedem Wechsel erhöht – die Oberfläche baut sich damit neu auf.
    var revision = 0
    var lastError: String?

    private let defaultsKey = "skinID"

    static var userFolder: URL { AppPaths.support.appendingPathComponent("Skins", isDirectory: true) }

    init() {
        current = ActiveSkin.current
        reload(libraryFolders: [])
    }

    /// Eingebaute Skins + JSON-Dateien aus dem Skin-Ordner und aus „Skins“ neben den ROM-Ordnern.
    func reload(libraryFolders: [String]) {
        var list = SkinCatalog.builtIn
        var folders = [Self.userFolder]
        for folder in libraryFolders {
            let lib = URL(fileURLWithPath: folder.expandingTilde, isDirectory: true)
            folders.append(lib.appendingPathComponent("Skins", isDirectory: true))
            folders.append(lib.deletingLastPathComponent().appendingPathComponent("Skins", isDirectory: true))
        }
        var problems: [String] = []
        for folder in folders {
            let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
            for file in files where file.pathExtension.lowercased() == "json" {
                do {
                    let skin = try JSONDecoder().decode(Skin.self, from: Data(contentsOf: file))
                    list.removeAll { $0.id == skin.id }
                    list.append(skin)
                } catch {
                    problems.append(file.lastPathComponent)
                }
            }
        }
        skins = list.sorted { ($0.order ?? 99, $0.name) < ($1.order ?? 99, $1.name) }
        lastError = problems.isEmpty ? nil : "Nicht lesbar: \(problems.joined(separator: ", "))"
        let wanted = UserDefaults.standard.string(forKey: defaultsKey) ?? "classic"
        apply(skins.first { $0.id == wanted } ?? skins.first ?? SkinCatalog.fallback, remember: false)
    }

    func select(_ skin: Skin) { apply(skin, remember: true) }

    /// Eigene Akzentfarbe setzen (nil = Standard des Themes); die Oberfläche baut sich neu auf.
    func setAccent(_ hex: String?) {
        ActiveSkin.accentOverride = hex
        if let hex { UserDefaults.standard.set(hex, forKey: "customAccent") } else { UserDefaults.standard.removeObject(forKey: "customAccent") }
        revision += 1
    }

    var accentHex: String? { ActiveSkin.accentOverride }

    private func apply(_ skin: Skin, remember: Bool) {
        if remember { UserDefaults.standard.set(skin.id, forKey: defaultsKey) }
        guard skin != current || ActiveSkin.current != skin else { return }
        ActiveSkin.current = skin
        current = skin
        revision += 1
    }

    /// Skin-Datei auswählen und in den eigenen Skin-Ordner übernehmen.
    func importSkin() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = true
        panel.prompt = "Importieren"
        panel.message = "Skin-Dateien (.json) auswählen"
        guard panel.runModal() == .OK else { return }
        try? FileManager.default.createDirectory(at: Self.userFolder, withIntermediateDirectories: true)
        var imported: Skin?
        for url in panel.urls {
            do {
                let skin = try JSONDecoder().decode(Skin.self, from: Data(contentsOf: url))
                let target = Self.userFolder.appendingPathComponent("\(skin.id).json")
                if FileManager.default.fileExists(atPath: target.path) { try FileManager.default.removeItem(at: target) }
                try FileManager.default.copyItem(at: url, to: target)
                imported = skin
            } catch {
                lastError = "\(url.lastPathComponent) ist kein gültiger Skin: \(error.localizedDescription)"
            }
        }
        let wanted = imported?.id
        reload(libraryFolders: [])
        if let wanted, let skin = skins.first(where: { $0.id == wanted }) { select(skin) }
    }

    func openFolder() {
        try? FileManager.default.createDirectory(at: Self.userFolder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(Self.userFolder)
    }
}
