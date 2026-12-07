import AppKit
import SwiftUI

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
    /// The first-start setup is on screen (it sets the folders long before it's done)
    @State private var inSetup = false
    /// Owned here: a theme switch rebuilds the body (`.id(skins.revision)`), the running setup must survive that
    @State private var setup = FirstRunSetup()
    /// Where the app is (page, game page, search, popups) – shared by every layout and the controller
    @State private var router = AppRouter()
    /// Play, Bonus Round and the start-up wiring
    @State private var launch = LaunchCoordinator()
    @State private var columns = 5
    @State private var sort: SortMode = .title
    @State private var allFilter = "all"
    /// Keyboard focus of the content area – taken back after a page change (otherwise AppKit put it into the search field).
    @FocusState private var contentFocused: Bool
    @FocusState private var searchFocused: Bool
    /// Width of the content area (steps of 40 pt) – pages and tiles grow with it
    @State private var pageWidth: CGFloat = 1200
    @State private var isFullScreen = false
    /// Start: the splash only while there's really nothing to show yet (first start without a saved library)
    @State private var splash = false

    var body: some View {
        Group {
            if inSetup || !onboardingDone || store.config.libraryFolders.isEmpty {
                OnboardingView(model: setup) { exit in
                    if exit == .freeGames { router.go(.homebrew) }
                    onboardingDone = true
                    inSetup = false
                    setup = FirstRunSetup()   // “Setup Assistant …” starts from the welcome again
                }
                // The setup stays on screen until its last button – even after it has found the first folder
                .onAppear { inSetup = true }
                .environment(\.controllerFocusEnabled, true)
            } else {
                main
                    .overlay {
                        if splash {
                            SlotSplash().transition(.opacity)
                        }
                    }
                    .animation(.easeOut(duration: 0.22), value: splash)
                    .task {
                        // Splash “Slot In”: only if the library isn't there after 150 ms, then at least 450 ms,
                        // and never longer than 4 s – the data keeps loading in the background
                        try? await Task.sleep(for: .milliseconds(150))
                        guard !library.isReady else { return }
                        splash = true
                        let shown = Date()
                        while !library.isReady && Date().timeIntervalSince(shown) < 4 {
                            try? await Task.sleep(for: .milliseconds(50))
                        }
                        let rest: Double = 0.45 - Date().timeIntervalSince(shown)
                        if rest > 0 { try? await Task.sleep(for: .seconds(rest)) }
                        splash = false
                    }
            }
        }
        .environment(\.gameActions, router.actions(play: play))
        .environment(router.popup)
        .environment(router.detailNav)
        .environment(router)
        .onAppear(perform: wireUp)
        .onChange(of: store.config.controller) { launch.applyControllerSettings() }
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
            if let content = router.popup.content {
                PopupContainer(close: { router.popup.close() }) { content }
                    .environment(\.focusLayer, 2)
                    .id(router.popup.token)
            }
        }
        .animation(.easeOut(duration: 0.18), value: router.popup.token)
        .animation(.easeOut(duration: 0.18), value: router.popup.isOpen)
    }

    // MARK: Hauptfenster

    /// Split view with toolbar – kept apart from `main` so the compiler stays fast.
    private var splitView: some View {
        windowColumns
        .toolbarBackground(.hidden, for: .windowToolbar)
        // One backdrop for the whole window (LayLow: the floating sidebar sits on it)
        .background { if Theme.laylow { ThemeBackdrop().ignoresSafeArea() } }
        .environment(\.sharedBackdrop, Theme.laylow)
    }

    /// LayLow: own two-column layout with fixed frames – the sidebar can never be pushed by a page that
    /// wants to be wider (that moved it on every click). No toolbar: the window buttons sit above the panel,
    /// and full screen shows no grey title-bar strip.
    @ViewBuilder
    private var windowColumns: some View {
        if Theme.laylow {
            GeometryReader { geo in
                let size = geo.size
                let safeTop = geo.safeAreaInsets.top
                LayLowColumns(size: size, safeTop: safeTop, fullScreen: isFullScreen, sidebar: laylowSidebar, detail: detail)
            }
            .ignoresSafeArea(.container, edges: .top)
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didEnterFullScreenNotification)) { _ in isFullScreen = true }
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didExitFullScreenNotification)) { _ in isFullScreen = false }
        } else {
            NavigationSplitView {
                sidebar
            } detail: {
                detail
            }
        }
    }

    // Split in three steps: one long modifier chain took the type checker ~1.4 s (limit 1.5 s)
    private var main: some View {
        withOverlays
            .onChange(of: router.detailGame) { if router.detailGame == nil { launch.reveal = nil } }
            .environment(\.controllerFocusEnabled, true)
            .background(MainWindowReader())
            .onChange(of: router.route) {
                router.selection = nil; router.detailGame = nil
                // Do not steal the focus while the user is typing a search
                guard router.search.trimmingCharacters(in: .whitespaces).isEmpty else { return }
                DispatchQueue.main.async { contentFocused = true }
            }
            // Searching on pages without their own result list (news, Top 100) shows the results on the home page
            .onChange(of: router.search) {
                guard !router.search.trimmingCharacters(in: .whitespaces).isEmpty else { return }
                router.detailGame = nil
                switch router.route ?? .home {
                case .news, .top100, .homebrew: router.route = .home
                default: break
                }
            }
    }

    private var withAlert: some View {
        splitView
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
    }

    private var withOverlays: some View {
        withAlert
            .overlay(alignment: .bottom) { statusOverlay }
            .overlay { keyboardLayer }
            .overlay { testerLayer }
            .onChange(of: skins.revision) { controller.applyLight() }
            .animation(.spring(response: 0.35, dampingFraction: 0.9), value: router.showKeyboard)
            .overlay(alignment: .bottomTrailing) { hintLayer }
            .overlay { revealLayer }
            .modifier(UpdatePrompts(popup: router.popup, gameRunning: launcher.running != nil))
    }

    @ViewBuilder private var testerLayer: some View {
        if controller.testing {
            ControllerTester().environment(\.focusLayer, 4).transition(.opacity)
        }
    }

    @ViewBuilder private var hintLayer: some View {
        if FocusEngine.shared.active && controller.connectedName != nil && !router.showKeyboard {
            ControllerHintBar(onPage: router.detailGame != nil || router.popup.isOpen, glyphs: controller.glyphs)
                .padding(18)
                .transition(.opacity)
        }
    }

    @ViewBuilder private var revealLayer: some View {
        if let reveal = launch.reveal {
            BonusRoundLayer(show: reveal) { won, linger in
                // The game page opens behind the fading curtain – no glimpse of the old page in between
                launch.bonusRoundWon(won, linger: linger)
            }
            .id(reveal.id)
            .transition(.opacity)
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
        LaunchCoordinator.systemsWithGames(config: store.config, library: library)
    }

    /// Classic sidebar (system split view): search on top, footer at the bottom.
    private var sidebar: some View {
        sidebarList
            .scrollContentBackground(Theme.sidebar == nil ? .automatic : .hidden)
            .safeAreaInset(edge: .top, spacing: 0) { sidebarSearch }
            .safeAreaInset(edge: .bottom) { sidebarFooter }
            .background { Theme.sidebar ?? Color.clear }
            .navigationSplitViewColumnWidth(min: 220, ideal: 260, max: 340)
    }

    /// LayLow: floating glass panel – search, list and footer stacked (a footer in a safe-area inset
    /// was lifted into the title bar by SwiftUI).
    private var laylowSidebar: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        return VStack(spacing: 0) {
            sidebarSearch.padding(.top, 6)
            if Theme.boxStage {
                laylowNav
            } else {
                sidebarList
                    .listStyle(.sidebar)
                    .scrollContentBackground(.hidden)
            }
            sidebarFooter
        }
        .background { GlassSidebar() }
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
    }

    /// LayLow v2: own rows (SideRow) instead of the system list selection.
    private var laylowNav: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                navRow("Home", icon: "house", .home)
                navRow("Top 100", icon: "list.number", .top100)
                if store.config.homebrew?.enabled ?? false { navRow("Free games", icon: "peace", .homebrew) }
                navRow("Favorites", icon: "heart", .favorites, badge: userData.favorites(from: library.allGames).count)
                navRow("Recently played", icon: "clock", .recent)
                SideRow(title: "Bonus Round", icon: "shuffle", tag: "PLAY") { surprise() }
                    .disabled(library.allGames.isEmpty)
                    .help("Can’t decide? Play for it – win a good one, lose and take what you get.")
                    .controllerFocusable(id: "route-random", radius: 9, zone: .sidebar, primary: { surprise() })
                Text("Systems")
                    .font(.system(size: 11.5, weight: .semibold, design: Theme.fontDesign))
                    .foregroundStyle(Theme.secondaryText)
                    .padding(.leading, 10)
                    .padding(.top, 16)
                    .padding(.bottom, 4)
                ForEach(systemsWithGames) { system in
                    navRow(system.name, icon: nil, .system(system.id), badge: library.games[system.id]?.count ?? 0, strong: true)
                }
                Spacer().frame(height: 12)
                navRow("All games", icon: "square.grid.3x3.fill", .all, badge: library.totalCount)
                if store.config.news?.enabled ?? false { navRow("Retronews", icon: "newspaper", .news) }
                if controller.connectedName != nil { navRow("Settings", icon: "gearshape", .settings) }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 8)
        }
        .scrollIndicators(.never)
    }

    private func navRow(_ title: String, icon: String?, _ r: Route, badge: Int? = nil, strong: Bool = false) -> some View {
        SideRow(title: title, icon: icon, badge: badge, active: (router.route ?? .home) == r, strong: strong) { go(r) }
            .controllerFocusable(id: routeKey(r), radius: 9, zone: .sidebar, primary: { go(r) })
    }

    private var sidebarList: some View {
        List(selection: routeSelection) {
            Section {
                Label("Home", systemImage: "house").controllerFocusable(id: routeKey(.home), radius: 8, zone: .sidebar, primary: { go(.home) })
                    .tag(Route.home).modifier(ReselectTap { go(Route.home) })
                Label("Top 100", systemImage: "list.number").controllerFocusable(id: routeKey(.top100), radius: 8, zone: .sidebar, primary: { go(.top100) })
                    .tag(Route.top100).modifier(ReselectTap { go(Route.top100) })
                if store.config.homebrew?.enabled ?? false {
                    Label { Text("Free games") } icon: { SidebarIcon(name: "peace") }.controllerFocusable(id: routeKey(.homebrew), radius: 8, zone: .sidebar, primary: { go(.homebrew) })
                    .tag(Route.homebrew).modifier(ReselectTap { go(Route.homebrew) })
                }
                Label("Favorites", systemImage: "heart")
                    .badge(userData.favorites(from: library.allGames).count)
                    .controllerFocusable(id: routeKey(.favorites), radius: 8, zone: .sidebar, primary: { go(.favorites) })
                    .tag(Route.favorites).modifier(ReselectTap { go(Route.favorites) })
                Label("Recently played", systemImage: "clock").controllerFocusable(id: routeKey(.recent), radius: 8, zone: .sidebar, primary: { go(.recent) })
                    .tag(Route.recent).modifier(ReselectTap { go(Route.recent) })
                // Dice: a random game from the collection (a button, not a page)
                Button { surprise() } label: {
                    Label("Bonus Round", systemImage: "shuffle")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(library.allGames.isEmpty)
                .help("Can’t decide? Let RetroSlim pick.")
                .controllerFocusable(id: "route-random", radius: 8, zone: .sidebar, primary: { surprise() })
            }
            Section("Systems") {
                // Name only – clearly set, without a symbol in front
                ForEach(systemsWithGames) { system in
                    Text(system.name)
                        .font(.system(size: 14, weight: .medium, design: Theme.fontDesign))
                        .padding(.vertical, 1.5)
                        .badge(library.games[system.id]?.count ?? 0)
                        .controllerFocusable(id: routeKey(.system(system.id)), radius: 8, zone: .sidebar, primary: { go(.system(system.id)) })
                        .tag(Route.system(system.id)).modifier(ReselectTap { go(Route.system(system.id)) })
                }
            }
            Section {
                Label("All games", systemImage: "square.grid.3x3.fill")
                    .badge(library.totalCount)
                    .controllerFocusable(id: routeKey(.all), radius: 8, zone: .sidebar, primary: { go(.all) })
                    .tag(Route.all).modifier(ReselectTap { go(Route.all) })
                if store.config.news?.enabled ?? false {
                    Label("Retronews", systemImage: "newspaper").controllerFocusable(id: routeKey(.news), radius: 8, zone: .sidebar, primary: { go(.news) })
                    .tag(Route.news).modifier(ReselectTap { go(Route.news) })
                }
                if controller.connectedName != nil {
                    Label("Settings", systemImage: "gearshape")
                        .controllerFocusable(id: routeKey(.settings), radius: 8, zone: .sidebar, primary: { go(.settings) })
                        .tag(Route.settings).modifier(ReselectTap { go(Route.settings) })
                }
            }
        }
    }

    /// LayLow: distance of the floating panel to the window edges.
    static let floatInset: CGFloat = 16

    /// The one search of the app: typing filters right away, Return opens the first hit, ⌘F jumps here.
    /// With the controller, Cross on it opens the on-screen keyboard (same text).
    private var sidebarSearch: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
            TextField("Search games", text: $router.search)
                .textFieldStyle(.plain)
                .focused($searchFocused)
                .onSubmit { if let first = searchResults.first { openDetail(first) } }
            if !router.search.isEmpty {
                Button { router.search = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Clear search")
            }
        }
        .font(.system(size: 13))
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Color.primary.opacity(searchFocused ? 0.1 : 0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(searchFocused ? 0.22 : 0.07), lineWidth: 1)
        }
        .controllerFocusable(id: "route-search", radius: 10, zone: .sidebar, primary: { router.showKeyboard = true })
        .background {
            Button("") { searchFocused = true }
                .keyboardShortcut("f", modifiers: .command)
                .opacity(0)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 10)
        .padding(.top, 6)
        .padding(.bottom, 8)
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
                HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Looking through your games …").font(.caption) }
            }
            if installer.isBusy {
                InstallerProgress(compact: true)
            }
            HStack(spacing: 6) {
                Image(systemName: controller.connectedName == nil ? "gamecontroller" : "gamecontroller.fill")
                Text(controller.connectedName ?? "No controller").lineLimit(1)
                Spacer(minLength: 4)
                Button { library.scan(config: store.config) } label: {
                    Image(systemName: "arrow.clockwise").font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(.plain)
                .disabled(library.isScanning)
                .help("Rescan library (⌘R)")
                .controllerFocusable(id: "route-rescan", radius: 6, zone: .sidebar, primary: { library.scan(config: store.config) })
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        // own background so the list below doesn't shine through
        .background {
            if Theme.laylow {
                Rectangle().fill(.ultraThinMaterial).environment(\.colorScheme, .dark)
            } else if let sidebar = Theme.sidebar {
                sidebar
            } else {
                Rectangle().fill(.bar)
            }
        }
        .overlay(alignment: .top) { Divider().opacity(0.5) }
    }

    // MARK: Inhalt

    private var searchResults: [Game] {
        let query = router.search.trimmingCharacters(in: .whitespaces)
        return library.allGames.filter { $0.title.localizedCaseInsensitiveContains(query) }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    /// Games of the current page (for keyboard/controller navigation).
    private var visibleGames: [Game] {
        let query = router.search.trimmingCharacters(in: .whitespaces)
        switch router.route ?? .home {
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
            // Look each year up once, not on every comparison
            let years: [String: String] = Dictionary(games.map { ($0.id, MetadataService.stored(for: $0)?.year ?? "9999") },
                                                     uniquingKeysWith: { first, _ in first })
            return games.sorted { (years[$0.id] ?? "9999") < (years[$1.id] ?? "9999") }
        }
    }

    @ViewBuilder
    private var detail: some View {
        let query = router.search.trimmingCharacters(in: .whitespaces)
        Group {
            switch router.route ?? .home {
            case .home:
                if query.isEmpty {
                    HomeView()
                } else {
                    CollectionPage(title: "Search", subtitle: "Results for “\(query)”", games: visibleGames,
                                   emptyText: "Nothing found.", emptySymbol: "magnifyingglass",
                                   selection: $router.selection, columns: $columns)
                }
            case .top100:
                TopGamesPage()
            case .news:
                NewsPage(openArticle: $router.openArticle, category: $router.newsCategory)
            case .homebrew:
                HomebrewPage()
            case .settings:
                ControllerSettingsPage()
            case .all:
                AllGamesPage(games: visibleGames, filter: $allFilter, selection: $router.selection, columns: $columns, sort: $sort)
            case .favorites:
                CollectionPage(title: "Favorites", subtitle: "The ones you’d save from a fire.", games: visibleGames,
                               emptyText: "No favorites yet.\nTap the heart in the details or press Square on the controller.",
                               emptySymbol: "heart", selection: $router.selection, columns: $columns, art: .heart, favoritesFilter: false)
            case .recent:
                CollectionPage(title: "Recently played", subtitle: "Right where you left off. No judgement.", games: visibleGames,
                               emptyText: "Nothing played yet.", emptySymbol: "clock", selection: $router.selection, columns: $columns)
            case .system(let id):
                if let system = store.system(id) {
                    SystemPage(system: system, games: visibleGames, searching: !query.isEmpty,
                               selection: $router.selection, columns: $columns, sort: $sort)
                } else {
                    HomeView()
                }
            }
        }
        .modifier(WindowTopPadding(skip: (router.route ?? .home) == .home && query.isEmpty))
        .environment(\.pageCovered, router.detailGame != nil || launch.reveal != nil)
        .overlay { detailPage }
        .environment(\.pageWidth, pageWidth)
        .background {
            GeometryReader { geo in
                Color.clear
                    .onAppear { updatePageWidth(geo.size.width) }
                    .onChange(of: geo.size.width) { _, width in updatePageWidth(width) }
            }
        }
        .animation(.spring(response: 0.38, dampingFraction: 0.9), value: router.detailGame?.id)
        .focusable()
        .focused($contentFocused)
        .focusEffectDisabled()
        // On-screen keyboard open: the Mac keyboard types into the search as well
        .onKeyPress(phases: .down) { press in router.typeIntoSearch(press) }
        .onChange(of: router.showKeyboard) { if router.showKeyboard { contentFocused = true } }
        .onAppear { DispatchQueue.main.async { contentFocused = true } }
        .onKeyPress(.escape) {
            if router.showKeyboard { router.showKeyboard = false; return .handled }
            guard router.detailGame != nil else { return .ignored }
            closeDetail()
            return .handled
        }
        .onKeyPress(characters: CharacterSet(charactersIn: "[")) { press in
            guard press.modifiers.contains(.command), router.detailGame != nil else { return .ignored }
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
        if let game = router.detailGame {
            GameDetailView(game: game)
                .environment(\.closePopup, { closeDetail() })
                .environment(\.gameActions, router.detailActions(play: play))
                .modifier(LeadingBleed())
                .background(Theme.page)
                .environment(\.focusLayer, 1)
                .environment(\.pageCovered, launch.reveal != nil)
                .id(game.id)
                .transition(.move(edge: .trailing).combined(with: .opacity))
        }
    }

    /// On-screen keyboard for the search (controller only).
    @ViewBuilder
    private var keyboardLayer: some View {
        if router.showKeyboard {
            ControllerKeyboard(text: $router.search, results: Array(searchResults.prefix(14)),
                               open: { game in router.showKeyboard = false; openDetail(game) },
                               play: { game in router.showKeyboard = false; play(game) },
                               close: { router.showKeyboard = false })
                .environment(\.focusLayer, 3)
        }
    }

    /// Sidebar selection; choosing the entry that is already active closes the game page and returns to the top.
    private var routeSelection: Binding<Route?> {
        Binding(get: { router.route }, set: { newValue in
            guard let newValue else { return }
            router.go(newValue)
        })
    }

    private func go(_ r: Route) { router.go(r) }
    private func routeKey(_ r: Route) -> String { AppRouter.key(r) }
    private func openDetail(_ game: Game) { router.openDetail(game) }
    private func closeDetail() { router.closeDetail() }
    private func play(_ game: Game) { launch.play(game) }
    private func surprise() { launch.surprise() }
    private func handle(_ event: NavEvent) { launch.handle(event) }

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
                        Text("running in \(running.emulatorName) · PS button quits")
                            .font(.caption).foregroundStyle(.secondary)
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


    // MARK: Start

    private func wireUp() {
        launch.start(LaunchCoordinator.Services(store: store, library: library, launcher: launcher, controller: controller,
                                                userData: userData, enrichment: enrichment, installer: installer, skins: skins,
                                                news: news, homebrew: homebrew),
                     router: router)
    }

    // MARK: Window width

    private func updatePageWidth(_ width: CGFloat) {
        let stepped: CGFloat = (width / 40).rounded() * 40
        if stepped != pageWidth { pageWidth = stepped }
    }
}


/// LayLow window layout with explicit frames for both columns. Origin = top of the window
/// (title-bar area included); the page keeps its distance to the title bar, the panel starts just
/// below the window buttons (full screen: small inset at the top).
private struct LayLowColumns<Sidebar: View, Detail: View>: View {
    let size: CGSize
    let safeTop: CGFloat
    let fullScreen: Bool
    let sidebar: Sidebar
    let detail: Detail

    static var column: CGFloat { Theme.boxStage ? 283 : 284 }

    var body: some View {
        if Theme.boxStage { boxColumns } else { columns }
    }

    /// LayLow v2: panel a little further in and lower; the page reaches up to the window top
    /// (its safe area keeps the content below the title strip, headers may draw behind it).
    private var boxColumns: some View {
        let panelTop: CGFloat = fullScreen ? 8 : 42
        let panelHeight = max(0, size.height - panelTop - 16)
        let detailWidth = max(0, size.width - Self.column)
        // Page below, panel on top: the home header's picture may run behind the panel (whole window width)
        return ZStack(alignment: .topLeading) {
            detail
                .environment(\.windowTopInset, fullScreen ? 14 : max(safeTop, 28))
                .environment(\.windowLeadingInset, Self.column)
                .frame(width: detailWidth, height: size.height)
                .padding(.leading, Self.column)
            sidebar
                .frame(width: 232, height: panelHeight)
                .padding(.leading, 26)
                .padding(.top, panelTop)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }

    private var columns: some View {
        let inset = RootView.floatInset
        // Window: below the window buttons (title bar ≈ 28 pt); full screen: small inset
        let panelTop: CGFloat = fullScreen ? inset / 2 : max(safeTop, 28) + 6
        let panelHeight = max(0, size.height - panelTop - inset)
        let detailWidth = max(0, size.width - Self.column)
        let detailHeight = max(0, size.height - safeTop)
        return HStack(alignment: .top, spacing: 0) {
            sidebar
                .frame(width: Self.column - 2 * inset, height: panelHeight)
                .padding(.horizontal, inset)
                .padding(.top, panelTop)
            detail
                .frame(width: detailWidth, height: detailHeight)
                .clipped()
                .padding(.top, safeTop)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }
}

/// Click on a sidebar row: navigates itself (a tap gesture on macOS List rows swallows the selection) and also fires on the active row.
private struct ReselectTap: ViewModifier {
    let action: () -> Void
    func body(content: Content) -> some View {
        content.simultaneousGesture(TapGesture().onEnded { action() })
    }
}

/// Height of the window's title strip above a page that reaches up to the window top (LayLow v2); 0 elsewhere.
private struct WindowTopInsetKey: EnvironmentKey { static let defaultValue: CGFloat = 0 }

private struct WindowLeadingInsetKey: EnvironmentKey { static let defaultValue: CGFloat = 0 }

extension EnvironmentValues {
    /// Width of the window area left of the page (sidebar column), LayLow v2.
    var windowLeadingInset: CGFloat {
        get { self[WindowLeadingInsetKey.self] }
        set { self[WindowLeadingInsetKey.self] = newValue }
    }
    var windowTopInset: CGFloat {
        get { self[WindowTopInsetKey.self] }
        set { self[WindowTopInsetKey.self] = newValue }
    }
}

/// Keeps a page below the title strip; the home page of LayLow v2 handles it itself (its header band runs up to the top).
private struct WindowTopPadding: ViewModifier {
    @Environment(\.windowTopInset) private var inset
    let skip: Bool
    func body(content: Content) -> some View { content.padding(.top, skip ? 0 : inset) }
}

/// LayLow v2: the view also covers the sidebar column (whole window width; the panel lies on top).
struct LeadingBleed: ViewModifier {
    @Environment(\.windowLeadingInset) private var lead
    func body(content: Content) -> some View { content.padding(.leading, -lead) }
}
