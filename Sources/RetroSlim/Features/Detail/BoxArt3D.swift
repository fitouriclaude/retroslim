import AppKit
import ImageIO
import SceneKit
import SwiftUI

// MARK: - Form of the real case per system

/// Real-world packaging of a system: proportions (depth), edge radius and plastic colour.
enum BoxForm: String, CaseIterable {
    case cardboard   // NES, SNES, N64, Game Boy …: printed cardboard, matte
    case clamshell   // Mega Drive / Master System / PC Engine: black plastic case, cover under film
    case jewel       // CD jewel case (PS1, Saturn, Dreamcast)
    case keepCase    // DVD/Blu-ray keep case (PS2, GameCube, Wii, Xbox …)
    case smallCase   // handheld cases (DS, 3DS, PSP)

    static func form(for systemId: String) -> BoxForm {
        switch systemId {
        case "megadrive", "mastersystem", "pcengine": return .clamshell
        case "psx", "saturn", "dreamcast": return .jewel
        case "ps2", "gc", "wii", "wiiu", "xbox", "ps3": return .keepCase
        case "nds", "n3ds", "psp", "vita": return .smallCase
        default: return .cardboard
        }
    }

    /// Depth relative to the shorter side of the front (real measurements: NES 1.25″ on 5″, jewel 10 mm on 125 mm …).
    var depthFactor: CGFloat {
        switch self {
        case .cardboard: return 0.26
        case .clamshell: return 0.15
        case .jewel: return 0.085
        case .keepCase: return 0.105
        case .smallCase: return 0.11
        }
    }

    /// Real boxes of the Game Boy family are slimmer than NES/SNES boxes (silver spine with the system wordmark).
    static func handheldDepth(for systemId: String) -> CGFloat? {
        switch systemId {
        case "gb", "gbc": return 0.2
        case "gba": return 0.17
        default: return nil
        }
    }

    /// Edge radius relative to the shorter side.
    var chamferFactor: CGFloat {
        switch self {
        case .cardboard: return 0.006
        case .jewel: return 0.012
        case .clamshell, .keepCase, .smallCase: return 0.03
        }
    }

    var isPlastic: Bool { self != .cardboard }

    /// Plastic colour of the case for a system (hex), nil = take the colour from the cover.
    static func plasticHex(for systemId: String) -> String? {
        switch systemId {
        case "wii", "nds", "n3ds": return "#EDEDED"
        case "wiiu": return "#1F6FBF"
        case "ps3": return "#2B3E63"
        case "ps2", "gc", "xbox", "psp", "megadrive", "mastersystem", "psx", "saturn", "dreamcast", "pcengine": return "#151515"
        default: return nil
        }
    }
}

// MARK: - Right stick (rotates the box)

/// Last position of the right stick, written from the GameController queue, read by the render loop.
final class BoxStick {
    private static let lock = NSLock()
    private static var value = CGPoint.zero
    static func set(_ x: Float, _ y: Float) { lock.lock(); value = CGPoint(x: CGFloat(x), y: CGFloat(y)); lock.unlock() }
    static func get() -> CGPoint { lock.lock(); defer { lock.unlock() }; return value }
}

// MARK: - Images for the box

struct BoxArtwork: Equatable {
    let id: String
    let front: CGImage
    let back: CGImage?
    let spine: CGImage?
    let form: BoxForm
    let title: String
    let systemName: String
    let plastic: NSColor?
    let hasCover: Bool
    /// Identifies the cover file (path + date) – key for cached tile renders.
    var stamp: String = ""
    /// System id (for system-specific box shapes, e.g. Game Boy family).
    var systemId: String = ""
    /// For a made-up back (no scan of the real one): in-game picture and a short text, printed like on a real box.
    var backShot: CGImage? = nil
    var blurb: String? = nil

    static func == (a: BoxArtwork, b: BoxArtwork) -> Bool { a.id == b.id }

    /// What's printed on the box – equal content means the same-looking box.
    var content: String {
        "\(stamp)|\(back != nil)|\(spine != nil)|\(backShot != nil)|\(blurb ?? "")"
    }
}

enum BoxTextures {
    /// Downscaled image for a texture (ImageIO thumbnail, sniffs the format, also .img cache files).
    static func load(_ url: URL, maxPixel: Int = 1024) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    /// Same from bytes in memory (downloaded screenshots).
    static func load(data: Data, maxPixel: Int = 1024) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    /// Average colour of a strip of the image (left edge = colour of the spine on a real box).
    static func averageColor(_ image: CGImage, leftStrip: Bool) -> NSColor {
        let w: Int = image.width, h: Int = image.height
        let rect = CGRect(x: 0, y: 0, width: leftStrip ? max(w / 16, 1) : w, height: h)
        let part: CGImage = image.cropping(to: rect) ?? image
        var pixel: [UInt8] = [0, 0, 0, 0]
        let space = CGColorSpaceCreateDeviceRGB()
        let info = CGImageAlphaInfo.premultipliedLast.rawValue
        guard let ctx = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: space, bitmapInfo: info) else {
            return NSColor.darkGray
        }
        ctx.interpolationQuality = .medium
        ctx.draw(part, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return NSColor(srgbRed: CGFloat(pixel[0]) / 255, green: CGFloat(pixel[1]) / 255, blue: CGFloat(pixel[2]) / 255, alpha: 1)
    }

    /// Edge/side colour of a box: the cover's edge colour, never washed out or white – darker and a little richer.
    static func tone(_ c: NSColor, maxBrightness: CGFloat, minSaturation: CGFloat) -> NSColor {
        let s: NSColor = c.usingColorSpace(.sRGB) ?? c
        var h: CGFloat = 0, sat: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        s.getHue(&h, saturation: &sat, brightness: &b, alpha: &a)
        if sat < 0.12 { return NSColor(white: min(b, maxBrightness) * 0.8, alpha: 1) }
        return NSColor(hue: h, saturation: max(sat, minSaturation), brightness: min(b, maxBrightness), alpha: 1)
    }

    private static func luminance(_ c: NSColor) -> CGFloat {
        let s: NSColor = c.usingColorSpace(.sRGB) ?? c
        return 0.299 * s.redComponent + 0.587 * s.greenComponent + 0.114 * s.blueComponent
    }

