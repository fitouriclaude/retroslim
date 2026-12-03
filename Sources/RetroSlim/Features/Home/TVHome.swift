import AppKit
import SwiftUI

// MARK: - TV mode: big cinema stage, calm rows like on Apple TV

struct TVHome: View {
    @Environment(LibraryStore.self) private var library
    @Environment(\.gameActions) private var actions
    let data: HomeData
    let sections: [HomeSection]

    static let inset: CGFloat = 56

    var body: some View {
        FocusScroll {
            LazyVStack(alignment: .leading, spacing: 46) {
                if !data.featured.isEmpty {
                    TVStage(games: data.featured)
                } else if data.hasScanned {
                    EmptyLibraryCard().padding(.horizontal, Self.inset).padding(.top, 40)
                }
                SetupHint().padding(.horizontal, Self.inset)
                ForEach(sections) { section in
                    content(section)
                }
            }
            .padding(.bottom, 80)
        }
        .themePage()
    }

    @ViewBuilder
    private func content(_ section: HomeSection) -> some View {
        switch section {
        case .recent:
            if !data.recent.isEmpty {
                TVRow(title: Theme.title("Continue playing"), items: data.recent, itemWidth: 352) { TVWideCard(game: $0) }
            }
        case .top100:
            if !data.topOwned.isEmpty {
                TVRow(title: Theme.title("Classics from the Top 100"), items: data.topOwned, action: ("Top 100", actions.openTop)) { TVPoster(game: $0) }
            } else {
                TopTeaser().padding(.horizontal, Self.inset)
            }
        case .favorites:
            if !data.favorites.isEmpty {
                TVRow(title: Theme.title("Favorites"), items: data.favorites) { TVPoster(game: $0) }
            }
        case .systems:
            if !data.systems.isEmpty {
                TVRow(title: Theme.title("Systems"), items: data.systems, itemWidth: 236) { system in
                    TVSystemTile(system: system, count: data.counts[system.id] ?? 0)
                }
                ForEach(data.systems) { system in
                    let games = Array((library.games[system.id] ?? []).prefix(24))
                    if !games.isEmpty {
                        TVRow(title: Theme.title(system.name), items: games,
                              action: ("All \(data.counts[system.id] ?? 0)", { actions.openSystem(system.id) })) { TVPoster(game: $0) }
                    }
                }
            }
        case .discover:
            if data.discover.count > 4 {
                TVRow(title: Theme.title("Discover"), items: data.discover) { TVPoster(game: $0) }
            }
        case .homebrew:
            HomebrewTeaser().padding(.horizontal, Self.inset)
        case .news:
            NewsTeaser().padding(.horizontal, Self.inset)
        case .achievements:
            RecentAchievementsShelf().padding(.horizontal, Self.inset)
        }
    }
}

// MARK: - Stage

/// Full-width stage with screenshot, gentle camera zoom, console logo and page dots.
private struct TVStage: View {
    @Environment(ConfigStore.self) private var store
    @Environment(UserDataStore.self) private var userData
    @Environment(\.gameActions) private var actions
    let games: [Game]
    @State private var index = 0
    @State private var hovering = false
    @State private var zoom = false

    private var game: Game { games[min(index, games.count - 1)] }

