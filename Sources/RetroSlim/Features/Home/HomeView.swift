import SwiftUI

struct HomeView: View {
    @Environment(ConfigStore.self) private var store
    @Environment(LibraryStore.self) private var library
    @Environment(UserDataStore.self) private var userData
    @Environment(\.gameActions) private var actions
    @AppStorage(HomeSectionOrder.key) private var sectionOrder = ""

    private var allGames: [Game] { library.allGames }
    private var recent: [Game] { userData.recent(from: allGames) }
    private var favorites: [Game] { userData.favorites(from: allGames) }

    /// Täglich wechselnde Auswahl (stabil innerhalb eines Tages).
    private func picks(_ count: Int, salt: Int) -> [Game] {
        let day = Int(Date().timeIntervalSince1970 / 86_400)
        return allGames
            .map { game -> (Game, Int) in (game, (game.id + "\(day)-\(salt)").stableHash & Int.max) }
            .sorted { $0.1 < $1.1 }
            .prefix(count).map { $0.0 }
    }

    /// Hero: zuletzt gespielt, sonst Klassiker aus der Bestenliste, die in der Sammlung sind, sonst Zufall.
    private var featured: [Game] {
        var list = Array(recent.prefix(5))
        if list.count < 5 {
            let owned = TopGames.owned(in: library.games)
            let classics = TopGames.all.compactMap { owned[$0.rank] }.filter { !list.contains($0) }
            list += classics.prefix(5 - list.count)
        }
        if list.count < 5 { list += picks(5 - list.count, salt: 1).filter { !list.contains($0) } }
        return list
    }

    private var systemsWithGames: [SystemConfig] {
        store.config.systems.filter { $0.enabled && !(library.games[$0.id]?.isEmpty ?? true) }
    }

    /// Alles, was die verschiedenen Startseiten-Aufbauten brauchen.
    private var data: HomeData {
        let owned = TopGames.owned(in: library.games)
        var discover = picks(16, salt: 2)
        discover.removeAll { recent.prefix(6).contains($0) }
        return HomeData(recent: recent, favorites: favorites, featured: featured,
                        carousel: carousel, discover: discover,
                        topOwned: TopGames.all.compactMap { owned[$0.rank] },
                        systems: systemsWithGames,
                        counts: library.games.mapValues(\.count),
                        total: allGames.count,
                        hasScanned: library.hasScanned)
    }

    /// Für das Karussell: zuletzt gespielt, Favoriten, Klassiker, Tagesauswahl – ohne Doppelte.
    private var carousel: [Game] {
        var list: [Game] = []
        let owned = TopGames.owned(in: library.games)
        let classics: [Game] = TopGames.all.compactMap { owned[$0.rank] }
        var candidates: [Game] = Array(recent.prefix(4))
        candidates += Array(favorites.prefix(4))
        candidates += Array(classics.prefix(6))
        candidates += picks(8, salt: 3)
        for game in candidates where !list.contains(game) { list.append(game) }
        return Array(list.prefix(15))
    }

    var body: some View {
        switch Theme.layout {
        case .classic: classic
        case .showcase: ShowcaseHome(data: data, sections: HomeSectionOrder.visible(sectionOrder))
        case .tv: TVHome(data: data, sections: HomeSectionOrder.visible(sectionOrder))
        }
    }

