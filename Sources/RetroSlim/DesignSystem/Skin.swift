import AppKit
import Observation
import SwiftUI
import UniformTypeIdentifiers

/// A skin (theme) describes the launcher's colors, fonts, shapes, layout, effects and assets – all in ONE
/// JSON file. Built-in ones live in Support/Skins, own ones in Application Support/RetroSlim/Skins
/// or in a “Skins” folder next to the ROM folder.
///
/// Format 2 (Foundation 2026, see THEME-FORMAT.md) groups the settings: `colors`, `fonts`, `shape`,
/// `layout`, `effects`, `assets`. Format 1 (all keys flat) is still read, so older and own skins keep working.
/// In memory a skin stays flat – the design system (`Theme`) reads the same properties as before.
struct Skin: Codable, Identifiable, Equatable {
    static let format = "retroslim-theme"
    static let currentVersion = 2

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
    /// Layout of the interface: "classic" | "showcase" | "tv"
    var layout: String?
    /// Background effect: "none" | "vaporwave" | "aurora" | "meta" (glass drops) | "frost" (light glass) | "steam" | "laylow" (living artwork background)
    var effect: String?
    /// Upper-case headings, marquee header etc. – see ThemeLayout
    var headline: String?
    /// Own font for large headings only: "helvetica" (bold) | "serif" | "rounded" | "monospaced" (otherwise like `font`)
    var headlineFont: String?
    /// 3D boxes instead of flat covers on tiles (LayLow v2)
    var boxes3D: Bool?
    /// Home header: "box" = big floating 3D box (LayLow v2/v3)
    var heroStage: String?
    /// Calm variant: one accent hue only, no second gradient colour, quieter backgrounds (LayLow v3)
    var calm: Bool?
    /// Pictures and other files of the theme, relative to the theme file (format 2; not drawn yet –
    /// the base for the theme kit)
    var assets: SkinAssets?
    /// Folder of the theme file (own skins) – assets are resolved against it; not stored
    var folder: URL?

    init(id: String, name: String, description: String? = nil, author: String? = nil, appearance: String? = nil,
         font: String? = nil, cornerRadius: Double? = nil, shadowOpacity: Double? = nil, colors: SkinColors, order: Int? = nil,
         layout: String? = nil, effect: String? = nil, headline: String? = nil, headlineFont: String? = nil,
         boxes3D: Bool? = nil, heroStage: String? = nil, calm: Bool? = nil, assets: SkinAssets? = nil) {
        self.id = id; self.name = name; self.description = description; self.author = author
        self.appearance = appearance; self.font = font; self.cornerRadius = cornerRadius; self.shadowOpacity = shadowOpacity
        self.colors = colors; self.order = order; self.layout = layout; self.effect = effect; self.headline = headline
        self.headlineFont = headlineFont; self.boxes3D = boxes3D; self.heroStage = heroStage; self.calm = calm; self.assets = assets
    }

    // MARK: File format