    private static func bitmap(width: Int, height: Int, draw: (CGContext) -> Void) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let previous = NSGraphicsContext.current
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        draw(ctx)
        NSGraphicsContext.current = previous
        return ctx.makeImage()
    }

    /// Spine with the title running top to bottom (as on US/EU boxes) when no real spine scan exists.
    static func spine(title: String, system: String, color: NSColor, aspect: CGFloat) -> CGImage? {
        let height = 1024
        let width = max(Int(CGFloat(height) * aspect), 48)
        let ink: NSColor = luminance(color) > 0.6 ? NSColor(white: 0.08, alpha: 1) : NSColor(white: 0.97, alpha: 1)
        return bitmap(width: width, height: height) { ctx in
            ctx.setFillColor(color.cgColor)
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
            // soft light from the top, like printed card
            let shade = [NSColor.white.withAlphaComponent(0.10).cgColor, NSColor.black.withAlphaComponent(0.18).cgColor] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: shade, locations: [0, 1]) {
                ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: height), end: CGPoint(x: 0, y: 0), options: [])
            }
            ctx.saveGState()
            ctx.translateBy(x: CGFloat(width) / 2, y: CGFloat(height) / 2)
            ctx.rotate(by: -.pi / 2)
            let size: CGFloat = min(CGFloat(width) * 0.42, 46)
            let titleFont: NSFont = NSFont.systemFont(ofSize: size, weight: .heavy)
            let attrs: [NSAttributedString.Key: Any] = [.font: titleFont, .foregroundColor: ink]
            let text = NSAttributedString(string: title.uppercased(), attributes: attrs)
            let maxLength = CGFloat(height) * 0.72
            let textSize = text.size()
            let scale: CGFloat = textSize.width > maxLength ? maxLength / textSize.width : 1
            ctx.scaleBy(x: scale, y: scale)
            text.draw(at: CGPoint(x: -textSize.width / 2 - CGFloat(height) * 0.06 / scale, y: -textSize.height / 2))
            ctx.restoreGState()
            // system name at the bottom of the spine
            ctx.saveGState()
            ctx.translateBy(x: CGFloat(width) / 2, y: CGFloat(height) * 0.1)
            ctx.rotate(by: -.pi / 2)
            let small: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: size * 0.42, weight: .bold),
                                                        .foregroundColor: ink.withAlphaComponent(0.7)]
            let name = NSAttributedString(string: system.uppercased(), attributes: small)
            let nameSize = name.size()
            name.draw(at: CGPoint(x: -nameSize.width / 2, y: -nameSize.height / 2))
            ctx.restoreGState()
        }
    }

    /// Silver spine of Game Boy / Color / Advance boxes: metallic gradient, system wordmark running down, small title at the top.
    static func handheldSpine(systemId: String, title: String, aspect: CGFloat) -> CGImage? {
        let height = 1024
        let width = max(Int(CGFloat(height) * aspect), 64)
        return bitmap(width: width, height: height) { ctx in
            let silver = [NSColor(white: 0.93, alpha: 1).cgColor, NSColor(white: 0.62, alpha: 1).cgColor,
                          NSColor(white: 0.86, alpha: 1).cgColor, NSColor(white: 0.55, alpha: 1).cgColor] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: silver, locations: [0, 0.38, 0.7, 1]) {
                ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: height), end: CGPoint(x: 0, y: 0), options: [])
            }
            let ink = NSColor(white: 0.24, alpha: 1)
            let font = NSFont.systemFont(ofSize: CGFloat(width) * 0.5, weight: .heavy)
            let word = NSMutableAttributedString()
            func add(_ s: String, _ color: NSColor) { word.append(NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: color, .kern: 1.5])) }
            add("GAME BOY", ink)
            switch systemId {
            case "gba": add(" ADVANCE", NSColor(srgbRed: 0.18, green: 0.2, blue: 0.5, alpha: 1))
            case "gbc":
                add(" ", ink)
                let palette: [NSColor] = [NSColor(srgbRed: 0.2, green: 0.3, blue: 0.75, alpha: 1), NSColor(srgbRed: 0.85, green: 0.15, blue: 0.2, alpha: 1),
                                          NSColor(srgbRed: 0.95, green: 0.7, blue: 0.1, alpha: 1), NSColor(srgbRed: 0.2, green: 0.6, blue: 0.3, alpha: 1),
                                          NSColor(srgbRed: 0.5, green: 0.25, blue: 0.7, alpha: 1)]
                for (i, ch) in "COLOR".enumerated() { add(String(ch), palette[i % palette.count]) }
            default: break
            }
            ctx.saveGState()
            ctx.translateBy(x: CGFloat(width) / 2, y: CGFloat(height) * 0.42)
            ctx.rotate(by: -.pi / 2)
            let size = word.size()
            let scale: CGFloat = min(1, CGFloat(height) * 0.62 / max(size.width, 1))
            ctx.scaleBy(x: scale, y: scale)
            word.draw(at: CGPoint(x: -size.width / 2, y: -size.height / 2))
            ctx.restoreGState()
            // title at the top of the spine
            ctx.saveGState()
            ctx.translateBy(x: CGFloat(width) / 2, y: CGFloat(height) * 0.85)
            ctx.rotate(by: -.pi / 2)
            let small = NSAttributedString(string: title.uppercased(), attributes: [
                .font: NSFont.systemFont(ofSize: CGFloat(width) * 0.24, weight: .bold), .foregroundColor: NSColor(white: 0.3, alpha: 1)])
            let ssize = small.size()
            let sscale: CGFloat = min(1, CGFloat(height) * 0.24 / max(ssize.width, 1))
            ctx.scaleBy(x: sscale, y: sscale)
            small.draw(at: CGPoint(x: -ssize.width / 2, y: -ssize.height / 2))
            ctx.restoreGState()
        }
    }

    /// Back without a scan: darker case colour, title and system, quietly.
    /// Colour of the box body: dark covers get a dark box, light covers a light one (always a little richer than the cover).
    static func boxTone(_ front: CGImage) -> NSColor {
        let edge: NSColor = averageColor(front, leftStrip: true)
        let whole: NSColor = averageColor(front, leftStrip: false)
        if luminance(whole) > 0.6 && luminance(edge) > 0.5 {
            let s: NSColor = edge.usingColorSpace(.sRGB) ?? edge
            var h: CGFloat = 0, sat: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            s.getHue(&h, saturation: &sat, brightness: &b, alpha: &a)
            return NSColor(hue: h, saturation: min(sat, 0.22), brightness: max(min(b, 0.93), 0.82), alpha: 1)
        }
        return tone(edge, maxBrightness: 0.5, minSaturation: 0.3)
    }

    static func isLight(_ c: NSColor) -> Bool { luminance(c) > 0.6 }

    /// 3–4 sentences, at most ~340 characters – the length of a real back-of-box text.
    static func blurb(_ text: String) -> String? {
        let clean = text.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.count > 20 else { return nil }
        var sentences: [String] = []
        clean.enumerateSubstrings(in: clean.startIndex..<clean.endIndex, options: .bySentences) { sub, _, _, stop in
            guard let sub else { return }
            let next = (sentences + [sub.trimmingCharacters(in: .whitespaces)]).joined(separator: " ")
            if sentences.count >= 4 || (next.count > 340 && sentences.count >= 2) { stop = true; return }
            sentences.append(sub.trimmingCharacters(in: .whitespaces))
        }
        var out = sentences.joined(separator: " ")
        if out.count > 380 { out = String(out.prefix(370)).trimmingCharacters(in: .whitespaces) + "…" }
        return out.isEmpty ? nil : out
    }

    /// Back of a box without a scan: box colour, the in-game picture printed top centre, a short text below –
    /// each element only if there is one.
    static func back(title: String, system: String, color: NSColor, aspect: CGFloat, shot: CGImage? = nil, blurb: String? = nil) -> CGImage? {
        let height = 1024
        let width = max(Int(CGFloat(height) * aspect), 64)
        let w = CGFloat(width), h = CGFloat(height)
        let light: Bool = isLight(color)
        let ink: NSColor = light ? NSColor(white: 0.1, alpha: 0.88) : NSColor(white: 0.96, alpha: 0.88)
        return bitmap(width: width, height: height) { ctx in
            // CG origin bottom-left
            ctx.setFillColor(color.cgColor)
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            let shade = [NSColor.white.withAlphaComponent(light ? 0.18 : 0.07).cgColor, NSColor.black.withAlphaComponent(light ? 0.06 : 0.22).cgColor] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: shade, locations: [0, 1]) {
                ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: h), end: CGPoint(x: 0, y: 0), options: [])
            }
            let margin: CGFloat = w * 0.09
            var cursor: CGFloat = h - h * 0.075   // top edge of the next element
            if let shot, blurb != nil {
                let maxW: CGFloat = w - margin * 2
                let maxH: CGFloat = h * 0.42
                let ratio: CGFloat = CGFloat(shot.width) / CGFloat(max(shot.height, 1))
                var sw: CGFloat = maxW, sh: CGFloat = maxW / ratio
                if sh > maxH { sh = maxH; sw = maxH * ratio }
                let rect = CGRect(x: (w - sw) / 2, y: cursor - sh, width: sw, height: sh)
                // printed picture: thin frame, soft drop shadow
                ctx.saveGState()
                ctx.setShadow(offset: CGSize(width: 0, height: -6), blur: 18, color: NSColor.black.withAlphaComponent(light ? 0.25 : 0.55).cgColor)
                ctx.setFillColor((light ? NSColor.white : NSColor(white: 0.08, alpha: 1)).cgColor)
                ctx.fill(rect.insetBy(dx: -7, dy: -7))
                ctx.restoreGState()
                ctx.interpolationQuality = .none
                ctx.draw(shot, in: rect)
                ctx.setStrokeColor(NSColor.black.withAlphaComponent(0.25).cgColor)
                ctx.setLineWidth(1)
                ctx.stroke(rect)
                cursor = rect.minY - h * 0.05
            }
            let previous = NSGraphicsContext.current
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
            if let blurb {
                let style = NSMutableParagraphStyle()
                style.alignment = .left
                style.lineHeightMultiple = 1.16
                let size: CGFloat = max(min(w * 0.042, 30), 17)
                let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: size, weight: .medium), .foregroundColor: ink, .paragraphStyle: style]
                let text = NSAttributedString(string: blurb, attributes: attrs)
                let box = CGRect(x: margin, y: h * 0.12, width: w - margin * 2, height: max(cursor - h * 0.12, 0))
                text.draw(with: box, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
            }
            let sysAttrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: max(w * 0.026, 12), weight: .bold),
                                                           .foregroundColor: ink.withAlphaComponent(0.5), .kern: 2.0]
            NSAttributedString(string: system.uppercased(), attributes: sysAttrs).draw(at: CGPoint(x: margin, y: h * 0.045))
            NSGraphicsContext.current = previous
        }
    }

    /// Soft elliptical shadow (black, alpha falls off to the edge).
    static let hoverShadow: CGImage? = {
        let size = 256
        return bitmap(width: size, height: size) { ctx in
            let colors = [NSColor(white: 0, alpha: 0.95).cgColor, NSColor(white: 0, alpha: 0.6).cgColor,
                          NSColor(white: 0, alpha: 0.2).cgColor, NSColor(white: 0, alpha: 0).cgColor] as CFArray
            guard let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 0.3, 0.65, 1]) else { return }
            let c = CGPoint(x: size / 2, y: size / 2)
            ctx.drawRadialGradient(g, startCenter: c, startRadius: 0, endCenter: c, endRadius: CGFloat(size) / 2, options: [])
        }
    }()

    static let contactShadow: CGImage? = {
        let size = 256
        return bitmap(width: size, height: size) { ctx in
            let colors = [NSColor(white: 0, alpha: 0.62).cgColor, NSColor(white: 0, alpha: 0.22).cgColor, NSColor(white: 0, alpha: 0).cgColor] as CFArray
            guard let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 0.45, 1]) else { return }
            let c = CGPoint(x: size / 2, y: size / 2)
            ctx.drawRadialGradient(g, startCenter: c, startRadius: 0, endCenter: c, endRadius: CGFloat(size) / 2, options: [])
        }
    }()

    /// Studio lighting as an equirectangular image: dark room, a large softbox above-front, two strip lights.
    static let studio: CGImage? = {
        let w = 512, h = 256
        return bitmap(width: w, height: h) { ctx in
            let space = CGColorSpaceCreateDeviceRGB()
            let room = [NSColor(white: 0.20, alpha: 1).cgColor, NSColor(white: 0.035, alpha: 1).cgColor] as CFArray
            if let g = CGGradient(colorsSpace: space, colors: room, locations: [0, 1]) {
                ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: h), end: CGPoint(x: 0, y: 0), options: [])
            }
            func softbox(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ strength: CGFloat) {
                let light = [NSColor(white: 1, alpha: strength).cgColor, NSColor(white: 1, alpha: 0).cgColor] as CFArray
                guard let g = CGGradient(colorsSpace: space, colors: light, locations: [0, 1]) else { return }
                let c = CGPoint(x: x * CGFloat(w), y: y * CGFloat(h))
                ctx.drawRadialGradient(g, startCenter: c, startRadius: r * 0.25, endCenter: c, endRadius: r, options: [.drawsBeforeStartLocation])
            }
            softbox(0.5, 0.80, 70, 1.0)    // key softbox, above the camera
            softbox(0.25, 0.62, 40, 0.65)  // strip left
            softbox(0.75, 0.62, 40, 0.65)  // strip right
            softbox(0.0, 0.58, 46, 0.45)   // rim from behind (wraps around)
            softbox(1.0, 0.58, 46, 0.45)
        }
    }()
}

/// Back and spine scans from the LaunchBox Games Database (only if its index is already on this Mac), cached once.
enum BoxExtras {
    static func url(game: Game, platform: String?, type: String, suffix: String) async -> URL? {
        // eXo collections: the real scan straight from the collection
        if let local = ExoMedia.image(for: game, types: [type]) { return local }
        let safe: String = String(game.id.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? Character($0) : "_" }.suffix(120))
        let folder = AppPaths.caches.appendingPathComponent("box3d", isDirectory: true).appendingPathComponent(game.systemId, isDirectory: true)
        let file = folder.appendingPathComponent("\(safe)-\(suffix).img")
        let miss = file.appendingPathExtension("miss")
        let fm = FileManager.default
        if fm.fileExists(atPath: file.path) { return file }
        if fm.fileExists(atPath: miss.path) { return nil }
        guard let platform, let remote = await LaunchBoxIndex.shared.extraImage(game: game, platform: platform, type: type) else {
            return nil   // index not there yet: try again another time
        }
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        do {
            let (data, response) = try await URLSession.shared.data(from: remote)
            if (response as? HTTPURLResponse)?.statusCode == 200, data.count > 1000 {
                try data.write(to: file, options: .atomic)
                return file
            }
            fm.createFile(atPath: miss.path, contents: Data())
        } catch {}
        return nil
    }
}

