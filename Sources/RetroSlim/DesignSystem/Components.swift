import AppKit
import SwiftUI

// MARK: - Actions needed everywhere

struct GameActions {
    var play: (Game) -> Void = { _ in }
    var details: (Game) -> Void = { _ in }
    var openSystem: (String) -> Void = { _ in }
    var openTop: () -> Void = {}
    /// Open retro news, optionally straight with an article
    var openNews: (NewsItem?) -> Void = { _ in }
    var openHomebrew: () -> Void = {}
    /// Open the news page with a category (e.g. homebrew)
    var openNewsCategory: (NewsCategory) -> Void = { _ in }
}

private struct GameActionsKey: EnvironmentKey {
    static let defaultValue = GameActions()
}

extension EnvironmentValues {
    var gameActions: GameActions {
        get { self[GameActionsKey.self] }
        set { self[GameActionsKey.self] = newValue }
    }
}

// MARK: - Einheitlicher Platzhalter

/// Gestaltetes Ersatz-Cover: Systemfarbe, Systemsymbol als Wasserzeichen, Titel in klarer Typografie.
struct CoverPlaceholder: View {
    let title: String
    let system: SystemConfig?
    var compact = false

    var body: some View {
        let accent = Color(hex: system?.accent, fallback: .gray)
        ZStack(alignment: .topLeading) {
            Color.black
            LinearGradient(colors: [accent, accent.opacity(0.55)], startPoint: .topLeading, endPoint: .bottomTrailing)
            LinearGradient(colors: [.white.opacity(0.18), .clear], startPoint: .top, endPoint: .center)
            if compact {
                Image(systemName: system?.symbol ?? "gamecontroller")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                GeometryReader { geo in
                    let w = geo.size.width
                    ZStack(alignment: .topLeading) {
                        Image(systemName: system?.symbol ?? "gamecontroller")
                            .font(.system(size: w * 0.62, weight: .ultraLight))
                            .foregroundStyle(.white.opacity(0.13))
                            .rotationEffect(.degrees(-14))
                            .position(x: w * 0.74, y: geo.size.height * 0.30)
                        VStack(alignment: .leading, spacing: 0) {
                            Text((system?.name ?? "").uppercased())
                                .font(.system(size: max(8, w * 0.058), weight: .bold))
                                .tracking(1.2)
                                .foregroundStyle(.white.opacity(0.75))
                                .lineLimit(1)
                            Spacer(minLength: 0)
                            Rectangle().fill(.white.opacity(0.6)).frame(width: w * 0.16, height: 2).padding(.bottom, w * 0.05)
                            Text(title)
                                .font(.system(size: max(11, w * 0.105), weight: .bold))
                                .foregroundStyle(.white)
                                .lineLimit(4)
                                .minimumScaleFactor(0.6)
                                .multilineTextAlignment(.leading)
                        }
                        .padding(w * 0.09)
                        .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
                    }
                }
            }
        }
    }
}

// MARK: - Cover

struct CoverArt: View {
    /// tile: tile; plain: filling (backgrounds only); glow: soft color glow – without an expensive blur;
    /// card: whole cover in its real aspect ratio, corners, light edge and shadow right on the image (never cropped)
    enum Style { case tile, plain, glow, card }

    @Environment(ConfigStore.self) private var store
    @Environment(LibraryStore.self) private var library
    @Environment(EnrichmentService.self) private var enrichment
    let game: Game
    var style: Style = .tile
    var compact = false
    /// `.card` only: corner radius and alignment within the available frame
    var cardRadius: CGFloat = 14
    var cardAlignment: Alignment = .bottom
    @State private var url: URL?
    @State private var token = -1
    @State private var loadedFor = ""

    private var system: SystemConfig? { store.system(game.systemId) }

    var body: some View {
        if style == .card { card } else { flat }
    }