    private enum Key: String, CodingKey {
        case format, version, id, name, description, author, order, appearance, colors
        case fonts, shape, layout, effects, assets
        // format 1 (flat)
        case font, cornerRadius, shadowOpacity, effect, headline, headlineFont, boxes3D, heroStage, calm
    }
    private enum FontKey: String, CodingKey { case body, headline, headlineCase }
    private enum ShapeKey: String, CodingKey { case cornerRadius, shadowOpacity }
    private enum LayoutKey: String, CodingKey { case style, boxes3D, heroStage }
    private enum EffectKey: String, CodingKey { case background, calm }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        description = try c.decodeIfPresent(String.self, forKey: .description)
        author = try c.decodeIfPresent(String.self, forKey: .author)
        order = try c.decodeIfPresent(Int.self, forKey: .order)
        appearance = try c.decodeIfPresent(String.self, forKey: .appearance)
        colors = try c.decode(SkinColors.self, forKey: .colors)
        assets = try c.decodeIfPresent(SkinAssets.self, forKey: .assets)
        // Grouped (format 2) wins; the flat keys of format 1 fill in what a group doesn't have
        let fonts = try? c.nestedContainer(keyedBy: FontKey.self, forKey: .fonts)
        font = try fonts?.decodeIfPresent(String.self, forKey: .body) ?? c.decodeIfPresent(String.self, forKey: .font)
        headlineFont = try fonts?.decodeIfPresent(String.self, forKey: .headline) ?? c.decodeIfPresent(String.self, forKey: .headlineFont)
        headline = try fonts?.decodeIfPresent(String.self, forKey: .headlineCase) ?? c.decodeIfPresent(String.self, forKey: .headline)
        let shape = try? c.nestedContainer(keyedBy: ShapeKey.self, forKey: .shape)
        cornerRadius = try shape?.decodeIfPresent(Double.self, forKey: .cornerRadius) ?? c.decodeIfPresent(Double.self, forKey: .cornerRadius)
        shadowOpacity = try shape?.decodeIfPresent(Double.self, forKey: .shadowOpacity) ?? c.decodeIfPresent(Double.self, forKey: .shadowOpacity)
        if let group = try? c.nestedContainer(keyedBy: LayoutKey.self, forKey: .layout) {
            layout = try group.decodeIfPresent(String.self, forKey: .style)
            boxes3D = try group.decodeIfPresent(Bool.self, forKey: .boxes3D) ?? c.decodeIfPresent(Bool.self, forKey: .boxes3D)
            heroStage = try group.decodeIfPresent(String.self, forKey: .heroStage) ?? c.decodeIfPresent(String.self, forKey: .heroStage)
        } else {
            layout = try c.decodeIfPresent(String.self, forKey: .layout)
            boxes3D = try c.decodeIfPresent(Bool.self, forKey: .boxes3D)
            heroStage = try c.decodeIfPresent(String.self, forKey: .heroStage)
        }
        if let group = try? c.nestedContainer(keyedBy: EffectKey.self, forKey: .effects) {
            effect = try group.decodeIfPresent(String.self, forKey: .background) ?? c.decodeIfPresent(String.self, forKey: .effect)
            calm = try group.decodeIfPresent(Bool.self, forKey: .calm) ?? c.decodeIfPresent(Bool.self, forKey: .calm)
        } else {
            effect = try c.decodeIfPresent(String.self, forKey: .effect)
            calm = try c.decodeIfPresent(Bool.self, forKey: .calm)
        }
    }

    /// Always writes format 2.
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Key.self)
        try c.encode(Self.format, forKey: .format)
        try c.encode(Self.currentVersion, forKey: .version)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encodeIfPresent(description, forKey: .description)
        try c.encodeIfPresent(author, forKey: .author)
        try c.encodeIfPresent(order, forKey: .order)
        try c.encodeIfPresent(appearance, forKey: .appearance)
        try c.encode(colors, forKey: .colors)
        if font != nil || headlineFont != nil || headline != nil {
            var group = c.nestedContainer(keyedBy: FontKey.self, forKey: .fonts)
            try group.encodeIfPresent(font, forKey: .body)
            try group.encodeIfPresent(headlineFont, forKey: .headline)
            try group.encodeIfPresent(headline, forKey: .headlineCase)
        }
        if cornerRadius != nil || shadowOpacity != nil {
            var group = c.nestedContainer(keyedBy: ShapeKey.self, forKey: .shape)
            try group.encodeIfPresent(cornerRadius, forKey: .cornerRadius)
            try group.encodeIfPresent(shadowOpacity, forKey: .shadowOpacity)
        }
        if layout != nil || boxes3D != nil || heroStage != nil {
            var group = c.nestedContainer(keyedBy: LayoutKey.self, forKey: .layout)
            try group.encodeIfPresent(layout, forKey: .style)
            try group.encodeIfPresent(boxes3D, forKey: .boxes3D)
            try group.encodeIfPresent(heroStage, forKey: .heroStage)
        }
        if effect != nil || calm != nil {
            var group = c.nestedContainer(keyedBy: EffectKey.self, forKey: .effects)
            try group.encodeIfPresent(effect, forKey: .background)
            try group.encodeIfPresent(calm, forKey: .calm)
        }
        try c.encodeIfPresent(assets, forKey: .assets)
    }

    /// Asset file of this theme (nil if not set or the theme has no folder).
    func asset(_ path: String?) -> URL? {
        guard let path, !path.isEmpty, let folder else { return nil }
        return folder.appendingPathComponent(path)
    }

    /// Assets the theme names that aren't there (shown as a hint when importing).
    var missingAssets: [String] {
        guard let assets, folder != nil else { return [] }
        return assets.allPaths.filter { path in asset(path).map { !FileManager.default.fileExists(atPath: $0.path) } ?? false }
    }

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

