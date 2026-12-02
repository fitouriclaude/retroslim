import AppKit
import SwiftUI

/// Design-System: alle Farben, Schriften und Formen kommen aus dem aktiven Skin.
/// Beim Skin-Wechsel baut sich die Oberfläche neu auf (siehe RootView `.id(skins.revision)`).
enum Theme {
    static var skin: Skin { ActiveSkin.current }

    static var page: Color { skin.colors.page.color }
    static var card: Color { skin.colors.card.color }
    static var sidebar: Color? { skin.colors.sidebar?.color }
    static var text: Color { skin.colors.text?.color ?? .primary }
    static var secondaryText: Color { skin.colors.secondaryText.color }
    static var accent: Color { ActiveSkin.accent.color }
    /// Dunklere Akzentfarbe (Verläufe in Glas-Titeln)
    static var accentDeep: Color {
        let base = SkinColor.nsColor(ActiveSkin.accent.light)
        return Color(nsColor: base.blended(withFraction: 0.38, of: .black) ?? base)
    }
    /// Helles Glas-Theme („Liquid“)
    static var liquid: Bool { skin.themeEffect == .liquid }
    static var accent2: Color { skin.colors.accent2?.color ?? accent }
    /// Schrift-/Symbolfarbe auf der Akzentfarbe (Schwarz auf hellem Akzent, sonst Weiß)
    static var onAccent: Color {
        let dark = skin.colorScheme == .dark
        let accent = ActiveSkin.accent
        let hex = dark ? (accent.dark ?? accent.light) : accent.light
        let c = SkinColor.nsColor(hex).usingColorSpace(.sRGB) ?? .white
        let luminance = 0.2126 * c.redComponent + 0.7152 * c.greenComponent + 0.0722 * c.blueComponent
        return luminance > 0.65 ? .black : .white
    }
    static var layout: ThemeLayout { skin.themeLayout }
    static var effect: ThemeEffect { skin.themeEffect }
    /// Überschriften in Großbuchstaben (Vaporwave)
    static var shouty: Bool { skin.headline == "upper" }
    /// Alter Name, bleibt für Lesbarkeit erhalten.
    static var blue: Color { accent }

    static var fontDesign: Font.Design { skin.fontDesign }
    static func hero(_ size: CGFloat = 48) -> Font {
        let design = skin.headlineDesign
        return .system(size: size, weight: skin.headline == "light" ? .light : (design == .serif ? .medium : .bold), design: design)
    }
    /// Gläserne Flächen, feine Linien (Theme „Darkmeta“)
    static var glass: Bool { skin.themeEffect == .meta }
    static func title(_ text: String) -> String { shouty ? text.uppercased() : text }
    static func font(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font { .system(size: size, weight: weight, design: fontDesign) }
    static var eyebrow: Font { .system(size: 13, weight: .semibold, design: fontDesign) }
    static var sectionTitle: Font {
        let design = skin.headlineDesign
        return .system(size: design == .serif ? 30 : 28, weight: design == .serif ? .medium : .bold, design: design)
    }

    static var cornerRadius: CGFloat { CGFloat(skin.cornerRadius ?? 18) }
    static var shadow: Color { Color.black.opacity(skin.shadowOpacity ?? 0.08) }
}

extension Color {
    /// "#RRGGBB"
    init(hex: String?, fallback: Color = .accentColor) {
        guard let hex, hex.hasPrefix("#"), hex.count == 7, let value = Int(hex.dropFirst(), radix: 16) else {
            self = fallback
            return
        }
        self.init(red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255, blue: Double(value & 0xFF) / 255)
    }
}

/// Apple-typischer Pillen-Button, reagiert auf Zeigen und Drücken.
struct PillButtonStyle: ButtonStyle {
    var prominent = true
    var large = false

    func makeBody(configuration: Configuration) -> some View {
        PillBody(configuration: configuration, prominent: prominent, large: large)
    }

    private struct PillBody: View {
        let configuration: ButtonStyleConfiguration
        let prominent: Bool
        let large: Bool
        @State private var hovering = false