    /// Show the whole cover: the card hugs the aspect ratio instead of cropping the image.
    private var card: some View {
        let shape = RoundedRectangle(cornerRadius: cardRadius, style: .continuous)
        return ZStack {
            if let url {
                AsyncFileImage(url: url, maxPixel: 700, contentMode: .fit)
                    .clipShape(shape)
                    .overlay(shape.strokeBorder(Color.white.opacity(0.22), lineWidth: 0.5))
                    .shadow(color: Color.black.opacity(0.4), radius: 20, y: 10)
                    .transition(.opacity)
            } else {
                CoverPlaceholder(title: game.title, system: system, compact: compact)
                    .aspectRatio(0.75, contentMode: .fit)
                    .clipShape(shape)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: cardAlignment)
        .task(id: taskKey) { await load() }
    }

    private var flat: some View {
        ZStack {
            if url == nil {
                if style == .glow {
                    Color(hex: system?.accent, fallback: .gray).opacity(0.6)
                } else {
                    CoverPlaceholder(title: game.title, system: system, compact: compact)
                }
            }
            if let url {
                switch style {
                case .tile:
                    ZStack {
                        Color.black
                        // Color glow from a tiny, softly upscaled image instead of blur()
                        AsyncFileImage(url: url, maxPixel: 12, contentMode: .fill, smooth: true)
                            .opacity(0.7)
                            .scaleEffect(1.2)
                        AsyncFileImage(url: url, maxPixel: 640, contentMode: .fit)
                            .padding(compact ? 0 : 6)
                    }
                    .transition(.opacity)
                case .plain:
                    AsyncFileImage(url: url, maxPixel: 640, contentMode: .fill)
                        .transition(.opacity)
                case .glow:
                    AsyncFileImage(url: url, maxPixel: 10, contentMode: .fill, smooth: true)
                        .transition(.opacity)
                case .card:
                    EmptyView()   // own rendering in `card`
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .contentShape(Rectangle())
        .allowsHitTesting(style != .glow)
        .task(id: taskKey) { await load() }
    }

    private func load() async {
        // New game in the same view (e.g. hero) or reload: drop the old cover
        if token != library.coverReloadToken || loadedFor != game.id {
            token = library.coverReloadToken
            loadedFor = game.id
            url = nil
        }
        guard url == nil, let system else { return }
        let found = await CoverService.shared.coverURL(for: game, system: system, covers: store.config.covers)
        if found != url { withAnimation(.easeOut(duration: 0.3)) { url = found } }
    }

    private var taskKey: String {
        url == nil ? "\(game.id)#\(library.coverReloadToken)#\(enrichment.revision)" : "\(game.id)#\(library.coverReloadToken)"
    }
}

/// Screenshot/title screen of a game (pixels stay sharp). Reports whether an image was found.
struct GameArt: View {
    @Environment(ConfigStore.self) private var store
    let game: Game
    let kind: ArtKind
    var onResult: ((Bool) -> Void)?
    @State private var image: NSImage?

    var body: some View {
        ZStack {
            Color.black
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.none)
                    .aspectRatio(contentMode: .fit)
                    .transition(.opacity)
            }
        }
        .task(id: game.id) {
            image = nil
            guard let system = store.system(game.systemId) else { onResult?(false); return }
            if let found = await CoverService.shared.artURL(for: game, system: system, kind: kind),
               let loaded = NSImage(contentsOf: found) {
                withAnimation(.easeOut(duration: 0.3)) { image = loaded }
                onResult?(true)
            } else {
                onResult?(false)
            }
        }
    }
}

/// Official logo of a system – monochrome and cut out: light on dark, dark on light.
/// Without a logo: typeset wordmark in the same color.
struct SystemLogo: View {
    @Environment(\.colorScheme) private var colorScheme
    let system: SystemConfig
    var padding: CGFloat = 14
    @State private var url: URL?
    @State private var loaded = false

    private var ink: Color { colorScheme == .dark ? Color.white.opacity(0.92) : Color.black.opacity(0.82) }

    var body: some View {
        ZStack {
            if system.id == "arcade" {
                // Own wordmark (there's no official logo for “Arcade”)
                ArcadeWordmark()
                    .foregroundStyle(ink)
                    .scaleEffect(system.logoScale ?? 0.92)
                    .padding(padding)
            } else if let url {
                AsyncFileImage(url: url, maxPixel: 700, contentMode: .fit, template: true)
                    .foregroundStyle(ink)
                    .scaleEffect(system.logoScale ?? 1)
                    .padding(padding)
            } else if loaded {
                Text(system.name)
                    .font(.system(size: 26, weight: .heavy, design: .rounded))
                    .tracking(-0.5)
                    .foregroundStyle(ink)
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.4)
                    .lineLimit(2)
                    .padding(padding)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: system.id) {
            url = nil
            loaded = false
            guard system.id != "arcade" else { loaded = true; return }
            url = await MetadataService.systemLogoMono(for: system)
            loaded = true
        }
    }
}

/// Calm surface for logos – slightly set off from the background, matching the appearance.
struct SystemLogoPanel: View {
    @Environment(\.colorScheme) private var colorScheme
    let system: SystemConfig
    var radius: CGFloat = 16
    var padding: CGFloat = 14

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        SystemLogo(system: system, padding: padding)
            .background(colorScheme == .dark ? Color.white.opacity(0.045) : Color.black.opacity(0.035), in: shape)
            .overlay(shape.strokeBorder(colorScheme == .dark ? Color.white.opacity(0.07) : Color.black.opacity(0.06), lineWidth: 0.5))
    }
}

// MARK: - Game tile

struct GameTile: View {
    @Environment(UserDataStore.self) private var userData
    @Environment(\.gameActions) private var actions
    @Environment(ControllerManager.self) private var controller
    let game: Game
    var selected = false
    private var isSelected: Bool { selected || (FocusEngine.shared.active && FocusEngine.shared.focusedID == game.id) }
    var subtitle: String?
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            flatCover

