import AppKit
import SwiftUI

enum Route: Hashable {
    case home, top100, favorites, recent, all, news, homebrew, settings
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
    @State private var detailNav = DetailNav()
    @State private var focusBeforeDetail: String?
    @State private var showKeyboard = false
    /// Keyboard focus of the content area – taken back after a page change (otherwise AppKit put it into the search field).
    @FocusState private var contentFocused: Bool

    var body: some View {
        Group {
            if !onboardingDone || store.config.libraryFolders.isEmpty {
                OnboardingView { onboardingDone = true }
            } else {
                main
            }
        }
        .environment(\.gameActions, GameActions(play: play, details: { openDetail($0) }, openSystem: { route = .system($0) },
                                                openTop: { route = .top100 },
                                                openNews: { item in newsCategory = .all; route = .news; openArticle = item },
                                                openHomebrew: { route = .homebrew },
                                                openNewsCategory: { category in newsCategory = category; route = .news }))
        .environment(popup)
        .environment(detailNav)
        .onAppear(perform: wireUp)
        .onChange(of: store.config.controller) { applyControllerSettings() }
        .onChange(of: store.config.libraryFolders) { library.scan(config: store.config) }
        .onChange(of: scanSignature) { library.scan(config: store.config) }
        .onChange(of: store.config.libraryFolders) { skins.reload(libraryFolders: store.config.libraryFolders) }
        .foregroundStyle(Theme.text)
        .tint(Theme.accent)
        // Skin switch: rebuild the whole interface
        .id(skins.revision)
    }

    // MARK: Popups