        var body: some View {
            configuration.label
                .font(Theme.font(large ? 17 : 14, .semibold))
                .padding(.horizontal, large ? 26 : 18)
                .padding(.vertical, large ? 12 : 8)
                .foregroundStyle(textColor)
                .background { pillBackground }
                .brightness(prominent && hovering ? 0.06 : 0)
                .fixedSize()
                .scaleEffect(configuration.isPressed ? 0.96 : (hovering ? 1.03 : 1))
                .animation(.spring(response: 0.25, dampingFraction: 0.7), value: hovering)
                .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
                .onHover { hovering = $0 }
        }

        private var textColor: Color {
            if prominent { return Theme.onAccent }
            if Theme.liquid { return Theme.accentDeep }
            return Theme.glass ? Theme.text : Theme.accent
        }

        @ViewBuilder
        private var pillBackground: some View {
            if Theme.liquid {
                LiquidPill(prominent: prominent, hovering: hovering)
            } else if Theme.glass && !prominent {
                let fill: Color = Color.white.opacity(hovering ? 0.1 : 0.055)
                Capsule().fill(fill)
                    .overlay(Capsule().strokeBorder(GlassStyle.buttonStroke, lineWidth: 0.75))
            } else {
                let fill: Color = prominent ? Theme.accent : Theme.accent.opacity(hovering ? 0.16 : 0.1)
                Capsule().fill(fill)
            }
        }
    }
}

/// Vorbereitete Verläufe für die Glasflächen (Theme „Darkmeta“) – einmal erzeugt, eindeutig typisiert.
enum GlassStyle {
    static let liquidFill: LinearGradient = LinearGradient(
        colors: [Color.white.opacity(0.55), Color.white.opacity(0.12)], startPoint: .top, endPoint: .bottom)
    static let liquidStroke: LinearGradient = LinearGradient(
        colors: [Color.white.opacity(0.95), Color.white.opacity(0.35), Color.white.opacity(0.7)],
        startPoint: .topLeading, endPoint: .bottomTrailing)
    static let buttonStroke: LinearGradient = LinearGradient(
        colors: [Color.white.opacity(0.28), Color.white.opacity(0.06)], startPoint: .top, endPoint: .bottom)
    static let cardFill: LinearGradient = LinearGradient(
        colors: [Color.white.opacity(0.06), Color.white.opacity(0.015)], startPoint: .top, endPoint: .bottom)
    static let cardStroke: LinearGradient = LinearGradient(
        colors: [Color.white.opacity(0.17), Color.white.opacity(0.04), Color.white.opacity(0.08)],
        startPoint: .topLeading, endPoint: .bottomTrailing)
}

/// Halbtransparenter heller Knopf auf dunklem Grund.
struct WhitePillStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        WhitePillBody(configuration: configuration)
    }

    private struct WhitePillBody: View {
        let configuration: ButtonStyleConfiguration
        @State private var hovering = false

        var body: some View {
            configuration.label
                .font(Theme.font(17, .semibold))
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
                .foregroundStyle(.white)
                .background(.white.opacity(configuration.isPressed ? 0.32 : (hovering ? 0.26 : 0.18)), in: Capsule())
                .overlay(Capsule().strokeBorder(.white.opacity(0.35), lineWidth: 1))
                .fixedSize()
                .scaleEffect(configuration.isPressed ? 0.96 : (hovering ? 1.03 : 1))
                .animation(.spring(response: 0.25, dampingFraction: 0.7), value: hovering)
                .onHover { hovering = $0 }
        }
    }
}

/// Karte mit großem Radius und weichem Schatten.
struct CardBackground: ViewModifier {
    var radius: CGFloat?
    func body(content: Content) -> some View {
        let shape: RoundedRectangle = RoundedRectangle(cornerRadius: radius ?? Theme.cornerRadius, style: .continuous)
        if Theme.liquid {
            content
                .background { LiquidCardShape(shape: shape) }
                .shadow(color: Color.black.opacity(0.07), radius: 22, y: 10)
        } else if Theme.glass {
            // Glas ohne Weichzeichner (schnell beim Scrollen): leicht durchscheinend, Lichtkante oben, Haarlinie
            content
                .background { GlassCardShape(shape: shape) }
                .shadow(color: Color.black.opacity(0.35), radius: 22, y: 10)
        } else {
            content
                .background(Theme.card, in: shape)
                .shadow(color: Theme.shadow, radius: 18, y: 6)
        }
    }
}

