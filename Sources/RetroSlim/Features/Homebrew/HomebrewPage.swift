import AppKit
import SwiftUI

/// Bild aus dem Netz, gestochen scharf (Pixelgrafik), dauerhaft im Cache.
struct PixelImage: View {
    let url: URL?
    var contentMode: ContentMode = .fit
    /// Text für die Ersatzgrafik, wenn es kein Bild gibt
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
                let loaded = NSImage(contentsOf: file)
                failed = loaded == nil
                withAnimation(.easeOut(duration: 0.25)) { image = loaded }
            }
    }
}

// MARK: - Seite

struct HomebrewPage: View {
    @Environment(HomebrewService.self) private var homebrew
    @Environment(NewsService.self) private var news
    @Environment(ConfigStore.self) private var store
    @State private var detail: HomebrewGame?
    @State private var heroIndex = 0
    @State private var heroHover = false
    @AppStorage(SectionPage.homebrew.key) private var sectionOrder = ""

    private var config: HomebrewConfig? { store.config.homebrew }
    private struct Platform: Identifiable {
        var id: String { code }
        let code: String
        let name: String
    }

    private var platforms: [Platform] {
        let order = ["GB", "GBC", "GBA", "NES"]
        return order.compactMap { code in
            guard let id = config?.platforms[code], let system = store.system(id) else { return nil }
            return Platform(code: code, name: system.name)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 44) {
                header
                if homebrew.games.isEmpty { emptyState }
                ForEach(PageSectionOrder.visible(.homebrew, sectionOrder), id: \.self) { id in
                    pageSection(id)
                }
                footer
            }
            .padding(.horizontal, 44)
            .padding(.vertical, 34)
            .frame(maxWidth: 1400, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .themePage()
        .popup(item: $detail) { game in HomebrewDetail(game: game) }
        .onAppear { homebrew.loadIfNeeded(config: config) }
    }

    /// Eine Rubrik der Seite – Reihenfolge und Sichtbarkeit aus Einstellungen → Seiten.
    @ViewBuilder
    private func pageSection(_ id: String) -> some View {
        switch id {
        case "news":
            NewsTeaser(title: "Aus der Homebrew-Szene",
                       subtitle: "Neue Spiele, Entwickler und Projekte für alte Hardware.", homebrewOnly: true)
        case _ where homebrew.games.isEmpty:
            EmptyView()
        case "hero":
            let highlights = homebrew.highlights(config: config)
            if !highlights.isEmpty { hero(highlights) }
        case "added":
            section("Neu hinzugekommen", "Seit der letzten Prüfung neu im Katalog.", homebrew.newlyAdded)
        case "highlights":
            section("Highlights", "Die Perlen der Szene – handverlesen.", homebrew.highlights(config: config))
        case "newest":
            section("Neu erschienen", "Frisch aus der Homebrew-Werkstatt.", homebrew.newest(24))
        case "platforms":
            VStack(alignment: .leading, spacing: 44) {
                ForEach(platforms) { platform in
                    section("Neu für \(platform.name)", nil, homebrew.games(platform: platform.code, count: 30))
                }
            }
        default:
            EmptyView()
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 6) {
                Text(Theme.title("Homebrew")).font(Theme.hero(54)).tracking(-1)
                Text("Neue Spiele für alte Konsolen – kostenlos und legal, direkt von den Entwicklern.")
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(Theme.secondaryText)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 5) {
                Button {
                    homebrew.refresh(config: config)
                    news.refresh(config: store.config.news)
                } label: {
                    Label(homebrew.isLoading ? "Prüfe … \(Int(homebrew.progress * 100)) %" : "Aktualisieren", systemImage: "arrow.clockwise")
                        .contentTransition(.numericText())
                }
                .buttonStyle(PillButtonStyle(prominent: false))
                .disabled(homebrew.isLoading)
                .help("Nach neuen Spielen und Homebrew-News suchen")
                Group {
                    if let error = homebrew.error, !homebrew.games.isEmpty {
                        Label(error, systemImage: "wifi.exclamationmark").foregroundStyle(.orange)
                    } else if homebrew.isLoading {
                        Text("Suche nach neuen Spielen …")
                    } else if let result = homebrew.lastResult {
                        Text("\(result) · \(homebrew.games.count) Spiele")
                    } else if !homebrew.games.isEmpty {
                        Text("\(homebrew.games.count) Spiele" + (homebrew.lastUpdate.map { " · Stand \($0.formatted(.relative(presentation: .named)))" } ?? ""))
                    }
                }
                .font(.caption)
                .foregroundStyle(Theme.secondaryText)
                .lineLimit(1)
            }
        }
    }