    /// Game details and other popups above the whole window – a click next to them closes.
    private var popupLayer: some View {
        ZStack {
            if let content = popup.content {
                PopupContainer(close: { popup.close() }) { content }
                    .environment(\.focusLayer, 2)
                    .id(popup.token)
            }
        }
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
        .searchable(text: $search, placement: .toolbar, prompt: "Search games")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { surprise() } label: { Label("Random game", systemImage: "dice") }
                    .help("Surprise me – a random game from your collection")
                    .disabled(library.allGames.isEmpty)
            }
            ToolbarItem(placement: .primaryAction) {
                Button { library.scan(config: store.config) } label: { Label("Rescan", systemImage: "arrow.clockwise") }
                    .help("Rescan library (⌘R)")
                    .disabled(library.isScanning)
            }
        }
        .overlay { popupLayer }
        .alert(launcher.error?.title ?? "", isPresented: errorBinding, presenting: launcher.error) { error in
            if let key = error.missingEmulator {
                Button("Set up now") {
                    let systems = store.config.systems.filter { $0.emulator == key && $0.enabled }
                    installer.startSetUp(systems: systems, store: store)
                }
            }
            Button("OK", role: .cancel) {}
        } message: { error in
            Text(error.message)
        }
        .overlay(alignment: .bottom) { statusOverlay }
        .overlay { keyboardLayer }
        .overlay {
            if controller.testing {
                ControllerTester().environment(\.focusLayer, 4).transition(.opacity)
            }
        }
        .onChange(of: skins.revision) { controller.applyLight() }
        .animation(.spring(response: 0.35, dampingFraction: 0.9), value: showKeyboard)
        .overlay(alignment: .bottomTrailing) {
            if FocusEngine.shared.active && controller.connectedName != nil && !showKeyboard {
                ControllerHintBar(onPage: detailGame != nil || popup.isOpen, glyphs: controller.glyphs)
                    .padding(18)
                    .transition(.opacity)
            }
        }
        .environment(\.controllerFocusEnabled, true)
        .background(MainWindowReader())
        .onChange(of: route) {
            selection = nil; detailGame = nil
            // Do not steal the focus while the user is typing a search
            guard search.trimmingCharacters(in: .whitespaces).isEmpty else { return }
            DispatchQueue.main.async { contentFocused = true }
        }
        // Searching on pages without their own result list (news, Top 100) shows the results on the home page
        .onChange(of: search) {
            guard !search.trimmingCharacters(in: .whitespaces).isEmpty else { return }
            detailGame = nil
            switch route ?? .home {
            case .news, .top100, .homebrew: route = .home
            default: break
            }
        }
    }

    /// Only changes that affect detection trigger a new scan (not shaders etc.).
    private var scanSignature: [String] {
        store.config.systems.map { "\($0.id)|\($0.enabled)|\($0.folder)|\($0.extensions)|\($0.aliases ?? [])|\($0.directoryMarker ?? "")" }
            + store.config.ignoreFolders
    }

    private var errorBinding: Binding<Bool> {
        Binding(get: { launcher.error != nil }, set: { if !$0 { launcher.error = nil } })
    }

    // MARK: Sidebar

    private var systemsWithGames: [SystemConfig] {
        let list = store.config.systems.filter { $0.enabled && !(library.games[$0.id]?.isEmpty ?? true) }
        return list.isEmpty && library.hasScanned ? [] : list
    }

    private var sidebar: some View {
        List(selection: $route) {
            Section {
                if controller.connectedName != nil {
                    Label("Search", systemImage: "magnifyingglass")
                        .controllerFocusable(id: "route-search", radius: 8, zone: .sidebar, primary: { showKeyboard = true })
                }
                Label("Home", systemImage: "house").controllerFocusable(id: routeKey(.home), radius: 8, zone: .sidebar, primary: { route = .home })
                    .tag(Route.home)
                Label("Top 100", systemImage: "trophy").controllerFocusable(id: routeKey(.top100), radius: 8, zone: .sidebar, primary: { route = .top100 })
                    .tag(Route.top100)
                if store.config.homebrew?.enabled ?? false {
                    Label("Homebrew", systemImage: "sparkles").controllerFocusable(id: routeKey(.homebrew), radius: 8, zone: .sidebar, primary: { route = .homebrew })
                    .tag(Route.homebrew)
                }
                Label("Favorites", systemImage: "heart")
                    .badge(userData.favorites(from: library.allGames).count)
                    .controllerFocusable(id: routeKey(.favorites), radius: 8, zone: .sidebar, primary: { route = .favorites })
                    .tag(Route.favorites)
                Label("Recently played", systemImage: "clock").controllerFocusable(id: routeKey(.recent), radius: 8, zone: .sidebar, primary: { route = .recent })
                    .tag(Route.recent)
            }
            Section("Systems") {
                // Name only – clearly set, without a symbol in front
                ForEach(systemsWithGames) { system in
                    Text(system.name)
                        .font(.system(size: 14, weight: .medium, design: Theme.fontDesign))
                        .padding(.vertical, 1.5)
                        .badge(library.games[system.id]?.count ?? 0)
                        .controllerFocusable(id: routeKey(.system(system.id)), radius: 8, zone: .sidebar, primary: { route = .system(system.id) })
                        .tag(Route.system(system.id))
                }
            }
            Section {
                Label("All games", systemImage: "square.grid.3x3.fill")
                    .badge(library.totalCount)
                    .controllerFocusable(id: routeKey(.all), radius: 8, zone: .sidebar, primary: { route = .all })
                    .tag(Route.all)
                if store.config.news?.enabled ?? false {
                    Label("Retronews", systemImage: "newspaper").controllerFocusable(id: routeKey(.news), radius: 8, zone: .sidebar, primary: { route = .news })
                    .tag(Route.news)
                }
                if controller.connectedName != nil {
                    Label("Settings", systemImage: "gearshape")
                        .controllerFocusable(id: routeKey(.settings), radius: 8, zone: .sidebar, primary: { route = .settings })
                        .tag(Route.settings)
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
                    Text("Loading \(enrichment.phase.isEmpty ? "data" : enrichment.phase) …").font(.caption.weight(.medium))
                    ProgressView(value: enrichment.progress).controlSize(.small)
                    Text("\(enrichment.done) of \(enrichment.total)").font(.caption2).foregroundStyle(.secondary).monospacedDigit()
                }
            } else if library.isScanning {
                HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Scanning library …").font(.caption) }
            }
            if installer.isBusy {
                InstallerProgress(compact: true)
            }
            HStack(spacing: 6) {
                Image(systemName: controller.connectedName == nil ? "gamecontroller" : "gamecontroller.fill")
                Text(controller.connectedName ?? "No controller").lineLimit(1)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        // own background so the list below doesn't shine through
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

    /// Games of the current page (for keyboard/controller navigation).
    private var visibleGames: [Game] {
        let query = search.trimmingCharacters(in: .whitespaces)
        switch route ?? .home {
        case .home:
            return query.isEmpty ? [] : searchResults
        case .news, .homebrew, .settings:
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
                    CollectionPage(title: "Search", subtitle: "Results for “\(query)”", games: visibleGames,
                                   emptyText: "Nothing found.", emptySymbol: "magnifyingglass",
                                   selection: $selection, columns: $columns)
                }
            case .top100:
                TopGamesPage()
            case .news:
                NewsPage(openArticle: $openArticle, category: $newsCategory)
            case .homebrew:
                HomebrewPage()
            case .settings:
                ControllerSettingsPage()
            case .all:
                AllGamesPage(games: visibleGames, filter: $allFilter, selection: $selection, columns: $columns, sort: $sort)
            case .favorites:
                CollectionPage(title: "Favorites", subtitle: "Your favorite games at a glance.", games: visibleGames,
                               emptyText: "No favorites yet.\nTap the heart in the details or press Square on the controller.",
                               emptySymbol: "heart", selection: $selection, columns: $columns)
            case .recent:
                CollectionPage(title: "Recently played", subtitle: "Continue where you left off.", games: visibleGames,
                               emptyText: "Nothing played yet.", emptySymbol: "clock", selection: $selection, columns: $columns)
            case .system(let id):
                if let system = store.system(id) {
                    SystemPage(system: system, games: visibleGames, searching: !query.isEmpty,
                               selection: $selection, columns: $columns, sort: $sort)
                } else {
                    HomeView()
                }
            }
        }
        .overlay { detailPage }
        .animation(.spring(response: 0.38, dampingFraction: 0.9), value: detailGame?.id)
        .focusable()
        .focused($contentFocused)
        .focusEffectDisabled()
        .onKeyPress(.escape) {
            if showKeyboard { showKeyboard = false; return .handled }
            guard detailGame != nil else { return .ignored }
            closeDetail()
            return .handled
        }
        .onKeyPress(characters: CharacterSet(charactersIn: "[")) { press in
            guard press.modifiers.contains(.command), detailGame != nil else { return .ignored }
            closeDetail()
            return .handled
        }
        .onKeyPress(.upArrow) { handle(.up); return .handled }
        .onKeyPress(.downArrow) { handle(.down); return .handled }
        .onKeyPress(.leftArrow) { handle(.left); return .handled }
        .onKeyPress(.rightArrow) { handle(.right); return .handled }
        .onKeyPress(.return) { handle(.confirm); return .handled }
        .onKeyPress(.space) { handle(.details); return .handled }
    }

    /// Game page above the current page – the page below stays as it was (scroll position) for “Back”.
    @ViewBuilder
    private var detailPage: some View {
        if let game = detailGame {
            GameDetailView(game: game)
                .environment(\.closePopup, { closeDetail() })
                .environment(\.gameActions, GameActions(play: play, details: { openDetail($0) }, openSystem: { route = .system($0) },
                                                        openTop: { route = .top100 }))
                .background(Theme.page)
                .environment(\.focusLayer, 1)
                .id(game.id)
                .transition(.move(edge: .trailing).combined(with: .opacity))
        }
    }

    /// On-screen keyboard for the search (controller only).
    @ViewBuilder
    private var keyboardLayer: some View {
        if showKeyboard {
            ControllerKeyboard(text: $search, results: Array(searchResults.prefix(14)),
                               open: { game in showKeyboard = false; openDetail(game) },
                               play: { game in showKeyboard = false; play(game) },
                               close: { showKeyboard = false })
                .environment(\.focusLayer, 3)
        }
    }

    private func openDetail(_ game: Game) {
        detailNav.reset()
        focusBeforeDetail = FocusEngine.shared.focusedID
        detailGame = game
        // With the controller: start on “Play”
        if FocusEngine.shared.active {
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 350_000_000)
                FocusEngine.shared.focus("detail-play")
            }
        }
    }

    private func closeDetail() {
        detailGame = nil
        if let id = focusBeforeDetail { FocusEngine.shared.focusedID = id }
    }

    private func routeKey(_ r: Route) -> String { "route-" + String(describing: r) }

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
                        Text("running in \(running.emulatorName) · PS button quits").font(.caption).foregroundStyle(.secondary)
                    }
                    Button("Quit") { launcher.stop() }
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
        // Launch the chosen language version (playtime counts for the merged entry)
        let game = library.effective(chosen)
        guard let system = store.system(game.systemId) else { return }
        selection = chosen.id
        // If the RetroArch core is missing, it's downloaded first and the game launched afterwards
        if system.emulator == "retroarch", let core = system.core,
           FileManager.default.fileExists(atPath: (store.config.emulators["retroarch"]?.path ?? "").expandingTilde),
           !EmulatorInstaller.coreInstalled(core, config: store.config) {
            launcher.notice = "Loading the emulator core for \(system.name) …"
            Task {
                if await installer.ensureCore(core, store: store) {
                    launcher.notice = nil
                    launcher.launch(game, system: system, config: store.config)
                } else {
                    launcher.launch(game, system: system, config: store.config)   // shows the error with a hint
                }
            }
            return
        }
        launcher.launch(game, system: system, config: store.config)
    }

    /// Random game – opens the details so you can look at it first.
    private func surprise() {
        guard let game = library.allGames.randomElement() else { return }
        openDetail(game)
    }

    private func wireUp() {
        guard !wired else { return }
        wired = true
        launcher.onSessionEnd = { id, seconds in
            let primary = library.primaryId(for: id)
            userData.recordPlay(primary, seconds: seconds)
            if let game = library.allGames.first(where: { $0.id == primary }) {
                Task {
                    let unlocked = await AchievementService.shared.sessionEnded(game)
                    if unlocked > 0 { launcher.notice = "🏆 \(unlocked) new achievement\(unlocked == 1 ? "" : "s") unlocked in \(game.title)!" }
                }
            }
        }
        // Mouse back button closes the game page
        NSEvent.addLocalMonitorForEvents(matching: .otherMouseDown) { event in
            guard event.buttonNumber == 3, detailGame != nil else { return event }
            closeDetail()
            return nil
        }
        launcher.onRunningChanged = { running in controller.gameRunning = running }
        controller.onQuitRequest = { launcher.stop() }
        controller.onEvent = { event in handle(event) }
        launcher.store = store
        // PS button in game opens the game bar; there the gamepad controls the buttons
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
        // Locally stored SteamGridDB key (never in the repository) – take it over once
        if store.config.covers.steamGridDBKey.isEmpty && !LocalSecrets.steamGridDBKey.isEmpty {
            store.config.covers.steamGridDBKey = LocalSecrets.steamGridDBKey
            store.save()
            CoverService.clearMisses()   // new source: look again for covers not found so far
        }
        applyControllerSettings()
        // Once: remove old “not found” markers from the time of the cover server outage
        if cacheGeneration < 3 {
            CoverService.clearMisses()
            MetadataService.clearMisses()
            cacheGeneration = 3
        }
        library.onScanFinished = {
            userData.merge(primaryOf: library.primaryOf)
            // Put homebrew games where the system's games already are
            var folders: [String: URL] = [:]
            for (system, games) in library.games {
                if let dir = games.map(\.baseDir).first(where: { $0.lastPathComponent != "Homebrew" }) { folders[system] = dir }
            }
            homebrew.knownFolders = folders
            // Arcade: real titles instead of short names – load the database once, then rescan
            if !(library.games["arcade"]?.isEmpty ?? true) && !ArcadeNames.isAvailable {
                Task {
                    if await ArcadeNames.download() { library.scan(config: store.config) }
                }
            }
            enrichment.start(games: library.allGames, config: store.config)
            AchievementService.shared.matchLibrary(library.allGames)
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

    /// Controller and arrow keys: spatial focus over everything visible (sidebar, tiles, buttons, tabs, lists).
    private func handle(_ event: NavEvent) {
        guard launcher.running == nil else { return }
        if launcher.error != nil {
            if event == .confirm || event == .back { launcher.error = nil }
            return
        }
        let focus = FocusEngine.shared
        if showKeyboard {
            switch event {
            case .back, .search: showKeyboard = false
            case .favorite: if !search.isEmpty { search.removeLast() }
            case .details: search.append(" ")
            case .up, .down, .left, .right: focus.move(event)
            case .confirm: focus.activate()
            case .nextSystem, .previousSystem: break
            }
            return
        }
        switch event {
        case .search:
            if popup.isOpen { popup.close() }
            showKeyboard = true
        case .up, .down, .left, .right:
            focus.move(event)
        case .confirm:
            focus.activate()
        case .details:
            if !focus.secondary(), let game = detailGame { play(game) }
        case .favorite:
            if !focus.favorite(), let game = detailGame { userData.toggleFavorite(game.id) }
        case .back:
            if popup.isOpen {
                popup.close()
            } else if detailGame != nil {
                closeDetail()
            } else if !search.isEmpty {
                search = ""
            } else {
                focus.focusSidebar(routeKey(route ?? .home))
            }
        case .nextSystem, .previousSystem:
            let step: Int = event == .nextSystem ? 1 : -1
            if detailGame != nil { detailNav.stepTab(step) } else { stepRoute(step) }
        }
    }

    /// Pages in sidebar order (for L1/R1 and the sidebar focus).
    private var routeOrder: [Route] {
        var routes: [Route] = [.home, .top100]
        if store.config.homebrew?.enabled ?? false { routes.append(.homebrew) }
        routes += [.favorites, .recent]
        routes += systemsWithGames.map { Route.system($0.id) }
        routes.append(.all)
        if store.config.news?.enabled ?? false { routes.append(.news) }
        if controller.connectedName != nil { routes.append(.settings) }
        return routes
    }

    private func stepRoute(_ delta: Int) {
        let routes = routeOrder
        let current = routes.firstIndex(of: route ?? .home) ?? 0
        route = routes[min(max(current + delta, 0), routes.count - 1)]
    }

    /// Focus the first tile of the current page after leaving the sidebar.
    private func enterContent() {
        if case .home = route ?? .home, search.isEmpty, !controller.focusRows.isEmpty {
            controller.moveFocus(dx: 0, dy: 0)
        } else if let first = visibleGames.first {
            selection = first.id
        }
    }
}