private struct GlassCardShape: View {
    let shape: RoundedRectangle

    var body: some View {
        let base: Color = Theme.card.opacity(0.72)
        ZStack {
            shape.fill(base)
            shape.fill(GlassStyle.cardFill)
            shape.strokeBorder(GlassStyle.cardStroke, lineWidth: 0.75)
        }
    }
}

/// Helles Glas für Karten: milchig-weiß, Lichtkante oben, zarte Kontur – ohne Weichzeichner (schnell in Listen).
private struct LiquidCardShape: View {
    let shape: RoundedRectangle

    var body: some View {
        ZStack {
            shape.fill(Color.white.opacity(0.58))
            shape.fill(GlassStyle.liquidFill)
            shape.strokeBorder(GlassStyle.liquidStroke, lineWidth: 1)
        }
    }
}

/// Knopf aus Glas: echtes Liquid Glass ab macOS 26, sonst milchiges Glas.
private struct LiquidPill: View {
    let prominent: Bool
    let hovering: Bool

    var body: some View {
        if #available(macOS 26.0, *) {
            if prominent {
                Capsule().fill(Color.clear)
                    .glassEffect(SwiftUI.Glass.regular.tint(Theme.accent).interactive(), in: Capsule())
            } else {
                Capsule().fill(Color.clear)
                    .glassEffect(SwiftUI.Glass.regular.interactive(), in: Capsule())
            }
        } else {
            let fill: Color = prominent ? Theme.accent : Color.white.opacity(hovering ? 0.8 : 0.6)
            Capsule().fill(fill)
                .overlay(Capsule().fill(GlassStyle.liquidFill))
                .overlay(Capsule().strokeBorder(GlassStyle.liquidStroke, lineWidth: 1))
        }
    }
}

/// Große Überschriften als Glas: Verlauf in der Akzentfarbe, helle Lichtkante, farbiger Schein (nur Liquid).
struct GlassTitle: ViewModifier {
    func body(content: Content) -> some View {
        if Theme.liquid {
            let fill: LinearGradient = LinearGradient(colors: [Theme.accentDeep, Theme.accent], startPoint: .top, endPoint: .bottom)
            let shine: LinearGradient = LinearGradient(colors: [Color.white.opacity(0.7), Color.white.opacity(0)],
                                                       startPoint: .top, endPoint: .center)
            content
                .foregroundStyle(fill)
                .overlay { content.foregroundStyle(shine).allowsHitTesting(false) }
                .shadow(color: Color.white.opacity(0.95), radius: 0, x: 0, y: 1.5)
                .shadow(color: Theme.accent.opacity(0.35), radius: 18, x: 0, y: 8)
        } else {
            content
        }
    }
}

extension View {
    func glassTitle() -> some View { modifier(GlassTitle()) }

    func card(radius: CGFloat? = nil) -> some View { modifier(CardBackground(radius: radius)) }
}

/// Lädt ein Bild verkleinert aus einer Datei-URL.
struct AsyncFileImage: View {
    let url: URL?
    var maxPixel = 700
    var contentMode: ContentMode = .fill
    /// Nur die Form zeigen, eingefärbt mit foregroundStyle (für einfarbige Logos)
    var template = false
    /// Sanftes Hochskalieren sehr kleiner Bilder (unscharfer Farbschein ohne teuren Weichzeichner)
    var smooth = false
    @State private var image: NSImage?

    var body: some View {
        ZStack {
            if let image {
                Image(nsImage: image)
                    .renderingMode(template ? .template : .original)
                    .resizable()
                    .interpolation(smooth ? .high : .medium)
                    .aspectRatio(contentMode: contentMode)
                    .transition(.opacity)
            }
        }
        .task(id: url) {
            guard let url else { image = nil; return }
            if let cached = ImageLoader.shared.cachedImage(url, maxPixel: maxPixel) { image = cached; return }
            let loaded = await ImageLoader.shared.image(url, maxPixel: maxPixel)
            withAnimation(.easeOut(duration: 0.25)) { image = loaded }
        }
    }
}