    private var classic: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 56) {
                header
                if !featured.isEmpty {
                    HeroBanner(games: featured, eyebrow: recent.isEmpty ? "Aus deiner Sammlung" : "Weiterspielen")
                }
                SetupHint()
                if allGames.isEmpty && library.hasScanned { emptyLibrary }
                ForEach(HomeSectionOrder.visible(sectionOrder)) { section in
                    classicSection(section)
                }
            }
            .padding(.horizontal, 44)
            .padding(.top, 30)
            .padding(.bottom, 60)
            .frame(maxWidth: 1400, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .themePage()
    }

    @ViewBuilder
    private func classicSection(_ section: HomeSection) -> some View {
        switch section {
        case .recent:
            if !recent.isEmpty { Shelf(title: Theme.title("Zuletzt gespielt"), subtitle: "Genau da weitermachen, wo du aufgehört hast.", games: recent) }
        case .top100: TopTeaser()
        case .favorites:
            if !favorites.isEmpty { Shelf(title: Theme.title("Favoriten"), games: favorites) }
        case .systems:
            if !systemsWithGames.isEmpty { systemsSection }
        case .discover:
            if allGames.count > 8 { Shelf(title: Theme.title("Entdecken"), subtitle: "Eine Auswahl aus deiner Sammlung – jeden Tag neu.", games: picks(14, salt: 2)) }
        case .homebrew: HomebrewTeaser()
        case .news: NewsTeaser()
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(greeting)
                .font(Theme.eyebrow)
                .foregroundStyle(Theme.secondaryText)
                .textCase(.uppercase)
            Text(Theme.title("Deine Spiele."))
                .font(Theme.hero(Theme.liquid ? 68 : 56))
                .tracking(-1.2)
                .glassTitle()
            Text(allGames.isEmpty ? "Wähle einen ROM-Ordner, um loszulegen." : "\(allGames.count.formatted()) Titel auf \(systemsWithGames.count) Systemen – bereit zum Spielen.")
                .font(.system(size: 21, weight: .medium))
                .foregroundStyle(Theme.secondaryText)
        }
    }

    private var greeting: String {
        switch Calendar.current.component(.hour, from: Date()) {
        case 5..<12: return "Guten Morgen"
        case 12..<18: return "Guten Tag"
        default: return "Guten Abend"
        }
    }

    private var systemsSection: some View {
        VStack(alignment: .leading, spacing: 18) {
            SectionHeader(title: Theme.title("Systeme"), subtitle: "Deine Sammlung nach Konsole.")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 230, maximum: 320), spacing: 22)], spacing: 22) {
                ForEach(systemsWithGames) { system in
                    SystemCard(system: system, count: library.games[system.id]?.count ?? 0)
                }
            }
        }
    }

    private var emptyLibrary: some View { EmptyLibraryCard() }
}

struct HomeData {
    var recent: [Game]
    var favorites: [Game]
    var featured: [Game]
    var carousel: [Game]
    var discover: [Game]
    var topOwned: [Game]
    var systems: [SystemConfig]
    var counts: [String: Int]
    var total: Int
    var hasScanned: Bool
}

struct EmptyLibraryCard: View {
    @Environment(LibraryStore.self) private var library

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "folder.badge.questionmark").font(.system(size: 44, weight: .light)).foregroundStyle(Theme.secondaryText)
            Text("Keine Spiele gefunden").font(.system(size: 24, weight: .bold))
            Text("Wähle in den Einstellungen einen anderen ROM-Ordner oder lege deine Spiele in Unterordner wie „ps2“ oder „snes“.")
                .multilineTextAlignment(.center)
                .foregroundStyle(Theme.secondaryText)
                .frame(maxWidth: 520)
            if library.unassigned > 0 {
                Text("\(library.unassigned) Dateien konnten keinem System zugeordnet werden.")
                    .font(.callout).foregroundStyle(Theme.secondaryText)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(50)
        .card()
    }
}

// MARK: - Systemkarte

struct SystemCard: View {
    @Environment(\.gameActions) private var actions
    let system: SystemConfig
    let count: Int
    @State private var hovering = false

    var body: some View {
        Button { actions.openSystem(system.id) } label: {
            VStack(alignment: .leading, spacing: 0) {
                SystemLogoPanel(system: system, radius: max(Theme.cornerRadius - 6, 2), padding: 22)
                    .frame(height: 150)
                    .padding([.horizontal, .top], 12)
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(system.name).font(.system(size: 18, weight: .semibold)).foregroundStyle(.primary).lineLimit(1)
                        Text(count == 1 ? "1 Spiel" : "\(count.formatted()) Spiele").font(.system(size: 13)).foregroundStyle(Theme.secondaryText)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.secondaryText.opacity(hovering ? 1 : 0.5))
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 16)
            }
            .card(radius: 22)
            .overlay(alignment: .bottomLeading) {
                Capsule().fill(Color(hex: system.accent, fallback: .gray)).frame(width: 28, height: 3).padding(.leading, 18).padding(.bottom, 8)
            }
            .scaleEffect(hovering ? 1.015 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.8), value: hovering)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

// MARK: - Titelbild

/// Hintergrund des Titelbilds: Systemfarbe mit Farbschein des Covers – bei Darkmeta gedämpft und dunkel.
private struct HeroBackdrop: View {
    let game: Game
    let accent: Color

