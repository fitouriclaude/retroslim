import SwiftUI

/// Hintergrund einer Seite – je nach Theme schlicht, Vaporwave-Sonnenuntergang, Arcade-Röhre, Papier oder Polarlicht.
struct ThemeBackdrop: View {
    var body: some View {
        ZStack {
            Theme.page
            switch Theme.effect {
            case .none: EmptyView()
            case .vaporwave: VaporwaveBackdrop()
            case .arcade: ArcadeBackdrop()
            case .paper: PaperBackdrop()
            case .aurora: AuroraBackdrop()
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

extension View {
    /// Seitenhintergrund des aktiven Themes.
    func themePage() -> some View { background { ThemeBackdrop() } }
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

                // Sonne mit Streifen
                let sun = min(size.width, size.height) * 0.42
                SunShape()
                    .fill(LinearGradient(colors: [Color(red: 1, green: 0.86, blue: 0.35), Color(red: 1, green: 0.30, blue: 0.62)],
                                         startPoint: .top, endPoint: .bottom))
                    .frame(width: sun, height: sun)
                    .shadow(color: Color(red: 1, green: 0.3, blue: 0.6).opacity(0.7), radius: 40)
                    .position(x: size.width * 0.74, y: horizon - sun * 0.32)
                    .mask(alignment: .top) { Rectangle().frame(height: horizon) }
                    .opacity(0.9)

                // Bewegtes Gitter
                TimelineView(.animation(minimumInterval: 1.0 / 24)) { timeline in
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
                        // Querlinien, perspektivisch, laufen auf den Betrachter zu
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
                // Horizont-Leuchten
                Rectangle()
                    .fill(Color(red: 1, green: 0.4, blue: 0.85))
                    .frame(height: 2)
                    .shadow(color: Color(red: 1, green: 0.4, blue: 0.85), radius: 10)
                    .offset(y: horizon)
            }
        }
        // Lesbarkeit: Inhalt liegt darüber, deshalb abgedunkelt
        .overlay(Color.black.opacity(0.28))
    }
}

/// Sonne mit den typischen waagerechten Aussparungen in der unteren Hälfte.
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

// MARK: - Arcade

private struct ArcadeBackdrop: View {
    var body: some View {
        ZStack {
            RadialGradient(colors: [Theme.accent2.opacity(0.22), .clear], center: .topLeading, startRadius: 0, endRadius: 700)
            RadialGradient(colors: [Theme.accent.opacity(0.12), .clear], center: .bottomTrailing, startRadius: 0, endRadius: 800)
            // Röhren-Zeilen
            Canvas { context, size in
                var y: CGFloat = 0
                while y < size.height {
                    context.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 1)), with: .color(.white.opacity(0.035)))
                    y += 3
                }
            }
            // Vignette
            RadialGradient(colors: [.clear, .black.opacity(0.55)], center: .center, startRadius: 300, endRadius: 1100)
        }
    }
}

// MARK: - Papier

private struct PaperBackdrop: View {
    var body: some View {
        Canvas { context, size in
            var rng = SeededRandom(seed: 42)
            let count = Int(size.width * size.height / 900)
            for _ in 0..<min(count, 6000) {
                let x = rng.next() * size.width
                let y = rng.next() * size.height
                let dark = rng.next() > 0.5
                context.fill(Path(CGRect(x: x, y: y, width: 1.2, height: 1.2)),
                             with: .color(dark ? Color.black.opacity(0.05) : Color.white.opacity(0.35)))
            }
        }
        .overlay(LinearGradient(colors: [.white.opacity(0.25), .clear, Color(red: 0.6, green: 0.45, blue: 0.25).opacity(0.08)],
                                startPoint: .topLeading, endPoint: .bottomTrailing))
    }
}

// MARK: - Polarlicht

private struct AuroraBackdrop: View {
    @State private var drift = false

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Ellipse()
                    .fill(Theme.accent.opacity(0.35))
                    .frame(width: geo.size.width * 0.9, height: geo.size.height * 0.5)
                    .blur(radius: 120)
                    .offset(x: drift ? -geo.size.width * 0.18 : geo.size.width * 0.05, y: -geo.size.height * 0.32)
                Ellipse()
                    .fill(Theme.accent2.opacity(0.28))
                    .frame(width: geo.size.width * 0.7, height: geo.size.height * 0.45)
                    .blur(radius: 130)
                    .offset(x: drift ? geo.size.width * 0.25 : geo.size.width * 0.05, y: -geo.size.height * 0.18)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 18).repeatForever(autoreverses: true)) { drift = true }
        }
    }
}

/// Kleiner deterministischer Zufallsgenerator – Muster sehen bei jedem Start gleich aus.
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
