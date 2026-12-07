import AppKit
import SceneKit
import SwiftUI

/// Renders 3D boxes for tiles once (offscreen, SceneKit) and keeps them in memory and on disk.
/// Tiles stay static images – scrolling through thousands of games costs nothing extra after the first render.
actor BoxSnapshotter {
    static let shared = BoxSnapshotter()

    private var renderer: SCNRenderer?
    private let memory: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 260
        return cache
    }()

    static var folder: URL { AppPaths.caches.appendingPathComponent("box3d-tiles", isDirectory: true) }

    /// Pixel size of a tile render (3:4 like the tiles).
    /// Square: portrait boxes fill the height, landscape boxes the width – both look about equally large.
    static let pixelSize = CGSize(width: 560, height: 560)

    func image(for art: BoxArtwork, systemId: String, gameId: String) -> NSImage? {
        let safe: String = String(gameId.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? Character($0) : "_" }.suffix(100))
        let key = "\(safe)-\(art.form.rawValue)-\(art.stamp)-t13"
        if let hit = memory.object(forKey: key as NSString) { return hit }
        let file = Self.folder.appendingPathComponent(systemId, isDirectory: true).appendingPathComponent(key + ".png")
        if art.hasCover, let stored = NSImage(contentsOf: file) {
            memory.setObject(stored, forKey: key as NSString)
            return stored
        }
        if Task.isCancelled { return nil }
        guard let rendered = render(art) else { return nil }
        memory.setObject(rendered, forKey: key as NSString)
        if art.hasCover { Self.write(rendered, to: file) }
        return rendered
    }

    private func render(_ art: BoxArtwork) -> NSImage? {
        if renderer == nil {
            renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
        }
        guard let renderer else { return nil }
        let scene = SCNScene()
        BoxStage.prepare(scene, intensity: 2.0)
        scene.rootNode.addChildNode(BoxStage.keyLight(scale: 2.0, angles: SCNVector3(-1.05, -0.55, 0), intensity: 1400))
        scene.rootNode.addChildNode(BoxStage.rimLight())

        let made = BoxModel.make(art)
        let size = made.size
        let pivot = SCNNode()
        pivot.addChildNode(made.node)
        pivot.eulerAngles = SCNVector3(0.04, 0.42, 0)   // spine visible on the left, slightly from above
        scene.rootNode.addChildNode(pivot)

        let floor = BoxStage.shadowFloor()
        floor.position = SCNVector3(0, -size.y / 2 - 0.004, 0)
        _ = floor   // tiles: no floor shadow (the boxes sit cleanly on the page)
        // Standing box: contact shadow as wide as the box footprint (seen turned), soft at the edges
        let contact = BoxStage.contactShadow(strength: 0.75)
        contact.position = SCNVector3(0, -size.y / 2 - 0.002, 0)
        let shadowW: CGFloat = size.x * 1.18
        let shadowD: CGFloat = max(size.z * 2.2, size.x * 0.32)
        contact.scale = SCNVector3(shadowW, shadowD, 1)

        let camera = SCNCamera()
        camera.fieldOfView = 20
        camera.zNear = 0.05
        camera.zFar = 50
        let cameraNode = SCNNode()
        cameraNode.camera = camera
        let aspect: Double = Double(Self.pixelSize.width / Self.pixelSize.height)
        let lift: Double = 0.14 * Double(size.y)
        // Exact fit of this pose: tall boxes are no longer cut at the top
        let pose = BoxFit.Pose(pitch: 0.04, yaw: 0.42)
        let lens = BoxFit.Lens(fov: 20, aspect: aspect, lift: lift, aimY: -0.04, margin: 1.03)
        // The whole shadow must fit into the image (otherwise it looks cut off at the bottom)
        var fit: [SIMD3<Double>] = BoxFit.points(size, poses: [pose])
        let floorY: Double = -Double(size.y) / 2
        for x in [-Double(shadowW) / 2, Double(shadowW) / 2] {
            for z in [-Double(shadowD) / 2, Double(shadowD) / 2] { fit.append(SIMD3(x, floorY, z)) }
        }
        let distance: Double = BoxFit.distance(fit, lens: lens)
        // Box stands on the bottom of the tile: aim a bit above the centre so the floor sits low
        cameraNode.position = SCNVector3(0, CGFloat(lift - 0.04), CGFloat(distance))
        cameraNode.eulerAngles = SCNVector3(CGFloat(-atan(lift / distance)), 0, 0)
        scene.rootNode.addChildNode(cameraNode)

        renderer.scene = scene
        renderer.pointOfView = cameraNode
        renderer.autoenablesDefaultLighting = false
        return renderer.snapshot(atTime: 0, with: Self.pixelSize, antialiasingMode: .multisampling4X)
    }

    private static func write(_ image: NSImage, to file: URL) {
        guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? png.write(to: file, options: .atomic)
    }

    func clear() {
        memory.removeAllObjects()
        try? FileManager.default.removeItem(at: Self.folder)
    }
}

/// Tile cover as a 3D box (theme option `boxes3D`). Shows the flat cover until the render is ready.
struct BoxTile: View {
    @Environment(ConfigStore.self) private var store
    @Environment(LibraryStore.self) private var library
    @Environment(EnrichmentService.self) private var enrichment
    let game: Game
    @State private var image: NSImage?
    @State private var loadedKey = ""
    @State private var hasCover = false

    var body: some View {
        ZStack(alignment: .bottom) {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .transition(.opacity)
            } else {
                CoverArt(game: game, style: .card, cardRadius: 5, cardAlignment: .bottom)
                    .padding(.horizontal, 26)
                    .padding(.top, 30)
                    .padding(.bottom, 14)
                    .opacity(0.9)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .task(id: taskKey) { await load() }
    }

    private var taskKey: String {
        let base = "\(game.id)#\(library.coverReloadToken)"
        return hasCover ? base : base + "#\(enrichment.revision)"
    }

    private func load() async {
        let key = taskKey
        guard key != loadedKey, let system = store.system(game.systemId) else { return }
        guard let art = await BoxArtLoader.load(game: game, system: system, covers: store.config.covers, key: key, extras: false, maxPixel: 600),
              !Task.isCancelled else { return }
        let gameId = game.id, systemId = game.systemId
        let rendered: NSImage? = await BoxSnapshotter.shared.image(for: art, systemId: systemId, gameId: gameId)
        guard let rendered, !Task.isCancelled else { return }
        hasCover = art.hasCover
        loadedKey = taskKey
        withAnimation(.easeOut(duration: 0.25)) { image = rendered }
    }
}

/// Very soft shadow under a floating box: a radial gradient that fades out completely inside its own
/// circle, squashed flat – no visible edge, nothing cut off.
struct FloatShadow: View {
    var width: CGFloat
    var strength: Double = 0.3
    var flatness: CGFloat = 0.14

    var body: some View {
        let colors: [Color] = [Color.black.opacity(strength), Color.black.opacity(strength * 0.45),
                               Color.black.opacity(strength * 0.12), Color.black.opacity(0)]
        Circle()
            .fill(RadialGradient(colors: colors, center: .center, startRadius: 0, endRadius: width / 2))
            .frame(width: width, height: width)
            .scaleEffect(x: 1, y: flatness)
            .frame(width: width, height: width * flatness)
            .allowsHitTesting(false)
    }
}
