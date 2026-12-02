import SwiftUI

/// Eigener Schriftzug „ARCADE“ im Stil der Spielhallen-Logos: kräftige Buchstaben mit einer feinen
/// Innenlinie. Vektorgrafik – wird wie die übrigen Logos mit der Vordergrundfarbe eingefärbt.
struct ArcadeWordmark: View {
    /// Buchstaben als Polygone (x, y, Eckenradius) in einem Raster mit Höhe 100. Erste Kontur außen, weitere = Löcher.
    private typealias Vertex = (x: CGFloat, y: CGFloat, r: CGFloat)
    private static let glyphs: [Character: (width: CGFloat, contours: [[Vertex]])] = [
        "A": (92, [[(0, 100, 0), (34, 0, 12), (58, 0, 12), (92, 100, 0), (62, 100, 0), (57, 84, 0), (35, 84, 0), (30, 100, 0)],
                   [(40, 62, 0), (52, 62, 0), (46, 42, 0)]]),
        "R": (80, [[(0, 0, 0), (80, 0, 24), (80, 56, 12), (67, 62, 0), (80, 100, 0), (50, 100, 0), (39, 66, 0), (30, 66, 0), (30, 100, 0), (0, 100, 0)],
                   [(30, 26, 0), (55, 26, 7), (55, 40, 7), (30, 40, 0)]]),
        "C": (80, [[(80, 0, 0), (80, 29, 0), (34, 29, 4), (34, 71, 4), (80, 71, 0), (80, 100, 0), (0, 100, 26), (0, 0, 26)]]),
        "D": (84, [[(0, 0, 0), (84, 0, 26), (84, 100, 26), (0, 100, 0)],
                   [(30, 29, 0), (54, 29, 4), (54, 71, 4), (30, 71, 0)]]),
        "E": (80, [[(80, 0, 0), (80, 28, 0), (34, 28, 4), (34, 37, 0), (72, 37, 0), (72, 63, 0), (34, 63, 0), (34, 72, 4),
                    (80, 72, 0), (80, 100, 0), (0, 100, 26), (0, 0, 26)]]),
    ]
    private static let text = "ARCADE"
    private static let gap: CGFloat = 5
    /// Abstand der Innenlinie vom Rand und ihre Stärke
    private static let inset: CGFloat = 7
    private static let line: CGFloat = 3.2

    static let width: CGFloat = {
        let sum = text.compactMap { glyphs[$0]?.width }.reduce(0, +)
        return sum + gap * CGFloat(text.count - 1)
    }()
    static let height: CGFloat = 100

    var body: some View {
        Canvas { context, size in
            let scale = min(size.width / Self.width, size.height / Self.height)
            let origin = CGPoint(x: (size.width - Self.width * scale) / 2, y: (size.height - Self.height * scale) / 2)
            var x: CGFloat = 0
            for ch in Self.text {
                guard let glyph = Self.glyphs[ch] else { continue }
                let path = Self.path(glyph.contours)
                    .applying(CGAffineTransform(translationX: origin.x / scale + x, y: origin.y / scale).concatenating(CGAffineTransform(scaleX: scale, y: scale)))
                let even = FillStyle(eoFill: true)
                context.drawLayer { layer in
                    layer.fill(path, with: .foreground, style: even)
                    layer.clip(to: path, style: even)
                    layer.blendMode = .destinationOut
                    layer.stroke(path, with: .color(.black), style: StrokeStyle(lineWidth: 2 * (Self.inset + Self.line) * scale, lineJoin: .round))
                    layer.blendMode = .normal
                    layer.stroke(path, with: .foreground, style: StrokeStyle(lineWidth: 2 * Self.inset * scale, lineJoin: .round))
                }
                x += glyph.width + Self.gap
            }
        }
        .aspectRatio(Self.width / Self.height, contentMode: .fit)
        .accessibilityLabel("Arcade")
    }

    /// Geschlossene Konturen mit abgerundeten Ecken (Tangentenbögen).
    private static func path(_ contours: [[Vertex]]) -> Path {
        var path = Path()
        for vertices in contours where vertices.count > 2 {
            let last = vertices[vertices.count - 1], first = vertices[0]
            path.move(to: CGPoint(x: (last.x + first.x) / 2, y: (last.y + first.y) / 2))
            for i in vertices.indices {
                let v = vertices[i]
                let next = vertices[(i + 1) % vertices.count]
                if v.r > 0 {
                    path.addArc(tangent1End: CGPoint(x: v.x, y: v.y), tangent2End: CGPoint(x: next.x, y: next.y), radius: v.r)
                } else {
                    path.addLine(to: CGPoint(x: v.x, y: v.y))
                }
            }
            path.closeSubpath()
        }
        return path
    }
}
