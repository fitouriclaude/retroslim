import AppKit
import SwiftUI

/// Hintergrund einer Seite – je nach Theme schlicht, Vaporwave-Sonnenuntergang, Polarlicht oder Darkmeta-Punktfeld.
struct ThemeBackdrop: View {
    var body: some View {
        ZStack {
            Theme.page
            switch Theme.effect {
            case .none: EmptyView()
            case .vaporwave: VaporwaveBackdrop()
            case .aurora: AuroraBackdrop()
            case .meta: MetaBackdrop()
            case .liquid: LiquidBackdrop()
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

// MARK: - Polarlicht

private struct AuroraBackdrop: View {
    // Ruhende Lichtfelder aus Verläufen – sieht weich aus wie ein Weichzeichner, kostet beim Scrollen aber fast nichts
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

// MARK: - Darkmeta

/// Ruhiger, edler Hintergrund: weiche Lichtfelder, feine Rasterlinien, Filmkorn und zwei langsam
/// kreisende Punktkugeln. Gezeichnet wird einmal; bewegt wird nur gedreht (30 Bilder/s, pausiert im Hintergrund).
private struct MetaBackdrop: View {
    @State private var active = NSApp.isActive

    var body: some View {
        GeometryReader { geo in
            MetaLayers(size: geo.size, active: active)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in active = true }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in active = false }
    }
}

/// Alle Ebenen mit fest berechneten Maßen (eindeutige Typen halten auch den Compiler schnell).
private struct MetaLayers: View {
    let size: CGSize
    let active: Bool

    var body: some View {
        let w: CGFloat = size.width
        let h: CGFloat = size.height
        let longSide: CGFloat = max(w, h)
        let warm: [Color] = [Theme.accent.opacity(0.06), Color.clear]
        let cool: [Color] = [Theme.accent2.opacity(0.10), Color.clear]
        let vignette: [Color] = [Color.clear, Color.black.opacity(0.5)]
        let warmRadius: CGFloat = longSide * 0.7
        let coolRadius: CGFloat = longSide * 0.5
        let vignetteStart: CGFloat = min(w, h) * 0.35
        let vignetteEnd: CGFloat = longSide * 0.85
        return ZStack {
            RadialGradient(colors: warm, center: UnitPoint(x: 0.12, y: -0.05), startRadius: 0, endRadius: warmRadius)
            RadialGradient(colors: cool, center: UnitPoint(x: 0.88, y: 0.12), startRadius: 0, endRadius: coolRadius)
            MetaHairlines()
            MetaSpheres(width: w, active: active)
            MetaGrain.image
                .resizable(resizingMode: .tile)
                .opacity(0.045)
            RadialGradient(colors: vignette, center: .center, startRadius: vignetteStart, endRadius: vignetteEnd)
        }
        .frame(width: w, height: h)
    }
}

/// Zwei Punktkugeln, die sich langsam gegeneinander drehen (30 Bilder/s, nur Drehung – kein Neuzeichnen).
private struct MetaSpheres: View {
    let width: CGFloat
    let active: Bool

    var body: some View {
        let r: CGFloat = min(max(width * 0.2, 200), 400)
        let big: CGFloat = r * 2
        let small: CGFloat = r * 1.1
        let bigCenter = CGPoint(x: width - r * 0.45, y: r * 0.7)
        let smallCenter = CGPoint(x: width - r * 1.25, y: r * 1.7)
        return TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !active)) { context in
            let t: Double = context.date.timeIntervalSinceReferenceDate
            let a1: Double = t.truncatingRemainder(dividingBy: 240) * 1.5
            let a2: Double = t.truncatingRemainder(dividingBy: 180) * -2
            ZStack {
                MetaDotField(count: 900, seed: 1)
                    .frame(width: big, height: big)
                    .rotationEffect(Angle.degrees(a1))
                    .position(bigCenter)
                    .opacity(0.5)
                MetaDotField(count: 380, seed: 2)
                    .frame(width: small, height: small)
                    .rotationEffect(Angle.degrees(a2))
                    .position(smallCenter)
                    .opacity(0.36)
            }
        }
    }
}

/// Punktwolke auf einer Kugel (Fibonacci-Verteilung): vorne hell und größer, hinten zart.
struct MetaDotField: View {
    let count: Int
    let seed: UInt64

    var body: some View {
        Canvas { context, size in
            let ink = Theme.text
            for dot in MetaDotField.dots(count: count, seed: seed, size: size) {
                context.fill(Path(ellipseIn: dot.rect), with: .color(ink.opacity(dot.alpha)))
            }
        }
        .drawingGroup()
        .allowsHitTesting(false)
    }
}

extension MetaDotField {
    struct Dot {
        let rect: CGRect
        let alpha: Double
    }

    static func dots(count: Int, seed: UInt64, size: CGSize) -> [Dot] {
        let radius: CGFloat = min(size.width, size.height) / 2
        let cx: CGFloat = size.width / 2
        let cy: CGFloat = size.height / 2
        let golden: Double = Double.pi * (3.0 - 5.0.squareRoot())
        var rng = SeededRandom(seed: seed)
        var result: [Dot] = []
        result.reserveCapacity(count)
        for i in 0..<count {
            let y: Double = 1.0 - (Double(i) + 0.5) / Double(count) * 2.0
            let ring: Double = (1.0 - y * y).squareRoot()
            let phi: Double = golden * Double(i)
            let x: Double = cos(phi) * ring
            let z: Double = sin(phi) * ring
            // leicht gekippt, damit die Kugel räumlich wirkt
            let ty: Double = y * 0.92 - z * 0.39
            let tz: Double = y * 0.39 + z * 0.92
            let depth: Double = (tz + 1.0) / 2.0
            let jitter: Double = Double(rng.next()) * 0.25
            let d: CGFloat = CGFloat(0.6 + depth * 1.3 + jitter)
            let px: CGFloat = cx + CGFloat(x) * radius
            let py: CGFloat = cy + CGFloat(ty) * radius
            result.append(Dot(rect: CGRect(x: px - d / 2, y: py - d / 2, width: d, height: d), alpha: 0.12 + depth * 0.75))
        }
        return result
    }
}

/// Redaktionelles Raster: wenige feine senkrechte Linien.
private struct MetaHairlines: View {
    var body: some View {
        Canvas { context, size in
            let columns = 6
            for i in 1..<columns {
                let x = (size.width * CGFloat(i) / CGFloat(columns)).rounded() + 0.5
                context.fill(Path(CGRect(x: x, y: 0, width: 0.5, height: size.height)), with: .color(Color.white.opacity(0.03)))
            }
        }
    }
}

/// Feines Filmkorn als kleine, gekachelte Graustufen-Textur (einmal erzeugt).
enum MetaGrain {
    static let image: Image = {
        let size = 160
        var rng = SeededRandom(seed: 11)
        var pixels = [UInt8](repeating: 0, count: size * size)
        for i in 0..<pixels.count { pixels[i] = UInt8(rng.next() * 255) }
        let data = Data(pixels) as CFData
        guard let provider = CGDataProvider(data: data),
              let cg = CGImage(width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: size,
                               space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                               provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        else { return Image(systemName: "circle") }
        return Image(decorative: cg, scale: 2)
    }()
}

// MARK: - Liquid

/// Heller, ruhiger Hintergrund: weiche Farbfelder in der Akzentfarbe, die langsam treiben
/// (15 Bilder/s, nur Verschiebung, pausiert im Hintergrund) – darüber liegt das Glas.
private struct LiquidBackdrop: View {
    @State private var active = NSApp.isActive

    var body: some View {
        GeometryReader { geo in
            TimelineView(.animation(minimumInterval: 1.0 / 15, paused: !active)) { context in
                LiquidBlobs(size: geo.size, time: context.date.timeIntervalSinceReferenceDate)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in active = true }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in active = false }
    }
}

private struct LiquidBlobs: View {
    let size: CGSize
    let time: Double

    var body: some View {
        let w: CGFloat = size.width
        let h: CGFloat = size.height
        let long: CGFloat = max(w, h)
        let t: Double = time / 18
        let dx1: CGFloat = CGFloat(sin(t)) * w * 0.06
        let dy1: CGFloat = CGFloat(cos(t * 0.8)) * h * 0.05
        let dx2: CGFloat = CGFloat(cos(t * 0.7)) * w * 0.07
        let dy2: CGFloat = CGFloat(sin(t * 0.9)) * h * 0.06
        let accent: [Color] = [Theme.accent.opacity(0.30), Theme.accent.opacity(0)]
        let second: [Color] = [Theme.accent2.opacity(0.22), Theme.accent2.opacity(0)]
        let light: [Color] = [Color.white.opacity(0.9), Color.white.opacity(0)]
        let r1: CGFloat = long * 0.55
        let r2: CGFloat = long * 0.5
        let r3: CGFloat = long * 0.45
        return ZStack {
            RadialGradient(colors: accent, center: .center, startRadius: 0, endRadius: r1)
                .frame(width: r1 * 2, height: r1 * 2)
                .position(x: w * 0.12 + dx1, y: h * 0.08 + dy1)
            RadialGradient(colors: second, center: .center, startRadius: 0, endRadius: r2)
                .frame(width: r2 * 2, height: r2 * 2)
                .position(x: w * 0.92 + dx2, y: h * 0.3 + dy2)
            RadialGradient(colors: light, center: .center, startRadius: 0, endRadius: r3)
                .frame(width: r3 * 2, height: r3 * 2)
                .position(x: w * 0.55 - dx1, y: h * 0.95 - dy2)
        }
        .frame(width: w, height: h)
        .drawingGroup()
    }
}