/// Files of a theme (format 2), relative to the theme file. Unknown keys are ignored, so later
/// app versions can add more without breaking older themes.
struct SkinAssets: Codable, Equatable {
    /// Picture behind the pages
    var background: String?
    /// Own logo in the sidebar
    var logo: String?
    /// Font files the theme brings along (.ttf/.otf)
    var fonts: [String]?
    /// Sounds by event name (e.g. "launch", "select")
    var sounds: [String: String]?

    var allPaths: [String] {
        [background, logo].compactMap { $0 } + (fonts ?? []) + (sounds.map { Array($0.values) } ?? [])
    }
}

/// Basic layout of the interface – a theme is layout + colors + effect.
enum ThemeLayout: String, CaseIterable {
    case classic, showcase, tv
    var label: String {
        switch self {
        case .classic: return "Classic"
        case .showcase: return "Showcase"
        case .tv: return "TV"
        }
    }
}

enum ThemeEffect: String {
    case none, vaporwave, aurora, meta, frost, steam, laylow
}

struct SkinColors: Codable, Equatable {
    var page: SkinColor
    var card: SkinColor
    var sidebar: SkinColor?
    var text: SkinColor?
    var secondaryText: SkinColor
    var accent: SkinColor
    /// Second accent color for effects (gradients, glow)
    var accent2: SkinColor?
}

/// Color as "#RRGGBB" or { "light": "#…", "dark": "#…" }.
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

    /// Cached per hex pair: the theme reads its colours on every view update, and a fresh dynamic colour
    /// each time would also look like a change to SwiftUI.
    var color: Color {
        let key: String = light + "|" + (dark ?? "")
        Self.cacheLock.lock(); defer { Self.cacheLock.unlock() }
        if let cached = Self.cache[key] { return cached }
        let lightColor = Self.nsColor(light)
        let darkColor = Self.nsColor(dark ?? light)
        let made = Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? darkColor : lightColor
        })
        Self.cache[key] = made
        return made
    }
    nonisolated(unsafe) private static var cache: [String: Color] = [:]
    private static let cacheLock = NSLock()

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

/// Built-in skins (from Support/Skins, embedded at build time).
enum SkinCatalog {
    static let fallback = Skin(id: "classic", name: "Classic", colors: SkinColors(
        page: SkinColor(light: "#F5F5F7", dark: "#000000"), card: SkinColor(light: "#FFFFFF", dark: "#1C1C1E"),
        sidebar: nil, text: nil, secondaryText: SkinColor(light: "#6E6E73", dark: "#98989D"),
        accent: SkinColor(light: "#0071E3", dark: "#2997FF")))

    static let builtIn: [Skin] = BuiltInSkins.json.compactMap { try? JSONDecoder().decode(Skin.self, from: Data($0.utf8)) }
}

/// Active skin – globally readable for the design system (`Theme`).
enum ActiveSkin {
    static var current: Skin = SkinCatalog.builtIn.first ?? SkinCatalog.fallback
    /// Accent color of the active theme
    static var accent: SkinColor { current.colors.accent }
}

/// Loads built-in and own skins, remembers the choice.
@MainActor @Observable
final class SkinManager {
    var skins: [Skin] = []
    var current: Skin
    /// Increases with every switch – the interface rebuilds with it.
    var revision = 0
    var lastError: String?

