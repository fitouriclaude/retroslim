import AppKit
import SwiftUI

// MARK: - Shared parts of the Free games portal

/// Small pointer from a system page to the free games (instead of repeating the catalogue there).
struct FreeGamesHint: View {
    @Environment(\.gameActions) private var actions
    let text: String
    let category: FreeCategory
    @AppStorage("freeTab") private var tabRaw = FreeTab.discover.rawValue
    @AppStorage("freeRoom") private var roomRaw = ""
    @State private var hovering = false

    var body: some View {
        Button {
            tabRaw = FreeTab.discover.rawValue
            roomRaw = category.rawValue
            actions.openHomebrew()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "gift.fill").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.accent)
                Text(text).font(Theme.font(14, .medium)).foregroundStyle(Theme.text)
                Text("Discover free games").font(Theme.font(14, .semibold)).foregroundStyle(Theme.accent)
                Image(systemName: "arrow.right").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.accent)
                    .offset(x: hovering ? 3 : 0)
            }
            .padding(.horizontal, 18).padding(.vertical, 12)
            .background(Theme.text.opacity(hovering ? 0.07 : 0.04), in: Capsule())
            .overlay(Capsule().strokeBorder(Theme.text.opacity(0.08), lineWidth: 1))
        }
        .buttonStyle(.plain).controllerFocusable()
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.18), value: hovering)
    }
}

// MARK: - Internet Archive

/// Box art from the archive item, shown on the system's 3D box (like the homebrew covers).
struct ArchiveCoverImage: View {
    @Environment(ConfigStore.self) private var store
    let game: ArchiveGame
    @State private var image: NSImage?
    @State private var boxed = false

    var body: some View {
        ZStack {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: boxed ? 0 : 6, style: .continuous))
                    .shadow(color: .black.opacity(boxed ? 0 : 0.35), radius: 10, y: 6)
                    .transition(.opacity)
            } else {
                CoverPlaceholderArt(title: game.title)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .task(id: game.id) { await load() }
    }

    private func load() async {
        guard let data = await ArchiveGames.coverData(game), let made = NSImage(data: data), !Task.isCancelled else { return }
        if Theme.boxes3D, let cg = NSBitmapImageRep(data: data)?.cgImage {
            let name: String = store.system(game.systemId)?.name ?? game.systemId
            let art = BoxArtwork(id: "ia-\(game.id)", front: cg, back: nil, spine: nil, form: BoxForm.form(for: game.systemId),
                                 title: game.title, systemName: name, plastic: nil, hasCover: true, stamp: "ia1-\(game.id)", systemId: game.systemId)
            if let rendered = await BoxSnapshotter.shared.image(for: art, systemId: game.systemId, gameId: "ia-\(game.id)") {
                boxed = true
                withAnimation(.easeOut(duration: 0.25)) { image = rendered }
                return
            }
        }
        withAnimation(.easeOut(duration: 0.25)) { image = made }
    }
}

/// Quiet stand-in while a cover loads.
struct CoverPlaceholderArt: View {
    let title: String
    var body: some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(Theme.text.opacity(0.05))
            .overlay(Text(title).font(Theme.font(13, .semibold)).foregroundStyle(Theme.secondaryText)
                .multilineTextAlignment(.center).padding(16))
            .padding(.horizontal, 30)
    }
}