    var body: some View {
        let glass: Bool = Theme.glass
        // Liquid: Titelbild in der (wählbaren) Akzentfarbe statt Systemfarbe
        let base: Color = Theme.liquid ? Theme.accent : accent
        let top: [Color] = glass ? [Theme.card, Color.black] : [base, Theme.liquid ? Theme.accentDeep : Color.black]
        let shade: [Color] = glass ? [Color.black.opacity(0.2), Color.black.opacity(0.75)]
            : (Theme.liquid ? [Color.black.opacity(0), Color.black.opacity(0.3)] : [Color.black.opacity(0.05), Color.black.opacity(0.7)])
        let glowOpacity: Double = glass ? 0.3 : (Theme.liquid ? 0.35 : 0.65)
        ZStack {
            LinearGradient(colors: top, startPoint: .topLeading, endPoint: .bottomTrailing)
            CoverArt(game: game, style: .glow)
                .opacity(glowOpacity)
                .scaleEffect(1.4)
            LinearGradient(colors: shade, startPoint: .top, endPoint: .bottom)
        }
    }
}

/// Feine Lichtkante um das Titelbild (nur Darkmeta).
private struct HeroGlassEdge: View {
    var body: some View {
        if Theme.glass {
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .strokeBorder(GlassStyle.cardStroke, lineWidth: 0.75)
                .allowsHitTesting(false)
        } else if Theme.liquid {
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .strokeBorder(GlassStyle.liquidStroke, lineWidth: 1.5)
                .allowsHitTesting(false)
        }
    }
}

/// Großes Titelbild im Stil der Apple-Startseite, wechselt automatisch mit weicher Überblendung.
struct HeroBanner: View {
    @Environment(ConfigStore.self) private var store
    @Environment(\.gameActions) private var actions
    let games: [Game]
    let eyebrow: String
    @State private var index = 0
    @State private var hasSnap: [String: Bool] = [:]
    /// Maus auf dem Titelbild: nicht automatisch weiterblättern (sonst wechselt es unter dem Klick)
    @State private var pointerInside = false

    private let height: CGFloat = 420
    private var game: Game { games[min(index, games.count - 1)] }

