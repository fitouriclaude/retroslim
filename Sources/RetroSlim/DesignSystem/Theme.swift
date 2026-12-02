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
    static var accent: Color { skin.colors.accent.color }
    static var accent2: Color { skin.colors.accent2?.color ?? accent }
    /// Schrift-/Symbolfarbe auf der Akzentfarbe (Schwarz auf hellem Akzent, sonst Weiß)
    static var onAccent: Color {
        let dark = skin.colorScheme == .dark
        let hex = dark ? (skin.colors.accent.dark ?? skin.colors.accent.light) : skin.colors.accent.light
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
        .system(size: size, weight: skin.headline == "light" ? .light : (fontDesign == .serif ? .semibold : .bold), design: fontDesign)
    }
    static func title(_ text: String) -> String { shouty ? text.uppercased() : text }
    static func font(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font { .system(size: size, weight: weight, design: fontDesign) }
    static var eyebrow: Font { .system(size: 13, weight: .semibold, design: fontDesign) }
    static var sectionTitle: Font { .system(size: 28, weight: .bold, design: fontDesign) }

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
                .foregroundStyle(prominent ? Theme.onAccent : Theme.accent)
                .background(prominent ? Theme.accent : Theme.accent.opacity(hovering ? 0.16 : 0.1), in: Capsule())
                .brightness(prominent && hovering ? 0.06 : 0)
                .fixedSize()
                .scaleEffect(configuration.isPressed ? 0.96 : (hovering ? 1.03 : 1))
                .animation(.spring(response: 0.25, dampingFraction: 0.7), value: hovering)
                .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
                .onHover { hovering = $0 }
        }
    }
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
        content
            .background(Theme.card, in: RoundedRectangle(cornerRadius: radius ?? Theme.cornerRadius, style: .continuous))
            .shadow(color: Theme.shadow, radius: 18, y: 6)
    }
}

extension View {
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