            VStack(alignment: .leading, spacing: 2) {
                Text(game.title)
                    .font(Theme.font(14, .semibold))
                    .lineLimit(2)
                Text(subtitle ?? " ")
                    .font(Theme.font(12))
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(1)
            }
            .padding(.horizontal, 2)
        }
        .zIndex(hovering || isSelected ? 1 : 0)
        .animation(.spring(response: 0.3, dampingFraction: 0.72), value: hovering)
        .animation(.spring(response: 0.3, dampingFraction: 0.72), value: isSelected)
        .contentShape(Rectangle())
        .onHover { inside in
            hovering = inside
            if inside { AmbientArt.shared.show(game) }
        }
        .controllerFocusable(id: game.id, ring: false, primary: { actions.details(game) }, secondary: { actions.play(game) },
                             favorite: { userData.toggleFavorite(game.id) })
        .onChange(of: isSelected) { if isSelected { AmbientArt.shared.show(game) } }
        .onTapGesture(count: 2) { actions.play(game) }
        .onTapGesture { actions.details(game) }
        .contextMenu { GameContextMenu(game: game) }
        .help(game.fileName)
    }

    private var flatCover: some View {
            Color.clear
                .aspectRatio(0.75, contentMode: .fit)
                .overlay { CoverArt(game: game) }
                .clipShape(RoundedRectangle(cornerRadius: Theme.tileRadius, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: Theme.tileRadius, style: .continuous)
                        .strokeBorder(isSelected ? Theme.blue : Color.black.opacity(0.06), lineWidth: isSelected ? 3 : 0.5)
                }
                .overlay(alignment: .topTrailing) {
                    if userData.isFavorite(game.id) {
                        Image(systemName: "heart.fill")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 24, height: 24)
                            .background(.pink, in: Circle())
                            .shadow(color: .black.opacity(0.2), radius: 3, y: 1)
                            .padding(8)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if hovering || isSelected {
                        PlayCircleButton { actions.play(game) }
                            .padding(10)
                            .transition(.scale(scale: 0.6).combined(with: .opacity))
                    }
                }
                .overlay(alignment: .bottomLeading) { AchievementTileBadge(game: game) }
                .scaleEffect(hovering || isSelected ? 1.1 : 1, anchor: .bottom)
                .shadow(color: .black.opacity(hovering || isSelected ? 0.4 : 0), radius: hovering || isSelected ? 22 : 0, y: hovering ? 14 : 0)
    }
}

struct GameContextMenu: View {
    @Environment(ConfigStore.self) private var store
    @Environment(LibraryStore.self) private var library
    @Environment(UserDataStore.self) private var userData
    @Environment(\.gameActions) private var actions
    let game: Game

