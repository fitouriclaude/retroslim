import SwiftUI

// MARK: - Showcase: Cover-Karussell wie eine Bühne

struct ShowcaseHome: View {
    @Environment(ConfigStore.self) private var store
    @Environment(\.gameActions) private var actions
    let data: HomeData
    @State private var index = 0

    private var games: [Game] { data.carousel }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 50) {
                if games.isEmpty {
                    if data.hasScanned { EmptyLibraryCard() }
                } else {
                    stage
                }
                VStack(alignment: .leading, spacing: 50) {
                    SetupHint()
                    if !data.recent.isEmpty { Shelf(title: Theme.title("Weiterspielen"), games: data.recent) }
                    TopTeaser()
                    if !data.systems.isEmpty { SystemLogoStrip(systems: data.systems, counts: data.counts) }
                    if !data.favorites.isEmpty { Shelf(title: Theme.title("Favoriten"), games: data.favorites) }
                    if data.discover.count > 4 { Shelf(title: Theme.title("Entdecken"), subtitle: "Jeden Tag eine neue Auswahl.", games: data.discover) }
                    HomebrewTeaser()
                    NewsTeaser()
                }
                .padding(.horizontal, 44)
            }
            .padding(.bottom, 60)
            .frame(maxWidth: 1500)
            .frame(maxWidth: .infinity)
        }
        .themePage()
    }

    private var current: Game { games[min(index, games.count - 1)] }

    private var stage: some View {
        let game = current
        let system = store.system(game.systemId)
        return VStack(spacing: 26) {
            GeometryReader { geo in
                let width = geo.size.width
                let spread = Double(min(120, width / 11))
                ZStack {
                    ForEach(Array(games.enumerated()), id: \.element.id) { offset, item in
                        let distance = Double(offset - index)
                        if abs(distance) <= 4 {
                            CarouselCover(game: item, focused: distance == 0)
                                .frame(width: 250, height: 333)
                                .rotation3DEffect(.degrees(distance == 0 ? 0 : (distance > 0 ? -48 : 48)), axis: (0, 1, 0), perspective: 0.6)
                                .scaleEffect(distance == 0 ? 1 : 0.78)
                                .offset(x: CGFloat(Self.carouselOffset(distance, spread: spread)))
                                .zIndex(10 - abs(distance))
                                .opacity(abs(distance) > 3 ? 0 : 1)
                                .onTapGesture {
                                    if distance == 0 { actions.details(item) } else { withAnimation(.spring(response: 0.5, dampingFraction: 0.85)) { index = offset } }
                                }
                        }
                    }
                }
                .frame(width: width, height: geo.size.height)
            }
            .frame(height: 380)

            VStack(spacing: 10) {
                Text(game.title)
                    .font(Theme.hero(40))
                    .tracking(-0.6)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                    .id("title-\(game.id)")
                    .transition(.opacity)
                Text(subtitle(game, system))
                    .font(Theme.font(16, .medium))
                    .foregroundStyle(Theme.secondaryText)
                HStack(spacing: 12) {
                    Button { step(-1) } label: { Image(systemName: "chevron.left").frame(width: 18) }
                        .buttonStyle(PillButtonStyle(prominent: false, large: true))
                        .disabled(index == 0)
                    Button { actions.play(game) } label: { Label("Spielen", systemImage: "play.fill") }
                        .buttonStyle(PillButtonStyle(large: true))
                    Button { actions.details(game) } label: { Text("Details") }
                        .buttonStyle(PillButtonStyle(prominent: false, large: true))
                    Button { step(1) } label: { Image(systemName: "chevron.right").frame(width: 18) }
                        .buttonStyle(PillButtonStyle(prominent: false, large: true))
                        .disabled(index >= games.count - 1)
                }
                .padding(.top, 8)
            }
            .padding(.horizontal, 44)
        }
        .padding(.top, 36)
        .padding(.bottom, 10)
        .background {
            // Lichtschein in der Farbe des Covers
            CoverArt(game: game, style: .plain)
                .blur(radius: 90)
                .opacity(0.45)
                .scaleEffect(1.2)
                .mask(LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom))
                .id("glow-\(game.id)")
                .transition(.opacity)
                .allowsHitTesting(false)
        }
        .animation(.easeInOut(duration: 0.45), value: index)
        .onChange(of: games.map(\.id)) { index = min(index, max(games.count - 1, 0)) }
    }

    static func carouselOffset(_ distance: Double, spread: Double) -> Double {
        guard distance != 0 else { return 0 }
        let side: Double = distance > 0 ? 1 : -1
        return side * (150 + (abs(distance) - 1) * spread)
    }

    private func step(_ delta: Int) {
        withAnimation(.spring(response: 0.5, dampingFraction: 0.85)) {
            index = min(max(index + delta, 0), games.count - 1)
        }
    }

    private func subtitle(_ game: Game, _ system: SystemConfig?) -> String {
        var parts = [system?.name ?? ""]
        if let info = MetadataService.stored(for: game) {
            if let year = info.year { parts.append(year) }
            if let genre = info.genre { parts.append(genre) }
        }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

private struct CarouselCover: View {
    let game: Game
    let focused: Bool

    var body: some View {
        CoverArt(game: game, style: .plain)
            .clipShape(RoundedRectangle(cornerRadius: max(Theme.cornerRadius - 4, 3), style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: max(Theme.cornerRadius - 4, 3), style: .continuous)
                .strokeBorder(focused ? Theme.accent.opacity(Theme.effect == .vaporwave ? 0.9 : 0) : .white.opacity(0.08), lineWidth: 2))
            .shadow(color: focused ? Theme.accent.opacity(Theme.effect == .none ? 0.2 : 0.55) : .black.opacity(0.4), radius: focused ? 30 : 14, y: 12)
            // Spiegelung auf dem Boden
            .background(alignment: .bottom) {
                CoverArt(game: game, style: .plain)
                    .scaleEffect(x: 1, y: -1)
                    .opacity(0.18)
                    .mask(LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .center))
                    .offset(y: 340)
                    .allowsHitTesting(false)
            }
    }
}