    /// Großes Titelbild mit wechselnden Höhepunkten und Pfeilen.
    private func hero(_ games: [HomebrewGame]) -> some View {
        let game = games[min(heroIndex, games.count - 1)]
        return ZStack(alignment: .bottomLeading) {
            PixelImage(url: game.screenshotURLs.first, contentMode: .fill)
                .blur(radius: 30)
                .opacity(0.6)
                .scaleEffect(1.3)
                .allowsHitTesting(false)
            LinearGradient(colors: [.black.opacity(0.9), .black.opacity(0.35)], startPoint: .leading, endPoint: .trailing)
            HStack(alignment: .center, spacing: 40) {
                VStack(alignment: .leading, spacing: 12) {
                    Text(platformName(game).uppercased())
                        .font(Theme.eyebrow).tracking(1).foregroundStyle(.white.opacity(0.7))
                    Text(Theme.title(game.title))
                        .font(Theme.hero(46))
                        .tracking(-0.6)
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .minimumScaleFactor(0.5)
                    Text([game.developer, game.year].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(Theme.font(16, .medium)).foregroundStyle(.white.opacity(0.75))
                    if let text = game.description {
                        Text(text).font(Theme.font(14)).foregroundStyle(.white.opacity(0.7)).lineLimit(3)
                    }
                    HStack(spacing: 12) {
                        HomebrewGetButton(game: game, large: true)
                        Button("Mehr erfahren") { detail = game }.buttonStyle(WhitePillStyle())
                    }
                    .padding(.top, 6)
                }
                .frame(maxWidth: 520, alignment: .leading)
                Spacer(minLength: 0)
                PixelImage(url: game.screenshotURLs.first, fallback: game.title)
                    .frame(width: 400, height: 330)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .shadow(color: .black.opacity(0.5), radius: 24, y: 12)
            }
            .padding(.horizontal, 56)
            .padding(.vertical, 40)
            .id("homebrew-hero-\(game.slug)")
            .transition(.opacity)
        }
        .frame(height: 420)
        .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
        .onHover { heroHover = $0 }
        .overlay(alignment: .leading) {
            RowArrow(direction: -1, visible: games.count > 1) { withAnimation(.easeInOut(duration: 0.5)) { heroIndex = (heroIndex - 1 + games.count) % games.count } }
        }
        .overlay(alignment: .trailing) {
            RowArrow(direction: 1, visible: games.count > 1) { withAnimation(.easeInOut(duration: 0.5)) { heroIndex = (heroIndex + 1) % games.count } }
        }
        .task(id: games.map(\.slug)) {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(10))
                if Task.isCancelled { break }
                // Nicht weiterblättern, solange die Maus auf dem Titelbild ist
                if heroHover || detail != nil { continue }
                withAnimation(.easeInOut(duration: 0.7)) { heroIndex = (heroIndex + 1) % games.count }
            }
        }
    }

    @ViewBuilder
    private func section(_ title: String, _ subtitle: String?, _ games: [HomebrewGame]) -> some View {
        if !games.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                SectionHeader(title: Theme.title(title), subtitle: subtitle)
                PagedRow(items: games, spacing: 22, itemWidth: 240) { game in
                    HomebrewTile(game: game) { detail = game }
                }
                .padding(.horizontal, -4)
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            if homebrew.isLoading {
                ProgressView(value: homebrew.progress).frame(width: 260)
                Text("Homebrew-Katalog wird geladen … (einmalig)").foregroundStyle(Theme.secondaryText)
            } else {
                Image(systemName: "sparkles").font(.system(size: 40, weight: .light)).foregroundStyle(Theme.secondaryText)
                Text(homebrew.error ?? "Noch kein Katalog geladen.").foregroundStyle(Theme.secondaryText)
                Button("Jetzt laden") { homebrew.refresh(config: config) }.buttonStyle(PillButtonStyle())
            }
        }
        .frame(maxWidth: .infinity)
        .padding(60)
        .card()
    }

    private var footer: some View {
        Text("Quelle: Homebrew Hub (gbdev.io, nesdev.org). Alle Spiele werden von ihren Entwicklern frei angeboten; Lizenz und Webseite stehen in den Details.")
            .font(.caption)
            .foregroundStyle(Theme.secondaryText)
    }

    private func platformName(_ game: HomebrewGame) -> String {
        platforms.first { $0.code == game.platform }?.name ?? game.platform
    }
}

