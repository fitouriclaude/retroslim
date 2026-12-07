import AppKit
import CoreImage
import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import Vision

/// Console photo for the top of a system page: the Wikipedia article's main image, cut out with Vision
/// (foreground mask, macOS 14) and cached as a transparent PNG. Without a clear foreground the photo stays as it is.
enum ConsoleArt {
    @MainActor private static var memory: [String: CGImage] = [:]

    @MainActor static func cached(_ id: String) -> CGImage? { memory[id] }

    @MainActor static func image(for system: SystemConfig) async -> CGImage? {
        if let hit = memory[system.id] { return hit }
        let folder = AppPaths.caches.appendingPathComponent("systems", isDirectory: true)
        let pinned = deviceFiles[system.id] != nil
        let file = folder.appendingPathComponent("\(system.id)-console-\(pinned ? "pin2" : "cut2").png")
        let result: CGImage?
        if FileManager.default.fileExists(atPath: file.path) {
            result = await Task.detached(priority: .utility) { BoxTextures.load(file, maxPixel: 1600) }.value
        } else {
            // Fixed photo, else the device from the Wikipedia article (infobox picture, or – if that is a logo – the first photo)
            var source: URL?
            if source == nil, let names = deviceFiles[system.id] {
                for name in names where source == nil { source = await commonsFile(name, cacheName: "\(system.id)-pinned.img") }
            }
            if source == nil, let title = system.wikiTitle { source = await deviceImage(title: title) }
            guard let source else { return nil }
            result = await Task.detached(priority: .utility) { () -> CGImage? in
                guard let photo = BoxTextures.load(source, maxPixel: 1600) else { return nil }
                let art = hasTransparentEdges(photo) ? photo : (cutOut(photo) ?? photo)
                write(art, to: file)
                return art
            }.value
        }
        if let result { memory[system.id] = result }
        return result
    }

    /// Fixed device photos from Wikimedia Commons (free licences, loaded at runtime, never bundled) where the
    /// article's pictures are logos or don't show a device. First file that loads wins.
    private static let deviceFiles: [String: [String]] = [
        "psx": ["PlayStation-SCPH-1000-with-Controller.jpg", "PSX-Console-wController.jpg"],
        "mastersystem": ["Sega-Master-System-Set.png", "Sega-Master-System-Set.jpg"],
        "arcade": ["Donkey_Kong_arcade_at_the_QuakeCon_2005.png"],
        "scummvm": ["IBM_PC_5150.jpg"],
        "dos": ["IBM_PC_5150.jpg"],
        "win3x": ["IBM_PC_5150.jpg"]
    ]

    private static func commonsFile(_ name: String, cacheName: String) async -> URL? {
        let file = AppPaths.caches.appendingPathComponent("systems", isDirectory: true).appendingPathComponent(cacheName)
        if FileManager.default.fileExists(atPath: file.path) { return file }
        guard let url = URL(string: "https://commons.wikimedia.org/wiki/Special:FilePath/\(CoverService.encode(name))?width=1600"),
              let picture = try? await CoverService.get(url), picture.1 == 200, CoverService.isImage(picture.0) else { return nil }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? picture.0.write(to: file, options: .atomic)
        return file
    }

    /// File names that are a logo or a diagram, not a photo of the device.
    nonisolated private static func isLogo(_ name: String) -> Bool {
        let n = name.lowercased()
        if n.hasSuffix(".svg") || n.hasSuffix(".gif") { return true }
        return ["logo", "wordmark", "emblem", "icon", "map", "chart", "diagram", "screenshot", "sales"].contains { n.contains($0) }
    }

