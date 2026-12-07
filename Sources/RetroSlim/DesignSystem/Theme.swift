import AppKit
import SwiftUI

/// Design system: all colors, fonts and shapes come from the active skin.
/// When the skin changes, the interface rebuilds (see RootView `.id(skins.revision)`).
enum Theme {
    static var skin: Skin { ActiveSkin.current }

    static var page: Color { skin.colors.page.color }
    static var card: Color { skin.colors.card.color }
    static var sidebar: Color? { skin.colors.sidebar?.color }
    static var text: Color { skin.colors.text?.color ?? .primary }
    static var secondaryText: Color { skin.colors.secondaryText.color }
    static var accent: Color { ActiveSkin.accent.color }
    /// Light glass theme (“Glass”)
    static var frost: Bool { skin.themeEffect == .frost }
    static var accent2: Color { calm ? accent : (skin.colors.accent2?.color ?? accent) }
    /// Calm variant (LayLow v3): one hue, quieter light.
    static var calm: Bool { skin.calm == true }
    /// Text/symbol color on the accent color (black on a light accent, otherwise white)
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
    /// Upper-case headings (Vaporwave)
    static var shouty: Bool { skin.headline == "upper" }
    /// Old name, kept for readability.
    static var blue: Color { accent }

    static var fontDesign: Font.Design { skin.fontDesign }
    /// Bold Helvetica headings like in the app icon (Darkmeta)
    static var helvetica: Bool { skin.headlineFont == "helvetica" }
    /// Futura headings (LayLow v2, test)
    static var futura: Bool { skin.headlineFont == "futura" }
    /// 3D boxes on tiles (LayLow v2)
    static var boxes3D: Bool { skin.boxes3D == true }
    /// Home header as a still life with retro TV (LayLow v2)
    /// Home header with a large floating 3D box and a full-width band (LayLow v2).
    static var boxStage: Bool { skin.heroStage == "box" }
    /// Left/right margin of pages (LayLow v2: one edge everywhere, as on its home page).
    static var pageMargin: CGFloat { boxStage ? 32 : 44 }
    static func hero(_ size: CGFloat = 48) -> Font {
        if futura { return .custom("Futura-Bold", size: size) }
        if helvetica { return .custom("HelveticaNeue-Bold", size: size) }
        let design = skin.headlineDesign
        return .system(size: size, weight: skin.headline == "light" ? .light : (design == .serif ? .medium : .bold), design: design)
    }
    /// Glass surfaces like glass drops (theme “Darkmeta”)
    static var glass: Bool { skin.themeEffect == .meta }
    static func title(_ text: String) -> String { shouty ? text.uppercased() : text }
    static func font(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font { .system(size: size, weight: weight, design: fontDesign) }
    static var eyebrow: Font {
        if futura { return .custom("Futura-Medium", size: 13) }
        return .system(size: 13, weight: .semibold, design: fontDesign)
    }
    static var sectionTitle: Font {
        if futura { return .custom("Futura-Bold", size: 28) }
        if helvetica { return .custom("HelveticaNeue-Bold", size: 28) }
        let design = skin.headlineDesign
        return .system(size: design == .serif ? 30 : 28, weight: design == .serif ? .medium : .bold, design: design)
    }

    static var cornerRadius: CGFloat { CGFloat(skin.cornerRadius ?? 18) }
    static var shadow: Color { Color.black.opacity(skin.shadowOpacity ?? 0.08) }
    /// Corner radius of game tiles (at most 14)
    static var tileRadius: CGFloat { min(cornerRadius, 14) }
    static var steam: Bool { skin.themeEffect == .steam }
    static var laylow: Bool { skin.themeEffect == .laylow }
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

/// Apple-style pill button, reacts to hover and press.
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
        @Environment(\.focusIDOverride) private var focusID
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .font(Theme.font(large ? 17 : 14, .semibold))
                .padding(.horizontal, large ? 26 : 18)
                .padding(.vertical, large ? 12 : 8)
                .foregroundStyle(textColor)
                .background { pillBackground }
                .brightness(prominent && hovering ? 0.06 : 0)
                .fixedSize()
                .opacity(isEnabled ? 1 : 0.45)
                .scaleEffect(configuration.isPressed ? 0.96 : (hovering && isEnabled ? 1.03 : 1))
                .animation(.spring(response: 0.25, dampingFraction: 0.7), value: hovering)
                .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
                .onHover { hovering = $0 }
                .controllerFocusable(id: focusID, radius: Theme.steam ? 3 : 999)
        }

        private var textColor: Color {
            if hovering && Theme.laylow { return Color.white }
            if prominent { return Theme.steam || Theme.laylow ? Color.white : Theme.onAccent }
            return Theme.glass || Theme.steam || Theme.laylow ? Theme.text : Theme.accent
        }

        @ViewBuilder
        private var pillBackground: some View {
            if Theme.frost {
                FrostPill(prominent: prominent, hovering: hovering)
            } else if Theme.glass {
                DropPill(prominent: prominent, hovering: hovering)
            } else if Theme.steam {
                let shape = RoundedRectangle(cornerRadius: 3, style: .continuous)
                if prominent { shape.fill(ThemeStyles.steamPlay) } else { shape.fill(Color.white.opacity(hovering ? 0.17 : 0.09)) }
            } else if Theme.laylow {
                if prominent {
                    Capsule().fill(LinearGradient(colors: [Theme.accent, Theme.accent2], startPoint: .leading, endPoint: .trailing))
                        .shadow(color: Theme.accent.opacity(Theme.calm ? (hovering ? 0.28 : 0.1) : (hovering ? 0.55 : 0.3)), radius: hovering ? 12 : 6, y: 3)
                } else {
                    Capsule().fill(Color.white.opacity(hovering ? 0.14 : 0.08))
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
                }
            } else {
                let fill: Color = prominent ? Theme.accent : Theme.accent.opacity(hovering ? 0.16 : 0.1)
                Capsule().fill(fill)
            }
        }
    }
}

