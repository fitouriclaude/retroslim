import SwiftUI

/// Start splash “Slot In”: the app icon’s cartridge drops into the glowing slot, the light flares once.
/// Shown only when the library is not there after 150 ms, then for at least 450 ms; a line of copy after 1.5 s.
struct SlotSplash: View {
    /// Design space of the drawing (the icon’s artwork), scaled to `width`.
    private static let space = CGSize(width: 624, height: 470)
    private static let slotTop: CGFloat = 378
    private static let lines = ["Blowing on the cartridges …", "Dusting off your library …",
                                "Counting your games. Impressive.", "Almost there. Probably."]
    private static let lavender = Color(red: 0.788, green: 0.757, blue: 1)
    private static let glow = Color(red: 0.545, green: 0.482, blue: 1)

    var width: CGFloat = 300
    @State private var dropped = false
    @State private var line: String?
    private let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

    private struct Drop {
        var y: CGFloat = -150
        var opacity: Double = 0
        var flare: Double = 0.25
        var scale: CGFloat = 1
    }

    var body: some View {
        let k: CGFloat = width / Self.space.width
        ZStack {
            RadialGradient(colors: [Color(red: 0.114, green: 0.094, blue: 0.22), Color(red: 0.043, green: 0.043, blue: 0.059)],
                           center: UnitPoint(x: 0.5, y: 0.62), startRadius: 0, endRadius: 620)
            KeyframeAnimator(initialValue: reduceMotion ? Drop(y: 0, opacity: 1, flare: 0.7) : Drop(), trigger: dropped) { d in
                stage(d, k: k)
            } keyframes: { _ in
                Self.dropTracks
            }
            .offset(y: -20)
            if let line {
                Text(line)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color(red: 0.66, green: 0.65, blue: 0.74))
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, 80)
                    .transition(.opacity)
            }
        }
        .ignoresSafeArea()
        .accessibilityElement()
        .accessibilityLabel("RetroSlim is loading")
        .onAppear { if !reduceMotion { dropped = true } }
        .task {
            try? await Task.sleep(for: .milliseconds(1350))
            withAnimation(.easeOut(duration: 0.4)) { line = Self.lines.randomElement() }
        }
    }

    private func stage(_ d: Drop, k: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            Canvas { c, _ in Self.drawSlot(c, k: k, flare: d.flare) }
            Canvas { c, _ in Self.drawCart(c, k: k) }
                .offset(y: d.y * k)
                .opacity(d.opacity)
                .mask(alignment: .top) { Rectangle().frame(height: Self.slotTop * k) }
            Canvas { c, _ in Self.drawLip(c, k: k, flare: d.flare) }
        }
        .frame(width: width, height: Self.space.height * k)
        .scaleEffect(d.scale)
    }

    /// Drops from above (fast, accelerating), overshoots 8 into the slot, settles; the light flares as it clicks in.
    @KeyframesBuilder<Drop> private static var dropTracks: some Keyframes<Drop> {
        KeyframeTrack(\.y) {
            LinearKeyframe(-150, duration: 0.05)
            CubicKeyframe(8, duration: 0.2)
            SpringKeyframe(0, duration: 0.14, spring: .snappy)
        }
        KeyframeTrack(\.opacity) {
            LinearKeyframe(1, duration: 0.05)
        }
        KeyframeTrack(\.flare) {
            LinearKeyframe(0.25, duration: 0.29)
            LinearKeyframe(1, duration: 0.07)
            CubicKeyframe(0.7, duration: 0.12)
        }
        KeyframeTrack(\.scale) {
            LinearKeyframe(1, duration: 0.29)
            LinearKeyframe(0.985, duration: 0.04)
            CubicKeyframe(1, duration: 0.09)
        }
    }

    // MARK: Drawing (design space, see `space`)

    private static func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ k: CGFloat) -> CGRect {
        CGRect(x: x * k, y: y * k, width: w * k, height: h * k)
    }

    private static func vertical(_ a: Color, _ b: Color, _ r: CGRect) -> GraphicsContext.Shading {
        .linearGradient(Gradient(colors: [a, b]), startPoint: CGPoint(x: r.midX, y: r.minY), endPoint: CGPoint(x: r.midX, y: r.maxY))
    }

    private static func drawSlot(_ c: GraphicsContext, k: CGFloat, flare: Double) {
        let bezel = rect(16, 348, 592, 40, k)
        c.fill(Path(roundedRect: bezel, cornerRadius: 20 * k),
               with: vertical(Color(red: 0.173, green: 0.169, blue: 0.208), Color(red: 0.059, green: 0.055, blue: 0.075), bezel))
        let slot = rect(36, 362, 552, 22, k)
        c.fill(Path(roundedRect: slot, cornerRadius: 11 * k), with: .color(.black))
        var lit = c
        lit.opacity = flare
        lit.fill(Path(roundedRect: slot, cornerRadius: 11 * k),
                 with: .linearGradient(Gradient(stops: [.init(color: glow.opacity(0), location: 0.35), .init(color: glow.opacity(0.75), location: 1)]),
                                       startPoint: CGPoint(x: slot.midX, y: slot.minY), endPoint: CGPoint(x: slot.midX, y: slot.maxY)))
    }

    private static func drawCart(_ c: GraphicsContext, k: CGFloat) {
        let shell = rect(52, 36, 520, 490, k)
        var body = Path()
        body.move(to: CGPoint(x: 52 * k, y: 106 * k))
        body.addQuadCurve(to: CGPoint(x: 122 * k, y: 36 * k), control: CGPoint(x: 52 * k, y: 36 * k))
        body.addLine(to: CGPoint(x: 502 * k, y: 36 * k))
        body.addQuadCurve(to: CGPoint(x: 572 * k, y: 106 * k), control: CGPoint(x: 572 * k, y: 36 * k))
        body.addLine(to: CGPoint(x: 572 * k, y: 526 * k))
        body.addLine(to: CGPoint(x: 52 * k, y: 526 * k))
        body.closeSubpath()
        c.fill(body, with: vertical(Color(red: 0.416, green: 0.353, blue: 0.902), Color(red: 0.616, green: 0.561, blue: 1), shell))
        var sheen = c
        sheen.clip(to: Path(rect(0, 0, 624, 114, k)))
        sheen.fill(body, with: .color(.white.opacity(0.08)))
        for x: CGFloat in [70, 538] {
            c.fill(Path(roundedRect: rect(x, 116, 16, 160, k), cornerRadius: 8 * k), with: .color(lavender))
        }
        for y: CGFloat in [66, 82, 98] {
            c.fill(Path(roundedRect: rect(142, y, 340, 7, k), cornerRadius: 3.5 * k), with: .color(lavender))
        }
        let screen = rect(122, 126, 380, 250, k)
        c.fill(Path(roundedRect: screen, cornerRadius: 12 * k), with: .color(Color(red: 0.047, green: 0.047, blue: 0.063)))
        var scan = c
        scan.clip(to: Path(roundedRect: screen, cornerRadius: 12 * k))
        var y: CGFloat = 126
        while y < 376 {
            scan.fill(Path(rect(122, y, 380, 4, k)), with: .color(.black.opacity(0.35)))
            y += 8
        }
        let mark = Text("RS").font(.system(size: 165 * k, weight: .black).italic()).tracking(-6 * k).foregroundStyle(.white)
        c.draw(mark, at: CGPoint(x: 312 * k, y: 281 * k), anchor: UnitPoint(x: 0.5, y: 0.78))
        c.fill(Path(roundedRect: rect(167, 316, 290, 10, k), cornerRadius: 5 * k), with: .color(.white))
    }

    private static func drawLip(_ c: GraphicsContext, k: CGFloat, flare: Double) {
        var lip = Path()
        lip.move(to: CGPoint(x: 16 * k, y: 378 * k))
        lip.addLine(to: CGPoint(x: 608 * k, y: 378 * k))
        lip.addLine(to: CGPoint(x: 608 * k, y: 384 * k))
        lip.addQuadCurve(to: CGPoint(x: 588 * k, y: 404 * k), control: CGPoint(x: 608 * k, y: 404 * k))
        lip.addLine(to: CGPoint(x: 36 * k, y: 404 * k))
        lip.addQuadCurve(to: CGPoint(x: 16 * k, y: 384 * k), control: CGPoint(x: 16 * k, y: 404 * k))
        lip.closeSubpath()
        c.fill(lip, with: vertical(Color(red: 0.204, green: 0.2, blue: 0.243), Color(red: 0.082, green: 0.078, blue: 0.102), rect(16, 378, 592, 26, k)))
        var edge = Path()
        edge.move(to: CGPoint(x: 36 * k, y: 378.5 * k))
        edge.addLine(to: CGPoint(x: 588 * k, y: 378.5 * k))
        c.stroke(edge, with: .color(lavender.opacity(0.9)), style: StrokeStyle(lineWidth: max(3 * k, 1), lineCap: .round))
        var spill = c
        spill.opacity = flare
        spill.translateBy(x: 312 * k, y: 416 * k)
        spill.scaleBy(x: 1, y: 40.0 / 330.0)
        let r: CGFloat = 330 * k
        spill.fill(Path(ellipseIn: CGRect(x: -r, y: -r, width: 2 * r, height: 2 * r)),
                   with: .radialGradient(Gradient(colors: [glow.opacity(0.55), glow.opacity(0)]), center: .zero, startRadius: 0, endRadius: r))
    }
}