    var body: some View {
        let system = store.system(game.systemId)
        let accent = Color(hex: system?.accent, fallback: .indigo)
        let showSnap = hasSnap[game.id] == true
        ZStack {
            // Hintergrund: Systemfarbe + unscharfes Cover
            HeroBackdrop(game: game, accent: accent)
            .id("bg-\(game.id)")
            .transition(.opacity)

            HStack(alignment: .center, spacing: 36) {
                CoverArt(game: game, style: .card, cardRadius: 16, cardAlignment: .center)
                    .frame(width: 248, height: 248)
                    .id("cover-\(game.id)")
                    .transition(.opacity.combined(with: .scale(scale: 0.97)))

                VStack(alignment: .leading, spacing: 12) {
                    Text(eyebrow.uppercased())
                        .font(Theme.eyebrow)
                        .tracking(0.8)
                        .foregroundStyle(.white.opacity(0.7))
                    Text(game.title)
                        .font(Theme.hero(44))
                        .tracking(-0.6)
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .minimumScaleFactor(0.5)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(subtitle(system))
                        .font(Theme.font(17, .medium))
                        .foregroundStyle(.white.opacity(0.78))
                        .lineLimit(1)
                    HStack(spacing: 12) {
                        Button { actions.play(game) } label: { Label("Spielen", systemImage: "play.fill") }
                            .buttonStyle(PillButtonStyle(large: true))
                        Button { actions.details(game) } label: { Text("Mehr erfahren") }
                            .buttonStyle(WhitePillStyle())
                    }
                    .padding(.top, 6)
                }
                .frame(maxWidth: 520, alignment: .leading)
                .id("text-\(game.id)")
                .transition(.opacity.combined(with: .offset(y: 8)))

                Spacer(minLength: 0)

                if showSnap {
                    GameArt(game: game, kind: .snap)
                        .frame(width: 340, height: 255)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(0.18), lineWidth: 0.5))
                        .shadow(color: .black.opacity(0.45), radius: 26, y: 14)
                        .id("snap-\(game.id)")
                        .transition(.opacity)
                }
            }
            .padding(.horizontal, 44)
            .padding(.vertical, 40)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
        .overlay { HeroGlassEdge() }
        .shadow(color: Color.black.opacity(Theme.glass ? 0.4 : 0.15), radius: 30, y: 14)
        .overlay(alignment: .bottomTrailing) { dots }
        .overlay(alignment: .leading) {
            RowArrow(direction: -1, visible: games.count > 1) { index = (index - 1 + games.count) % games.count }
        }
        .overlay(alignment: .trailing) {
            RowArrow(direction: 1, visible: games.count > 1) { index = (index + 1) % games.count }
        }
        .background {
            // unsichtbar prüfen, ob es einen Screenshot gibt
            GameArt(game: game, kind: .snap) { found in hasSnap[game.id] = found }
                .frame(width: 1, height: 1)
                .hidden()
        }
        .animation(.easeInOut(duration: 0.7), value: index)
        .animation(.easeInOut(duration: 0.4), value: showSnap)
        .onHover { pointerInside = $0 }
        .task(id: games.map(\.id)) {
            index = 0
            while !Task.isCancelled && games.count > 1 {
                try? await Task.sleep(for: .seconds(9))
                if Task.isCancelled { break }
                if pointerInside { continue }
                index = (index + 1) % games.count
            }
        }
    }

    @ViewBuilder
    private var dots: some View {
        if games.count > 1 {
            HStack(spacing: 7) {
                ForEach(games.indices, id: \.self) { i in
                    Capsule()
                        .fill(.white.opacity(i == index ? 0.95 : 0.4))
                        .frame(width: i == index ? 18 : 7, height: 7)
                        .contentShape(Rectangle().inset(by: -6))
                        .onTapGesture { index = i }
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(.black.opacity(0.25), in: Capsule())
            .padding(20)
        }
    }

    private func subtitle(_ system: SystemConfig?) -> String {
        var parts = [system?.name ?? ""]
        if let info = MetadataService.stored(for: game) {
            if let year = info.year { parts.append(year) }
            if let genre = info.genre { parts.append(genre) }
        }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

// MARK: - Einrichtungshinweis

/// Hinweis, wenn für gefundene Spiele noch Emulatoren fehlen – mit Ein-Klick-Einrichtung.
struct SetupHint: View {
    @Environment(ConfigStore.self) private var store
    @Environment(LibraryStore.self) private var library
    @Environment(EmulatorInstaller.self) private var installer

    private var missing: [String] {
        let needed = Set(store.config.systems.filter { $0.enabled && !(library.games[$0.id]?.isEmpty ?? true) }.map(\.emulator))
        return needed.sorted().compactMap { key in
            guard let emu = store.config.emulators[key], LaunchPlanner.executable(inApp: emu.path) == nil else { return nil }
            return emu.name
        }
    }

    var body: some View {
        let missing = self.missing
        if !missing.isEmpty {
            HStack(spacing: 18) {
                Image(systemName: "sparkles")
                    .font(.system(size: 26))
                    .foregroundStyle(Theme.blue)
                    .frame(width: 34)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Fast fertig.").font(.system(size: 19, weight: .semibold))
                    Text("Für deine Spiele fehlen noch: \(missing.joined(separator: ", ")). Die App lädt sie von den offiziellen Seiten und richtet alles ein – inklusive PS4-Controller.")
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                    if installer.isBusy {
                        InstallerProgress().padding(.top, 6)
                    }
                }
                Spacer()
                if !installer.isBusy {
                    Button("Alles einrichten") {
                        let systems = store.config.systems.filter { $0.enabled && !(library.games[$0.id]?.isEmpty ?? true) }
                        installer.startSetUp(systems: systems, store: store)
                    }
                    .buttonStyle(PillButtonStyle())
                }
            }
            .padding(24)
            .card()
        }
    }
}

/// Fortschrittsbalken mit Text und Abbrechen-Knopf.
struct InstallerProgress: View {
    @Environment(EmulatorInstaller.self) private var installer
    var compact = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(installer.statusLine)
                    .font(compact ? .caption : .callout)
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 4)
                Button { installer.cancel() } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.secondaryText)
                }
                .buttonStyle(.plain)
                .help("Abbrechen")
            }
            if let progress = installer.progress {
                ProgressView(value: progress).controlSize(.small)
            } else {
                ProgressView().progressViewStyle(.linear).controlSize(.small)
            }
        }
        .frame(maxWidth: compact ? .infinity : 420)
    }
}

extension String {
    /// Über Programmstarts hinweg stabiler Hash (anders als hashValue).
    var stableHash: Int {
        var hash: UInt64 = 5381
        for byte in utf8 { hash = (hash &* 33) &+ UInt64(byte) }
        return Int(truncatingIfNeeded: hash)
    }
}
