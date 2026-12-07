import AppKit
import SwiftUI

/// Page background – depending on the theme plain, Vaporwave sunset, aurora or light glass background (Darkmeta plain).
struct ThemeBackdrop: View {
    var body: some View {
        ZStack {
            Theme.page
            switch Theme.effect {
            case .none: EmptyView()
            case .vaporwave: VaporwaveBackdrop()
            case .aurora: AuroraBackdrop()
            case .meta: EmptyView()
            case .frost: FrostBackdrop()
            case .steam: SteamBackdrop()
            case .laylow: LivingBackdrop()
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

private struct SharedBackdropKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// The main window draws one backdrop behind sidebar and content – pages then leave theirs out,
    /// so the background runs through without a seam.
    var sharedBackdrop: Bool {
        get { self[SharedBackdropKey.self] }
        set { self[SharedBackdropKey.self] = newValue }
    }
}

private struct ThemePageBackground: ViewModifier {
    @Environment(\.sharedBackdrop) private var windowDraws
    @Environment(\.windowLeadingInset) private var lead
    let shared: Bool

    func body(content: Content) -> some View {
        content.background {
            // LayLow v2: also behind the sidebar column (whole window width)
            if !(shared && windowDraws) { ThemeBackdrop().padding(.leading, -lead) }
        }
    }
}

extension View {
    /// Page background of the active theme. `shared`: a page of the main window, which may use the window's backdrop.
    /// Views lying over a page (game page, detail sheets) keep their own, opaque background.
    func themePage(shared: Bool = false) -> some View { modifier(ThemePageBackground(shared: shared)) }
}

// MARK: - Vaporwave

private struct VaporwaveBackdrop: View {
    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let horizon = size.height * 0.64
            ZStack(alignment: .topLeading) {
                // Himmel
                LinearGradient(stops: [
                    .init(color: Color(red: 0.10, green: 0.04, blue: 0.18), location: 0),
                    .init(color: Color(red: 0.30, green: 0.07, blue: 0.40), location: 0.45),
                    .init(color: Color(red: 0.78, green: 0.20, blue: 0.55), location: 0.62),
                    .init(color: Color(red: 0.10, green: 0.03, blue: 0.16), location: 0.645),
                    .init(color: Color(red: 0.06, green: 0.02, blue: 0.11), location: 1),
                ], startPoint: .top, endPoint: .bottom)

                // Sterne
                Canvas { context, canvas in
                    var rng = SeededRandom(seed: 7)
                    for _ in 0..<90 {
                        let x = rng.next() * canvas.width
                        let y = rng.next() * horizon * 0.8
                        let r = 0.6 + rng.next() * 1.2
                        context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: r, height: r)), with: .color(.white.opacity(0.25 + rng.next() * 0.5)))
                    }
                }

                // Sun with stripes
                let sun = min(size.width, size.height) * 0.42
                SunShape()
                    .fill(LinearGradient(colors: [Color(red: 1, green: 0.86, blue: 0.35), Color(red: 1, green: 0.30, blue: 0.62)],
                                         startPoint: .top, endPoint: .bottom))
                    .frame(width: sun, height: sun)
                    .shadow(color: Color(red: 1, green: 0.3, blue: 0.6).opacity(0.7), radius: 40)
                    .position(x: size.width * 0.74, y: horizon - sun * 0.32)
                    .mask(alignment: .top) { Rectangle().frame(height: horizon) }
                    .opacity(0.9)

                // Moving grid
                TimelineView(.animation(minimumInterval: 1.0 / 24, paused: !AppActivity.shared.live)) { timeline in
                    let phase = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 4) / 4
                    Canvas { context, canvas in
                        let groundHeight = canvas.height - horizon
                        let pink = Color(red: 1, green: 0.31, blue: 0.85)
                        let cyan = Color(red: 0.13, green: 0.95, blue: 1)
                        // Fluchtlinien
                        let vanishing = CGPoint(x: canvas.width / 2, y: horizon)
                        for i in -22...22 {
                            var path = Path()
                            path.move(to: vanishing)
                            path.addLine(to: CGPoint(x: canvas.width / 2 + CGFloat(i) * canvas.width / 9, y: canvas.height))
                            context.stroke(path, with: .color(pink.opacity(0.55)), lineWidth: 1)
                        }
                        // Cross lines, in perspective, running towards the viewer
                        for i in 0..<18 {
                            let t = (Double(i) + phase) / 18
                            let y = horizon + CGFloat(t * t) * groundHeight
                            var path = Path()
                            path.move(to: CGPoint(x: 0, y: y))
                            path.addLine(to: CGPoint(x: canvas.width, y: y))
                            context.stroke(path, with: .color(cyan.opacity(0.25 + 0.5 * t)), lineWidth: 0.6 + 1.2 * t)
                        }
                    }
                    .mask(LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.72)))
                }
                // Horizon glow
                Rectangle()
                    .fill(Color(red: 1, green: 0.4, blue: 0.85))
                    .frame(height: 2)
                    .shadow(color: Color(red: 1, green: 0.4, blue: 0.85), radius: 10)
                    .offset(y: horizon)
            }
        }
        // Readability: content sits on top, so it's darkened
        .overlay(Color.black.opacity(0.28))
    }
}

