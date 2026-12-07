import AppKit
import CoreGraphics
import ImageIO

/// Homebrew games known by file name, so the cover service can recognise them (thread-safe).
enum HomebrewArtIndex {
    private static let lock = NSLock()
    private static var byFile: [String: HomebrewGame] = [:]

    static func register(_ games: [HomebrewGame]) {
        var map: [String: HomebrewGame] = [:]
        for game in games {
            if let file = game.file.map({ ($0 as NSString).lastPathComponent.lowercased() }), !file.isEmpty { map[file] = game }
        }
        lock.lock(); byFile = map; lock.unlock()
    }

    /// Catalogue title for a downloaded file name (nil if unknown or empty).
    static func title(forFile name: String) -> String? {
        lock.lock(); defer { lock.unlock() }
        let title: String? = byFile[name.lowercased()]?.title.trimmingCharacters(in: .whitespaces)
        return (title?.isEmpty ?? true) ? nil : title
    }

    /// Homebrew entry of a game that lives in a “Homebrew” folder (where RetroSlim installs them).
    static func entry(for game: Game) -> HomebrewGame? {
        let parent = game.url.deletingLastPathComponent()
        guard parent.lastPathComponent == "Homebrew"
              || parent.deletingLastPathComponent().lastPathComponent == "Homebrew" else { return nil }
        lock.lock(); defer { lock.unlock() }
        return byFile[game.fileName.lowercased()]
    }
}

/// Builds a box cover for a homebrew game from its own screenshot (Homebrew Hub entry): platform band,
/// pixel-sharp screenshot, title and developer. Cached as PNG.
enum HomebrewCoverMaker {
    static let width = 600, height = 800
    /// Game Boy family boxes are square.
    static func height(for platform: String) -> Int { ["GB", "GBC", "GBA"].contains(platform.uppercased()) ? 600 : 800 }
    private static var folder: URL { AppPaths.caches.appendingPathComponent("homebrew-covers", isDirectory: true) }

    static func data(for game: HomebrewGame) async -> Data? {
        let file = folder.appendingPathComponent(safe(game.slug) + "-v6.png")
        if let cached = try? Data(contentsOf: file) { return cached }
        let shot: CGImage? = await shots(for: game).first
        // without the in-game picture (site slow or down) there is no cover yet: try again next time
        guard shot != nil || game.screenshots.isEmpty, let png = render(game, shot: shot) else { return nil }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? png.write(to: file, options: .atomic)
        return png
    }

    /// The entry's pictures, real game screens first: a picture in the system's own resolution (or a clean multiple
    /// of it) beats one with the right shape, which beats photos of boxes or artwork. Up to 6 are looked at.
    static func shots(for game: HomebrewGame) async -> [CGImage] {
        var found: [(image: CGImage, score: Int, index: Int)] = []
        for (i, url) in game.screenshotURLs.prefix(6).enumerated() {
            guard let result = try? await URLSession.shared.data(from: url),
                  ((result.1 as? HTTPURLResponse)?.statusCode ?? 200) == 200,
                  let source = CGImageSourceCreateWithData(result.0 as CFData, nil),
                  let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { continue }
            found.append((image, screenScore(image, platform: game.platform), i))
        }
        return found.sorted { $0.score != $1.score ? $0.score > $1.score : $0.index < $1.index }.map(\.image)
    }

    static func nativeSizes(_ platform: String) -> [(Int, Int)] {
        switch platform.uppercased() {
        case "GB", "GBC", "GG": return [(160, 144)]
        case "GBA": return [(240, 160)]
        case "NES": return [(256, 240), (256, 224), (240, 224)]
        case "SMS": return [(256, 192), (256, 224)]
        case "SNES": return [(256, 224), (512, 448), (256, 239)]
        case "MD": return [(320, 224), (256, 224), (320, 240)]
        case "2600": return [(160, 192), (160, 210), (320, 210)]
        default: return []
        }
    }

    static func screenScore(_ image: CGImage, platform: String) -> Int {
        let w = image.width, h = image.height
        let natives = nativeSizes(platform)
        for (nw, nh) in natives where w % nw == 0 && h % nh == 0 && w / nw == h / nh { return 3 }
        let ratio = Double(w) / Double(max(h, 1))
        for (nw, nh) in natives where abs(ratio - Double(nw) / Double(nh)) < 0.06 { return 2 }
        return natives.isEmpty ? 1 : 0
    }

