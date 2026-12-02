import AppKit
import SwiftUI

// MARK: - Aktionen, die überall gebraucht werden

struct GameActions {
    var play: (Game) -> Void = { _ in }
    var details: (Game) -> Void = { _ in }
    var openSystem: (String) -> Void = { _ in }
    var openTop: () -> Void = {}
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
    enum Style { case tile, plain }

    @Environment(ConfigStore.self) private var store
    @Environment(LibraryStore.self) private var library
    @Environment(EnrichmentService.self) private var enrichment
    let game: Game
    var style: Style = .tile
    var compact = false
    @State private var url: URL?
    @State private var token = -1
    @State private var loadedFor = ""

    private var system: SystemConfig? { store.system(game.systemId) }

    var body: some View {
        ZStack {
            CoverPlaceholder(title: game.title, system: system, compact: compact)
            if let url {
                if style == .tile {
                    ZStack {
                        Color.black
                        AsyncFileImage(url: url, maxPixel: 160, contentMode: .fill)
                            .blur(radius: 22)
                            .opacity(0.75)
                            .scaleEffect(1.2)
                        AsyncFileImage(url: url, maxPixel: 640, contentMode: .fit)
                            .shadow(color: .black.opacity(0.35), radius: 8, y: 4)
                            .padding(compact ? 0 : 6)
                    }
                    .transition(.opacity)
                } else {
                    AsyncFileImage(url: url, maxPixel: 640, contentMode: .fill)
                        .transition(.opacity)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .task(id: taskKey) {
            // Neues Spiel in derselben Ansicht (z. B. Titelbild) oder Neu-Laden: altes Cover verwerfen
            if token != library.coverReloadToken || loadedFor != game.id {
                token = library.coverReloadToken
                loadedFor = game.id
                url = nil
            }
            guard url == nil, let system else { return }
            let found = await CoverService.shared.coverURL(for: game, system: system, covers: store.config.covers)
            if found != url { withAnimation(.easeOut(duration: 0.3)) { url = found } }
        }
    }

    private var taskKey: String {
        url == nil ? "\(game.id)#\(library.coverReloadToken)#\(enrichment.revision)" : "\(game.id)#\(library.coverReloadToken)"
    }
}

/// Screenshot/Titelbild eines Spiels (Pixel bleiben scharf). Meldet, ob ein Bild gefunden wurde.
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

/// Darstellung der Systeme: Gerätefoto oder Logo – überall gleich, umschaltbar.
enum SystemArtStyle: String, CaseIterable, Identifiable {
    case photo, logo
    var id: String { rawValue }
    var label: String { self == .photo ? "Geräte" : "Logos" }
}

struct SystemArt: View {
    let system: SystemConfig
    let style: SystemArtStyle
    @State private var url: URL?
    @State private var loaded = false

    var body: some View {
        ZStack {
            if let url {
                AsyncFileImage(url: url, maxPixel: 900, contentMode: .fit)
                    .padding(style == .logo ? 18 : 6)
            } else if loaded {
                Image(systemName: system.symbol)
                    .font(.system(size: 46, weight: .ultraLight))
                    .foregroundStyle(Color(hex: system.accent, fallback: .gray))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: "\(system.id)-\(style.rawValue)") {
            url = nil
            loaded = false
            switch style {
            case .photo:
                if let title = system.wikiTitle { url = await MetadataService.wikipediaImage(title: title) }
            case .logo:
                if let id = system.wikidataPlatform { url = await MetadataService.systemLogo(wikidataId: id) }
            }
            loaded = true
        }
    }
}

/// Heller Rahmen, in dem Fotos und Logos aller Systeme gleich wirken (auch im dunklen Modus).
struct SystemArtPanel: View {
    let system: SystemConfig
    let style: SystemArtStyle

    var body: some View {
        SystemArt(system: system, style: style)
            .environment(\.colorScheme, .light)
            .padding(14)
            .background(Color(white: 0.965), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

// MARK: - Spielkachel

struct GameTile: View {
    @Environment(UserDataStore.self) private var userData
    @Environment(\.gameActions) private var actions
    let game: Game
    var isSelected = false
    var subtitle: String?
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Color.clear
                .aspectRatio(0.75, contentMode: .fit)
                .overlay { CoverArt(game: game) }
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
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
                .shadow(color: .black.opacity(hovering || isSelected ? 0.22 : 0.10), radius: hovering || isSelected ? 18 : 10, y: hovering ? 10 : 5)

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
        .offset(y: hovering ? -4 : 0)
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: hovering)
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: isSelected)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(count: 2) { actions.play(game) }
        .onTapGesture { actions.details(game) }
        .contextMenu { GameContextMenu(game: game) }
        .help(game.fileName)
    }
}

struct GameContextMenu: View {
    @Environment(ConfigStore.self) private var store
    @Environment(LibraryStore.self) private var library
    @Environment(UserDataStore.self) private var userData
    @Environment(\.gameActions) private var actions
    let game: Game

    var body: some View {
        Button { actions.play(game) } label: { Label("Spielen", systemImage: "play.fill") }
        Button { actions.details(game) } label: { Label("Details", systemImage: "info.circle") }
        Button { userData.toggleFavorite(game.id) } label: {
            Label(userData.isFavorite(game.id) ? "Aus Favoriten entfernen" : "Zu Favoriten", systemImage: "heart")
        }
        Divider()
        Button { NSWorkspace.shared.activateFileViewerSelecting([game.url]) } label: {
            Label("Im Finder zeigen", systemImage: "folder")
        }
        Button {
            Task {
                await CoverService.shared.invalidate(game)
                await MetadataService.shared.invalidate(game)
                await SpeedrunService.shared.invalidate(game)
                ImageLoader.shared.removeAll()
                library.coverReloadToken += 1
                // gleich wieder befüllen (nur dieses Spiel)
                if let system = store.system(game.systemId) {
                    _ = await CoverService.shared.coverURL(for: game, system: system, covers: store.config.covers)
                    _ = await MetadataService.shared.info(for: game, system: system, language: store.config.metadata.language)
                    _ = await SpeedrunService.shared.info(for: game)
                    library.coverReloadToken += 1
                }
            }
        } label: {
            Label("Alle Daten dieses Spiels aktualisieren", systemImage: "arrow.triangle.2.circlepath")
        }
    }
}

// MARK: - Raster mit Tastatur-/Controller-Auswahl

struct GameGrid: View {
    @Environment(UserDataStore.self) private var userData
    @Environment(ConfigStore.self) private var store
    @Environment(EnrichmentService.self) private var enrichment
    let games: [Game]
    @Binding var selection: String?
    @Binding var columns: Int
    var showSystem = false

    private let minTile: CGFloat = 158
    private let spacing: CGFloat = 26

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: minTile, maximum: 210), spacing: spacing, alignment: .top)],
                  alignment: .leading, spacing: 34) {
            ForEach(games) { game in
                GameTile(game: game, isSelected: game.id == selection, subtitle: subtitle(for: game))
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

// MARK: - Überschrift einer Sektion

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
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 22) {
                    ForEach(games) { game in
                        GameTile(game: game).frame(width: 168)
                    }
                }
                .padding(.vertical, 14)
                .padding(.horizontal, 4)
            }
            .padding(.horizontal, -4)
        }
    }
}