    var body: some View {
        Button { actions.play(game) } label: { Label("Play", systemImage: "play.fill") }
        Button { actions.details(game) } label: { Label("Details", systemImage: "info.circle") }
        Button { userData.toggleFavorite(game.id) } label: {
            Label(userData.isFavorite(game.id) ? "Remove from favorites" : "Add to favorites", systemImage: "heart")
        }
        Divider()
        Button { NSWorkspace.shared.activateFileViewerSelecting([game.url]) } label: {
            Label("Show in Finder", systemImage: "folder")
        }
        Button {
            Task {
                await CoverService.shared.invalidate(game)
                await MetadataService.shared.invalidate(game)
                await SpeedrunService.shared.invalidate(game)
                ImageLoader.shared.removeAll()
                library.coverReloadToken += 1
                // refill right away (this game only)
                if let system = store.system(game.systemId) {
                    _ = await CoverService.shared.coverURL(for: game, system: system, covers: store.config.covers)
                    _ = await MetadataService.shared.info(for: game, system: system, language: store.config.metadata.language)
                    _ = await SpeedrunService.shared.info(for: game)
                    library.coverReloadToken += 1
                }
            }
        } label: {
            Label("Refresh all data for this game", systemImage: "arrow.triangle.2.circlepath")
        }
    }
}

// MARK: - Grid with keyboard/controller selection

struct GameGrid: View {
    @Environment(UserDataStore.self) private var userData
    @Environment(ConfigStore.self) private var store
    @Environment(EnrichmentService.self) private var enrichment
    let games: [Game]
    @Binding var selection: String?
    @Binding var columns: Int
    var showSystem = false

    private var minTile: CGFloat { Theme.layout == .tv ? 190 : 158 }
    private var spacing: CGFloat { Theme.layout == .tv ? 32 : 26 }

    var body: some View {
        grid
    }

    private var grid: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: minTile, maximum: minTile + 52), spacing: spacing, alignment: .top)],
                  alignment: .leading, spacing: 34) {
            ForEach(games) { game in
                GameTile(game: game, selected: game.id == selection, subtitle: subtitle(for: game))
                    .id(game.id)
            }
        }
        .background {
            GeometryReader { geo in
                Color.clear
                    .onAppear { updateColumns(geo.size.width) }
                    .onChange(of: geo.size.width) { updateColumns(geo.size.width) }
            }
        }
    }

    private func subtitle(for game: Game) -> String? {
        _ = enrichment.revision
        var parts: [String] = []
        if showSystem, let system = store.system(game.systemId) { parts.append(system.name) }
        if let info = MetadataService.stored(for: game) {
            if let year = info.year { parts.append(year) }
            if !showSystem, let genre = info.genre { parts.append(genre) }
        }
        if parts.isEmpty, let seconds = userData.stats[game.id]?.playSeconds, seconds > 0 {
            parts.append(UserDataStore.formatPlaytime(seconds))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func updateColumns(_ width: CGFloat) {
        columns = max(1, Int((width + spacing) / (minTile + spacing)))
    }
}

// MARK: - Section heading

struct SectionHeader<Accessory: View>: View {
    let title: String
    var subtitle: String?
    @ViewBuilder var accessory: () -> Accessory

    var body: some View {
        HStack(alignment: .lastTextBaseline) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(Theme.sectionTitle).tracking(-0.3)
                if let subtitle { Text(subtitle).font(.system(size: 15)).foregroundStyle(Theme.secondaryText) }
            }
            Spacer()
            accessory()
        }
    }
}

extension SectionHeader where Accessory == EmptyView {
    init(title: String, subtitle: String? = nil) {
        self.title = title
        self.subtitle = subtitle
        self.accessory = { EmptyView() }
    }
}

// MARK: - Horizontale Reihe

struct Shelf: View {
    let title: String
    var subtitle: String?
    let games: [Game]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: title, subtitle: subtitle)
            PagedRow(items: games, itemWidth: 168) { game in
                GameTile(game: game).frame(width: 168)
            }
            .padding(.horizontal, -4)
        }
    }
}

// MARK: - Round play button with hover reaction

struct PlayCircleButton: View {
    var size: CGFloat = 38
    let action: () -> Void
    @State private var hovering = false
    @State private var pressed = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "play.fill")
                .font(.system(size: size * 0.37, weight: .bold))
                .foregroundStyle(Theme.onAccent)
                .offset(x: size * 0.03)
                .frame(width: size, height: size)
                .background(Theme.accent, in: Circle())
                .overlay(Circle().strokeBorder(.white.opacity(hovering ? 0.55 : 0), lineWidth: 2))
                .brightness(hovering ? 0.08 : 0)
                .shadow(color: Theme.accent.opacity(hovering ? 0.55 : 0.3), radius: hovering ? 12 : 6, y: hovering ? 4 : 2)
                .scaleEffect(hovering ? 1.14 : 1)
                .animation(.spring(response: 0.28, dampingFraction: 0.6), value: hovering)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("Play")
    }
}