    private static func safe(_ s: String) -> String {
        String(s.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? Character($0) : "_" })
    }

    static func platformName(_ p: String) -> String {
        switch p.uppercased() {
        case "GB": return "GAME BOY"
        case "GBC": return "GAME BOY COLOR"
        case "GBA": return "GAME BOY ADVANCE"
        case "NES": return "NES"
        case "SMS": return "MASTER SYSTEM"
        case "GG": return "GAME GEAR"
        case "SNES": return "SUPER NINTENDO"
        case "MD": return "MEGA DRIVE"
        case "2600": return "ATARI 2600"
        default: return p.uppercased()
        }
    }

    private static func platformColor(_ p: String) -> NSColor {
        switch p.uppercased() {
        case "GB": return NSColor(srgbRed: 0.42, green: 0.55, blue: 0.10, alpha: 1)
        case "GBC": return NSColor(srgbRed: 0.45, green: 0.25, blue: 0.75, alpha: 1)
        case "GBA": return NSColor(srgbRed: 0.25, green: 0.32, blue: 0.75, alpha: 1)
        case "NES": return NSColor(srgbRed: 0.78, green: 0.16, blue: 0.16, alpha: 1)
        case "SMS": return NSColor(srgbRed: 0.12, green: 0.30, blue: 0.70, alpha: 1)
        case "GG": return NSColor(srgbRed: 0.18, green: 0.20, blue: 0.24, alpha: 1)
        case "SNES": return NSColor(srgbRed: 0.40, green: 0.36, blue: 0.66, alpha: 1)
        case "MD": return NSColor(srgbRed: 0.12, green: 0.12, blue: 0.14, alpha: 1)
        case "2600": return NSColor(srgbRed: 0.52, green: 0.32, blue: 0.15, alpha: 1)
        default: return NSColor(srgbRed: 0.85, green: 0.25, blue: 0.65, alpha: 1)
        }
    }

    /// “Edition” cover (the Platinum principle): one frame per system in its colour – metallic header band with the
    /// system name, the title screen in a bevelled window, title band below. Same frame for every game of a system.
    static func render(_ game: HomebrewGame, shot: CGImage?) -> Data? {
        let height: Int = Self.height(for: game.platform)
        let w = CGFloat(width), h = CGFloat(height)
        let square: Bool = height < width + 1
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        // top-left origin
        ctx.translateBy(x: 0, y: h)
        ctx.scaleBy(x: 1, y: -1)
        let previous = NSGraphicsContext.current
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        defer { NSGraphicsContext.current = previous }
        let space = CGColorSpace(name: CGColorSpace.sRGB)

        let tint = platformColor(game.platform)
        let bright = tint.blended(withFraction: 0.32, of: .white) ?? tint
        let deep = tint.blended(withFraction: 0.55, of: .black) ?? tint
        let darker = tint.blended(withFraction: 0.85, of: .black) ?? .black

        // 1. Frame: brushed metal in the system colour (light from the top)
        if let metal = CGGradient(colorsSpace: space, colors: [bright.cgColor, tint.cgColor, deep.cgColor, tint.cgColor, deep.cgColor] as CFArray,
                                  locations: [0, 0.18, 0.5, 0.82, 1]) {
            ctx.drawLinearGradient(metal, start: .zero, end: CGPoint(x: 0, y: h), options: [])
        }
        // fine brushed lines
        ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.035).cgColor)
        ctx.setLineWidth(1)
        var y: CGFloat = 0
        while y < h { ctx.move(to: CGPoint(x: 0, y: y)); ctx.addLine(to: CGPoint(x: w, y: y)); y += 3 }
        ctx.strokePath()

        let side: CGFloat = 24
        let top: CGFloat = square ? 74 : 96
        let bottom: CGFloat = square ? 128 : 178
        let window = CGRect(x: side, y: top, width: w - side * 2, height: h - top - bottom)

        // 2. Header: system name + “HOMEBREW EDITION” seal
        draw(platformName(game.platform), font: .systemFont(ofSize: square ? 30 : 36, weight: .black), color: .white, kern: 3,
             in: CGRect(x: side + 4, y: square ? 20 : 28, width: w * 0.62, height: 44))
        let sealW: CGFloat = 214, sealH: CGFloat = 38
        let seal = CGRect(x: w - side - sealW, y: (top - sealH) / 2 + 2, width: sealW, height: sealH)
        let sealPath = CGPath(roundedRect: seal, cornerWidth: sealH / 2, cornerHeight: sealH / 2, transform: nil)
        ctx.addPath(sealPath)
        ctx.setFillColor(NSColor.white.withAlphaComponent(0.92).cgColor)
        ctx.fillPath()
        draw("HOMEBREW EDITION", font: .systemFont(ofSize: 13, weight: .heavy), color: deep, kern: 1.3,
             in: CGRect(x: seal.minX + 18, y: seal.minY + 11, width: sealW - 36, height: 20), align: .center)

        // 3. Window: dark well, dimmed fill of the picture, then the picture pixel-sharp and complete
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 3), blur: 10, color: NSColor.black.withAlphaComponent(0.55).cgColor)
        ctx.setFillColor(darker.cgColor)
        ctx.fill(window)
        ctx.restoreGState()
        ctx.saveGState()
        ctx.clip(to: window)
        if let shot {
            let sw = CGFloat(shot.width), sh = CGFloat(shot.height)
            ctx.interpolationQuality = .none
            // backdrop: the same picture, filling, dimmed
            let fill = max(window.width / sw, window.height / sh)
            drawImage(shot, ctx: ctx, in: CGRect(x: window.midX - sw * fill / 2, y: window.midY - sh * fill / 2, width: sw * fill, height: sh * fill))
            ctx.setFillColor(darker.withAlphaComponent(0.72).cgColor)
            ctx.fill(window)
            // the picture itself, whole, as large as possible (integer-ish scale keeps pixels crisp)
            let fit = min(window.width / sw, window.height / sh)
            let scale = fit >= 2 ? floor(fit) + (fit - floor(fit) > 0.85 ? 1 : 0) : fit
            let shown = min(scale, fit)
            let rect = CGRect(x: window.midX - sw * shown / 2, y: window.midY - sh * shown / 2, width: sw * shown, height: sh * shown)
            drawImage(shot, ctx: ctx, in: rect)
        } else {
            draw(game.platform.uppercased(), font: .systemFont(ofSize: 120, weight: .black), color: NSColor.white.withAlphaComponent(0.12),
                 kern: 6, in: CGRect(x: window.minX, y: window.midY - 70, width: window.width, height: 140), align: .center)
        }
        // glass sheen over the window
        if let sheen = CGGradient(colorsSpace: space, colors: [NSColor.white.withAlphaComponent(0.10).cgColor, NSColor.white.withAlphaComponent(0).cgColor] as CFArray,
                                  locations: [0, 1]) {
            ctx.drawLinearGradient(sheen, start: CGPoint(x: window.minX, y: window.minY), end: CGPoint(x: window.minX + window.width * 0.6, y: window.minY + window.height * 0.5), options: [])
        }
        ctx.restoreGState()
        // bevel: light inner edge, dark outer edge
        ctx.setStrokeColor(NSColor.black.withAlphaComponent(0.45).cgColor)
        ctx.setLineWidth(3)
        ctx.stroke(window.insetBy(dx: -1.5, dy: -1.5))
        ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.35).cgColor)
        ctx.setLineWidth(1.5)
        ctx.stroke(window.insetBy(dx: -4.5, dy: -4.5))

        // 4. Title band
        let titleTop: CGFloat = window.maxY + (square ? 16 : 22)
        let boxW: CGFloat = w - side * 2 - 8
        var size: CGFloat = square ? 40 : 50
        var titleHeight: CGFloat = 0
        let available: CGFloat = h - titleTop - (square ? 40 : 52)
        while size > 22 {
            titleHeight = measure(game.title, font: .systemFont(ofSize: size, weight: .heavy), width: boxW)
            if titleHeight <= min(available, size * 2.4) { break }
            size -= 2
        }
        draw(game.title, font: .systemFont(ofSize: size, weight: .heavy), color: .white, kern: -0.5,
             in: CGRect(x: side + 4, y: titleTop, width: boxW, height: titleHeight + 4), wraps: true)
        let byline = [game.developer, game.year ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
        draw(byline, font: .systemFont(ofSize: square ? 18 : 21, weight: .semibold), color: NSColor.white.withAlphaComponent(0.7),
             in: CGRect(x: side + 4, y: titleTop + titleHeight + 6, width: boxW, height: 28))
        // top highlight line of the frame
        ctx.setFillColor(NSColor.white.withAlphaComponent(0.28).cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: 2))

        guard let image = ctx.makeImage() else { return nil }
        let rep = NSBitmapImageRep(cgImage: image)
        return rep.representation(using: .png, properties: [:])
    }

    /// Draws an image upright in the flipped context.
    private static func drawImage(_ image: CGImage, ctx: CGContext, in rect: CGRect) {
        ctx.saveGState()
        ctx.translateBy(x: rect.minX, y: rect.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(image, in: CGRect(origin: .zero, size: rect.size))
        ctx.restoreGState()
    }

    private static func attributes(_ font: NSFont, _ color: NSColor, kern: CGFloat, align: NSTextAlignment, wraps: Bool) -> [NSAttributedString.Key: Any] {
        let style = NSMutableParagraphStyle()
        style.alignment = align
        style.lineBreakMode = wraps ? .byWordWrapping : .byTruncatingTail
        style.lineHeightMultiple = wraps ? 0.92 : 1
        return [.font: font, .foregroundColor: color, .kern: kern, .paragraphStyle: style]
    }

    private static func measure(_ text: String, font: NSFont, width: CGFloat) -> CGFloat {
        let attr = NSAttributedString(string: text, attributes: attributes(font, .white, kern: -0.5, align: .left, wraps: true))
        return ceil(attr.boundingRect(with: CGSize(width: width, height: 2000), options: [.usesLineFragmentOrigin, .usesFontLeading]).height)
    }

    private static func draw(_ text: String, font: NSFont, color: NSColor, kern: CGFloat = 0, in rect: CGRect,
                             align: NSTextAlignment = .left, wraps: Bool = false) {
        let attr = NSAttributedString(string: text, attributes: attributes(font, color, kern: kern, align: align, wraps: wraps))
        attr.draw(with: rect, options: [.usesLineFragmentOrigin, .usesFontLeading, .truncatesLastVisibleLine])
    }
}