    private static func deviceImage(title: String) async -> URL? {
        let file = AppPaths.caches.appendingPathComponent("systems", isDirectory: true).appendingPathComponent(title + "-device.img")
        if FileManager.default.fileExists(atPath: file.path) { return file }
        guard let summary = await MetadataService.wikipediaImage(title: title) else { return nil }
        // The summary picture is fine unless it is a logo
        var name: String?
        if let url = URL(string: "https://en.wikipedia.org/api/rest_v1/page/summary/\(CoverService.encode(title))"),
           let reply = try? await CoverService.get(url), reply.1 == 200,
           let json = try? JSONSerialization.jsonObject(with: reply.0) as? [String: Any],
           let src = ((json["originalimage"] as? [String: Any])?["source"] as? String) {
            name = src.components(separatedBy: "/").last?.removingPercentEncoding
        }
        if let name, !isLogo(name) { return summary }
        guard let list = URL(string: "https://en.wikipedia.org/api/rest_v1/page/media-list/\(CoverService.encode(title))"),
              let reply = try? await CoverService.get(list), reply.1 == 200,
              let json = try? JSONSerialization.jsonObject(with: reply.0) as? [String: Any],
              let items = json["items"] as? [[String: Any]] else { return summary }
        let photo = items.lazy
            .filter { ($0["type"] as? String) == "image" }
            .compactMap { ($0["title"] as? String)?.replacingOccurrences(of: "File:", with: "") }
            .first { !isLogo($0) }
        guard let photo,
              let url = URL(string: "https://en.wikipedia.org/wiki/Special:FilePath/\(CoverService.encode(photo.replacingOccurrences(of: " ", with: "_")))?width=1600"),
              let picture = try? await CoverService.get(url), picture.1 == 200, CoverService.isImage(picture.0) else { return summary }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? picture.0.write(to: file, options: .atomic)
        return file
    }

    /// Already cut out (transparent corners) → no Vision pass.
    nonisolated private static func hasTransparentEdges(_ image: CGImage) -> Bool {
        guard image.alphaInfo != .none, image.alphaInfo != .noneSkipFirst, image.alphaInfo != .noneSkipLast else { return false }
        let w = 8, h = 8
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &pixels, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let corners = [0, w - 1, (h - 1) * w, h * w - 1]
        return corners.allSatisfy { pixels[$0 * 4 + 3] < 40 }
    }

    nonisolated private static func cutOut(_ image: CGImage) -> CGImage? {
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        do {
            try handler.perform([request])
            guard let observation = request.results?.first, !observation.allInstances.isEmpty else { return nil }
            let buffer = try observation.generateMaskedImage(ofInstances: observation.allInstances, from: handler,
                                                             croppedToInstancesExtent: true)
            let ci = CIImage(cvPixelBuffer: buffer)
            return CIContext().createCGImage(ci, from: ci.extent)
        } catch {
            return nil
        }
    }

    nonisolated private static func write(_ image: CGImage, to file: URL) {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let dest = CGImageDestinationCreateWithURL(file as CFURL, UTType.png.identifier as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(dest, image, nil)
        CGImageDestinationFinalize(dest)
    }
}

/// Large, faded console behind the heading of a system page.
struct ConsoleBackdrop: View {
    let system: SystemConfig
    @State private var image: CGImage?

    init(system: SystemConfig) { self.system = system }

    static let fade = LinearGradient(stops: [
        .init(color: .black, location: 0),
        .init(color: .black, location: 0.5),
        .init(color: .black.opacity(0), location: 1)
    ], startPoint: .top, endPoint: .bottom)

    /// Upright pictures (arcade cabinet) get more height, otherwise they look lost
    private var height: CGFloat {
        guard let image, image.height > 0 else { return 330 }
        return CGFloat(image.width) / CGFloat(image.height) < 0.8 ? 480 : 330
    }

    var body: some View {
        ZStack {
            if let image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .saturation(0.5)
                    .brightness(-0.08)
                    .opacity(0.11)
                    .mask(Self.fade)
                    .transition(.opacity)
            }
        }
        .frame(width: 620, height: height)
        // Upright pictures start lower, so the cabinet top isn't cut off by the window edge
        .offset(y: height > 330 ? 100 : 0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .animation(.easeInOut(duration: 0.5), value: image != nil)
        .task(id: system.id) {
            let id = system.id
            image = ConsoleArt.cached(id)
            guard image == nil else { return }
            let loaded = await ConsoleArt.image(for: system)
            // A slow load must not paint the previous system's console onto the new page
            guard !Task.isCancelled, id == system.id else { return }
            image = loaded
        }
    }
}
