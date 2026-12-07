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
               let loaded = await ImageLoader.shared.image(found, maxPixel: 1600) {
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
    /// Extra room left and right, so wide logos don't run into the edges of a flat panel
    var sideInset: CGFloat = 0

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let dark: Bool = colorScheme == .dark
        let fill: Color = dark ? Color.white.opacity(0.045) : Color.black.opacity(0.035)
        let stroke: Color = dark ? Color.white.opacity(0.07) : Color.black.opacity(0.06)
        SystemLogo(system: system, padding: padding)
            .padding(.horizontal, sideInset)
            .background(fill, in: shape)
            .overlay(shape.strokeBorder(stroke, lineWidth: 0.5))
    }
}

// MARK: - Game tile

/// Small marks next to a tile's title (3D boxes): achievements and favourite; on hover the play button
/// takes their place – one fixed slot, so nothing in the row moves.
struct TileMarks: View {
    @Environment(UserDataStore.self) private var userData
    @Environment(\.gameActions) private var actions
    let game: Game
    var showPlay = false

    var body: some View {
        ZStack(alignment: .trailing) {
            HStack(spacing: 8) {
                if let b = AchievementService.shared.badge(for: game), b.1 > 0, b.0 > 0 {
                    Image(systemName: "trophy.fill")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(b.0 >= b.1 ? Color(red: 1, green: 0.8, blue: 0.3) : Theme.secondaryText)
                        .help("\(b.0) of \(b.1) achievements")
                }
                if userData.isFavorite(game.id) {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.calm ? Theme.accent : Color.pink)
                }
            }
            .opacity(showPlay ? 0 : 1)
            Button { actions.play(game) } label: {
                Image(systemName: "play.fill")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Color.white)
                    .frame(width: 26, height: 26)
                    .background(Theme.accent, in: Circle())
            }
            .buttonStyle(.plain)
            .help("Play")
            .opacity(showPlay ? 1 : 0)
            .allowsHitTesting(showPlay)
        }
        .frame(minWidth: 26, alignment: .trailing)
        .animation(.easeOut(duration: 0.15), value: showPlay)
    }
}

struct GameTile: View {
    @Environment(UserDataStore.self) private var userData
    @Environment(LibraryStore.self) private var library
    @Environment(\.gameActions) private var actions
    @Environment(ControllerManager.self) private var controller
    let game: Game
    var selected = false
    private var isSelected: Bool { selected || (FocusEngine.shared.active && FocusEngine.shared.focusedID == game.id) }
    var subtitle: String?
    @State private var hovering = false