// MARK: - SwiftUI view

/// Animated 3D box of a game (game page). Loads cover, back and spine, falls back to the placeholder.
struct BoxArt3DView: View {
    @Environment(ConfigStore.self) private var store
    @Environment(LibraryStore.self) private var library
    @Environment(EnrichmentService.self) private var enrichment
    /// Bonus Round on top: the box holds still underneath
    @Environment(\.pageCovered) private var covered
    let game: Game
    /// Height of the stage; the width follows the box (landscape SNES/N64 boxes get more room).
    var height: CGFloat = 280
    @State private var art: BoxArtwork?

    var body: some View {
        BoxSceneView(art: art, suspended: covered)
            .frame(width: height * widthFactor, height: height)
            .animation(.easeOut(duration: 0.25), value: widthFactor)
            .task(id: taskKey) { await load() }
            .help("Drag to turn the box")
    }

    private var widthFactor: CGFloat {
        guard let art else { return 0.9 }
        let aspect = CGFloat(art.front.width) / CGFloat(max(art.front.height, 1))
        return min(max(aspect * 0.98 + 0.12, 0.86), 1.62)
    }

    private var taskKey: String {
        let base = "\(game.id)#\(library.coverReloadToken)"
        return (art?.hasCover ?? false) ? base : base + "#\(enrichment.revision)"
    }

    private func load() async {
        guard let system = store.system(game.systemId) else { return }
        let key = taskKey
        if art?.id == key { return }
        guard let loaded = await BoxArtLoader.load(game: game, system: system, covers: store.config.covers, key: key, extras: true),
              !Task.isCancelled else { return }
        // Background enrichment bumps the key now and then – only swap the box when something on it actually changed
        // (a new box spins in, which looked like a twitch right after opening the page)
        if let current = art, current.content == loaded.content { return }
        art = loaded
    }
}

/// Builds the images of a box: cover (or placeholder), optionally LaunchBox back/spine.
enum BoxArtLoader {
    @MainActor
    static func load(game: Game, system: SystemConfig, covers: CoverConfig, key: String, extras: Bool, maxPixel: Int = 1024) async -> BoxArtwork? {
        let form = BoxForm.form(for: game.systemId)
        let platform: String? = system.launchBoxPlatform
        let coverURL: URL? = await CoverService.shared.coverURL(for: game, system: system, covers: covers)
        let g = game
        var backURL: URL?
        var spineURL: URL?
        if extras {
            async let back: URL? = BoxExtras.url(game: g, platform: platform, type: "Box - Back", suffix: "back")
            async let spine: URL? = BoxExtras.url(game: g, platform: platform, type: "Box - Spine", suffix: "spine")
            backURL = await back
            spineURL = await spine
        }
        let urls: (URL?, URL?, URL?) = (coverURL, backURL, spineURL)
        let images: (CGImage?, CGImage?, CGImage?) = await Task.detached(priority: .userInitiated) {
            (urls.0.flatMap { BoxTextures.load($0, maxPixel: maxPixel) },
             urls.1.flatMap { BoxTextures.load($0, maxPixel: maxPixel) },
             urls.2.flatMap { BoxTextures.load($0, maxPixel: 1024) })
        }.value
        guard !Task.isCancelled else { return nil }
        let front: CGImage
        if let cover = images.0 { front = cover } else if let placeholder = placeholderImage(game: game, system: system) { front = placeholder } else { return nil }
        let plastic: NSColor? = BoxForm.plasticHex(for: game.systemId).map { NSColor(Color(hex: $0, fallback: .black)) }
        var stamp = "placeholder"
        if let coverURL {
            let date = (try? coverURL.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let name = String(coverURL.lastPathComponent.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? Character($0) : "_" }.suffix(60))
            let source: String = coverURL.path.contains("manual-covers") ? "m" : "a"
            stamp = "\(source)\(name)-\(Int(date.timeIntervalSince1970))"
        }
        var art = BoxArtwork(id: key, front: front, back: images.1, spine: images.2, form: form,
                             title: game.title, systemName: system.name, plastic: plastic, hasCover: images.0 != nil, stamp: stamp,
                             systemId: game.systemId)
        if extras && images.1 == nil {
            // No scanned back: print the in-game picture and a short description on it
            let text: String? = MetadataService.stored(for: game)?.summary ?? HomebrewArtIndex.entry(for: game)?.description ?? FreeArtIndex.entry(for: game)?.blurb
            art.blurb = text.map { TranslationCache.get($0) ?? $0 }.flatMap(BoxTextures.blurb)
            // Rule: without text no picture either (the back is then only colour + system name)
            if art.blurb == nil {
                // nothing to print
            } else if let snap = await CoverService.shared.artURL(for: game, system: system, kind: .snap) {
                art.backShot = await Task.detached(priority: .userInitiated) { BoxTextures.load(snap, maxPixel: 900) }.value
            } else if let entry = HomebrewArtIndex.entry(for: game) {
                // Homebrew: the second-best game screen (the best one is already on the front)
                let shots = await HomebrewCoverMaker.shots(for: entry)
                art.backShot = shots.count > 1 ? shots[1] : shots.first
            } else if let shot = FreeArtIndex.entry(for: game)?.shot, let reply = try? await CoverService.get(shot), reply.1 == 200 {
                art.backShot = BoxTextures.load(data: reply.0, maxPixel: 900)
            }
            guard !Task.isCancelled else { return nil }
        }
        return art
    }

    @MainActor
    static func placeholderImage(game: Game, system: SystemConfig) -> CGImage? {
        let view = CoverPlaceholder(title: game.title, system: system).frame(width: 300, height: 400)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        return renderer.cgImage
    }
}

// MARK: - Reusable model and stage

enum BoxModel {
    /// Box node centred at the origin (height `height`), plus its size.
    static func make(_ art: BoxArtwork, height: CGFloat = 1) -> (node: SCNNode, size: SCNVector3) {
        // Game Boy family: square boxes, like the real ones
        let square: Bool = BoxForm.handheldDepth(for: art.systemId) != nil
        let aspect: CGFloat = square ? 1 : min(max(CGFloat(art.front.width) / CGFloat(max(art.front.height, 1)), 0.55), 1.6)
        let width: CGFloat = aspect * height
        let short: CGFloat = min(width, height)
        let depth: CGFloat = (BoxForm.handheldDepth(for: art.systemId) ?? art.form.depthFactor) * short
        let chamfer: CGFloat = min(art.form.chamferFactor * short, depth * 0.45)
        let box = SCNBox(width: width, height: height, length: depth, chamferRadius: chamfer)
        box.chamferSegmentCount = 10
        box.materials = materials(for: art, width: width, height: height, depth: depth)
        let node = SCNNode(geometry: box)
        node.castsShadow = true
        return (node, SCNVector3(width, height, depth))
    }

    static func material(_ contents: Any, roughness: CGFloat, clearCoat: CGFloat = 0) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = contents
        m.diffuse.mipFilter = .linear
        m.diffuse.maxAnisotropy = 8
        m.roughness.contents = NSNumber(value: Double(roughness))
        m.metalness.contents = NSNumber(value: 0.0)
        // Lift the printed artwork (like brightening the photo): emission of the same image, no extra glare
        if contents is NSColor || CFGetTypeID(contents as CFTypeRef) == CGImage.typeID {
            m.emission.contents = contents
            m.emission.intensity = 0.4
        }
        if clearCoat > 0 {
            m.clearCoat.contents = NSNumber(value: Double(clearCoat))
            m.clearCoatRoughness.contents = NSNumber(value: 0.17)
        }
        return m
    }

    /// SCNBox order: front, right, back, left, top, bottom.
    static func materials(for art: BoxArtwork, width: CGFloat, height: CGFloat, depth: CGFloat) -> [SCNMaterial] {
        let edge: NSColor = art.plastic ?? BoxTextures.boxTone(art.front)
        let spineImage: Any
        let handheld: CGImage? = BoxForm.handheldDepth(for: art.systemId) != nil
            ? BoxTextures.handheldSpine(systemId: art.systemId, title: art.title, aspect: depth / height) : nil
        if let image = art.spine ?? handheld ?? BoxTextures.spine(title: art.title, system: art.systemName, color: edge, aspect: depth / height) {
            spineImage = image
        } else {
            spineImage = edge
        }
        let backImage: Any
        let backColor: NSColor = art.plastic.map { $0.blended(withFraction: 0.15, of: .white) ?? $0 } ?? edge
        if let image = art.back ?? BoxTextures.back(title: art.title, system: art.systemName, color: backColor, aspect: width / height,
                                                    shot: art.backShot, blurb: art.blurb) {
            backImage = image
        } else {
            backImage = edge
        }
        let front: SCNMaterial
        let sides: SCNMaterial
        switch art.form {
        case .cardboard:
            front = material(art.front, roughness: 0.6, clearCoat: 0.18)
            sides = material(edge, roughness: 0.7, clearCoat: 0.1)
        case .jewel:
            front = material(art.front, roughness: 0.35, clearCoat: 1)
            sides = material(edge, roughness: 0.3, clearCoat: 0.55)
        case .clamshell, .keepCase, .smallCase:
            front = material(art.front, roughness: 0.42, clearCoat: 1)
            sides = material(edge, roughness: 0.4, clearCoat: 0.4)
        }
        let plastic: Bool = art.form.isPlastic
        let spine = material(spineImage, roughness: plastic ? 0.32 : 0.65, clearCoat: plastic ? 0.8 : 0.12)
        let back = material(backImage, roughness: plastic ? 0.42 : 0.62, clearCoat: plastic ? 1 : 0.15)
        return [front, sides, back, spine, sides, sides]
    }
}

/// Studio stage shared by game page, tiles and home: environment light, key light with soft shadow, rim, floor.
enum BoxStage {
    /// Category for floor/shadow helpers (not mirrored, not seen by mirror tricks).
    static let helperCategory = 2

    static func prepare(_ scene: SCNScene, intensity: CGFloat = 1.5) {
        scene.background.contents = NSColor.clear
        scene.lightingEnvironment.contents = BoxTextures.studio
        scene.lightingEnvironment.intensity = intensity
    }