// MARK: - Runder Play-Knopf mit Hover-Reaktion

struct PlayCircleButton: View {
    var size: CGFloat = 38
    let action: () -> Void
    @State private var hovering = false
    @State private var pressed = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "play.fill")
                .font(.system(size: size * 0.37, weight: .bold))
                .foregroundStyle(.white)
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
        .help("Spielen")
    }
}

// MARK: - Fließ-Layout (z. B. Filter-Chips, die umbrechen)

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

// MARK: - System-Kürzel als Symbol (Seitenleiste)

struct SystemBadge: View {
    let system: SystemConfig
    var size: CGFloat = 1

    var body: some View {
        Text(system.shortName)
            .font(.system(size: 8.5 * size, weight: .heavy, design: .rounded))
            .tracking(-0.2)
            .foregroundStyle(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(width: 30 * size, height: 20 * size)
            .background(
                LinearGradient(colors: [Color(hex: system.accent, fallback: .gray).opacity(0.85), Color(hex: system.accent, fallback: .gray)],
                               startPoint: .top, endPoint: .bottom),
                in: RoundedRectangle(cornerRadius: 5 * size, style: .continuous)
            )
            .overlay(RoundedRectangle(cornerRadius: 5 * size, style: .continuous).strokeBorder(.white.opacity(0.18), lineWidth: 0.5))
    }
}

// MARK: - Gerätefoto und Logo im ruhigen Wechsel

struct CrossfadingSystemArt: View {
    let system: SystemConfig
    @State private var showLogo = false

    var body: some View {
        ZStack {
            SystemArt(system: system, style: .photo)
                .opacity(showLogo ? 0 : 1)
                .scaleEffect(showLogo ? 0.96 : 1)
                .blur(radius: showLogo ? 6 : 0)
            SystemArt(system: system, style: .logo)
                .opacity(showLogo ? 1 : 0)
                .scaleEffect(showLogo ? 1 : 1.04)
                .blur(radius: showLogo ? 0 : 6)
        }
        .environment(\.colorScheme, .light)
        .padding(14)
        .background(Color(white: 0.965), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .task(id: system.id) {
            showLogo = false
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(4.5))
                if Task.isCancelled { break }
                withAnimation(.easeInOut(duration: 1.6)) { showLogo.toggle() }
            }
        }
    }
}