// MARK: - Kachel

struct HomebrewTile: View {
    let game: HomebrewGame
    let open: () -> Void
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            PixelImage(url: game.screenshotURLs.first, contentMode: .fill, fallback: game.title)
                .frame(width: 240, height: 216)
                .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
                .overlay(alignment: .topLeading) {
                    Text(game.platform)
                        .font(.system(size: 10, weight: .heavy, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(.black.opacity(0.55), in: Capsule())
                        .padding(8)
                }
                .overlay(alignment: .bottomTrailing) {
                    if hovering { HomebrewGetButton(game: game).padding(10).transition(.opacity) }
                }
                .shadow(color: .black.opacity(hovering ? 0.25 : 0.1), radius: hovering ? 18 : 8, y: hovering ? 10 : 4)
            VStack(alignment: .leading, spacing: 2) {
                Text(game.title).font(Theme.font(14, .semibold)).lineLimit(1)
                Text([game.developer, game.year].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(Theme.font(12)).foregroundStyle(Theme.secondaryText).lineLimit(1)
            }
            .frame(width: 240, alignment: .leading)
        }
        .offset(y: hovering ? -4 : 0)
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: hovering)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { open() }
    }
}

// MARK: - Holen / Spielen

struct HomebrewGetButton: View {
    @Environment(HomebrewService.self) private var homebrew
    @Environment(ConfigStore.self) private var store
    @Environment(LibraryStore.self) private var library
    @Environment(\.gameActions) private var actions
    let game: HomebrewGame
    var large = false
    /// Schließt die Detailansicht beim Spielstart (nur innerhalb des Sheets gesetzt)
    var onPlay: (() -> Void)? = nil

    var body: some View {
        let state = homebrew.states[game.slug] ?? .idle
        if state == .loading {
            ProgressView().controlSize(.small).padding(.horizontal, 20)
        } else if homebrew.isInstalled(game, config: store.config) {
            Button { onPlay?(); play() } label: { Label("Spielen", systemImage: "play.fill") }
                .buttonStyle(PillButtonStyle(large: large))
        } else {
            Button {
                homebrew.install(game, config: store.config) { library.scan(config: store.config) }
            } label: {
                Label("Holen", systemImage: "arrow.down.circle.fill")
            }
            .buttonStyle(PillButtonStyle(large: large))
            .help("Kostenlos laden und in die Bibliothek legen")
        }
    }