/// Typed gradients of the Steam/LayLow themes (keeps the compiler fast).
enum ThemeStyles {
    /// Steam's green Play button
    static let steamPlay: LinearGradient = LinearGradient(
        colors: [Color(red: 0.459, green: 0.690, blue: 0.133), Color(red: 0.345, green: 0.541, blue: 0.106)],
        startPoint: .leading, endPoint: .trailing)
    static let steamTop: Color = Color(red: 0.106, green: 0.157, blue: 0.220)
    static let steamBottom: Color = Color(red: 0.090, green: 0.102, blue: 0.129)
    static let steamGlow: Color = Color(red: 0.165, green: 0.278, blue: 0.369)
}

/// Prepared gradients for the glass surfaces – created once, explicitly typed (keeps the compiler fast).
enum GlassStyle {
    // Darkmeta: glass drops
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
    // Glass (light)
    static let frostFill: LinearGradient = LinearGradient(
        colors: [Color.white.opacity(0.62), Color.white.opacity(0.22)], startPoint: .top, endPoint: .bottom)
    static let frostStroke: LinearGradient = LinearGradient(
        colors: [Color.white.opacity(0.95), Color.white.opacity(0.4), Color.white.opacity(0.75)],
        startPoint: .topLeading, endPoint: .bottomTrailing)
}

/// Darkmeta button like a glass drop: raised, soft inner highlight, light top edge, deep shadow.
/// Prominent buttons are light like mother-of-pearl. Real glass from macOS 26.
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

/// Dark glass of a Darkmeta button: real glass from macOS 26, otherwise a gradient.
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

/// Light glass button: real Liquid Glass from macOS 26, otherwise frosted glass.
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

/// Semi-transparent light button on a dark background.
struct WhitePillStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        WhitePillBody(configuration: configuration)
    }

    private struct WhitePillBody: View {
        let configuration: ButtonStyleConfiguration
        @State private var hovering = false
        @Environment(\.focusIDOverride) private var focusID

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
                .controllerFocusable(id: focusID, radius: 999)
        }
    }
}

/// Card with a large radius and soft shadow.
struct CardBackground: ViewModifier {
    var radius: CGFloat?
    func body(content: Content) -> some View {
        let shape: RoundedRectangle = RoundedRectangle(cornerRadius: radius ?? Theme.cornerRadius, style: .continuous)
        if Theme.frost {
            content
                .background { FrostCardShape(shape: shape) }
                .shadow(color: Color.black.opacity(0.08), radius: 22, y: 10)
        } else if Theme.glass {
            // Glass drop without blur (fast when scrolling): raised, highlight, light top edge, deep shadow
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

/// Light glass for cards: milky white, light edge, fine outline – without blur (fast in lists).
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

/// Loads a downscaled image from a file URL.
struct AsyncFileImage: View {
    let url: URL?
    var maxPixel = 700
    var contentMode: ContentMode = .fill
    /// Show only the shape, tinted with foregroundStyle (for monochrome logos)
    var template = false
    /// Soft upscaling of very small images (blurry color glow without an expensive blur)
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

// MARK: - Sizes that grow with the window

/// Layout sizes derived from the width of the content area: a larger window gets wider page columns,
/// a little more margin and larger tiles – so nothing looks lost or crammed.
struct PageMetrics {
    let width: CGFloat

    /// Extra side margin on top of the pages' own 44 pt
    var extraPadding: CGFloat { min(max((width - 1300) * 0.06, 0), 48) }
    /// Maximum width of a page column (including its margins)
    var maxContent: CGFloat { min(max(width * 0.94, 1400), 1840) }
    /// Width of a game tile (grids and rows)
    var tile: CGFloat { min(max(200 + (width - 1300) * 0.06, 200), 240) }
    /// Maximum width of the game page
    var detailWidth: CGFloat { min(max(width * 0.86, 1100), 1560) }
    /// Height of the game page's header
    var heroHeight: CGFloat { width > 1500 ? 380 : 340 }
    /// Size of the cover in the game page's header
    var heroCover: CGFloat { width > 1500 ? 280 : 250 }
}

private struct PageWidthKey: EnvironmentKey {
    static let defaultValue: CGFloat = 1200
}

extension EnvironmentValues {
    /// Width of the content area (set by the main window, in steps of 40 pt)
    var pageWidth: CGFloat {
        get { self[PageWidthKey.self] }
        set { self[PageWidthKey.self] = newValue }
    }
}

/// Column of a page: centred, grows with the window.
private struct PageColumn: ViewModifier {
    @Environment(\.pageWidth) private var width

    func body(content: Content) -> some View {
        let metrics = PageMetrics(width: width)
        content
            .padding(.horizontal, metrics.extraPadding)
            .frame(maxWidth: metrics.maxContent, alignment: .leading)
    }
}

extension View {
    /// Page column that adapts to the window width (use after the page's own padding).
    func pageColumn() -> some View { modifier(PageColumn()) }
}
