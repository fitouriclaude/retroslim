import SwiftUI

/// Header: a Top 100 game presents itself once – after its first turn a short aura flares up behind the box
/// (gold, silver, bronze for places 1–3, purple for the rest), rises like flames, and fades.
/// About two seconds, drawn only while it runs; once per game and session.
struct TopAura: View {
    let rank: Int
    let start: Date
    /// false: the glow behind the box; true: the small plate in front of it.
    var plate = false
    static let duration: Double = 2.4

    /// Games that have already shown their aura this session.
    @MainActor static var shown: Set<String> = []

    static func tint(for rank: Int) -> Color {
        switch rank {
        case 1: return Color(red: 1.0, green: 0.80, blue: 0.40)
        case 2: return Color(red: 0.84, green: 0.88, blue: 0.96)
        case 3: return Color(red: 0.90, green: 0.58, blue: 0.34)
        default: return Color(red: 0.66, green: 0.46, blue: 1.0)
        }
    }

    private static let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

    var body: some View {
        let tint = Self.tint(for: rank)
        TimelineView(.animation(minimumInterval: 1.0 / 60)) { context in
            let t: Double = min(max(context.date.timeIntervalSince(start) / Self.duration, 0), 1)
            // quick flare (first 15 %), hold, soft fade in the second half
            let rise: Double = min(t / 0.15, 1)
            let env: Double = (1 - pow(1 - rise, 3)) * (t < 0.5 ? 1 : 1 - pow((t - 0.5) / 0.5, 2))
            if plate {
                // in front of the box, at the stage's foot
                plaque(tint: tint)
                    .opacity(env)
                    .offset(y: -10 + 8 * (1 - rise))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            } else {
                // behind the box
                Canvas { c, size in draw(&c, size: size, t: t, env: env, tint: tint) }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func draw(_ c: inout GraphicsContext, size: CGSize, t: Double, env: Double, tint: Color) {
        let cx: CGFloat = size.width / 2
        let cy: CGFloat = size.height * 0.48
        // the box covers the middle; the aura shows around its edges
        let bh: CGFloat = size.height * 0.62
        let bw: CGFloat = min(size.width * 0.6, bh * 0.78)
        c.blendMode = .plusLighter

        // 1 · soft core glow
        let glow = CGRect(x: cx - bw * 0.95, y: cy - bh * 0.72, width: bw * 1.9, height: bh * 1.44)
        c.fill(Ellipse().path(in: glow), with: .radialGradient(
            Gradient(colors: [tint.opacity(0.55 * env), tint.opacity(0.18 * env), .clear]),
            center: CGPoint(x: cx, y: cy), startRadius: bw * 0.25, endRadius: bw * 1.0))

        // 2 · one burst ring at the start
        if t < 0.4 && !Self.reduceMotion {
            let u: Double = t / 0.4
            let s: CGFloat = 0.7 + 0.75 * CGFloat(1 - pow(1 - u, 3))
            let ring = CGRect(x: cx - bw * 0.62 * s, y: cy - bh * 0.6 * s, width: bw * 1.24 * s, height: bh * 1.2 * s)
            c.stroke(Ellipse().path(in: ring), with: .color(tint.opacity(0.5 * (1 - u))), lineWidth: 2.5 * (1 - u) + 0.5)
        }
        guard !Self.reduceMotion else { return }

        // 3 · flame tongues rising along the box's outline
        let time: Double = t * Self.duration
        let count = 26
        for i in 0..<count {
            let seed = Double(i) * 12.9898
            let r1 = fract(sin(seed) * 43758.5453)
            let r2 = fract(sin(seed * 1.7) * 24634.6345)
            let side: CGFloat = i % 2 == 0 ? -1 : 1
            // base: around the lower two thirds of the outline, a little outside the box
            let along: CGFloat = CGFloat(r1)
            let baseX: CGFloat = cx + side * (bw * 0.5 + 4) * (0.55 + 0.45 * along) - side * along * 6
            let baseY: CGFloat = cy + bh * (0.5 - 0.9 * along * along)
            let period: Double = 0.55 + 0.35 * r2
            let phase: Double = fract(time / period + r1)
            let lift: CGFloat = bh * 0.32 * CGFloat(phase)
            let sway: CGFloat = side * CGFloat(sin((time + r2) * 7)) * 3 + side * lift * 0.12
            let fade: Double = sin(.pi * phase) * env
            let w: CGFloat = 5 + 6 * CGFloat(r2)
            let h: CGFloat = w * (3.2 + 2 * CGFloat(1 - phase))
            let rect = CGRect(x: baseX + sway - w / 2, y: baseY - lift - h, width: w, height: h)
            c.fill(Capsule().path(in: rect), with: .linearGradient(
                Gradient(colors: [.clear, tint.opacity(0.5 * fade), tint.opacity(0.12 * fade)]),
                startPoint: CGPoint(x: rect.midX, y: rect.minY), endPoint: CGPoint(x: rect.midX, y: rect.maxY)))
        }

        // 4 · a few sparks drifting up
        for i in 0..<10 {
            let seed = Double(i) * 78.233
            let r1 = fract(sin(seed) * 43758.5453)
            let r2 = fract(sin(seed * 2.3) * 12345.678)
            let phase: Double = fract(time / (0.9 + 0.5 * r2) + r1)
            let x: CGFloat = cx + CGFloat(r1 - 0.5) * bw * 1.5
            let y: CGFloat = cy + bh * 0.45 - bh * 0.95 * CGFloat(phase)
            let a: Double = sin(.pi * phase) * env * 0.9
            let d: CGFloat = 2 + 1.5 * CGFloat(r2)
            c.fill(Circle().path(in: CGRect(x: x - d / 2, y: y - d / 2, width: d, height: d)), with: .color(tint.opacity(a)))
        }
    }

    /// Small plate under the box: “No. 1 · Top 100”.
    private func plaque(tint: Color) -> some View {
        Text("No. \(rank) · Top 100".uppercased())
            .font(Theme.eyebrow)
            .tracking(2)
            .foregroundStyle(tint)
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(Color.black.opacity(0.35), in: Capsule())
            .overlay(Capsule().strokeBorder(tint.opacity(0.45), lineWidth: 1))
    }

    private func fract(_ x: Double) -> Double { x - floor(x) }
}
