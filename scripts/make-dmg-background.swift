// DMG window background in the app's look (660×420 pt, drawn @2x).
// Usage: swiftc -O scripts/make-dmg-background.swift -o /tmp/mkbg && /tmp/mkbg Support/dmg-background.png
import AppKit

let W: CGFloat = 660, H: CGFloat = 420, k: CGFloat = 2
let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: Int(W * k), height: Int(H * k), bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
ctx.scaleBy(x: k, y: k)
ctx.translateBy(x: 0, y: H); ctx.scaleBy(x: 1, y: -1)   // y down

func hex(_ h: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((h >> 16) & 255) / 255, green: CGFloat((h >> 8) & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: a)
}
func grad(_ stops: [(CGFloat, CGColor)]) -> CGGradient {
    CGGradient(colorsSpace: cs, colors: stops.map(\.1) as CFArray, locations: stops.map(\.0))!
}

ctx.drawLinearGradient(grad([(0, hex(0x2A2140)), (0.55, hex(0x17121F)), (1, hex(0x0E0A14))]),
                       start: .zero, end: CGPoint(x: W * 0.35, y: H), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
for (x, a) in [(CGFloat(180), CGFloat(0.42)), (480, 0.28)] {
    ctx.drawRadialGradient(grad([(0, hex(0x8B7BFF, a)), (1, hex(0x8B7BFF, 0))]),
                           startCenter: CGPoint(x: x, y: 190), startRadius: 0, endCenter: CGPoint(x: x, y: 190), endRadius: 150, options: [])
}

func text(_ s: String, size: CGFloat, weight: NSFont.Weight, color: NSColor, y: CGFloat) {
    let attr = NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color])
    let line = CTLineCreateWithAttributedString(attr)
    let w = CTLineGetTypographicBounds(line, nil, nil, nil)
    ctx.saveGState()
    ctx.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
    ctx.textPosition = CGPoint(x: (W - CGFloat(w)) / 2, y: y)
    CTLineDraw(line, ctx)
    ctx.restoreGState()
}
text("Drag me over. That’s it.", size: 26, weight: .heavy, color: .white, y: 62)
text("Then go play – we’ll wait.", size: 13.5, weight: .medium, color: NSColor(white: 1, alpha: 0.55), y: 86)

// Gatekeeper hint (replaces the old "Read Me First.txt"): a quiet card at the bottom
let card = CGRect(x: 70, y: 318, width: W - 140, height: 64)
ctx.addPath(CGPath(roundedRect: card, cornerWidth: 14, cornerHeight: 14, transform: nil))
ctx.setFillColor(hex(0xFFFFFF, 0.06)); ctx.fillPath()
ctx.addPath(CGPath(roundedRect: card.insetBy(dx: 0.5, dy: 0.5), cornerWidth: 14, cornerHeight: 14, transform: nil))
ctx.setStrokeColor(hex(0x8B7BFF, 0.35)); ctx.setLineWidth(1); ctx.strokePath()
text("macOS being protective on first launch?", size: 12.5, weight: .semibold, color: NSColor(white: 1, alpha: 0.85), y: 343)
text("System Settings → Privacy & Security → “Open Anyway”. Once, then never again.", size: 11.5, weight: .regular,
     color: NSColor(white: 1, alpha: 0.55), y: 364)

// Dashed arrow from the app to Applications
ctx.setStrokeColor(hex(0x8B7BFF, 0.9)); ctx.setLineWidth(3.5); ctx.setLineCap(.round)
ctx.setLineDash(phase: 0, lengths: [2, 9])
ctx.move(to: CGPoint(x: 262, y: 186)); ctx.addLine(to: CGPoint(x: 388, y: 186)); ctx.strokePath()
ctx.setLineDash(phase: 0, lengths: [])
ctx.setLineJoin(.round)
ctx.move(to: CGPoint(x: 384, y: 175)); ctx.addLine(to: CGPoint(x: 398, y: 186)); ctx.addLine(to: CGPoint(x: 384, y: 197)); ctx.strokePath()

let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
rep.size = NSSize(width: W, height: H)   // 144 dpi → sharp on Retina, right size in Finder
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
