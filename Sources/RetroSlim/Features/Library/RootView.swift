import AppKit
import SwiftUI

enum Route: Hashable {
    case home, top100, favorites, recent, all, news, homebrew
    case system(String)
}

struct RootView: View {
    @Environment(ConfigStore.self) private var store
    @Environment(LibraryStore.self) private var library
    @Environment(EmulatorLauncher.self) private var launcher
    @Environment(ControllerManager.self) private var controller
    @Environment(UserDataStore.self) private var userData
    @Environment(EnrichmentService.self) private var enrichment
    @Environment(EmulatorInstaller.self) private var installer
    @Environment(SkinManager.self) private var skins
    @Environment(NewsService.self) private var news
    @Environment(HomebrewService.self) private var homebrew

    @AppStorage("onboardingDone") private var onboardingDone = false
    @AppStorage("cacheGeneration") private var cacheGeneration = 0
    @State private var route: Route? = .home
    @State private var detailGame: Game?
    @State private var selection: String?
    @State private var search = ""
    @State private var columns = 5
    @State private var sort: SortMode = .title
    @State private var allFilter = "all"
    @State private var wired = false
    @State private var openArticle: NewsItem?
    @State private var newsCategory: NewsCategory = .all
    @State private var popup = PopupCenter()

    var body: some View {
        Group {
            if !onboardingDone || store.config.libraryFolders.isEmpty {
                OnboardingView { onboardingDone = true }
            } else {
                main
            }
        }
        .environment(\.gameActions, GameActions(play: play, details: { detailGame = $0 }, openSystem: { route = .system($0) },
                                                openTop: { route = .top100 },
                                                openNews: { item in newsCategory = .all; route = .news; openArticle = item },
                                                openHomebrew: { route = .homebrew },
                                                openNewsCategory: { category in newsCategory = category; route = .news }))
        .environment(popup)
        .onAppear(perform: wireUp)
        .onChange(of: store.config.controller) { applyControllerSettings() }
        .onChange(of: store.config.libraryFolders) { library.scan(config: store.config) }
        .onChange(of: scanSignature) { library.scan(config: store.config) }
        .onChange(of: store.config.libraryFolders) { skins.reload(libraryFolders: store.config.libraryFolders) }
        .foregroundStyle(Theme.text)
        .tint(Theme.accent)
        // Skin-Wechsel: Oberfläche komplett neu aufbauen
        .id(skins.revision)
    }

    // MARK: Popups

    /// Spieldetails und andere Popups über dem ganzen Fenster – Klick daneben schließt.
    private var popupLayer: some View {
        ZStack {
            if let game = detailGame {
                PopupContainer(close: { detailGame = nil }) {
                    GameDetailView(game: game)
                        .environment(\.gameActions, GameActions(play: play, details: { _ in }, openSystem: { detailGame = nil; route = .system($0) },
                                                                openTop: { detailGame = nil; route = .top100 }))
                }
                .id(game.id)
            } else if let content = popup.content {
                PopupContainer(close: { popup.close() }) { content }
                    .id(popup.token)
            }
        }
        .animation(.easeOut(duration: 0.18), value: detailGame?.id)
        .animation(.easeOut(duration: 0.18), value: popup.token)
        .animation(.easeOut(duration: 0.18), value: popup.isOpen)
    }

    // MARK: Hauptfenster