// MARK: - TV: große Bühne, Reihen zum Durchblättern

struct TVHome: View {
    @Environment(ConfigStore.self) private var store
    @Environment(LibraryStore.self) private var library
    @Environment(\.gameActions) private var actions
    let data: HomeData
    @State private var focus: Game?

    private var stageGame: Game? { focus ?? data.featured.first }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 36) {
                if let game = stageGame {
                    stage(game)
                } else if data.hasScanned {
                    EmptyLibraryCard().padding(.horizontal, 50).padding(.top, 40)
                }
                SetupHint().padding(.horizontal, 50)
                VStack(alignment: .leading, spacing: 34) {
                    if !data.recent.isEmpty { row(Theme.title("Weiterspielen"), data.recent) }
                    if !data.favorites.isEmpty { row(Theme.title("Favoriten"), data.favorites) }
                    if !data.topOwned.isEmpty { row(Theme.title("Klassiker aus den Top 100"), data.topOwned) }
                    ForEach(data.systems) { system in
                        row(Theme.title(system.name), Array((library.games[system.id] ?? []).prefix(24)), system: system)
                    }
                    HomebrewTeaser().padding(.horizontal, 50)
                    NewsTeaser().padding(.horizontal, 50)
                }
                .padding(.bottom, 60)
            }
        }
        .themePage()
    }

    private func stage(_ game: Game) -> some View {
        let system = store.system(game.systemId)
        // Feste Bühnenhöhe: Hintergrund und Text werden in diese Fläche gelegt, nichts kann sie vergrößern
        return Color.clear
            .frame(maxWidth: .infinity)
            .frame(height: 500)
            .background {
            ZStack {
                Color.black
                CoverArt(game: game, style: .plain)
                    .blur(radius: 40)
                    .opacity(0.7)
                    .scaleEffect(1.3)
                HStack {
                    Spacer()
                    GameArt(game: game, kind: .snap)
                        .frame(width: 560, height: 500)
                        .mask(LinearGradient(colors: [.clear, .black, .black], startPoint: .leading, endPoint: .trailing))
                        .opacity(0.9)
                }
                LinearGradient(colors: [.black.opacity(0.85), .black.opacity(0.2), .clear], startPoint: .leading, endPoint: .trailing)
                LinearGradient(colors: [.clear, Theme.page], startPoint: UnitPoint(x: 0.5, y: 0.65), endPoint: .bottom)
            }
            .id("stage-\(game.id)")
            .transition(.opacity)
            }
            .overlay(alignment: .bottomLeading) {
            VStack(alignment: .leading, spacing: 12) {
                if Theme.effect == .arcade {
                    BlinkingText(text: "PRESS START").font(Theme.font(14, .bold)).foregroundStyle(Theme.accent)
                } else {
                    Text((system?.name ?? "").uppercased()).font(Theme.eyebrow).tracking(1).foregroundStyle(.white.opacity(0.7))
                }
                Text(Theme.title(game.title))
                    .font(Theme.hero(52))
                    .tracking(-0.8)
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .minimumScaleFactor(0.5)
                    .shadow(color: Theme.effect == .arcade ? Theme.accent2.opacity(0.8) : .clear, radius: 12)
                if let info = MetadataService.stored(for: game) {
                    Text([info.year, info.genre, info.developer].compactMap { $0 }.joined(separator: " · "))
                        .font(Theme.font(17, .medium))
                        .foregroundStyle(.white.opacity(0.75))
                    if let summary = info.summary {
                        Text(summary)
                            .font(Theme.font(15))
                            .foregroundStyle(.white.opacity(0.7))
                            .lineLimit(3)
                            .frame(maxWidth: 560, alignment: .leading)
                    }
                }
                HStack(spacing: 12) {
                    Button { actions.play(game) } label: { Label("Spielen", systemImage: "play.fill") }
                        .buttonStyle(PillButtonStyle(large: true))
                    Button { actions.details(game) } label: { Text("Mehr") }
                        .buttonStyle(WhitePillStyle())
                }
                .padding(.top, 6)
            }
            .padding(.horizontal, 50)
            .padding(.bottom, 40)
            .id("stage-text-\(game.id)")
            .transition(.opacity.combined(with: .offset(y: 10)))
            }
            .clipped()
            .overlay(alignment: .leading) {
                RowArrow(direction: -1, visible: data.featured.count > 1) { stepStage(-1, from: game) }
            }
            .overlay(alignment: .trailing) {
                RowArrow(direction: 1, visible: data.featured.count > 1) { stepStage(1, from: game) }
            }
        .animation(.easeInOut(duration: 0.4), value: game.id)
    }

    /// Bühne mit den Pfeilen durch die Auswahl blättern.
    private func stepStage(_ delta: Int, from game: Game) {
        let list = data.featured
        guard !list.isEmpty else { return }
        let current = list.firstIndex(of: game) ?? 0
        withAnimation(.easeInOut(duration: 0.4)) { focus = list[(current + delta + list.count) % list.count] }
    }

    private func row(_ title: String, _ games: [Game], system: SystemConfig? = nil) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .lastTextBaseline) {
                Text(title).font(Theme.font(24, .bold))
                if let system {
                    Button { actions.openSystem(system.id) } label: {
                        Text("Alle \(data.counts[system.id] ?? 0)").font(Theme.font(14, .semibold))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.secondaryText)
                }
            }
            .padding(.horizontal, 50)
            PagedRow(items: games, spacing: 26, itemWidth: 168, inset: 50) { game in
                TVTile(game: game, focused: focus == game) { hovering in
                    if hovering { withAnimation(.easeInOut(duration: 0.3)) { focus = game } }
                }
                .padding(.vertical, 8)
            }
        }
    }
}