/// Sun with the typical horizontal cut-outs in the lower half.
private struct SunShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path(ellipseIn: rect)
        let stripes = 6
        for i in 0..<stripes {
            let t = CGFloat(i) / CGFloat(stripes)
            let y = rect.minY + rect.height * (0.52 + t * 0.48)
            let h = rect.height * (0.012 + 0.02 * t)
            path = path.subtracting(Path(CGRect(x: rect.minX, y: y, width: rect.width, height: h)))
        }
        return path
    }
}

// MARK: - Polarlicht

private struct AuroraBackdrop: View {
    // Still light fields from gradients – looks soft like a blur but costs almost nothing when scrolling
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            ZStack {
                Ellipse()
                    .fill(RadialGradient(colors: [Theme.accent.opacity(0.32), Theme.accent.opacity(0)],
                                         center: .center, startRadius: 0, endRadius: w * 0.45))
                    .frame(width: w * 1.3, height: h * 0.9)
                    .offset(x: -w * 0.08, y: -h * 0.32)
                Ellipse()
                    .fill(RadialGradient(colors: [Theme.accent2.opacity(0.26), Theme.accent2.opacity(0)],
                                         center: .center, startRadius: 0, endRadius: w * 0.38))
                    .frame(width: w * 1.1, height: h * 0.8)
                    .offset(x: w * 0.18, y: -h * 0.18)
            }
            .frame(width: w, height: h)
        }
        .drawingGroup()
    }
}

/// Small deterministic random generator – patterns look the same on every launch.
struct SeededRandom {
    private var state: UInt64
    init(seed: UInt64) { state = seed &* 0x9E3779B97F4A7C15 | 1 }
    mutating func next() -> CGFloat {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return CGFloat(state % 1_000_000) / 1_000_000
    }
}

// MARK: - Darkmeta (plain background, page color only)

// MARK: - Steam

private struct SteamBackdrop: View {
    var body: some View {
        GeometryReader { geo in
            let long: CGFloat = max(geo.size.width, geo.size.height)
            let base: [Color] = [ThemeStyles.steamTop, ThemeStyles.steamBottom]
            let glow: [Color] = [ThemeStyles.steamGlow.opacity(0.6), ThemeStyles.steamGlow.opacity(0)]
            ZStack {
                LinearGradient(colors: base, startPoint: .top, endPoint: .bottom)
                RadialGradient(colors: glow, center: UnitPoint(x: 0.2, y: 0), startRadius: 0, endRadius: long * 0.75)
            }
            .drawingGroup()
        }
    }
}

// MARK: - LayLow (living background)