    private func play() {
        guard let target = homebrew.destination(for: game, config: store.config),
              let systemId = homebrew.systemId(for: game, config: store.config) else { return }
        let path = target.resolvingSymlinksInPath().path
        if let found = library.allGames.first(where: { $0.systemId == systemId && $0.url.resolvingSymlinksInPath().path == path }) {
            actions.play(found)
        } else {
            // Noch nicht gescannt: direkt starten
            let stem = target.deletingPathExtension().lastPathComponent
            actions.play(Game(id: target.path, url: target, title: game.title, fileName: target.lastPathComponent, stem: stem,
                              systemId: systemId, size: 0, baseDir: target.deletingLastPathComponent()))
        }
    }
}

// MARK: - Details

struct HomebrewDetail: View {
    @Environment(\.closePopup) private var dismiss
    @Environment(HomebrewService.self) private var homebrew
    let game: HomebrewGame
    @State private var shot = 0

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    PixelImage(url: game.screenshotURLs.isEmpty ? nil : game.screenshotURLs[min(shot, game.screenshotURLs.count - 1)])
                        .frame(height: 360)
                        .overlay(alignment: .leading) {
                            RowArrow(direction: -1, visible: game.screenshotURLs.count > 1) { shot = (shot - 1 + game.screenshotURLs.count) % game.screenshotURLs.count }
                        }
                        .overlay(alignment: .trailing) {
                            RowArrow(direction: 1, visible: game.screenshotURLs.count > 1) { shot = (shot + 1) % game.screenshotURLs.count }
                        }
                    VStack(alignment: .leading, spacing: 12) {
                        Text(game.platform).font(Theme.eyebrow).foregroundStyle(Theme.secondaryText)
                        Text(game.title).font(Theme.hero(34)).tracking(-0.4)
                        Text([game.developer, game.year].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.callout).foregroundStyle(Theme.secondaryText)
                        HStack(spacing: 10) {
                            HomebrewGetButton(game: game, large: true, onPlay: { dismiss() })
                            if let site = game.website, let url = URL(string: site) {
                                Button { NSWorkspace.shared.open(url) } label: { Label("Webseite", systemImage: "safari") }
                                    .buttonStyle(PillButtonStyle(prominent: false, large: true))
                            }
                        }
                        if case .failed(let message) = homebrew.states[game.slug] ?? .idle {
                            Text(message).font(.caption).foregroundStyle(.red)
                        }
                        if let text = game.description, !text.isEmpty {
                            Text(text).font(Theme.font(15)).lineSpacing(5).textSelection(.enabled)
                        }
                        if !game.tags.isEmpty {
                            Text(game.tags.map { "#\($0)" }.joined(separator: "  ")).font(.caption).foregroundStyle(Theme.secondaryText)
                        }
                        if let license = game.license {
                            Label("Lizenz: \(license)", systemImage: "checkmark.seal").font(.caption).foregroundStyle(Theme.secondaryText)
                        }
                    }
                    .padding(.horizontal, 36)
                    .padding(.bottom, 24)
                }
            }
        }
        .frame(maxWidth: 760, maxHeight: 720)
        .themePage()
    }
}

// MARK: - Teaser auf der Startseite

struct HomebrewTeaser: View {
    @Environment(HomebrewService.self) private var homebrew
    @Environment(ConfigStore.self) private var store
    @Environment(\.gameActions) private var actions
    @State private var detail: HomebrewGame?

    var body: some View {
        let games = homebrew.highlights(config: store.config.homebrew)
        if store.config.homebrew?.enabled ?? false, !games.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                SectionHeader(title: Theme.title("Homebrew-Highlights"), subtitle: "Neue Spiele für alte Konsolen – kostenlos.") {
                    Button { actions.openHomebrew() } label: { Text("Alle ansehen") }
                        .buttonStyle(PillButtonStyle(prominent: false))
                }
                PagedRow(items: games, spacing: 22, itemWidth: 240) { game in
                    HomebrewTile(game: game) { detail = game }
                }
                .padding(.horizontal, -4)
            }
            .popup(item: $detail) { game in HomebrewDetail(game: game) }
        }
    }
}
