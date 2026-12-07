import SwiftUI

/// Filters of a game list next to the alphabet bar's favorites heart: genre, decade and played/never played.
/// Genres from Wikidata are many and wordy (“Association football video game”), so they are folded into a
/// handful of familiar groups; a game can sit in more than one (“Action game, platform game”).
struct GameFilter: Equatable {
    enum Played: String, CaseIterable, Identifiable {
        case any = "All"
        case played = "Played"
        case never = "Never played"
        var id: String { rawValue }
    }

    var genre: String?
    var decade: Int?
    var played: Played = .any

    var isActive: Bool { genre != nil || decade != nil || played != .any }

    /// Familiar groups in menu order; the first keyword hit wins per genre part.
    static let groups: [(name: String, keys: [String])] = [
        ("Platformer", ["platform"]),
        ("Shooter", ["shoot 'em up", "shooter", "shoot-'em-up", "run and gun"]),
        ("Fighting", ["fighting", "wrestling", "boxing", "martial arts"]),
        ("Beat 'em up", ["beat 'em up", "beat-'em-up", "hack and slash"]),
        ("Racing", ["racing", "driving", "vehicular", "kart"]),
        ("Sports", ["sport", "football", "basketball", "hockey", "tennis", "golf", "baseball", "soccer", "volleyball", "skate", "snowboard", "olympic", "bowling", "billiards", "pinball"]),
        ("Role-playing", ["role-playing", "rpg"]),
        ("Adventure", ["adventure", "visual novel", "interactive fiction"]),
        ("Puzzle", ["puzzle", "maze", "tile-matching", "quiz", "trivia"]),
        ("Strategy", ["strategy", "board", "tactic", "simulation", "card"]),
        ("Action", ["action", "arcade"])
    ]

    static func genres(of info: GameInfo?) -> Set<String> {
        guard let raw = info?.genre?.lowercased(), !raw.isEmpty else { return [] }
        var out: Set<String> = []
        for part in raw.split(separator: ",") {
            let p = String(part)
            if let hit = groups.first(where: { g in g.keys.contains { p.contains($0) } }) { out.insert(hit.name) }
        }
        return out.isEmpty ? ["Other"] : out
    }

    static func decade(of info: GameInfo?) -> Int? {
        guard let y = info?.year?.prefix(4), let year = Int(y), year > 1950 else { return nil }
        return year / 10 * 10
    }

    static func decadeName(_ d: Int) -> String { d < 2000 ? "\(d % 100)s" : "\(d)s" }

    @MainActor func matches(_ game: Game, userData: UserDataStore) -> Bool {
        if played != .any {
            let count: Int = userData.stats[game.id]?.playCount ?? 0
            if (played == .played) != (count > 0) { return false }
        }
        guard genre != nil || decade != nil else { return true }
        let info = MetadataService.stored(for: game)
        if let genre, !Self.genres(of: info).contains(genre) { return false }
        if let decade, Self.decade(of: info) != decade { return false }
        return true
    }

    /// Favorites switch plus these filters.
    @MainActor static func apply(_ games: [Game], favoritesOnly: Bool, filter: GameFilter, userData: UserDataStore) -> [Game] {
        guard favoritesOnly || filter.isActive else { return games }
        return games.filter { (!favoritesOnly || userData.isFavorite($0.id)) && filter.matches($0, userData: userData) }
    }
}

/// Row of quiet pills: Genre, Year, Played, the favorites heart and “Clear”. Menus list only what the
/// list really has, with counts; an active pill takes the accent colour and names its choice.
struct GameFilterBar: View {
    /// Short lists need no filters
    static let threshold = 12
    let games: [Game]
    let model: AlphabetModel
    var showFavorites = true
    @Environment(UserDataStore.self) private var userData

