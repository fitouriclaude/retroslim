import SwiftUI

// MARK: - Showcase: Cover-Karussell wie eine Bühne

struct ShowcaseHome: View {
    @Environment(ConfigStore.self) private var store
    @Environment(\.gameActions) private var actions
    let data: HomeData
    let sections: [HomeSection]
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
                LazyVStack(alignment: .leading, spacing: 50) {
                    SetupHint()
                    ForEach(sections) { section in
                        switch section {
                        case .recent: if !data.recent.isEmpty { Shelf(title: Theme.title("Weiterspielen"), games: data.recent) }
                        case .top100: TopTeaser()
                        case .systems: if !data.systems.isEmpty { SystemLogoStrip(systems: data.systems, counts: data.counts) }
                        case .favorites: if !data.favorites.isEmpty { Shelf(title: Theme.title("Favoriten"), games: data.favorites) }
                        case .discover: if data.discover.count > 4 { Shelf(title: Theme.title("Entdecken"), subtitle: "Jeden Tag eine neue Auswahl.", games: data.discover) }
                        case .homebrew: HomebrewTeaser()
                        case .news: NewsTeaser()
                        }
                    }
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
            CoverArt(game: game, style: .glow)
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
