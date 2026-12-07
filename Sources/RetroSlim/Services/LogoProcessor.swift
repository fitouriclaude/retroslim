import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Turns a colored console logo into a monochrome, cut-out version.
/// Colored and dark areas become “ink”, white and background become transparent.
/// Result: white pixels whose opacity carries the ink – tinted when displayed.
enum LogoProcessor {
    enum Mode { case darkInk, lightInk, alphaOnly }

    @discardableResult
    static func monochrome(from source: URL, to destination: URL, lightInk: Bool = false) -> Bool {
        guard let src = CGImageSourceCreateWithURL(source as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(src, 0, nil),
              let result = monochrome(image, lightInk: lightInk) else { return false }
        try? FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let dest = CGImageDestinationCreateWithURL(destination as CFURL, UTType.png.identifier as CFString, 1, nil) else { return false }
        CGImageDestinationAddImage(dest, result, nil)
        return CGImageDestinationFinalize(dest)
    }

    static func monochrome(_ image: CGImage, lightInk: Bool = false) -> CGImage? {
        let width = image.width, height = image.height
        guard width > 0, height > 0 else { return nil }
        let space = CGColorSpaceCreateDeviceRGB()
        let info = CGImageAlphaInfo.premultipliedLast.rawValue
        let count = width * height * 4
        // The memory belongs to the context (data: nil) – that keeps the pointer valid as long as we need it
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: space, bitmapInfo: info) else { return nil }
        context.clear(CGRect(x: 0, y: 0, width: width, height: height))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let raw = context.data, context.bytesPerRow == width * 4 else { return nil }
        let pixels = raw.bindMemory(to: UInt8.self, capacity: count)

        func rgba(_ i: Int) -> (r: Double, g: Double, b: Double, a: Double) {
            let a = Double(pixels[i + 3]) / 255
            guard a > 0 else { return (0, 0, 0, 0) }
            return (Double(pixels[i]) / 255 / a, Double(pixels[i + 1]) / 255 / a, Double(pixels[i + 2]) / 255 / a, a)
        }
        func luminance(_ p: (r: Double, g: Double, b: Double, a: Double)) -> Double { 0.299 * p.r + 0.587 * p.g + 0.114 * p.b }

        // Determine the background: look at all edge pixels (corners alone mislead with tightly cropped logos)
        var edge: [(r: Double, g: Double, b: Double, a: Double)] = []
        let stepX = max(1, width / 200), stepY = max(1, height / 200)
        for x in stride(from: 0, to: width, by: stepX) {
            edge.append(rgba(x * 4)); edge.append(rgba(((height - 1) * width + x) * 4))
        }
        for y in stride(from: 0, to: height, by: stepY) {
            edge.append(rgba(y * width * 4)); edge.append(rgba((y * width + width - 1) * 4))
        }
        let clearEdge = edge.filter { $0.a < 0.1 }.count
        let transparent = clearEdge * 2 >= edge.count
        var mode = Mode.darkInk
        var backgroundLum = 1.0
        if transparent {
            // Light logo on a transparent background (e.g. white lettering): the shape alone counts
            var sum = 0.0, weight = 0.0
            var i = 0
            while i < count {
                let p = rgba(i)
                if p.a > 0.5 { sum += luminance(p); weight += 1 }
                i += 16 // every fourth pixel is enough
            }
            if weight > 0 && sum / weight > 0.82 { mode = .alphaOnly }
            // Logo with dark outlines around light letters: the outlines become the gaps
            if lightInk { mode = .lightInk; backgroundLum = 0.3 }
        } else {
            // Background brightness = median of the opaque edge pixels
            let lums = edge.filter { $0.a >= 0.1 }.map(luminance).sorted()
            backgroundLum = lums.isEmpty ? 1 : lums[lums.count / 2]
            if backgroundLum < 0.35 { mode = .lightInk }
        }

        var minX = width, minY = height, maxX = -1, maxY = -1
        var histogram = [Int](repeating: 0, count: 256)
        for y in 0..<height {
            for x in 0..<width {
                let i = (y * width + x) * 4
                let p = rgba(i)
                var ink: Double
                switch mode {
                case .alphaOnly:
                    ink = p.a
                case .darkInk:
                    let lum = luminance(p)
                    let sat = max(p.r, p.g, p.b) - min(p.r, p.g, p.b)
                    ink = p.a * min(1, max(0, max((0.92 - lum) * 2.6, (sat - 0.08) * 1.7)))
                case .lightInk:
                    // Outlined logos (lightInk flag): a hard edge so every letter gets the same full tone
                    let slope: Double = lightInk ? 7 : 2.4
                    ink = p.a * min(1, max(0, (luminance(p) - backgroundLum - 0.08) * slope))
                }
                let v = UInt8(max(0, min(255, (ink * 255).rounded())))
                pixels[i] = v; pixels[i + 1] = v; pixels[i + 2] = v; pixels[i + 3] = v
                histogram[Int(v)] += 1
                if v > 10 {
                    minX = min(minX, x); maxX = max(maxX, x)
                    minY = min(minY, y); maxY = max(maxY, y)
                }
            }
        }
        guard maxX >= minX, maxY >= minY else { return nil }
        // Bring pale logos (e.g. semi-transparent color) to full opacity:
        // the strongest part of the ink (95th percentile) should be fully opaque.
        let inked = histogram[26...].reduce(0, +)
        var seen = 0, strong = 255
        for level in stride(from: 255, through: 26, by: -1) {
            seen += histogram[level]
            if seen * 20 >= inked { strong = level; break }
        }
        // Then smooth gradients and halftones: everything from about half opacity becomes fully opaque,
        // only the edges stay soft – the logo looks uniform in one color.
        let gain = strong < 230 ? min(2.5, 255.0 / Double(max(strong, 1))) : 1
        var i = 0
        while i < count {
            let t = min(1, Double(pixels[i + 3]) * gain / 255)
            let x = min(1, max(0, (t - 0.06) / 0.42))
            let v = UInt8((x * x * (3 - 2 * x) * 255).rounded())
            pixels[i] = v; pixels[i + 1] = v; pixels[i + 2] = v; pixels[i + 3] = v
            i += 4
        }
        guard let full = context.makeImage() else { return nil }
        // Trim the edges so all logos look the same size (CGImage origin top left)
        let pad = 2
        let crop = CGRect(x: max(0, minX - pad), y: max(0, minY - pad),
                          width: min(width, maxX + pad + 1) - max(0, minX - pad),
                          height: min(height, maxY + pad + 1) - max(0, minY - pad))
        return full.cropping(to: crop) ?? full
    }
}