    static func keyLight(scale: CGFloat = 2.2, angles: SCNVector3 = SCNVector3(-1.0, -0.42, 0), intensity: CGFloat = 1150) -> SCNNode {
        let key = SCNLight()
        key.type = .directional
        key.intensity = intensity
        key.categoryBitMask = 1 | helperCategory   // not on glass/screens (category 4): no hot spot
        key.castsShadow = true
        key.shadowMode = .deferred
        key.shadowColor = NSColor(white: 0, alpha: 0.5)
        key.shadowSampleCount = 16
        key.shadowRadius = 9
        key.shadowMapSize = CGSize(width: 2048, height: 2048)
        key.orthographicScale = scale
        key.automaticallyAdjustsShadowProjection = true
        let node = SCNNode()
        node.light = key
        node.eulerAngles = angles
        return node
    }

    static func rimLight() -> SCNNode {
        let rim = SCNLight()
        rim.type = .directional
        rim.intensity = 300
        rim.categoryBitMask = 1 | helperCategory
        let node = SCNNode()
        node.light = rim
        node.eulerAngles = SCNVector3(-0.25, 2.6, 0)
        return node
    }

    static func shadowFloor(size: CGFloat = 8) -> SCNNode {
        let plane = SCNPlane(width: size, height: size)
        let shadowOnly = SCNMaterial()
        shadowOnly.lightingModel = .shadowOnly
        shadowOnly.writesToDepthBuffer = false
        plane.materials = [shadowOnly]
        let node = SCNNode(geometry: plane)
        node.eulerAngles = SCNVector3(-CGFloat.pi / 2, 0, 0)
        node.castsShadow = false
        node.categoryBitMask = helperCategory
        return node
    }

    static func contactShadow(strength: CGFloat = 1) -> SCNNode {
        let blob = SCNPlane(width: 1, height: 1)
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = BoxTextures.contactShadow
        m.writesToDepthBuffer = false
        m.blendMode = .alpha
        m.transparency = strength
        blob.materials = [m]
        let node = SCNNode(geometry: blob)
        node.eulerAngles = SCNVector3(-CGFloat.pi / 2, 0, 0)
        node.castsShadow = false
        node.renderingOrder = -1
        node.categoryBitMask = helperCategory
        return node
    }

}

// MARK: - Fit

/// Camera fit for a box in any orientation: smallest distance at which every corner stays inside the view.
/// Exact (corners projected through the real camera), so long boxes are never cut while they turn.
enum BoxFit {
    struct Pose {
        var pitch: Double = 0
        var yaw: Double = 0
        var roll: Double = 0
        var bob: Double = 0
    }

    struct Lens {
        var fov: Double = 20          // vertical, degrees
        var aspect: Double = 1        // view width / height
        var lift: Double = 0          // camera height above the aim point
        var aimY: Double = 0          // point the camera looks at (y)
        var margin: Double = 1.03
    }

    static func corners(_ box: SCNVector3) -> [SIMD3<Double>] {
        let w = Double(box.x) / 2, h = Double(box.y) / 2, d = Double(box.z) / 2
        var list: [SIMD3<Double>] = []
        for x in [-w, w] { for y in [-h, h] { for z in [-d, d] { list.append(SIMD3(x, y, z)) } } }
        return list
    }

    /// SceneKit euler order: roll (z), then yaw (y), then pitch (x).
    static func pose(_ p: SIMD3<Double>, _ o: Pose) -> SIMD3<Double> {
        var v = p
        let cr = cos(o.roll), sr = sin(o.roll)
        v = SIMD3(v.x * cr - v.y * sr, v.x * sr + v.y * cr, v.z)
        let cy = cos(o.yaw), sy = sin(o.yaw)
        v = SIMD3(v.x * cy + v.z * sy, v.y, -v.x * sy + v.z * cy)
        let cp = cos(o.pitch), sp = sin(o.pitch)
        v = SIMD3(v.x, v.y * cp - v.z * sp + o.bob, v.y * sp + v.z * cp)
        return v
    }

    static func points(_ box: SCNVector3, poses: [Pose]) -> [SIMD3<Double>] {
        let base = corners(box)
        var all: [SIMD3<Double>] = []
        all.reserveCapacity(base.count * poses.count)
        for o in poses { for c in base { all.append(pose(c, o)) } }
        return all
    }

    private static func fits(_ points: [SIMD3<Double>], distance: Double, lens: Lens, tanV: Double, tanH: Double) -> Bool {
        let theta: Double = atan(lens.lift / distance)
        let ct = cos(theta), st = sin(theta)
        let camY: Double = lens.aimY + lens.lift
        for p in points {
            let vy: Double = p.y - camY
            let vz: Double = p.z - distance
            let y: Double = vy * ct - vz * st
            let depth: Double = -(vy * st + vz * ct)
            if depth < 0.05 { return false }
            if abs(p.x) > tanH * depth || abs(y) > tanV * depth { return false }
        }
        return true
    }

    static func distance(_ points: [SIMD3<Double>], lens: Lens) -> Double {
        let half: Double = lens.fov * .pi / 360
        let tanV: Double = tan(half) / lens.margin
        let tanH: Double = tan(half) * lens.aspect / lens.margin
        var lo: Double = 0.2, hi: Double = 80
        if !fits(points, distance: hi, lens: lens, tanV: tanV, tanH: tanH) { return hi }
        for _ in 0..<32 {
            let mid = (lo + hi) / 2
            if fits(points, distance: mid, lens: lens, tanV: tanV, tanH: tanH) { hi = mid } else { lo = mid }
        }
        return hi
    }
}

// MARK: - SceneKit

/// How a box stage behaves: game page (on a floor, drag to turn) or home header (floating, bigger, spins).
struct BoxStageStyle: Equatable {
    /// Box height at rest as a share of the view height (nil: as large as the idle motion allows).
    var restHeight: Double? = nil
    /// Box width at rest as a share of the view width (landscape boxes).
    var restWidth: Double = 0.94
    var liftRatio: Double = 0.16
    var idleYaw: Double = 0.36
    var idleSpeed: Double = 0.42
    var idlePitch: Double = 0.035
    var idleRoll: Double = 0
    var bob: Double = 0.012
    var floor: Bool = true
    /// Turn once completely when the first box appears.
    var entrySpin: Bool = false
    /// Soft shadow under the floating box (no floor).
    var dropShadow: Bool = false
    /// Where the Play button is, seen from the box (turn of its “face”): yaw + = right, pitch + = down.
    var lookYaw: Double = 0.06
    var lookPitch: Double = 0.42
    /// Seconds of calm before the first look at Play (header: earlier, the next game comes after 10 s).
    var firstGlance: Double = 8

    static let page = BoxStageStyle()
    static let hero = BoxStageStyle(restHeight: 0.74, restWidth: 0.8, liftRatio: 0.03, idleYaw: 0.42, idleSpeed: 0.36,
                                    idlePitch: 0.045, idleRoll: 0.02, bob: 0.014, floor: false, entrySpin: true, dropShadow: true,
                                    lookYaw: -0.62, lookPitch: 0.2, firstGlance: 3.5)
}

struct BoxSceneView: NSViewRepresentable {
    let art: BoxArtwork?
    var style: BoxStageStyle = .page
    /// Raise to make the box spin once quickly.
    var spinToken: Int = 0
    /// Raise shortly before the header switches games: the box spins up and the next box carries the momentum on.
    var farewellToken: Int = 0
    /// Covered by another page: stop rendering (the box keeps its pose)
    var suspended: Bool = false
    var onTap: (() -> Void)? = nil
    /// Called once per new box when its entry turn has settled (header: the Top 100 glow), with the artwork id.
    var onEntered: ((String) -> Void)? = nil

    func makeCoordinator() -> BoxSceneCoordinator { BoxSceneCoordinator(style: style) }

    func makeNSView(context: Context) -> BoxSCNView {
        let view = BoxSCNView(frame: .zero, options: nil)
        context.coordinator.attach(view)
        context.coordinator.spinToken = spinToken
        context.coordinator.farewellToken = farewellToken
        return view
    }

    func updateNSView(_ view: BoxSCNView, context: Context) {
        let coordinator = context.coordinator
        coordinator.onTap = onTap
        coordinator.onEntered = onEntered
        if coordinator.suspended != suspended {
            coordinator.suspended = suspended
            coordinator.updateVisibility()
        }
        if let art { coordinator.apply(art) }
        if farewellToken != coordinator.farewellToken {
            coordinator.farewellToken = farewellToken
            coordinator.farewell()
        }
        if spinToken != coordinator.spinToken {
            coordinator.spinToken = spinToken
            coordinator.spin(duration: 0.9)
        }
    }

    static func dismantleNSView(_ view: BoxSCNView, coordinator: BoxSceneCoordinator) {
        coordinator.detach()
    }
}

/// SCNView that turns mouse drags into box rotation (no camera control); a click without dragging is a tap.
final class BoxSCNView: SCNView {
    weak var coordinator: BoxSceneCoordinator?
    private var travel: CGFloat = 0

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { travel = 0; coordinator?.beginDrag() }
    override func mouseDragged(with event: NSEvent) {
        travel += abs(event.deltaX) + abs(event.deltaY)
        coordinator?.drag(dx: event.deltaX, dy: event.deltaY)
    }
    override func mouseUp(with event: NSEvent) {
        coordinator?.endDrag()
        if travel < 4 { coordinator?.onTap?() }
    }
    override func scrollWheel(with event: NSEvent) { nextResponder?.scrollWheel(with: event) }
    override func resetCursorRects() {
        if coordinator?.onTap != nil { addCursorRect(bounds, cursor: .pointingHand) }
    }
    override func layout() {
        super.layout()
        coordinator?.fitCamera()
    }
    /// Re-check rendering at the start and end of a window resize.
    override func viewWillStartLiveResize() {
        super.viewWillStartLiveResize()
        coordinator?.updateVisibility()
    }
    override func viewDidEndLiveResize() {
        super.viewDidEndLiveResize()
        coordinator?.updateVisibility()
    }
}