    var body: some View {
        let options = Options(games)
        let filter = model.filter
        HStack(spacing: 8) {
            Menu {
                pick("All genres", selected: filter.genre == nil) { model.filter.genre = nil }
                Divider()
                ForEach(options.genres, id: \.name) { g in
                    pick("\(g.name)  \(g.count)", selected: filter.genre == g.name) { model.filter.genre = g.name }
                }
            } label: {
                pill(filter.genre ?? "Genre", icon: "square.grid.2x2", on: filter.genre != nil)
            }
            .disabled(options.genres.isEmpty)
            Menu {
                pick("All years", selected: filter.decade == nil) { model.filter.decade = nil }
                Divider()
                ForEach(options.decades, id: \.decade) { d in
                    pick("\(GameFilter.decadeName(d.decade))  \(d.count)", selected: filter.decade == d.decade) { model.filter.decade = d.decade }
                }
            } label: {
                pill(filter.decade.map(GameFilter.decadeName) ?? "Year", icon: "calendar", on: filter.decade != nil)
            }
            .disabled(options.decades.isEmpty)
            Menu {
                ForEach(GameFilter.Played.allCases) { p in
                    pick(p.rawValue, selected: filter.played == p) { model.filter.played = p }
                }
            } label: {
                pill(filter.played == .any ? "Played" : filter.played.rawValue, icon: "gamecontroller", on: filter.played != .any)
            }
            if showFavorites {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { model.favoritesOnly.toggle() }
                } label: {
                    pill("Favorites", icon: model.favoritesOnly ? "heart.fill" : "heart", on: model.favoritesOnly, chevron: false)
                }
                .buttonStyle(.plain)
                .controllerFocusable()
            }
            if filter.isActive || model.favoritesOnly {
                Button("Clear") {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        model.filter = GameFilter()
                        model.favoritesOnly = false
                    }
                }
                .buttonStyle(.plain)
                .font(Theme.font(13, .medium))
                .foregroundStyle(Theme.secondaryText)
                .padding(.horizontal, 6)
                .transition(.opacity)
            }
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .animation(.easeInOut(duration: 0.2), value: model.filter)
    }

    private func pick(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2)) { action() }
        } label: {
            if selected { Label(title, systemImage: "checkmark") } else { Text(title) }
        }
    }

    private func pill(_ title: String, icon: String, on: Bool, chevron: Bool = true) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon).font(.system(size: 11, weight: .semibold))
            Text(title).lineLimit(1)
            if chevron { Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).opacity(0.6) }
        }
        .font(Theme.font(13, .medium))
        .padding(.horizontal, 13)
        .padding(.vertical, 7)
        .foregroundStyle(on ? Color.white : Theme.text)
        .background(on ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Theme.text.opacity(0.05)), in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.text.opacity(on ? 0 : 0.08), lineWidth: 1))
        .contentShape(Capsule())
    }

    /// What the list offers: genre groups and decades with counts.
    private struct Options {
        var genres: [(name: String, count: Int)] = []
        var decades: [(decade: Int, count: Int)] = []

        init(_ games: [Game]) {
            var g: [String: Int] = [:]
            var d: [Int: Int] = [:]
            for game in games {
                let info = MetadataService.stored(for: game)
                for name in GameFilter.genres(of: info) { g[name, default: 0] += 1 }
                if let dec = GameFilter.decade(of: info) { d[dec, default: 0] += 1 }
            }
            let order: [String] = GameFilter.groups.map(\.name) + ["Other"]
            genres = order.compactMap { name in g[name].map { (name, $0) } }
            decades = d.keys.sorted().map { ($0, d[$0] ?? 0) }
        }
    }
}

/// Nothing left after filtering: say why and offer the way back.
struct FilterEmpty: View {
    let model: AlphabetModel

    var body: some View {
        let onlyFavorites: Bool = model.favoritesOnly && !model.filter.isActive
        VStack(spacing: 10) {
            Image(systemName: onlyFavorites ? "heart" : "line.3.horizontal.decrease.circle")
                .font(.system(size: 34, weight: .light)).foregroundStyle(Theme.secondaryText)
            Text(onlyFavorites ? "No favorites here yet" : "No games match these filters").font(.system(size: 20, weight: .bold))
            Button(onlyFavorites ? "Show all games" : "Clear filters") {
                withAnimation(.easeInOut(duration: 0.2)) {
                    model.filter = GameFilter()
                    model.favoritesOnly = false
                }
            }
            .buttonStyle(PillButtonStyle(prominent: false))
        }
        .frame(maxWidth: .infinity)
        .padding(50)
    }
}