    var body: some View {
        tileContent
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

    @ViewBuilder private var tileContent: some View {
        if Theme.boxes3D { card } else { classic }
    }

    private var classic: some View {
        VStack(alignment: .leading, spacing: 10) {
            flatCover
            VStack(alignment: .leading, spacing: 2) {
                Text(game.title)
                    .font(Theme.font(15, .semibold))
                    .lineLimit(2)
                Text(subtitle ?? " ")
                    .font(Theme.font(12.5))
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(1)
            }
            .padding(.horizontal, 2)
        }
    }

    /// 3D boxes: every game in the same quiet card – square stage for the box (portrait and landscape boxes
    /// get about the same visual weight), then one tidy text row: title, year · genre, marks on the right.
    private var card: some View {
        let lit: Bool = hovering || isSelected
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return VStack(alignment: .leading, spacing: 0) {
            flatCover
                .padding(.horizontal, 16)
                .padding(.top, 16)
                .padding(.bottom, 6)
            Rectangle().fill(Theme.text.opacity(0.06)).frame(height: 1)
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(game.title)
                        .font(Theme.font(14, .semibold))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                    Text(subtitle ?? " ")
                        .font(Theme.font(12, .medium))
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                TileMarks(game: game, showPlay: lit)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
        }
        .background(shape.fill(Theme.text.opacity(lit ? 0.07 : 0.035)))
        .overlay(shape.strokeBorder(isSelected ? Theme.accent.opacity(0.7) : Theme.text.opacity(lit ? 0.12 : 0.06), lineWidth: 1))
        .clipShape(shape)
        .overlay(alignment: .topTrailing) { ribbon }
    }

    /// Top 100 bookmark, hanging from the top edge, a little in from the right
    @ViewBuilder private var ribbon: some View {
        if let rank = TopRank.rank(of: game, in: library) {
            TopRibbon(rank: rank)
                .padding(.trailing, 16)
                .offset(y: -2)
        }
    }

    private var flatCover: some View {
            // The Top 100 ribbon takes the top right corner – the favorite heart moves to the left then
            let ranked: Bool = TopRank.rank(of: game, in: library) != nil
            return Color.clear
                .aspectRatio(Theme.boxes3D ? 1 : 0.75, contentMode: .fit)
                .overlay { TileFace(game: game, selected: isSelected) }
                .overlay(alignment: ranked ? .topLeading : .topTrailing) {
                    if userData.isFavorite(game.id) && !Theme.boxes3D {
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
                    if (hovering || isSelected) && !Theme.boxes3D {
                        PlayCircleButton { actions.play(game) }
                            .padding(10)
                            .transition(.scale(scale: 0.6).combined(with: .opacity))
                    }
                }
                .overlay(alignment: .bottomLeading) { if !Theme.boxes3D { AchievementTileBadge(game: game) } }
                .overlay(alignment: .topTrailing) { if !Theme.boxes3D { ribbon } }
                .scaleEffect(hovering || isSelected ? (Theme.boxes3D ? 1.03 : 1.1) : 1, anchor: .bottom)
                .shadow(color: .black.opacity((hovering || isSelected) && !Theme.boxes3D ? 0.4 : 0), radius: hovering || isSelected ? 22 : 0, y: hovering ? 14 : 0)
    }
}

/// Cover of a tile: flat card, or a rendered 3D box with themes that ask for it (LayLow v2).
struct TileFace: View {
    let game: Game
    var selected = false

    var body: some View {
        if Theme.boxes3D {
            BoxTile(game: game)
        } else {
            CoverArt(game: game)
                .clipShape(RoundedRectangle(cornerRadius: Theme.tileRadius, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: Theme.tileRadius, style: .continuous)
                        .strokeBorder(selected ? Theme.blue : Color.black.opacity(0.06), lineWidth: selected ? 3 : 0.5)
                }
        }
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
    @Environment(\.pageWidth) private var pageWidth
    let games: [Game]
    @Binding var selection: String?
    @Binding var columns: Int
    var showSystem = false

    /// Same tile size as the rows on the home page, growing with the window
    private var minTile: CGFloat { Theme.layout == .tv ? 190 : PageMetrics(width: pageWidth).tile }
    private var spacing: CGFloat { Theme.layout == .tv ? 32 : (Theme.boxes3D ? 18 : 30) }

    var body: some View {
        grid
    }

    private var grid: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: minTile), spacing: spacing, alignment: .top)],
                  alignment: .leading, spacing: Theme.boxes3D ? 18 : 38) {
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
    @Environment(\.pageWidth) private var pageWidth
    let title: String
    var subtitle: String?
    let games: [Game]

    var body: some View {
        let tile: CGFloat = PageMetrics(width: pageWidth).tile
        VStack(alignment: .leading, spacing: 16) {
            SectionHeader(title: title, subtitle: subtitle)
            PagedRow(items: games, spacing: 24, itemWidth: tile, stretches: true) { game in
                GameTile(game: game)
            }
            .padding(.horizontal, -14)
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
    /// Smallest gap between items – the real gap grows so whole items fill the row edge to edge
    var spacing: CGFloat = 22
    /// Exact width of an item – decides how many fit and how far an arrow pages
    var itemWidth: CGFloat = 170
    var alignment: VerticalAlignment = .top
    var inset: CGFloat = 14
    /// false: tvOS-style row that runs past the edge (TV home)
    var fitsWhole: Bool = true
    /// true: items grow a little so whole items fill the row with the normal gap (items must be flexible)
    var stretches: Bool = false
    @ViewBuilder let content: (Item) -> Content
    @State private var position: Item.ID?
    @State private var width: CGFloat = 800
    @State private var hovering = false
    @Environment(ControllerManager.self) private var controller

    /// Items that fit completely between the insets
    private var visible: Int {
        let room: CGFloat = width - inset * 2
        return max(1, Int((room + spacing) / (itemWidth + spacing)))
    }
    /// Gap that makes the first and last visible item touch the column edges
    private var gap: CGFloat {
        guard fitsWhole, !stretches, visible > 1 else { return spacing }
        let room: CGFloat = width - inset * 2
        let free: CGFloat = room - CGFloat(visible) * itemWidth
        // Whole points only: fractional gaps make the layout settle differently on every pass
        return max(spacing, (free / CGFloat(visible - 1)).rounded(.down))
    }
    /// Width of a stretched item
    private var fitted: CGFloat {
        let room: CGFloat = width - inset * 2
        return max(itemWidth, ((room - CGFloat(visible - 1) * spacing) / CGFloat(visible)).rounded(.down))
    }
    private var pageSize: Int { fitsWhole ? visible : max(1, visible - 1) }
    private var index: Int { items.firstIndex { $0.id == position } ?? 0 }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: alignment, spacing: gap) {
                ForEach(items) { item in
                    if stretches {
                        content(item).frame(width: fitted).id(item.id)
                    } else {
                        content(item).id(item.id)
                    }
                }
            }
            .scrollTargetLayout()
            .padding(.vertical, 28)
        }
        .contentMargins(.horizontal, inset, for: .scrollContent)
        .scrollPosition(id: $position, anchor: .leading)
        .background {
            GeometryReader { geo in
                Color.clear
                    .onAppear { width = geo.size.width.rounded() }
                    .onChange(of: geo.size.width) { _, new in
                        // Only real size changes (no feedback from sub-point jitter)
                        if abs(new - width) >= 1 { width = new.rounded() }
                    }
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
        let last: Int = max(0, items.count - pageSize)
        let target: Int = min(max(index + direction * pageSize, 0), last)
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
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollView { content() }
    }
}

/// A menu entry with AppKit's own check mark (NSMenuItem state). A Label with an SF Symbol "checkmark" was laid out
/// as image + title; in the game bar's shader menu on a fullscreen Retina game long names came out cut in the middle
/// ("CRT Gu…dvanced"). With the native state column AppKit sizes the menu itself.
struct MenuCheck: View {
    let title: String
    let checked: Bool
    let action: () -> Void

    var body: some View {
        Toggle(isOn: Binding(get: { checked }, set: { _ in action() })) {
            Text(title)
        }
    }
}