final class BoxSceneCoordinator: NSObject, SCNSceneRendererDelegate {
    let style: BoxStageStyle
    var onTap: (() -> Void)?
    var onEntered: ((String) -> Void)?
    /// A new box arrived and its entry turn is still running (main thread sets, render thread clears).
    private var entryPending = false
    var spinToken = 0
    /// Set by the view: another page lies on top – no rendering.
    var suspended = false
    var farewellToken = 0
    /// Spin kinds beyond the normal/playful turn: goodbye (speeds up, keeps turning) and arrival (takes the speed on, settles).
    private enum Loop { case none, farewell, arrival }
    private var loop: Loop = .none
    private var loopRequest: Loop?
    private var loopStart: TimeInterval = 0
    /// Angle (mod 2π) the goodbye spin had reached when the next box arrived.
    private var loopOffset: Double = 0
    private var loopAngle: Double = 0
    /// Turn direction of the loop: the way the box is already swaying, so it never jerks backwards first.
    private var loopSign: Double = 1
    private var carryMomentum = false
    /// Goodbye spin: time to full speed (one turn), then turns at that speed until the next box is there.
    static let loopRamp: Double = 1.2
    static var loopSpeed: Double { 3 * 2 * .pi / loopRamp }
    private weak var view: BoxSCNView?
    private let scene = SCNScene()
    private let pivot = SCNNode()
    private let cameraNode = SCNNode()
    private let floor = BoxStage.shadowFloor()
    private let contact = BoxStage.contactShadow()
    /// Floating box (header): soft shadow facing the camera below the box; follows its turn and lift.
    private let hoverShadow: SCNNode = {
        let node = BoxStage.contactShadow(strength: 1)
        node.eulerAngles = SCNVector3(0, 0, 0)
        // deeper core than the floor blob: the header backdrop is dark, a pale shadow would vanish
        node.geometry?.firstMaterial?.diffuse.contents = BoxTextures.hoverShadow
        return node
    }()
    private var boxNode: SCNNode?
    private var currentID = ""
    private var boxCount = 0
    private var boxSize = SCNVector3(0.75, 1, 0.2)
    private var visibilityTimer: Timer?
    private var observers: [NSObjectProtocol] = []

    // Window inactive → the box glides back to its start pose (a soft critical spring that takes its current motion along),
    // then rendering pauses. Main thread writes restRequested, the render thread owns the rest.
    private var restRequested = false
    private var resting = false
    private var restSettled = false
    private var restOffset = BoxFit.Pose(), restVelocity = BoxFit.Pose()
    private var restSquash: Double = 1, restSquashVelocity: Double = 0
    private var lastPose = BoxFit.Pose(), poseVelocity = BoxFit.Pose()
    private var lastSquash: Double = 1
    private var cameraGap: Double = 0
    // Frame-time log (only with RETROSLIM_FRAMELOG set): frames over 25 ms per 5 s
    private static let frameLog: Bool = ProcessInfo.processInfo.environment["RETROSLIM_FRAMELOG"] != nil
    private var logFrames = 0, logSlow = 0, logWorst: Double = 0, logStart: TimeInterval = 0

    // Camera (main thread writes, render thread reads; plain doubles)
    private var aspect: Double = 1
    private var restDistance: Double = 4
    private var shownDistance: Double = 0
    /// Box corners – written on the main thread (new box), read every frame on SceneKit's render thread.
    private var corners: [SIMD3<Double>] {
        get { cornersLock.lock(); defer { cornersLock.unlock() }; return cornersStore }
        set { cornersLock.lock(); cornersStore = newValue; cornersLock.unlock() }
    }
    private var cornersStore: [SIMD3<Double>] = BoxFit.corners(SCNVector3(0.75, 1, 0.2))
    private let cornersLock = NSLock()

    // Motion state
    private var yaw: Double = 0, yawVelocity: Double = 0
    private var pitch: Double = 0, pitchVelocity: Double = 0
    private var dragging = false
    private var idleBlend: Double = 1
    private var idleTime: Double = 0
    private var lastTime: TimeInterval = 0
    private var spinRequest: Double = 0
    private var spinStart: TimeInterval = 0
    private var spinDuration: Double = 0
    private var spinPlayful = false
    /// Now and then, after floating for a while, the box turns again.
    private var calmSince: TimeInterval = 0
    private var nextSpinAfter: Double = Double.random(in: 11...17)
    private var activePlayful = false
    private let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    // Gags: turned too hard → the box gets angry (red, shakes itself free); turned many times → dizzy
    private var rage: Double = 0
    private var dragTurns: Double = 0
    /// Net turn of the current drag (signed): three full turns one way → dizzy.
    private var dragNet: Double = 0
    /// Release time of the last drag: turns of several quick drags in a row add up (one drag rarely makes three turns).
    private var lastRelease: TimeInterval = 0
    private var wiggles: Double = 0
    private var lastDirection: Double = 0
    private var mood: Mood = .fine
    private var moodRequest: Mood?
    private var moodStart: TimeInterval = 0
    /// The first little act of each box has happened (a different one each time, not always the look at Play).
    private var glanceDone = false
    private static let firstActs: [Mood] = [.glance, .peek, .shimmer, .tilt, .nod, .stretch, .breathe, .leap]
    private var lastFirst: Mood?
    private enum Mood: CaseIterable {
        case fine, angry, dizzy, jump, hop, stomp, dance, waddle
        // “human” moments: looks at Play and back at you (double take), nods, shakes its head, stretches, gets shy, tilts its head
        case glance, nod, nope, stretch, shy, tilt
        // idle mix: floats up and down, shows its spine, tilts into the light, one small hop
        case breathe, peek, shimmer, leap
        /// Length of each little act in seconds.
        var duration: Double {
            switch self {
            case .fine: return 0
            case .angry: return 1.6
            case .dizzy: return 4.3
            case .jump: return 1.3
            case .hop: return 1.35
            case .stomp: return 1.6
            case .dance: return 3.0
            case .waddle: return 2.6
            case .glance: return 3.5
            case .nod: return 1.5
            case .nope: return 1.4
            case .stretch: return 2.4
            case .shy: return 2.8
            case .tilt: return 2.0
            case .breathe: return 3.2
            case .peek: return 2.8
            case .shimmer: return 1.8
            case .leap: return 1.3
            }
        }
    }

    /// The idle mix: what the box does on its own between long rests. `nil` is the rare full turn.
    /// Never the same twice in a row; with “Reduce motion” only breathing.
    private static let idleMix: [(act: Mood?, weight: Double)] = [
        (.glance, 12), (.breathe, 18), (.peek, 15), (.shimmer, 12), (.leap, 10), (.tilt, 10), (.stretch, 8), (.nod, 7), (nil, 5)
    ]
    private var lastIdle: Mood?? = .none

    private func nextIdle() -> Mood? {
        if reduceMotion { return .breathe }
        let pool = Self.idleMix.filter { lastIdle == .none || $0.act != lastIdle! }
        var r = Double.random(in: 0..<pool.reduce(0) { $0 + $1.weight })
        for item in pool {
            r -= item.weight
            if r < 0 { lastIdle = .some(item.act); return item.act }
        }
        lastIdle = .some(pool[0].act)
        return pool[0].act
    }

    /// One frame of a little act.
    private struct Act {
        var pitch: Double = 0, yaw: Double = 0, roll: Double = 0
        /// Lift in box heights (negative: sinks, e.g. lying on its back).
        var lift: Double = 0
        /// Height squash/stretch (1 = none); width compensates.
        var squash: Double = 1
        var flush: Double = 0
    }

    init(style: BoxStageStyle) {
        self.style = style
        super.init()
    }