/// Soft wash of the hovered/opened game's artwork plus the theme's accent gradient – no blur filter
/// (tiny image scaled up softly), cross-faded when the game changes.
private struct LivingBackdrop: View {
    var body: some View {
        let game: Game? = AmbientArt.shared.game
        GeometryReader { geo in
            let w: CGFloat = geo.size.width
            let h: CGFloat = geo.size.height
            let long: CGFloat = max(w, h)
            let calm: Bool = Theme.calm
            let a1: [Color] = [Theme.accent.opacity(calm ? 0.13 : 0.28), Theme.accent.opacity(0)]
            let a2: [Color] = [Theme.accent2.opacity(calm ? 0 : 0.22), Theme.accent2.opacity(0)]
            let veil: [Color] = [Theme.page.opacity(calm ? 0.45 : 0.25), Theme.page.opacity(calm ? 0.9 : 0.8)]
            ZStack {
                if let game {
                    CoverArt(game: game, style: .glow)
                        .frame(width: w, height: h)
                        .scaleEffect(1.25)
                        .opacity(calm ? 0.32 : 0.55)
                        .id(game.id)
                        .transition(.opacity)
                }
                RadialGradient(colors: a1, center: UnitPoint(x: 0.0, y: 0.0), startRadius: 0, endRadius: long * 0.7)
                RadialGradient(colors: a2, center: UnitPoint(x: 1.0, y: 1.0), startRadius: 0, endRadius: long * 0.65)
                LinearGradient(colors: veil, startPoint: .top, endPoint: .bottom)
            }
            .frame(width: w, height: h)
            .clipped()
            .animation(.easeInOut(duration: 0.9), value: game?.id)
        }
    }
}

// MARK: - Glas (hell)

/// Calm light background for the glass to sit on – drawn once, no motion.
private struct FrostBackdrop: View {
    var body: some View {
        GeometryReader { geo in
            let w: CGFloat = geo.size.width
            let h: CGFloat = geo.size.height
            let long: CGFloat = max(w, h)
            let white: [Color] = [Color.white.opacity(0.95), Color.white.opacity(0)]
            let blue: [Color] = [Theme.accent.opacity(0.13), Theme.accent.opacity(0)]
            let soft: [Color] = [Theme.accent2.opacity(0.16), Theme.accent2.opacity(0)]
            ZStack {
                RadialGradient(colors: white, center: UnitPoint(x: 0.15, y: 0.0), startRadius: 0, endRadius: long * 0.6)
                RadialGradient(colors: blue, center: UnitPoint(x: 0.95, y: 0.1), startRadius: 0, endRadius: long * 0.5)
                RadialGradient(colors: soft, center: UnitPoint(x: 0.45, y: 1.05), startRadius: 0, endRadius: long * 0.55)
            }
            .frame(width: w, height: h)
            .drawingGroup()
        }
    }
}

// MARK: - LayLow: glass sidebar

/// Frosted glass for the sidebar (LayLow): the artwork of the current game glows through a dark material,
/// tinted with the accent colours, with a light top edge and a fine highlight towards the content.
/// Drawn inside the window, so it also looks right in full screen.
struct GlassSidebar: View {
    private static let sheen: LinearGradient = LinearGradient(
        colors: [Color.white.opacity(0.08), Color.white.opacity(0)], startPoint: .top, endPoint: .center)

    var body: some View {
        let game: Game? = AmbientArt.shared.game
        let calm: Bool = Theme.calm
        let tint: [Color] = [Theme.accent.opacity(calm ? 0.1 : 0.26), Color.clear, Theme.accent2.opacity(calm ? 0 : 0.16)]
        ZStack {
            Theme.page
            if let game {
                CoverArt(game: game, style: .glow)
                    .scaleEffect(1.8)
                    .opacity(calm ? 0.35 : 0.6)
                    .id(game.id)
                    .transition(.opacity)
            }
            LinearGradient(colors: tint, startPoint: .topLeading, endPoint: .bottomTrailing)
            Rectangle().fill(.ultraThinMaterial).environment(\.colorScheme, .dark)
            Theme.page.opacity(0.28)
            Self.sheen
        }
        .overlay(alignment: .trailing) {
            Rectangle().fill(Color.white.opacity(0.1)).frame(width: 1)
        }
        .clipped()
        .animation(.easeInOut(duration: 0.9), value: game?.id)
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}