    var body: some View {
        let game = game
        let system = store.system(game.systemId)
        let info = MetadataService.stored(for: game)
        Color.clear
            .frame(maxWidth: .infinity)
            .containerRelativeFrame(.vertical) { height, _ in min(max(height * 0.68, 540), 780) }
            .background { background(game) }
            .overlay(alignment: .bottomLeading) { details(game, system: system, info: info) }
            .overlay(alignment: .bottomTrailing) { pageDots.padding(.trailing, TVHome.inset).padding(.bottom, 52) }
            .overlay(alignment: .leading) {
                RowArrow(direction: -1, visible: hovering && games.count > 1, size: 46) { step(-1) }.padding(.leading, 8)
            }
            .overlay(alignment: .trailing) {
                RowArrow(direction: 1, visible: hovering && games.count > 1, size: 46) { step(1) }.padding(.trailing, 8)
            }
            .clipped()
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
            .animation(.easeInOut(duration: 0.6), value: game.id)
            .animation(.easeOut(duration: 0.25), value: hovering)
            .task(id: games.map(\.id)) {
                index = min(index, max(games.count - 1, 0))
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(9))
                    if Task.isCancelled { break }
                    if !hovering && games.count > 1 { step(1) }
                }
            }
    }

    private func background(_ game: Game) -> some View {
        // Fixed area from the stage: the image must not enlarge it (otherwise the transition slips at the bottom)
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            ZStack {
                Theme.page
                // The cover's glow as base light
                CoverArt(game: game, style: .glow)
                    .opacity(0.55)
                    .scaleEffect(1.25)
                    .frame(width: w, height: h)
                // Screenshot on the right, pixel-perfect, with a slow camera zoom
                StageArt(game: game)
                    .frame(width: w * 0.68, height: h)
                    .scaleEffect(zoom ? 1.07 : 1, anchor: .center)
                    .clipped()
                    .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.38)],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(width: w, height: h, alignment: .trailing)
                // Readability on the left and a soft transition into the page
                LinearGradient(stops: [.init(color: .black.opacity(0.82), location: 0), .init(color: .black.opacity(0.35), location: 0.45),
                                       .init(color: .clear, location: 0.75)], startPoint: .leading, endPoint: .trailing)
                LinearGradient(stops: [.init(color: .clear, location: 0.5), .init(color: Theme.page.opacity(0.7), location: 0.82),
                                       .init(color: Theme.page, location: 1)], startPoint: .top, endPoint: .bottom)
            }
            .frame(width: w, height: h)
            .clipped()
        }
        .id("tv-bg-\(game.id)")
        .transition(.opacity)
        .allowsHitTesting(false)
        .onAppear {
            zoom = false
            withAnimation(.linear(duration: 14)) { zoom = true }
        }
    }

    private func details(_ game: Game, system: SystemConfig?, info: GameInfo?) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            if let system {
                SystemLogo(system: system, padding: 0)
                    .environment(\.colorScheme, .dark)
                    .frame(width: 150, height: 34)
                    .frame(width: 150, alignment: .leading)
                    .opacity(0.9)
            }
            Text(Theme.title(info?.title ?? game.title))
                .font(Theme.hero(60))
                .tracking(-1.2)
                .foregroundStyle(.white)
                .lineLimit(2)
                .minimumScaleFactor(0.5)
                .shadow(color: .black.opacity(0.35), radius: 16, y: 4)
            let chips = [info?.year, info?.genre, info?.developer].compactMap { $0 }.filter { !$0.isEmpty }
            if !chips.isEmpty {
                HStack(spacing: 8) {
                    ForEach(chips, id: \.self) { chip in
                        Text(chip)
                            .font(Theme.font(13, .semibold))
                            .foregroundStyle(.white.opacity(0.9))
                            .padding(.horizontal, 11).padding(.vertical, 5)
                            .background(.white.opacity(0.12), in: Capsule())
                            .overlay(Capsule().strokeBorder(.white.opacity(0.14), lineWidth: 0.5))
                    }
                }
            }
            if let summary = info?.summary {
                Text(summary)
                    .font(Theme.font(16))
                    .foregroundStyle(.white.opacity(0.78))
                    .lineSpacing(3)
                    .lineLimit(3)
                    .frame(maxWidth: 600, alignment: .leading)
            }
            HStack(spacing: 12) {
                Button { actions.play(game) } label: {
                    Label("Play", systemImage: "play.fill")
                        .font(Theme.font(17, .semibold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 28).padding(.vertical, 13)
                        .background(.white, in: Capsule())
                }
                .buttonStyle(TVPressStyle())
                Button { actions.details(game) } label: { Text("Details") }
                    .buttonStyle(WhitePillStyle())
                Button { userData.toggleFavorite(game.id) } label: {
                    Image(systemName: userData.isFavorite(game.id) ? "heart.fill" : "heart")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(userData.isFavorite(game.id) ? .pink : .white)
                        .frame(width: 48, height: 48)
                        .background(.white.opacity(0.16), in: Circle())
                        .overlay(Circle().strokeBorder(.white.opacity(0.3), lineWidth: 1))
                }
                .buttonStyle(TVPressStyle())
                .help(userData.isFavorite(game.id) ? "Remove from favorites" : "Add to favorites")
            }
            .padding(.top, 4)
        }
        .padding(.horizontal, TVHome.inset)
        .padding(.bottom, 48)
        .id("tv-text-\(game.id)")
        .transition(.opacity.combined(with: .offset(y: 12)))
    }

    private var pageDots: some View {
        HStack(spacing: 7) {
            ForEach(games.indices, id: \.self) { i in
                Button { withAnimation(.easeInOut(duration: 0.6)) { index = i } } label: {
                    Capsule()
                        .fill(.white.opacity(i == index ? 0.95 : 0.35))
                        .frame(width: i == index ? 22 : 7, height: 7)
                        .contentShape(Rectangle().inset(by: -6))
                }
                .buttonStyle(.plain).controllerFocusable()
            }
        }
        .opacity(games.count > 1 ? 1 : 0)
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: index)
    }

    private func step(_ delta: Int) {
        guard !games.isEmpty else { return }
        withAnimation(.easeInOut(duration: 0.6)) { index = (index + delta + games.count) % games.count }
    }
}