    func attach(_ view: BoxSCNView) {
        self.view = view
        view.coordinator = self
        view.scene = scene
        view.delegate = self
        view.backgroundColor = .clear
        view.wantsLayer = true
        view.layer?.isOpaque = false
        view.allowsCameraControl = false
        // 4× MSAA and 60 fps look the same on a slowly floating box but cost about half (was 8× / 120 fps)
        view.antialiasingMode = .multisampling4X
        // Tried 6.12.: 30 fps while only floating – frames came in 42 ms gaps (visible stutter) and switching the
        // rate cost more CPU than it saved. Stays at 60.
        view.preferredFramesPerSecond = 60
        view.rendersContinuously = true
        view.isPlaying = true
        buildStage()
        visibilityTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.updateVisibility() }
        // react at once (not only on the 0.5 s timer) when the app or window loses or gains focus
        let names: [Notification.Name] = [NSApplication.didResignActiveNotification, NSApplication.didBecomeActiveNotification,
                                          NSWindow.didResignKeyNotification, NSWindow.didBecomeKeyNotification]
        for name in names {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.updateVisibility()
            })
        }
    }

    func detach() {
        visibilityTimer?.invalidate()
        visibilityTimer = nil
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers = []
        view?.isPlaying = false
        view?.delegate = nil
    }

    /// Only render while someone can see it: window visible, view on screen. When the window turns inactive
    /// the box first glides back to its start pose, then rendering pauses.
    func updateVisibility() {
        guard let view else { return }
        let window = view.window
        let onScreen: Bool = window?.occlusionState.contains(.visible) ?? false
        // Keeps rendering while the window is resized: a paused Metal layer shows a stale, stretched frame
        // for a moment when its size changes – the flash above and below the box
        let canSee: Bool = onScreen && !suspended && !view.visibleRect.isEmpty && !view.isHiddenOrHasHiddenAncestor
        let focused: Bool = NSApp.isActive && ((window?.isKeyWindow ?? false) || (window?.isMainWindow ?? false))
        if restRequested == focused {
            restRequested = !focused
            restSettled = false
        }
        let visible: Bool = canSee && (focused || !restSettled)
        if view.isPlaying != visible {
            view.isPlaying = visible
            view.rendersContinuously = visible
            lastTime = 0
        }
    }

    // MARK: Stage

    private func buildStage() {
        BoxStage.prepare(scene)
        let camera = SCNCamera()
        camera.fieldOfView = 20
        camera.projectionDirection = .vertical
        camera.zNear = 0.05
        camera.zFar = 80
        cameraNode.camera = camera
        scene.rootNode.addChildNode(cameraNode)
        let key = BoxStage.keyLight()
        key.light?.shadowColor = NSColor(white: 0, alpha: 0.5 * 0.85)   // 15 % lighter
        scene.rootNode.addChildNode(key)
        scene.rootNode.addChildNode(BoxStage.rimLight())
        if style.floor {
            scene.rootNode.addChildNode(floor)
            scene.rootNode.addChildNode(contact)
        }
        if style.dropShadow { scene.rootNode.addChildNode(hoverShadow) }
        scene.rootNode.addChildNode(pivot)
    }

    // MARK: Box

    func apply(_ art: BoxArtwork) {
        guard art.id != currentID else { return }
        currentID = art.id
        glanceDone = false
        entryPending = true
        if reduceMotion {
            // no entry turn: say it has arrived once the box has faded in
            let id = art.id
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                guard let self, self.entryPending, self.currentID == id else { return }
                self.entryPending = false
                self.onEntered?(id)
            }
        }
        boxCount += 1
        let made = BoxModel.make(art)
        let node = made.node
        node.opacity = 0
        boxNode?.removeFromParentNode()
        pivot.addChildNode(node)
        boxNode = node
        boxSize = made.size
        corners = BoxFit.corners(made.size)
        let width: CGFloat = made.size.x, height: CGFloat = made.size.y, depth: CGFloat = made.size.z
        floor.position = SCNVector3(0, -height / 2 - 0.004, 0)
        contact.position = SCNVector3(0, -height / 2 - 0.002, 0)
        contact.scale = SCNVector3(width * 1.35, max(depth * 3.2, 0.55), 1)

        yawVelocity = 0
        pitch = 0
        pitchVelocity = 0
        // keep the idle sway running through a header loop – resetting it would jolt the turn
        if !carryMomentum { idleTime = 0 }
        // Every new box (header change, game page): one playful full turn
        yaw = 0
        if carryMomentum {
            // the next box takes over the swing of the previous one
            carryMomentum = false
            loopRequest = .arrival
        } else {
            spin(duration: 3.2, playful: true)
        }
        node.runAction(SCNAction.fadeIn(duration: 0.35))
        fitCamera()
    }

    /// The entry turn of a new box has settled: report it once (on the main thread).
    private func entered() {
        guard entryPending else { return }
        entryPending = false
        let id = currentID
        DispatchQueue.main.async { [weak self] in self?.onEntered?(id) }
    }

    /// One full turn. `playful`: winds up a little, overshoots and settles, tilting along the way.
    /// Goodbye before the header switches: speed up and keep turning; the next box carries the momentum on.
    func farewell() {
        guard !reduceMotion, !dragging else { return }
        carryMomentum = true
        loopRequest = .farewell
    }

    func spin(duration: Double, playful: Bool = false) {
        guard !reduceMotion else { return }
        spinPlayful = playful
        spinRequest = duration
    }

    /// Rest distance: the box at its size for this view; while it turns, the camera backs off just enough (see per frame).
    func fitCamera() {
        guard let view else { return }
        let size = view.bounds.size
        guard size.width > 10, size.height > 10 else { return }
        aspect = Double(size.width / size.height)
        let h = Double(boxSize.y), w = Double(boxSize.x), d = Double(boxSize.z)
        var idle: [BoxFit.Pose] = []
        for i in 0...8 {
            let a: Double = -style.idleYaw + style.idleYaw * Double(i) / 4
            for p in [-style.idlePitch, style.idlePitch] {
                idle.append(BoxFit.Pose(pitch: p, yaw: a, roll: style.idleRoll, bob: style.bob * h))
                idle.append(BoxFit.Pose(pitch: p, yaw: a, roll: -style.idleRoll, bob: -style.bob * h))
            }
        }
        var rest: Double = BoxFit.distance(BoxFit.points(boxSize, poses: idle), lens: lens(margin: 1.02))
        if let share = style.restHeight {
            let tanV: Double = tan(20 * .pi / 360)
            let byHeight: Double = h / (2 * tanV * share) + d / 2
            let byWidth: Double = w / (2 * tanV * aspect * style.restWidth) + d / 2
            rest = max(rest, byHeight, byWidth)
        }
        restDistance = rest
        if shownDistance < rest { shownDistance = rest }
        place(distance: shownDistance)
    }

    private func lens(margin: Double = 1.02) -> BoxFit.Lens {
        BoxFit.Lens(fov: 20, aspect: aspect, lift: style.liftRatio * Double(boxSize.y), aimY: 0, margin: margin)
    }

    private func place(distance: Double) {
        let lift: Double = style.liftRatio * Double(boxSize.y)
        cameraNode.position = SCNVector3(0, CGFloat(lift), CGFloat(distance))
        cameraNode.eulerAngles = SCNVector3(CGFloat(-atan(lift / distance)), 0, 0)
    }

    // MARK: Input

    func beginDrag() {
        // a new drag soon after the last one keeps counting the turns (same direction); otherwise start afresh
        if CACurrentMediaTime() - lastRelease > 2.5 { dragNet = 0 }
        beginDragState()
    }

    private func beginDragState() {
        dragging = true; yawVelocity = 0; pitchVelocity = 0; dragTurns = 0; wiggles = 0; lastDirection = 0; moodRequest = .fine
        dragSpeed = 0; pitchSpeed = 0; lastDragTime = CACurrentMediaTime()
    }

    // Speed of the hand while dragging (smoothed) – handed over on release, so the box turns on and eases out
    private var dragSpeed: Double = 0
    private var pitchSpeed: Double = 0
    private var lastDragTime: TimeInterval = 0

    func drag(dx: CGFloat, dy: CGFloat) {
        let delta: Double = abs(Double(dx) * 0.012)
        rage += delta
        dragTurns += delta
        dragNet += Double(dx) * 0.012
        // left-right-left …: count direction changes
        let direction: Double = dx > 0.5 ? 1 : (dx < -0.5 ? -1 : 0)
        if direction != 0 {
            if lastDirection != 0, direction != lastDirection { wiggles += 1 }
            lastDirection = direction
        }
        yaw += Double(dx) * 0.012
        pitch = min(max(pitch + Double(dy) * 0.006, -0.4), 0.4)
        let now = CACurrentMediaTime()
        let step = max(now - lastDragTime, 1.0 / 240)
        lastDragTime = now
        dragSpeed = dragSpeed * 0.6 + (Double(dx) * 0.012 / step) * 0.4
        pitchSpeed = pitchSpeed * 0.6 + (Double(dy) * 0.006 / step) * 0.4
    }

    func endDrag() {
        guard dragging else { return }
        dragging = false
        if !reduceMotion {
            // Turned round three times (one way) → staggers and tips over; pulled left-right-left … at least 5 times → shakes itself off
            if abs(dragNet) >= 2 * .pi * 2.7 {
                moodRequest = .dizzy
                dragNet = 0
            } else if wiggles >= 5 {
                moodRequest = .angry
                dragNet = 0
            }
        }
        lastRelease = CACurrentMediaTime()
        yaw = atan2(sin(yaw), cos(yaw))   // spring back the short way
        // a flick keeps its momentum (a held, motionless release does not)
        let held: Bool = lastRelease - lastDragTime > 0.08
        yawVelocity = held ? 0 : min(max(dragSpeed, -14), 14)
        pitchVelocity = held ? 0 : min(max(pitchSpeed, -4), 4)
    }

    // MARK: Per frame

    /// Red face when angry: tints every material of the box.
    private func setFlush(_ amount: Double) {
        guard let materials = boxNode?.geometry?.materials else { return }
        let a = CGFloat(min(max(amount, 0), 1))
        let tint = NSColor(srgbRed: 1, green: 1 - 0.5 * a, blue: 1 - 0.55 * a, alpha: 1)
        for m in materials { m.multiply.contents = tint }
    }

    /// Distance of the floating box's shadow below the box (share of the box height).
    static let shadowGap: Double = 0.09

    /// Smooth start and end of an act (0 → 1 → 0).
    private static func envelope(_ t: Double, _ length: Double) -> Double { sin(.pi * min(max(t / length, 0), 1)) }

    private static func easeOutBack(_ u: Double) -> Double {
        let c1: Double = 1.4, c3: Double = c1 + 1
        let v: Double = u - 1
        return 1 + c3 * v * v * v + c1 * v * v
    }

    /// The little acts, frame by frame (t in seconds since the act started).
    private func act(_ mood: Mood, _ t: Double) -> Act {
        var a = Act()
        switch mood {
        case .fine:
            break
        case .angry:
            // shakes itself off like a wet dog, stamps, goes red
            let decay: Double = 1 - t / 1.6
            a.roll = 0.2 * sin(t * 42) * decay
            a.yaw = 0.12 * sin(t * 31 + 0.7) * decay
            a.lift = 0.05 * abs(sin(t * 14)) * decay
            a.flush = min(t * 6, 1) * decay
        case .dizzy:
            // staggers in circles, tips over backwards, lies there for a moment, springs back up
            let fall: Double = -1.15
            if t < 1.6 {
                let amp: Double = 0.13 * (0.6 + 0.4 * t / 1.6)
                a.pitch = amp * sin(t * 4.6)
                a.roll = amp * cos(t * 4.6)
                a.yaw = 0.25 * sin(t * 2.3)
            } else if t < 2.15 {
                let u: Double = (t - 1.6) / 0.55
                let left: Double = 1 - u
                a.pitch = fall * u * u + 0.13 * sin(t * 4.6) * left
                a.roll = 0.13 * cos(t * 4.6) * left
                a.lift = -0.2 * u * u
            } else if t < 2.5 {
                let u: Double = (t - 2.15) / 0.35
                a.pitch = fall + 0.1 * sin(.pi * u) * (1 - u)          // little bounce on landing
                a.lift = -0.2 + 0.03 * sin(.pi * u)
            } else if t < 3.45 {
                a.pitch = fall
                a.lift = -0.2
                if t > 2.95 && t < 3.15 { a.roll = 0.04 * sin(t * 60) }  // twitches
            } else {
                let u: Double = min((t - 3.45) / 0.85, 1)
                a.pitch = fall * (1 - Self.easeOutBack(u))
                a.lift = -0.2 * (1 - u) + 0.07 * sin(.pi * u)
            }
        case .jump:
            // crouches, jumps with a full turn, lands with a squash
            if t < 0.2 {
                a.squash = 1 - 0.12 * sin(.pi / 2 * t / 0.2)
            } else if t < 0.85 {
                let u: Double = (t - 0.2) / 0.65
                a.lift = 0.3 * sin(.pi * u)
                a.squash = 1 + 0.07 * sin(.pi * u)
                let e: Double = u < 0.5 ? 2 * u * u : 1 - pow(-2 * u + 2, 2) / 2
                a.yaw = 2 * .pi * e
            } else {
                let u: Double = (t - 0.85) / 0.45
                a.squash = 1 - 0.1 * sin(.pi * u) * (1 - u * 0.5)
            }
        case .hop:
            // three little hops, leaning to alternate sides
            let period: Double = 0.45
            let n: Double = (t / period).rounded(.down)
            let u: Double = (t - n * period) / period
            let side: Double = Int(n) % 2 == 0 ? 1 : -1
            a.lift = 0.09 * sin(.pi * u)
            a.roll = 0.06 * sin(.pi * u) * side
            a.squash = u < 0.15 || u > 0.85 ? 0.95 : 1.03
        case .stomp:
            // stamps from foot to foot
            let e: Double = Self.envelope(t, 1.6)
            a.roll = 0.13 * sin(t * 9) * e
            a.lift = 0.045 * abs(sin(t * 9)) * e
            a.squash = 1 - 0.04 * abs(cos(t * 9)) * e
        case .dance:
            // sways, turns and bounces to an inner beat
            let e: Double = Self.envelope(t, 3.0)
            a.roll = 0.14 * sin(t * 6) * e
            a.yaw = 0.4 * sin(t * 3) * e
            a.pitch = 0.05 * sin(t * 12) * e
            a.lift = 0.035 * abs(sin(t * 6)) * e
            a.squash = 1 + 0.03 * sin(t * 12) * e
        case .glance:
            // looks over to Play … back to you … double take to Play, leans in a little, then back
            let ly: Double = style.lookYaw, lp: Double = style.lookPitch
            func ease(_ u: Double) -> Double { let c = min(max(u, 0), 1); return c * c * (3 - 2 * c) }
            var w: Double
            if t < 0.45 { w = ease(t / 0.45) }
            else if t < 1.15 { w = 1 }
            else if t < 1.5 { w = 1 - ease((t - 1.15) / 0.35) }
            else if t < 1.9 { w = 0 }
            else if t < 2.05 { w = ease((t - 1.9) / 0.15) }      // quick snap: “wait – Play!”
            else if t < 3.0 { w = 1 }
            else { w = 1 - ease((t - 3.0) / 0.5) }
            a.yaw = ly * w
            a.pitch = lp * w
            a.roll = -0.05 * w * (ly > 0 ? 1 : -1)
            if t > 2.05 && t < 3.0 { a.lift = 0.03 * sin(.pi * (t - 2.05) / 0.95) }   // leans towards it, eager
        case .nod:
            // “yes, yes”
            let e: Double = Self.envelope(t, 1.5)
            a.pitch = 0.16 * max(sin(t * 9), 0) * e
        case .nope:
            // “nope”: small quick head shakes
            let e: Double = Self.envelope(t, 1.4)
            a.yaw = 0.2 * sin(t * 13) * e
        case .stretch:
            // stretches tall, leans back, relaxes with a little shiver
            let e: Double = Self.envelope(t, 2.4)
            let up: Double = t < 1.6 ? sin(.pi / 2 * min(t / 0.9, 1)) : max(1 - (t - 1.6) / 0.5, 0)
            a.squash = 1 + 0.12 * up
            a.pitch = -0.12 * up
            a.lift = 0.04 * up
            if t > 1.9 { a.roll = 0.03 * sin(t * 40) * e }
        case .shy:
            // turns away, peeks back, hides again, comes back
            let away: Double = -(style.lookYaw > 0 ? 1 : -1) * 0.7
            let e: Double = Self.envelope(t, 2.8)
            let peek: Double = (t > 1.0 && t < 1.6) ? sin(.pi * (t - 1.0) / 0.6) : 0
            a.yaw = away * e * (1 - 0.8 * peek)
            a.pitch = 0.12 * e
            a.roll = 0.06 * e
        case .tilt:
            // tilts its head like a puzzled puppy
            let e: Double = Self.envelope(t, 2.0)
            a.roll = 0.2 * e
            a.yaw = 0.12 * e
        case .breathe:
            // floats up a little and settles again; the shadow breathes along (it follows the lift)
            let u: Double = t / 3.2
            a.lift = 0.05 * sin(.pi * u) * sin(.pi * u)
            a.pitch = -0.02 * sin(.pi * u)
        case .peek:
            // turns to show its spine, holds for a beat, back
            func ease(_ u: Double) -> Double { let c = min(max(u, 0), 1); return c * c * (3 - 2 * c) }
            let w: Double = t < 1.1 ? ease(t / 1.1) : (t < 1.8 ? 1 : 1 - ease((t - 1.8) / 1.0))
            a.yaw = 0.9 * w     // + shows the left side: the spine
            a.pitch = 0.04 * w
            a.lift = 0.015 * w
        case .shimmer:
            // tilts into the key light: the gloss sweeps across the cover once
            let u: Double = t / 1.8
            let w: Double = sin(.pi * u)
            a.yaw = 0.26 * sin(2 * .pi * u) * (1 - u * 0.3)
            a.pitch = -0.1 * w
            a.roll = 0.03 * w
        case .leap:
            // crouches, one small hop with a slight turn, lands with a squash: “ready!”
            if t < 0.3 {
                a.squash = 1 - 0.06 * sin(.pi / 2 * t / 0.3)
                a.lift = -0.01 * sin(.pi / 2 * t / 0.3)
            } else if t < 0.95 {
                let u: Double = (t - 0.3) / 0.65
                a.lift = 0.14 * sin(.pi * u)
                a.squash = 1 + 0.05 * sin(.pi * u)
                a.yaw = 0.08 * sin(.pi * u)
                a.pitch = -0.06 * sin(.pi * u)
            } else {
                let u: Double = (t - 0.95) / 0.35
                a.squash = 1 - 0.05 * sin(.pi * u) * (1 - u * 0.5)
            }
        case .waddle:
            // waddles along on the spot
            let e: Double = Self.envelope(t, 2.6)
            a.roll = 0.1 * sin(t * 8) * e
            a.yaw = 0.2 * sin(t * 4) * e
            a.pitch = 0.06 * e
            a.lift = 0.025 * abs(sin(t * 8)) * e
        }
        return a
    }

    /// Game page: contact shadow under the part of the box that touches the floor, as wide as its current footprint;
    /// fades when the box leaves the floor.
    private func updateFloorShadow(pose: BoxFit.Pose, h: Double) {
        let posed: [SIMD3<Double>] = corners.map { BoxFit.pose($0, pose) }
        guard let lowest = posed.map(\.y).min() else { return }
        let low: [SIMD3<Double>] = posed.filter { $0.y < lowest + h * 0.35 }
        let xs: [Double] = low.map(\.x), zs: [Double] = low.map(\.z)
        let spanX: Double = (xs.max() ?? 0) - (xs.min() ?? 0)
        let spanZ: Double = (zs.max() ?? 0) - (zs.min() ?? 0)
        let cx: Double = xs.reduce(0, +) / Double(max(xs.count, 1))
        let cz: Double = zs.reduce(0, +) / Double(max(zs.count, 1))
        let airborne: Double = max(lowest + h / 2, 0) / max(h, 0.001)
        contact.position = SCNVector3(CGFloat(cx), CGFloat(-h / 2 - 0.002), CGFloat(cz))
        contact.scale = SCNVector3(CGFloat(max(spanX, 0.05) * 1.3), CGFloat(max(spanZ * 2.4, h * 0.3)), 1)
        contact.opacity = CGFloat(0.85 * max(1 - airborne * 6, 0.2))
    }

    /// Shadow of the floating box: as wide as the box's current footprint seen from the front,
    /// smaller and lighter the higher the box lifts.
    private func updateHoverShadow(pose: BoxFit.Pose, h: Double) {
        let w = Double(boxSize.x), d = Double(boxSize.z)
        let footprint: Double = abs(w * cos(pose.yaw)) + abs(d * sin(pose.yaw))
        let lift: Double = max(pose.bob / max(h, 0.001), 0)
        let shrink: Double = max(1 - lift * 2.5, 0.6)
        hoverShadow.scale = SCNVector3(CGFloat(footprint * 1.5 * shrink), CGFloat(h * 0.14 * shrink), 1)
        hoverShadow.position = SCNVector3(0, CGFloat(-h * (0.5 + Self.shadowGap)), CGFloat(-d * 0.2))
        hoverShadow.opacity = CGFloat(0.85 * min(max(1 - lift * 4, 0.45), 1))
    }

    func renderer(_ renderer: SCNSceneRenderer, updateAtTime time: TimeInterval) {
        if Self.frameLog { logFrame(time) }
        let dt: Double = lastTime == 0 ? 1.0 / 60 : min(max(time - lastTime, 0), 1.0 / 20)
        lastTime = time
        if restRequested != resting {
            if restRequested { beginRest() } else { endRest() }
        }
        if resting {
            restFrame(dt)
            return
        }

        let stick = BoxStick.get()
        let stickActive: Bool = abs(stick.x) > 0.18 || abs(stick.y) > 0.18
        if !dragging {
            let targetYaw: Double = stickActive ? Double(stick.x) * 1.3 : 0
            let targetPitch: Double = stickActive ? Double(-stick.y) * 0.4 : 0
            // slightly underdamped spring: springs back with a small, soft overshoot
            // near-critical spring: settles calmly with a hint of overshoot (feels like a real object)
            let k: Double = 22, c: Double = 8.6
            yawVelocity += (k * (targetYaw - yaw) - c * yawVelocity) * dt
            yaw += yawVelocity * dt
            pitchVelocity += (k * (targetPitch - pitch) - c * pitchVelocity) * dt
            pitch += pitchVelocity * dt
        }

        // Full turn (header: on appear and on Play / Learn more)
        if spinRequest > 0 {
            spinDuration = spinRequest
            activePlayful = spinPlayful
            spinStart = time
            spinRequest = 0
        }
        var spinAngle: Double = 0
        var spinTilt: Double = 0
        var spinLift: Double = 0
        // Header loop: goodbye spin (speeds up, then keeps turning) → arrival of the next box (same speed, settles)
        if let request = loopRequest {
            if request == .arrival { loopOffset = loopAngle.truncatingRemainder(dividingBy: 2 * .pi) }
            if request == .arrival && loop != .farewell { loopOffset = 0 }
            if request == .farewell {
                let sway: Double = cos(idleTime * style.idleSpeed) * idleBlend
                loopSign = sway >= 0 ? 1 : -1
            }
            loop = request
            loopStart = time
            loopRequest = nil
            spinDuration = 0
        }
        switch loop {
        case .none:
            break
        case .farewell:
            let t: Double = time - loopStart
            let ramp: Double = Self.loopRamp
            if t < ramp {
                let u: Double = t / ramp
                loopAngle = 2 * .pi * u * u * u
            } else if t < ramp + 4 {
                loopAngle = 2 * .pi + Self.loopSpeed * (t - ramp)
            } else {
                // no new box came (e.g. only one game): let it settle
                loopOffset = loopAngle.truncatingRemainder(dividingBy: 2 * .pi)
                loop = .arrival
                loopStart = time
                carryMomentum = false
            }
            spinAngle = loopSign * loopAngle
        case .arrival:
            // ease-out over a distance chosen so the start speed equals the goodbye speed
            let distance: Double = 4 * .pi - loopOffset
            let length: Double = 3 * distance / Self.loopSpeed
            let u: Double = min((time - loopStart) / length, 1)
            let v: Double = 1 - u
            loopAngle = loopOffset + distance * (1 - v * v * v)
            spinAngle = loopSign * loopAngle
            if u >= 1 { loop = .none; loopAngle = 0; spinAngle = 0; entered() }
        }
        if loop == .none && spinDuration > 0 {
            let t: Double = min(max((time - spinStart) / spinDuration, 0), 1)
            if activePlayful {
                // ease in-out "back": small wind-up, soft overshoot, settles
                let c2: Double = 1.1 * 1.525
                let u: Double = 2 * t
                let eased: Double = t < 0.5 ? (u * u * ((c2 + 1) * u - c2)) / 2
                                            : ((u - 2) * (u - 2) * ((c2 + 1) * (u - 2) + c2) + 2) / 2
                spinAngle = 2 * .pi * eased
                let arc: Double = sin(.pi * t)
                spinTilt = 0.14 * arc * sin(.pi * t * 2.2)
                spinLift = 0.045 * arc
            } else {
                let eased: Double = t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2
                spinAngle = 2 * .pi * eased
            }
            if t >= 1 { spinDuration = 0; spinAngle = 0; spinTilt = 0; spinLift = 0; entered() }
        }

        let calm: Bool = !dragging && !stickActive && abs(yawVelocity) < 0.3 && spinDuration == 0 && mood == .fine && moodRequest == nil && loop == .none && loopRequest == nil
        if calm && spinRequest == 0 {
            if calmSince == 0 { calmSince = time }
            if time - calmSince > (glanceDone ? nextSpinAfter : style.firstGlance) {
                // first: one little act, never the same as the previous box's (looks at Play, peeks at its spine, nods …)
                // later: the idle mix, with 8–16 s of rest in between
                if !glanceDone && !reduceMotion {
                    let act: Mood = Self.firstActs.filter { $0 != lastFirst }.randomElement() ?? .glance
                    lastFirst = act
                    moodRequest = act
                    glanceDone = true
                    lastIdle = .some(act)
                } else if let act = nextIdle() {
                    moodRequest = act
                    glanceDone = true
                } else {
                    spinPlayful = true
                    spinRequest = 3.2
                }
                calmSince = 0
                nextSpinAfter = Double.random(in: 8...16)
            }
        } else {
            calmSince = 0
        }
        let blendTarget: Double = ((calm || loop != .none) && !reduceMotion) ? 1 : 0
        idleBlend += (blendTarget - idleBlend) * min(dt * (blendTarget > idleBlend ? 0.9 : 6), 1)
        idleTime += dt * idleBlend

        let h = Double(boxSize.y)
        let idleYaw: Double = style.idleYaw * sin(idleTime * style.idleSpeed)
        let idlePitch: Double = style.idlePitch * sin(idleTime * style.idleSpeed * 0.74)
        let idleRoll: Double = style.idleRoll * sin(idleTime * style.idleSpeed * 0.61 + 1.1)
        let bob: Double = style.bob * h * sin(idleTime * 0.9)
        // Mood gags
        rage = max(rage - dt * 3.2, 0)
        if !dragging { wiggles = max(wiggles - dt * 0.8, 0) }
        if let request = moodRequest {
            if mood == .angry { setFlush(0) }
            mood = request
            moodStart = time
            moodRequest = nil
        }
        var act = Act()
        if mood != .fine {
            let t: Double = time - moodStart
            if t >= mood.duration {
                if mood == .angry { setFlush(0) }
                mood = .fine
            } else {
                act = self.act(mood, t)
            }
        }
        if mood == .angry { setFlush(act.flush) }
        let pose = BoxFit.Pose(pitch: pitch + idlePitch * idleBlend + spinTilt * 0.4 + act.pitch,
                               yaw: yaw + idleYaw * idleBlend + spinAngle + act.yaw,
                               roll: idleRoll * idleBlend + spinTilt + act.roll, bob: bob * idleBlend + spinLift * h + act.lift * h)
        // remembered for a smooth hand-over when the window turns inactive
        let step: Double = max(dt, 1.0 / 240)
        poseVelocity = BoxFit.Pose(pitch: (pose.pitch - lastPose.pitch) / step, yaw: (pose.yaw - lastPose.yaw) / step,
                                   roll: (pose.roll - lastPose.roll) / step, bob: (pose.bob - lastPose.bob) / step)
        lastPose = pose
        lastSquash = act.squash
        present(pose, squash: act.squash, dt: dt)
    }

    /// Puts one pose on screen: squash, floor contact, shadows and the camera that keeps every corner in view.
    private func present(_ raw: BoxFit.Pose, squash: Double, dt: Double) {
        let h = Double(boxSize.y)
        var pose = raw
        let sq = CGFloat(squash)
        let side = CGFloat(1 / max(squash, 0.5).squareRoot())
        boxNode?.scale = SCNVector3(side, sq, side)
        if style.floor {
            // Game page: the box rests on the floor – its lowest corner touches it, whatever the pose;
            // lifts (bob, jumps) raise it, sinking (lying down) is taken over by the floor itself
            var flat = pose
            flat.bob = 0
            let sq: Double = squash, sw: Double = 1 / max(squash, 0.5).squareRoot()
            let lowest: Double = corners.map { BoxFit.pose(SIMD3($0.x * sw, $0.y * sq, $0.z * sw), flat).y }.min() ?? -h / 2
            pose.bob = (-h / 2 - lowest) + max(pose.bob, 0)
        }
        pivot.eulerAngles = SCNVector3(CGFloat(pose.pitch), CGFloat(pose.yaw), CGFloat(pose.roll))
        pivot.position = SCNVector3(0, CGFloat(pose.bob), 0)
        if style.dropShadow { updateHoverShadow(pose: pose, h: h) }
        if style.floor { updateFloorShadow(pose: pose, h: h) }

        // Camera: rest distance, backs off instantly when a corner would leave the view, eases back afterwards
        // the act's squash/stretch changes the box's size – the camera has to see that too (stretch was cut off)
        let sy: Double = squash, sxz: Double = 1 / max(squash, 0.5).squareRoot()
        var fitPoints: [SIMD3<Double>] = corners.map { BoxFit.pose(SIMD3($0.x * sxz, $0.y * sy, $0.z * sxz), pose) }
        if style.dropShadow {
            // only the soft core needs to stay in view – keeps the box as large as before
            fitPoints.append(SIMD3(0, -h * (0.5 + Self.shadowGap + 0.03), 0))
        }
        let needed: Double = BoxFit.distance(fitPoints, lens: lens(margin: 1.035))
        let target: Double = max(restDistance, needed)
        if shownDistance <= 0 { shownDistance = target }
        // backs off fast but smoothly (no jump), comes back slowly
        // backs off fast and smoothly, but never lags more than ~1.5 % behind (inside the margin → nothing is cut off)
        shownDistance = target > shownDistance ? max(shownDistance + (target - shownDistance) * min(dt * 18, 1), target / 1.015)
                                               : shownDistance + (target - shownDistance) * min(dt * 2.2, 1)
        cameraGap = abs(shownDistance - target) / max(target, 0.001)
        place(distance: shownDistance)
    }

    // MARK: Rest (window inactive)

    private func beginRest() {
        resting = true
        restSettled = false
        // glide to the start pose the way the box is already moving: aim at the full turn it would reach anyway
        let ahead: Double = lastPose.yaw + poseVelocity.yaw * 0.3
        let target: Double = (ahead / (2 * .pi)).rounded() * 2 * .pi
        restOffset = lastPose
        restOffset.yaw = lastPose.yaw - target
        restVelocity = poseVelocity
        restSquash = lastSquash
        restSquashVelocity = 0
        // stop every running act; the spring above takes over from the exact current pose (no jump)
        if mood == .angry { setFlush(0) }
        mood = .fine; moodRequest = nil
        spinDuration = 0; spinRequest = 0
        loop = .none; loopRequest = nil; loopAngle = 0; carryMomentum = false
        dragging = false
    }

    private func endRest() {
        resting = false
        restSettled = false
        // continue from the start pose: no leftover turn, idle sway fades in gently
        yaw = 0; yawVelocity = 0; pitch = 0; pitchVelocity = 0
        idleBlend = 0
        calmSince = 0
        spinRequest = 0; loopRequest = nil
        lastPose = BoxFit.Pose(); poseVelocity = BoxFit.Pose(); lastSquash = 1
    }

    private func restFrame(_ dt: Double) {
        guard !restSettled else { return }
        // critically damped (k 16 → settles in about 1.2 s, no overshoot)
        let k: Double = 16, c: Double = 8
        func spring(_ x: inout Double, _ v: inout Double) {
            v += (-k * x - c * v) * dt
            x += v * dt
        }
        spring(&restOffset.pitch, &restVelocity.pitch)
        spring(&restOffset.yaw, &restVelocity.yaw)
        spring(&restOffset.roll, &restVelocity.roll)
        spring(&restOffset.bob, &restVelocity.bob)
        var squashOffset: Double = restSquash - 1
        spring(&squashOffset, &restSquashVelocity)
        restSquash = 1 + squashOffset
        let offsets: [Double] = [restOffset.pitch, restOffset.yaw, restOffset.roll, restOffset.bob, squashOffset]
        let speeds: [Double] = [restVelocity.pitch, restVelocity.yaw, restVelocity.roll, restVelocity.bob, restSquashVelocity]
        let still: Bool = offsets.allSatisfy { abs($0) < 0.0008 } && speeds.allSatisfy { abs($0) < 0.003 }
        if still {
            restOffset = BoxFit.Pose(); restVelocity = BoxFit.Pose(); restSquash = 1; restSquashVelocity = 0
        }
        present(restOffset, squash: restSquash, dt: dt)
        if still && cameraGap < 0.002 {
            restSettled = true
            DispatchQueue.main.async { [weak self] in self?.updateVisibility() }
        }
    }

    private func logFrame(_ time: TimeInterval) {
        if logStart == 0 { logStart = time }
        if lastTime > 0 {
            let frame: Double = time - lastTime
            logFrames += 1
            if frame > 0.025 { logSlow += 1 }
            logWorst = max(logWorst, frame)
        }
        guard time - logStart >= 5 else { return }
        let line = String(format: "%@ frames %d, slow %d, worst %.1f ms\n", style.floor ? "page" : "header", logFrames, logSlow, logWorst * 1000)
        let file = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("retroslim-frames.log")
        if let handle = try? FileHandle(forWritingTo: file) {
            handle.seekToEndOfFile(); handle.write(Data(line.utf8)); try? handle.close()
        } else {
            try? Data(line.utf8).write(to: file)
        }
        logStart = time; logFrames = 0; logSlow = 0; logWorst = 0
    }
}