    private var main: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            detail
        }
        .searchable(text: $search, placement: .toolbar, prompt: "Spiele suchen")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { surprise() } label: { Label("Zufallsspiel", systemImage: "dice") }
                    .help("Überrasch mich – ein zufälliges Spiel aus deiner Sammlung")
                    .disabled(library.allGames.isEmpty)
            }
            ToolbarItem(placement: .primaryAction) {
                Button { library.scan(config: store.config) } label: { Label("Neu scannen", systemImage: "arrow.clockwise") }
                    .help("Bibliothek neu scannen (⌘R)")
                    .disabled(library.isScanning)
            }
        }
        .overlay { popupLayer }
        .alert(launcher.error?.title ?? "", isPresented: errorBinding, presenting: launcher.error) { error in
            if let key = error.missingEmulator {
                Button("Jetzt einrichten") {
                    let systems = store.config.systems.filter { $0.emulator == key && $0.enabled }
                    installer.startSetUp(systems: systems, store: store)
                }
            }
            Button("OK", role: .cancel) {}
        } message: { error in
            Text(error.message)
        }
        .overlay(alignment: .bottom) { statusOverlay }
        .onChange(of: route) { selection = nil }
        // Suchen auf Seiten ohne eigene Trefferliste (News, Top 100) zeigt die Ergebnisse auf der Startseite
        .onChange(of: search) {
            guard !search.trimmingCharacters(in: .whitespaces).isEmpty else { return }
            switch route ?? .home {
            case .news, .top100, .homebrew: route = .home
            default: break
            }
        }
    }

    /// Nur Änderungen, die die Erkennung betreffen, lösen einen neuen Scan aus (nicht Shader o. Ä.).
    private var scanSignature: [String] {
        store.config.systems.map { "\($0.id)|\($0.enabled)|\($0.folder)|\($0.extensions)|\($0.aliases ?? [])|\($0.directoryMarker ?? "")" }
            + store.config.ignoreFolders
    }

    private var errorBinding: Binding<Bool> {
        Binding(get: { launcher.error != nil }, set: { if !$0 { launcher.error = nil } })
    }

    // MARK: Seitenleiste

    private var systemsWithGames: [SystemConfig] {
        let list = store.config.systems.filter { $0.enabled && !(library.games[$0.id]?.isEmpty ?? true) }
        return list.isEmpty && library.hasScanned ? [] : list
    }

    private var sidebar: some View {
        List(selection: $route) {
            Section {
                Label("Startseite", systemImage: "house").tag(Route.home)
                Label("Top 100", systemImage: "trophy").tag(Route.top100)
                if store.config.homebrew?.enabled ?? false {
                    Label("Homebrew", systemImage: "sparkles").tag(Route.homebrew)
                }
                Label("Favoriten", systemImage: "heart")
                    .badge(userData.favorites(from: library.allGames).count)
                    .tag(Route.favorites)
                Label("Zuletzt gespielt", systemImage: "clock").tag(Route.recent)
            }
            Section("Systeme") {
                // Nur der Name – klar gesetzt, ohne Symbol davor
                ForEach(systemsWithGames) { system in
                    Text(system.name)
                        .font(.system(size: 14, weight: .medium, design: Theme.fontDesign))
                        .padding(.vertical, 1.5)
                        .badge(library.games[system.id]?.count ?? 0)
                        .tag(Route.system(system.id))
                }
            }
            Section {
                Label("Alle Spiele", systemImage: "square.grid.3x3.fill")
                    .badge(library.totalCount)
                    .tag(Route.all)
                if store.config.news?.enabled ?? false {
                    Label("Retronews", systemImage: "newspaper").tag(Route.news)
                }
            }
        }
        .scrollContentBackground(Theme.sidebar == nil ? .automatic : .hidden)
        .background(Theme.sidebar ?? Color.clear)
        .navigationSplitViewColumnWidth(min: 220, ideal: 260, max: 340)
        .safeAreaInset(edge: .bottom) { sidebarFooter }
    }

    private var sidebarFooter: some View {
        VStack(alignment: .leading, spacing: 8) {
            if enrichment.isRunning {
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(enrichment.phase.isEmpty ? "Daten" : enrichment.phase) werden geladen …").font(.caption.weight(.medium))
                    ProgressView(value: enrichment.progress).controlSize(.small)
                    Text("\(enrichment.done) von \(enrichment.total)").font(.caption2).foregroundStyle(.secondary).monospacedDigit()
                }
            } else if library.isScanning {
                HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Bibliothek wird gescannt …").font(.caption) }
            }
            if installer.isBusy {
                InstallerProgress(compact: true)
            }
            HStack(spacing: 6) {
                Image(systemName: controller.connectedName == nil ? "gamecontroller" : "gamecontroller.fill")
                Text(controller.connectedName ?? "Kein Controller").lineLimit(1)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        // eigener Hintergrund, damit die Liste darunter nicht durchscheint
        .background {
            if let sidebar = Theme.sidebar { sidebar } else { Rectangle().fill(.bar) }
        }
        .overlay(alignment: .top) { Divider().opacity(0.5) }
    }

    // MARK: Inhalt

    private var searchResults: [Game] {
        let query = search.trimmingCharacters(in: .whitespaces)
        return library.allGames.filter { $0.title.localizedCaseInsensitiveContains(query) }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    /// Spiele der aktuellen Seite (für Tastatur/Controller-Navigation).
    private var visibleGames: [Game] {
        let query = search.trimmingCharacters(in: .whitespaces)
        switch route ?? .home {
        case .home:
            return query.isEmpty ? [] : searchResults
        case .news, .homebrew:
            return []
        case .top100:
            let owned = TopGames.owned(in: library.games)
            return TopGames.all.compactMap { owned[$0.rank] }
        case .all:
            let all = library.allGames.filter { allFilter == "all" || $0.systemId == allFilter }
            return sorted(filtered(all, query).sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending })
        case .favorites:
            return filtered(userData.favorites(from: library.allGames), query)
        case .recent:
            return filtered(userData.recent(from: library.allGames, limit: 60), query)
        case .system(let id):
            return sorted(filtered(library.games[id] ?? [], query))
        }
    }

    private func filtered(_ games: [Game], _ query: String) -> [Game] {
        query.isEmpty ? games : games.filter { $0.title.localizedCaseInsensitiveContains(query) }
    }

    private func sorted(_ games: [Game]) -> [Game] {
        switch sort {
        case .title:
            return games
        case .recent:
            return games.sorted { (userData.stats[$0.id]?.lastPlayed ?? .distantPast) > (userData.stats[$1.id]?.lastPlayed ?? .distantPast) }
        case .year:
            return games.sorted { (MetadataService.stored(for: $0)?.year ?? "9999") < (MetadataService.stored(for: $1)?.year ?? "9999") }
        }
    }

    @ViewBuilder
    private var detail: some View {
        let query = search.trimmingCharacters(in: .whitespaces)
        Group {
            switch route ?? .home {
            case .home:
                if query.isEmpty {
                    HomeView()
                } else {
                    CollectionPage(title: "Suche", subtitle: "Ergebnisse für „\(query)“", games: visibleGames,
                                   emptyText: "Nichts gefunden.", emptySymbol: "magnifyingglass",
                                   selection: $selection, columns: $columns)
                }
            case .top100:
                TopGamesPage()
            case .news:
                NewsPage(openArticle: $openArticle, category: $newsCategory)
            case .homebrew:
                HomebrewPage()
            case .all:
                AllGamesPage(games: visibleGames, filter: $allFilter, selection: $selection, columns: $columns, sort: $sort)
            case .favorites:
                CollectionPage(title: "Favoriten", subtitle: "Deine Lieblingsspiele auf einen Blick.", games: visibleGames,
                               emptyText: "Noch keine Favoriten.\nHerz in den Details antippen oder Quadrat auf dem Controller drücken.",
                               emptySymbol: "heart", selection: $selection, columns: $columns)
            case .recent:
                CollectionPage(title: "Zuletzt gespielt", subtitle: "Weiterspielen, wo du aufgehört hast.", games: visibleGames,
                               emptyText: "Noch nichts gespielt.", emptySymbol: "clock", selection: $selection, columns: $columns)
            case .system(let id):
                if let system = store.system(id) {
                    SystemPage(system: system, games: visibleGames, searching: !query.isEmpty,
                               selection: $selection, columns: $columns, sort: $sort)
                } else {
                    HomeView()
                }
            }
        }
        .focusable()
        .focusEffectDisabled()
        .onKeyPress(.upArrow) { handle(.up); return .handled }
        .onKeyPress(.downArrow) { handle(.down); return .handled }
        .onKeyPress(.leftArrow) { handle(.left); return .handled }
        .onKeyPress(.rightArrow) { handle(.right); return .handled }
        .onKeyPress(.return) { handle(.confirm); return .handled }
        .onKeyPress(.space) { handle(.details); return .handled }
    }

    // MARK: Status unten

    @ViewBuilder
    private var statusOverlay: some View {
        VStack(spacing: 10) {
            if let notice = launcher.notice {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "info.circle.fill").foregroundStyle(Theme.blue)
                    Text(notice).font(.callout).fixedSize(horizontal: false, vertical: true)
                    Button { launcher.notice = nil } label: { Image(systemName: "xmark") }
                        .buttonStyle(.plain).foregroundStyle(.secondary)
                }
                .padding(16)
                .frame(maxWidth: 600)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .shadow(color: .black.opacity(0.15), radius: 16, y: 6)
                .task(id: notice) {
                    try? await Task.sleep(for: .seconds(10))
                    if launcher.notice == notice { launcher.notice = nil }
                }
            }
            if let running = launcher.running {
                HStack(spacing: 14) {
                    ProgressView().controlSize(.small)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(running.game.title).font(.headline)
                        Text("läuft in \(running.emulatorName) · PS-Taste beendet").font(.caption).foregroundStyle(.secondary)
                    }
                    Button("Beenden") { launcher.stop() }
                        .buttonStyle(PillButtonStyle(prominent: false))
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .background(.regularMaterial, in: Capsule())
                .shadow(color: .black.opacity(0.15), radius: 16, y: 6)
            }
        }
        .padding(.bottom, 24)
        .animation(.spring(duration: 0.35), value: launcher.running?.game.id)
        .animation(.spring(duration: 0.35), value: launcher.notice)
    }

    // MARK: Aktionen

    private func play(_ chosen: Game) {
        // Gewählte Sprachfassung starten (Spielzeit zählt für den zusammengefassten Eintrag)
        let game = library.effective(chosen)
        guard let system = store.system(game.systemId) else { return }
        detailGame = nil
        selection = chosen.id
        // Fehlt der RetroArch-Core, wird er erst geladen und das Spiel danach gestartet
        if system.emulator == "retroarch", let core = system.core,
           FileManager.default.fileExists(atPath: (store.config.emulators["retroarch"]?.path ?? "").expandingTilde),
           !EmulatorInstaller.coreInstalled(core, config: store.config) {
            launcher.notice = "Lade den Emulator-Core für \(system.name) …"
            Task {
                if await installer.ensureCore(core, store: store) {
                    launcher.notice = nil
                    launcher.launch(game, system: system, config: store.config)
                } else {
                    launcher.launch(game, system: system, config: store.config)   // zeigt den Fehler mit Hinweis
                }
            }
            return
        }
        launcher.launch(game, system: system, config: store.config)
    }

    /// Zufälliges Spiel – öffnet die Details, damit man es sich erst ansehen kann.
    private func surprise() {
        guard let game = library.allGames.randomElement() else { return }
        detailGame = game
    }

    private func wireUp() {
        guard !wired else { return }
        wired = true
        launcher.onSessionEnd = { id, seconds in userData.recordPlay(library.primaryId(for: id), seconds: seconds) }
        launcher.onRunningChanged = { running in controller.gameRunning = running }
        controller.onQuitRequest = { launcher.stop() }
        controller.onEvent = { event in handle(event) }
        launcher.store = store
        // PS-Taste im Spiel öffnet die Spielleiste; dort steuert das Gamepad die Knöpfe
        controller.onHomeInGame = { launcher.toggleGameBar() }
        controller.barActive = { launcher.gameBar.isVisible && launcher.session?.focus != nil }
        controller.onBarEvent = { event in
            guard let session = launcher.session else { return }
            switch event {
            case .left, .previousSystem: session.moveFocus(-1)
            case .right, .nextSystem: session.moveFocus(1)
            case .confirm: session.activateFocus()
            case .back: launcher.toggleGameBar()
            default: break
            }
        }
        skins.reload(libraryFolders: store.config.libraryFolders)
        // Lokal hinterlegter SteamGridDB-Schlüssel (nie im Repository) – einmalig übernehmen
        if store.config.covers.steamGridDBKey.isEmpty && !LocalSecrets.steamGridDBKey.isEmpty {
            store.config.covers.steamGridDBKey = LocalSecrets.steamGridDBKey
            store.save()
            CoverService.clearMisses()   // neue Quelle: bisher nicht gefundene Cover erneut suchen
        }
        applyControllerSettings()
        // Einmalig: alte „nicht gefunden“-Markierungen aus der Zeit des Cover-Server-Ausfalls entfernen
        if cacheGeneration < 3 {
            CoverService.clearMisses()
            MetadataService.clearMisses()
            cacheGeneration = 3
        }
        library.onScanFinished = {
            userData.merge(primaryOf: library.primaryOf)
            // Homebrew-Spiele dorthin legen, wo schon Spiele des Systems liegen
            var folders: [String: URL] = [:]
            for (system, games) in library.games {
                if let dir = games.map(\.baseDir).first(where: { $0.lastPathComponent != "Homebrew" }) { folders[system] = dir }
            }
            homebrew.knownFolders = folders
            // Arcade: echte Titel statt Kurznamen – Datenbank einmalig laden, dann neu einlesen
            if !(library.games["arcade"]?.isEmpty ?? true) && !ArcadeNames.isAvailable {
                Task {
                    if await ArcadeNames.download() { library.scan(config: store.config) }
                }
            }
            enrichment.start(games: library.allGames, config: store.config)
        }
        installer.detectAll(store: store)
        news.refreshIfStale(config: store.config.news)
        homebrew.loadIfNeeded(config: store.config.homebrew)
        if !store.config.libraryFolders.isEmpty { library.scan(config: store.config) }
    }

    private func applyControllerSettings() {
        controller.quitWithHome = store.config.controller.quitWithHomeButton
        controller.quitWithShareOptions = store.config.controller.quitWithShareOptions
    }

    private func handle(_ event: NavEvent) {
        guard launcher.running == nil else { return }
        if launcher.error != nil {
            if event == .confirm || event == .back { launcher.error = nil }
            return
        }
        if popup.isOpen {
            if event == .back || event == .details { popup.close() }
            return
        }
        if let game = detailGame {
            switch event {
            case .confirm: play(game)
            case .back, .details: detailGame = nil
            case .favorite: userData.toggleFavorite(game.id)
            default: break
            }
            return
        }
        let games = visibleGames
        let index = games.firstIndex { $0.id == selection }

        func move(_ delta: Int) {
            guard !games.isEmpty else { return }
            guard let index else { selection = games[0].id; return }
            selection = games[min(max(index + delta, 0), games.count - 1)].id
        }
        func switchRoute(_ delta: Int) {
            var routes: [Route] = [.home, .top100]
            if store.config.homebrew?.enabled ?? false { routes.append(.homebrew) }
            routes += [.favorites, .recent]
            if store.config.news?.enabled ?? false { routes.append(.news) }
            routes += systemsWithGames.map { Route.system($0.id) }
            routes.append(.all)
            let current = routes.firstIndex(of: route ?? .home) ?? 0
            route = routes[(current + delta + routes.count) % routes.count]
        }

        switch event {
        case .left: move(-1)
        case .right: move(1)
        case .up: move(-columns)
        case .down: move(columns)
        case .confirm:
            if let index { play(games[index]) } else if games.isEmpty, case .home = route ?? .home, let first = userData.recent(from: library.allGames, limit: 1).first { play(first) }
        case .details: if let index { detailGame = games[index] }
        case .favorite: if let index { userData.toggleFavorite(games[index].id) }
        case .back: if !search.isEmpty { search = "" } else { route = .home }
        case .nextSystem: switchRoute(1)
        case .previousSystem: switchRoute(-1)
        }
    }
}