    private let defaultsKey = "skinID"

    static var userFolder: URL { AppPaths.support.appendingPathComponent("Skins", isDirectory: true) }

    init() {
        current = ActiveSkin.current
        // Cleanup (5.6.0): Liquid and its color slider are gone – whoever used it gets “Glass”.
        UserDefaults.standard.removeObject(forKey: "customAccent")
        if UserDefaults.standard.string(forKey: defaultsKey) == "liquid" { UserDefaults.standard.set("glas", forKey: defaultsKey) }
        // 6.2.0: the colour variants of the living-background theme were merged into “LayLow”
        if let id = UserDefaults.standard.string(forKey: defaultsKey), id.hasPrefix("nos" + "talgi") {
            UserDefaults.standard.set("laylow", forKey: defaultsKey)
        }
        reload(libraryFolders: [])
    }

    /// Built-in skins + JSON files from the skin folder and from “Skins” next to the ROM folders.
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
                    var skin = try JSONDecoder().decode(Skin.self, from: Data(contentsOf: file))
                    skin.folder = folder
                    list.removeAll { $0.id == skin.id }
                    list.append(skin)
                } catch {
                    problems.append(file.lastPathComponent)
                }
            }
        }
        skins = list.sorted { ($0.order ?? 99, $0.name) < ($1.order ?? 99, $1.name) }
        lastError = problems.isEmpty ? nil : "Unreadable: \(problems.joined(separator: ", "))"
        let wanted = UserDefaults.standard.string(forKey: defaultsKey) ?? "classic"
        apply(skins.first { $0.id == wanted } ?? skins.first ?? SkinCatalog.fallback, remember: false)
    }

    func select(_ skin: Skin) { apply(skin, remember: true) }

    private func apply(_ skin: Skin, remember: Bool) {
        if remember { UserDefaults.standard.set(skin.id, forKey: defaultsKey) }
        guard skin != current || ActiveSkin.current != skin else { return }
        ActiveSkin.current = skin
        current = skin
        revision += 1
    }

    /// Choose a skin file and copy it into the own skin folder.
    func importSkin() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = true
        panel.prompt = "Import"
        panel.message = "Choose skin files (.json)"
        guard panel.runModal() == .OK else { return }
        try? FileManager.default.createDirectory(at: Self.userFolder, withIntermediateDirectories: true)
        var imported: Skin?
        for url in panel.urls {
            do {
                let skin = try JSONDecoder().decode(Skin.self, from: Data(contentsOf: url))
                let target = Self.userFolder.appendingPathComponent("\(skin.id).json")
                if FileManager.default.fileExists(atPath: target.path) { try FileManager.default.removeItem(at: target) }
                try FileManager.default.copyItem(at: url, to: target)
                // The theme's own files (format 2 assets) come along, same relative paths
                Self.copyAssets(of: skin, from: url.deletingLastPathComponent())
                imported = skin
            } catch {
                lastError = "\(url.lastPathComponent) is not a valid skin: \(error.localizedDescription)"
            }
        }
        let wanted = imported?.id
        reload(libraryFolders: [])
        if let wanted, let skin = skins.first(where: { $0.id == wanted }) { select(skin) }
    }

    /// Copies a theme's asset files next to its imported JSON (only paths inside the theme's folder).
    private static func copyAssets(of skin: Skin, from source: URL) {
        let fm = FileManager.default
        for path in skin.assets?.allPaths ?? [] where !path.hasPrefix("/") && !path.contains("..") {
            let from = source.appendingPathComponent(path)
            let to = userFolder.appendingPathComponent(path)
            guard fm.fileExists(atPath: from.path), from.standardizedFileURL != to.standardizedFileURL else { continue }
            try? fm.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? fm.removeItem(at: to)
            try? fm.copyItem(at: from, to: to)
        }
    }

    func openFolder() {
        try? FileManager.default.createDirectory(at: Self.userFolder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(Self.userFolder)
    }
}
