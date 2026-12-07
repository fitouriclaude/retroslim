import AppKit
import SwiftUI

/// Image from the web, crisp (pixel art), permanently cached.
struct PixelImage: View {
    let url: URL?
    var contentMode: ContentMode = .fit
    /// Text for the placeholder when there's no image
    var fallback: String? = nil
    @State private var image: NSImage?
    @State private var failed = false

    var body: some View {
        LinearGradient(colors: [Theme.accent.opacity(0.45), Theme.accent2.opacity(0.35), .black],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
            .overlay {
                if image == nil, failed || url == nil {
                    Text(fallback ?? "")
                        .font(.system(size: 22, weight: .heavy, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.85))
                        .multilineTextAlignment(.center)
                        .minimumScaleFactor(0.4)
                        .padding(14)
                }
            }
            .overlay {
                if let image {
                    Image(nsImage: image)
                        .resizable()
                        .interpolation(.none)
                        .aspectRatio(contentMode: contentMode)
                        .transition(.opacity)
                }
            }
            .clipped()
            .contentShape(Rectangle())
            .task(id: url) {
                image = nil
                failed = false
                guard let url, let file = await NewsImageCache.file(for: url.absoluteString) else { failed = true; return }
                let loaded = await ImageLoader.shared.image(file, maxPixel: 1200)
                failed = loaded == nil
                withAnimation(.easeOut(duration: 0.25)) { image = loaded }
            }
    }
}

// MARK: - Covers built from the homebrew screenshots

/// Flat cover made from the game's screenshot (games without a known file name).
struct HomebrewCoverImage: View {
    @Environment(HomebrewService.self) private var homebrew
    @Environment(ConfigStore.self) private var store
    let game: HomebrewGame
    @State private var image: NSImage?
    @State private var boxed = false

    var body: some View {
        ZStack {
            if let image {
                if boxed {
                    Image(nsImage: image)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .transition(.opacity)
                } else {
                    Image(nsImage: image)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .shadow(color: .black.opacity(0.35), radius: 10, y: 6)
                        .transition(.opacity)
                }
            } else {
                PixelImage(url: game.screenshotURLs.first, contentMode: .fill, fallback: game.title)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.tileRadius, style: .continuous))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .task(id: game.slug) { await load() }
    }

    /// Cover built from the screenshot; with 3D boxes it is put on the right box of the system (Game Boy, GBC, GBA, NES).
    private func load() async {
        guard let data = await HomebrewCoverMaker.data(for: game), let made = NSImage(data: data) else { return }
        if Theme.boxes3D, let cg = NSBitmapImageRep(data: data)?.cgImage {
            let systemId: String = homebrew.systemId(for: game, config: store.config) ?? game.platform.lowercased()
            let name: String = store.system(systemId)?.name ?? HomebrewCoverMaker.platformName(game.platform)
            let art = BoxArtwork(id: "hb-\(game.slug)", front: cg, back: nil, spine: nil, form: BoxForm.form(for: systemId),
                                 title: game.title, systemName: name, plastic: nil, hasCover: true, stamp: "hb7-\(game.slug)", systemId: systemId)
            if let rendered = await BoxSnapshotter.shared.image(for: art, systemId: systemId, gameId: "hb-\(game.slug)") {
                boxed = true
                withAnimation(.easeOut(duration: 0.25)) { image = rendered }
                return
            }
        }
        withAnimation(.easeOut(duration: 0.25)) { image = made }
    }
}
