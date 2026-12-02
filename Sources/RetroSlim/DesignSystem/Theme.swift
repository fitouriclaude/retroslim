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
    /// Helles Glas-Theme („Glas“)
    static var frost: Bool { skin.themeEffect == .frost }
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
    /// Fette Helvetica-Überschriften wie im App-Icon (Darkmeta)
    static var helvetica: Bool { skin.headlineFont == "helvetica" }
    static func hero(_ size: CGFloat = 48) -> Font {
        if helvetica { return .custom("HelveticaNeue-Bold", size: size) }
        let design = skin.headlineDesign
        return .system(size: size, weight: skin.headline == "light" ? .light : (design == .serif ? .medium : .bold), design: design)
    }
    /// Gläserne Flächen wie Glastropfen (Theme „Darkmeta“)
    static var glass: Bool { skin.themeEffect == .meta }
    static func title(_ text: String) -> String { shouty ? text.uppercased() : text }
    static func font(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font { .system(size: size, weight: weight, design: fontDesign) }
    static var eyebrow: Font { .system(size: 13, weight: .semibold, design: fontDesign) }
    static var sectionTitle: Font {
        if helvetica { return .custom("HelveticaNeue-Bold", size: 28) }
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
            return Theme.glass ? Theme.text : Theme.accent
        }

        @ViewBuilder
        private var pillBackground: some View {
            if Theme.frost {
                FrostPill(prominent: prominent, hovering: hovering)
            } else if Theme.glass {
                DropPill(prominent: prominent, hovering: hovering)
            } else {
                let fill: Color = prominent ? Theme.accent : Theme.accent.opacity(hovering ? 0.16 : 0.1)
                Capsule().fill(fill)
            }
        }
    }
}

/// Vorbereitete Verläufe für die Glasflächen – einmal erzeugt, eindeutig typisiert (hält den Compiler schnell).
enum GlassStyle {
    // Darkmeta: Glastropfen
    static let dropFill: LinearGradient = LinearGradient(
        colors: [Color(white: 0.17).opacity(0.92), Color(white: 0.07).opacity(0.94)], startPoint: .top, endPoint: .bottom)
    static let dropSpot: RadialGradient = RadialGradient(
        colors: [Color.white.opacity(0.09), Color.white.opacity(0)], center: UnitPoint(x: 0.5, y: 0.42), startRadius: 0, endRadius: 260)
    static let dropEdge: LinearGradient = LinearGradient(
        stops: [.init(color: Color.white.opacity(0.62), location: 0), .init(color: Color.white.opacity(0.12), location: 0.35),
                .init(color: Color.white.opacity(0.05), location: 0.7), .init(color: Color.white.opacity(0.22), location: 1)],
        startPoint: .top, endPoint: .bottom)
    static let dropShine: LinearGradient = LinearGradient(
        colors: [Color.white.opacity(0.10), Color.white.opacity(0)], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.45))
    static let dropPillFill: LinearGradient = LinearGradient(
        colors: [Color(white: 0.22).opacity(0.9), Color(white: 0.08).opacity(0.92)], startPoint: .top, endPoint: .bottom)
    static let dropPillSpot: RadialGradient = RadialGradient(
        colors: [Color.white.opacity(0.14), Color.white.opacity(0)], center: .center, startRadius: 0, endRadius: 60)
    static let pearlFill: LinearGradient = LinearGradient(
        colors: [Color.white, Color(white: 0.80)], startPoint: .top, endPoint: .bottom)
    // Glas (hell)
    static let frostFill: LinearGradient = LinearGradient(
        colors: [Color.white.opacity(0.62), Color.white.opacity(0.22)], startPoint: .top, endPoint: .bottom)
    static let frostStroke: LinearGradient = LinearGradient(
        colors: [Color.white.opacity(0.95), Color.white.opacity(0.4), Color.white.opacity(0.75)],
        startPoint: .topLeading, endPoint: .bottomTrailing)
}

/// Darkmeta-Knopf wie ein Glastropfen: erhaben, weicher Lichtpunkt innen, helle Kante oben, tiefer Schatten.
/// Hervorgehobene Knöpfe sind hell wie Perlmutt. Ab macOS 26 mit echtem Glas.
private struct DropPill: View {
    let prominent: Bool
    let hovering: Bool

    var body: some View {
        let shape = Capsule()
        ZStack {
            if prominent {
                shape.fill(GlassStyle.pearlFill)
                shape.fill(GlassStyle.dropShine)
            } else {
                DropPillGlass()
                shape.fill(GlassStyle.dropPillSpot)
            }
            shape.strokeBorder(GlassStyle.dropEdge, lineWidth: 1)
        }
        .brightness(hovering && !prominent ? 0.05 : 0)
        .shadow(color: Color.black.opacity(0.55), radius: 10, x: 0, y: 6)
        .shadow(color: Color.black.opacity(0.35), radius: 2, x: 0, y: 1)
    }
}

/// Dunkles Glas eines Darkmeta-Knopfs: echtes Glas ab macOS 26, sonst Verlauf.
private struct DropPillGlass: View {
    var body: some View {
        if #available(macOS 26.0, *) {
            Capsule().fill(GlassStyle.dropPillFill).opacity(0.55)
                .glassEffect(SwiftUI.Glass.regular.interactive(), in: Capsule())
        } else {
            Capsule().fill(GlassStyle.dropPillFill)
        }
    }
}

/// Heller Glasknopf: echtes Liquid Glass ab macOS 26, sonst milchiges Glas.
private struct FrostPill: View {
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
            let fill: Color = prominent ? Theme.accent : Color.white.opacity(hovering ? 0.85 : 0.65)
            Capsule().fill(fill)
                .overlay(Capsule().fill(GlassStyle.frostFill).opacity(prominent ? 0.35 : 1))
                .overlay(Capsule().strokeBorder(GlassStyle.frostStroke, lineWidth: 1))
                .shadow(color: Color.black.opacity(0.08), radius: 6, y: 3)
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
        let shape: RoundedRectangle = RoundedRectangle(cornerRadius: radius ?? Theme.cornerRadius, style: .continuous)
        if Theme.frost {
            content
                .background { FrostCardShape(shape: shape) }
                .shadow(color: Color.black.opacity(0.08), radius: 22, y: 10)
        } else if Theme.glass {
            // Glastropfen ohne Weichzeichner (schnell beim Scrollen): erhaben, Lichtpunkt, helle Oberkante, tiefer Schatten
            content
                .background { GlassCardShape(shape: shape) }
                .shadow(color: Color.black.opacity(0.6), radius: 26, y: 14)
                .shadow(color: Color.black.opacity(0.3), radius: 3, y: 2)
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
        ZStack {
            shape.fill(GlassStyle.dropFill)
            shape.fill(GlassStyle.dropSpot)
            shape.fill(GlassStyle.dropShine)
            shape.strokeBorder(GlassStyle.dropEdge, lineWidth: 1)
        }
    }
}

/// Helles Glas für Karten: milchig-weiß, Lichtkante, zarte Kontur – ohne Weichzeichner (schnell in Listen).
private struct FrostCardShape: View {
    let shape: RoundedRectangle

    var body: some View {
        ZStack {
            shape.fill(Color.white.opacity(0.6))
            shape.fill(GlassStyle.frostFill)
            shape.strokeBorder(GlassStyle.frostStroke, lineWidth: 1)
        }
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