// MARK: - Flow layout (e.g. filter chips that wrap)

struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var lineHeight: CGFloat = 0
        var widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxWidth {
                y += lineHeight + lineSpacing
                x = 0
                lineHeight = 0
            }
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: proposal.width ?? widest, height: y + lineHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var lineHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                y += lineHeight + lineSpacing
                x = bounds.minX
                lineHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
    }
}

// MARK: - Row with arrows (page by page)

/// Horizontal row that pages left/right with arrow buttons (like the App Store).
struct PagedRow<Item: Identifiable, Content: View>: View {
    let items: [Item]
    var spacing: CGFloat = 22
    /// Approximate width of an item – decides how far an arrow pages
    var itemWidth: CGFloat = 170
    var alignment: VerticalAlignment = .top
    var inset: CGFloat = 14
    @ViewBuilder let content: (Item) -> Content
    @State private var position: Item.ID?
    @State private var width: CGFloat = 800
    @State private var hovering = false
    @Environment(ControllerManager.self) private var controller

    private var pageSize: Int { max(1, Int((width - inset * 2) / (itemWidth + spacing)) - 1) }
    private var index: Int { items.firstIndex { $0.id == position } ?? 0 }

    /// Scrolls so the tile with the controller focus is visible.
    private func followFocus(_ id: String?) {
        guard let id, let i = items.firstIndex(where: { String(describing: $0.id) == id }) else { return }
        let first: Int = index
        let target: Int
        if i < first { target = i } else if i > first + pageSize { target = i - pageSize } else { return }
        withAnimation(.easeInOut(duration: 0.25)) { position = items[max(0, target)].id }
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: alignment, spacing: spacing) {
                ForEach(items) { item in
                    content(item).id(item.id)
                }
            }
            .scrollTargetLayout()
            .padding(.vertical, 28)
            .padding(.horizontal, inset)
        }
        .scrollPosition(id: $position, anchor: .leading)
        .onChange(of: controller.focusedID) { _, id in followFocus(id) }
        .background {
            GeometryReader { geo in
                Color.clear
                    .onAppear { width = geo.size.width }
                    .onChange(of: geo.size.width) { width = geo.size.width }
            }
        }
        .overlay(alignment: .leading) {
            RowArrow(direction: -1, visible: hovering && index > 0) { step(-1) }
        }
        .overlay(alignment: .trailing) {
            RowArrow(direction: 1, visible: hovering && index + pageSize < items.count) { step(1) }
        }
        .onHover { hovering = $0 }
        .animation(.easeInOut(duration: 0.2), value: hovering)
    }

    private func step(_ direction: Int) {
        guard !items.isEmpty else { return }
        let target = min(max(index + direction * pageSize, 0), items.count - 1)
        withAnimation(.spring(response: 0.5, dampingFraction: 0.9)) { position = items[target].id }
    }
}

/// Round arrow button at the edge of a row or hero.
struct RowArrow: View {
    let direction: Int
    var visible = true
    var size: CGFloat = 40
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: direction < 0 ? "chevron.left" : "chevron.right")
                .font(.system(size: size * 0.38, weight: .bold))
                .foregroundStyle(Theme.text)
                .frame(width: size, height: size)
                .background(.regularMaterial, in: Circle())
                .overlay(Circle().strokeBorder(Theme.text.opacity(0.08), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.2), radius: 8, y: 3)
                .scaleEffect(hovering ? 1.08 : 1)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .opacity(visible ? 1 : 0)
        .allowsHitTesting(visible)
        .padding(.horizontal, 6)
        .help(direction < 0 ? "Back" : "Next")
        .animation(.spring(response: 0.25, dampingFraction: 0.7), value: hovering)
    }
}

// MARK: - Vertical scroll view that follows the controller focus

struct FocusScroll<Content: View>: View {
    @Environment(ControllerManager.self) private var controller
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView { content() }
                .onChange(of: controller.focusedID) { _, id in
                    guard let id else { return }
                    withAnimation(.easeInOut(duration: 0.3)) { proxy.scrollTo(id, anchor: .center) }
                }
        }
    }
}