/// Kachel mit tvOS-artigem Fokus: wächst, hebt sich ab, leuchtet.
private struct TVTile: View {
    @Environment(\.gameActions) private var actions
    let game: Game
    let focused: Bool
    let onHover: (Bool) -> Void
    @State private var hovering = false

    var body: some View {
        CoverArt(game: game)
            .frame(width: 168, height: 224)
            .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                .strokeBorder(hovering ? Theme.accent : .clear, lineWidth: Theme.effect == .arcade ? 3 : 0))
            .overlay(alignment: .bottomTrailing) {
                if hovering { PlayCircleButton { actions.play(game) }.padding(10).transition(.scale.combined(with: .opacity)) }
            }
            .scaleEffect(hovering ? 1.1 : 1)
            .shadow(color: hovering ? (Theme.effect == .arcade ? Theme.accent.opacity(0.6) : .black.opacity(0.55)) : .black.opacity(0.25),
                    radius: hovering ? 24 : 8, y: hovering ? 16 : 4)
            .zIndex(hovering ? 1 : 0)
            .animation(.spring(response: 0.3, dampingFraction: 0.75), value: hovering)
            .onHover { hovering = $0; onHover($0) }
            .onTapGesture(count: 2) { actions.play(game) }
            .onTapGesture { actions.details(game) }
            .contextMenu { GameContextMenu(game: game) }
            .help(game.title)
    }
}