/// Screenshot (otherwise title screen, otherwise cover) – filling and pixel-perfect.
private struct StageArt: View {
    @Environment(ConfigStore.self) private var store
    let game: Game
    @State private var image: NSImage?

    var body: some View {
        ZStack {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.none)
                    .aspectRatio(contentMode: .fill)
                    .transition(.opacity)
            } else {
                CoverArt(game: game, style: .plain)
                    .opacity(0.85)
            }
        }
        .clipped()
        .task(id: game.id) {
            image = nil
            guard let system = store.system(game.systemId) else { return }
            for kind in [ArtKind.snap, .title] {
                if let url = await CoverService.shared.artURL(for: game, system: system, kind: kind),
                   let loaded = await ImageLoader.shared.image(url, maxPixel: 1600) {
                    withAnimation(.easeOut(duration: 0.35)) { image = loaded }
                    return
                }
            }
        }
    }
}

// MARK: - Reihen

/// Row with a large heading, aligned with the stage.
private struct TVRow<Item: Identifiable, Content: View>: View {
    let title: String
    let items: [Item]
    var itemWidth: CGFloat = 176
    var action: (String, () -> Void)? = nil
    @ViewBuilder let content: (Item) -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .lastTextBaseline) {
                Text(title).font(Theme.font(26, .bold)).tracking(-0.4)
                Spacer()
                if let action {
                    Button(action: action.1) {
                        HStack(spacing: 4) {
                            Text(action.0)
                            Image(systemName: "chevron.right").font(.system(size: 12, weight: .bold))
                        }
                        .font(Theme.font(15, .semibold))
                    }
                    .buttonStyle(.plain).controllerFocusable()
                    .foregroundStyle(Theme.secondaryText)
                }
            }
            .padding(.horizontal, TVHome.inset)
            PagedRow(items: items, spacing: 28, itemWidth: itemWidth, inset: TVHome.inset) { item in
                content(item).padding(.vertical, 14)
            }
        }
    }
}

/// Portrait tile with tvOS focus: lifts, grows, gets a light sheen.
private struct TVPoster: View {
    @Environment(UserDataStore.self) private var userData
    @Environment(\.gameActions) private var actions
    let game: Game
    @State private var hovering = false
    @Environment(ControllerManager.self) private var controller
    private var active: Bool { hovering || (FocusEngine.shared.active && FocusEngine.shared.focusedID == game.id) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            CoverArt(game: game)
                .frame(width: 176, height: 234)
                .overlay { TVSheen(active: active) }
                .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
                .overlay(alignment: .topTrailing) {
                    if userData.isFavorite(game.id) {
                        Image(systemName: "heart.fill")
                            .font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                            .frame(width: 22, height: 22).background(.pink, in: Circle())
                            .padding(8)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if active { PlayCircleButton { actions.play(game) }.padding(10).transition(.scale.combined(with: .opacity)) }
                }
                .overlay(alignment: .bottomLeading) { AchievementTileBadge(game: game) }
                .scaleEffect(active ? 1.13 : 1)
                .shadow(color: .black.opacity(active ? 0.55 : 0.22), radius: active ? 30 : 8, y: active ? 20 : 4)
            Text(game.title)
                .font(Theme.font(13, .semibold))
                .foregroundStyle(active ? Theme.text : Theme.secondaryText)
                .lineLimit(1)
                .frame(width: 176, alignment: .leading)
                .offset(y: active ? 8 : 0)
        }
        .zIndex(active ? 1 : 0)
        .animation(.spring(response: 0.32, dampingFraction: 0.72), value: active)
        .contentShape(Rectangle())
        .onHover { inside in
            hovering = inside
            if inside { AmbientArt.shared.show(game) }
        }
        .controllerFocusable(id: game.id, ring: false, primary: { actions.details(game) }, secondary: { actions.play(game) },
                             favorite: { userData.toggleFavorite(game.id) })
        .onTapGesture(count: 2) { actions.play(game) }
        .onTapGesture { actions.details(game) }
        .contextMenu { GameContextMenu(game: game) }
        .help(game.title)
    }
}