/// Blinkender Schriftzug (Arcade).
struct BlinkingText: View {
    let text: String
    @State private var visible = true

    var body: some View {
        Text(text)
            .opacity(visible ? 1 : 0.15)
            .task {
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(650))
                    visible.toggle()
                }
            }
    }
}

// MARK: - Kompakt: Listen statt Kacheln

struct CompactHome: View {
    @Environment(ConfigStore.self) private var store
    @Environment(UserDataStore.self) private var userData
    @Environment(\.gameActions) private var actions
    let data: HomeData

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 30) {
                header
                SetupHint()
                HStack(alignment: .top, spacing: 24) {
                    panel(Theme.title("Weiterspielen"), games: Array(data.recent.prefix(8)), empty: "Noch nichts gespielt.")
                    panel(Theme.title("Favoriten"), games: Array(data.favorites.prefix(8)), empty: "Noch keine Favoriten.")
                }
                systemsTable
                if !data.discover.isEmpty {
                    panel(Theme.title("Entdecken"), games: Array(data.discover.prefix(10)), empty: "")
                }
                if data.total == 0 && data.hasScanned { EmptyLibraryCard() }
                HomebrewTeaser()
                NewsTeaser()
            }
            .padding(.horizontal, 36)
            .padding(.vertical, 28)
            .frame(maxWidth: 1300, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .themePage()
    }

    private var header: some View {
        HStack(alignment: .lastTextBaseline, spacing: 28) {
            Text(Theme.title("Bibliothek")).font(Theme.hero(34)).tracking(-0.5)
            stat("\(data.total.formatted())", "Spiele")
            stat("\(data.systems.count)", "Systeme")
            stat(UserDataStore.formatPlaytime(userData.stats.values.reduce(0) { $0 + $1.playSeconds }), "gespielt")
            stat("\(data.favorites.count)", "Favoriten")
            Spacer()
        }
    }

    private func stat(_ value: String, _ label: String) -> some View {
        HStack(alignment: .lastTextBaseline, spacing: 5) {
            Text(value).font(Theme.font(20, .semibold)).monospacedDigit()
            Text(label).font(Theme.font(13)).foregroundStyle(Theme.secondaryText)
        }
    }

    private func panel(_ title: String, games: [Game], empty: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(Theme.font(15, .bold)).foregroundStyle(Theme.secondaryText)
            VStack(spacing: 0) {
                if games.isEmpty {
                    Text(empty).foregroundStyle(Theme.secondaryText).frame(maxWidth: .infinity, alignment: .leading).padding(14)
                }
                ForEach(games) { game in
                    GameRow(game: game, isSelected: false, showSystem: true)
                    if game != games.last { Divider().padding(.leading, 60) }
                }
            }
            .card()
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private var systemsTable: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(Theme.title("Systeme")).font(Theme.font(15, .bold)).foregroundStyle(Theme.secondaryText)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 12)], spacing: 12) {
                ForEach(data.systems) { system in
                    Button { actions.openSystem(system.id) } label: {
                        HStack(spacing: 12) {
                            SystemLogoPanel(system: system, radius: 6, padding: 5)
                                .frame(width: 70, height: 40)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(system.name).font(Theme.font(14, .semibold)).lineLimit(1)
                                Text("\(data.counts[system.id] ?? 0) Spiele · \(store.config.emulators[system.emulator]?.name ?? system.emulator)")
                                    .font(Theme.font(12)).foregroundStyle(Theme.secondaryText).lineLimit(1)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Theme.secondaryText)
                        }
                        .padding(10)
                        .contentShape(Rectangle())
                        .card()
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

// MARK: - Listenzeile (Kompakt-Aufbau)

struct GameRow: View {
    @Environment(ConfigStore.self) private var store
    @Environment(UserDataStore.self) private var userData
    @Environment(EnrichmentService.self) private var enrichment
    @Environment(\.gameActions) private var actions
    let game: Game
    var isSelected: Bool
    var showSystem = false
    @State private var hovering = false

    var body: some View {
        _ = enrichment.revision
        let info = MetadataService.stored(for: game)
        let stats = userData.stats[game.id]
        return HStack(spacing: 14) {
            CoverArt(game: game, compact: true)
                .frame(width: 36, height: 48)
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(game.title).font(Theme.font(14, .semibold)).lineLimit(1)
                    if userData.isFavorite(game.id) {
                        Image(systemName: "heart.fill").font(.system(size: 9)).foregroundStyle(.pink)
                    }
                }
                Text([showSystem ? store.system(game.systemId)?.name : nil, info?.genre, info?.developer].compactMap { $0 }.joined(separator: " · "))
                    .font(Theme.font(12))
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(1)
            }
            Spacer(minLength: 10)
            Text(info?.year ?? "")
                .font(Theme.font(12)).foregroundStyle(Theme.secondaryText).monospacedDigit()
                .frame(width: 44, alignment: .trailing)
            Text(stats.map { $0.playSeconds > 0 ? UserDataStore.formatPlaytime($0.playSeconds) : "" } ?? "")
                .font(Theme.font(12)).foregroundStyle(Theme.secondaryText).monospacedDigit()
                .lineLimit(1)
                .fixedSize()
                .frame(minWidth: 70, alignment: .trailing)
            PlayCircleButton(size: 28) { actions.play(game) }
                .opacity(hovering || isSelected ? 1 : 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(isSelected ? Theme.accent.opacity(0.16) : (hovering ? Theme.text.opacity(0.05) : .clear),
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(count: 2) { actions.play(game) }
        .onTapGesture { actions.details(game) }
        .contextMenu { GameContextMenu(game: game) }
        .help(game.fileName)
    }
}

/// Liste aller Spiele einer Seite (Kompakt-Aufbau statt Raster).
struct GameList: View {
    let games: [Game]
    @Binding var selection: String?
    var showSystem = false

    var body: some View {
        LazyVStack(spacing: 2) {
            ForEach(games) { game in
                GameRow(game: game, isSelected: game.id == selection, showSystem: showSystem)
                    .id(game.id)
            }
        }
        .padding(6)
        .card()
    }
}

// MARK: - Logo-Leiste der Systeme (Showcase)

struct SystemLogoStrip: View {
    @Environment(\.gameActions) private var actions
    let systems: [SystemConfig]
    let counts: [String: Int]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: Theme.title("Systeme"))
            PagedRow(items: systems, spacing: 18, itemWidth: 190) { system in
                LogoTile(system: system, count: counts[system.id] ?? 0) { actions.openSystem(system.id) }
            }
            .padding(.horizontal, -4)
        }
    }
}

private struct LogoTile: View {
    let system: SystemConfig
    let count: Int
    let open: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: open) {
            VStack(spacing: 8) {
                SystemLogoPanel(system: system, radius: max(Theme.cornerRadius - 6, 3), padding: 16)
                    .frame(width: 190, height: 100)
                    .shadow(color: hovering ? Theme.accent.opacity(0.45) : Theme.shadow, radius: hovering ? 18 : 8, y: 5)
                Text("\(count) Spiele").font(Theme.font(12, .medium)).foregroundStyle(Theme.secondaryText)
            }
            .scaleEffect(hovering ? 1.04 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.8), value: hovering)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}