/// Wide card for continue playing: screenshot, console and when last played.
private struct TVWideCard: View {
    @Environment(ConfigStore.self) private var store
    @Environment(UserDataStore.self) private var userData
    @Environment(\.gameActions) private var actions
    let game: Game
    @State private var hovering = false
    @Environment(ControllerManager.self) private var controller
    private var active: Bool { hovering || (FocusEngine.shared.active && FocusEngine.shared.focusedID == game.id) }

    var body: some View {
        let last = userData.stats[game.id]?.lastPlayed
        VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .bottomLeading) {
                StageArt(game: game)
                    .frame(width: 352, height: 198)
                LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .center, endPoint: .bottom)
                HStack(alignment: .bottom) {
                    Text(game.title)
                        .font(Theme.font(17, .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    if active { PlayCircleButton(size: 34) { actions.play(game) }.transition(.scale.combined(with: .opacity)) }
                }
                .padding(14)
            }
            .frame(width: 352, height: 198)
            .overlay { TVSheen(active: active) }
            .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
            .scaleEffect(active ? 1.09 : 1)
            .shadow(color: .black.opacity(active ? 0.55 : 0.22), radius: active ? 30 : 8, y: active ? 18 : 4)
            HStack(spacing: 6) {
                Text(store.system(game.systemId)?.name ?? "")
                if let last { Text("·"); Text(last.formatted(.relative(presentation: .named))) }
            }
            .font(Theme.font(13, .medium))
            .foregroundStyle(Theme.secondaryText)
            .lineLimit(1)
            .offset(y: active ? 6 : 0)
        }
        .zIndex(active ? 1 : 0)
        .animation(.spring(response: 0.32, dampingFraction: 0.72), value: active)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .controllerFocusable(id: game.id, ring: false, primary: { actions.details(game) }, secondary: { actions.play(game) },
                             favorite: { userData.toggleFavorite(game.id) })
        .onTapGesture(count: 2) { actions.play(game) }
        .onTapGesture { actions.details(game) }
        .contextMenu { GameContextMenu(game: game) }
    }
}

/// Console tile: logo on slightly tinted glass.
private struct TVSystemTile: View {
    @Environment(\.gameActions) private var actions
    let system: SystemConfig
    let count: Int
    @State private var hovering = false

    var body: some View {
        let accent = Color(hex: system.accent, fallback: .gray)
        Button { actions.openSystem(system.id) } label: {
            VStack(alignment: .leading, spacing: 10) {
                ZStack {
                    LinearGradient(colors: [accent.opacity(0.55), accent.opacity(0.12)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    Theme.card.opacity(0.35)
                    SystemLogo(system: system, padding: 26)
                        .environment(\.colorScheme, .dark)
                }
                .frame(width: 236, height: 132)
                .overlay { TVSheen(active: hovering) }
                .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous).strokeBorder(.white.opacity(0.08), lineWidth: 1))
                .scaleEffect(hovering ? 1.1 : 1)
                .shadow(color: hovering ? accent.opacity(0.45) : .black.opacity(0.2), radius: hovering ? 24 : 8, y: hovering ? 14 : 4)
                Text(count == 1 ? "1 game" : "\(count.formatted()) games")
                    .font(Theme.font(13, .medium))
                    .foregroundStyle(Theme.secondaryText)
                    .offset(y: hovering ? 6 : 0)
            }
            .animation(.spring(response: 0.32, dampingFraction: 0.72), value: hovering)
        }
        .buttonStyle(.plain).controllerFocusable()
        .zIndex(hovering ? 1 : 0)
        .onHover { hovering = $0 }
        .help(system.name)
    }
}

/// Light sheen over a focused tile (like tvOS).
private struct TVSheen: View {
    let active: Bool

    var body: some View {
        LinearGradient(stops: [.init(color: .white.opacity(0), location: 0.25), .init(color: .white.opacity(0.22), location: 0.45),
                               .init(color: .white.opacity(0), location: 0.65)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
            .offset(x: active ? 40 : -260, y: active ? 20 : -120)
            .opacity(active ? 1 : 0)
            .animation(.easeOut(duration: 0.6), value: active)
            .allowsHitTesting(false)
    }
}

private struct TVPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        PressBody(configuration: configuration)
    }

    private struct PressBody: View {
        let configuration: ButtonStyleConfiguration
        @State private var hovering = false

        var body: some View {
            configuration.label
                .scaleEffect(configuration.isPressed ? 0.95 : (hovering ? 1.05 : 1))
                .shadow(color: .black.opacity(hovering ? 0.35 : 0), radius: 12, y: 6)
                .animation(.spring(response: 0.25, dampingFraction: 0.7), value: hovering)
                .onHover { hovering = $0 }
                .controllerFocusable(radius: 999)
        }
    }
}
