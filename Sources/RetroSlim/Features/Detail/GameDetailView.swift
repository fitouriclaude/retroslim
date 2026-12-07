import AppKit
import SwiftUI

/// Game page (replaces the popup): hero with play bar, sticky tabs, “Back” to the previous page.
/// Controller: L1/R1 or left/right switch tabs, up/down move through rows, Cross plays, Circle goes back.
struct GameDetailView: View {
    typealias Tab = DetailTab

    @Environment(ConfigStore.self) private var store
    @Environment(UserDataStore.self) private var userData
    @Environment(LibraryStore.self) private var library
    @Environment(ControllerManager.self) private var controller
    @Environment(\.gameActions) private var actions
    @Environment(\.closePopup) private var dismiss
    @Environment(DetailNav.self) private var nav
    @Environment(\.pageWidth) private var pageWidth
    @Environment(HomebrewService.self) private var homebrew
    @Environment(EmulatorInstaller.self) private var installer
    @AppStorage("box3D") private var box3D = true
    let game: Game
    @State private var info: GameInfo?
    @State private var loadingInfo = true
    @State private var speedruns: SpeedrunInfo?
    @State private var loadingRuns = false
    @State private var runsLoaded = false
    @State private var refreshing = false
    @State private var achievements: RAGameProgress?
    /// 0–5 in half steps; nil = no rating found (nothing shown)
    @State private var rating: Double?
    @State private var loadingAchievements = false
    @AppStorage(SectionPage.detail.key) private var sectionOrder = ""

    private var system: SystemConfig? { store.system(game.systemId) }
    @State private var tabPinned = false
    @Environment(\.windowTopInset) private var topInset
    /// LayLow v2: the page spans the whole window (behind the sidebar); its content stays in the page column.
    @Environment(\.windowLeadingInset) private var lead
    private var metrics: PageMetrics { PageMetrics(width: pageWidth) }

    // MARK: Free games (opened from the Free games portal)

    /// The free game behind this page, when it was opened from the portal.
    private var offer: FreeItem? { FreeOffers.shared.items[game.id] }
    private var freeOps: FreeOps { FreeOps(store: store, library: library, homebrew: homebrew, installer: installer) }
    /// Not on the Mac yet: the page shows “Get” and the source's details instead of play stats.
    private var isOffer: Bool {
        guard let offer else { return false }
        return !freeOps.isInstalled(offer)
    }
    /// Homebrew has no Wikipedia articles – a search would only find namesakes.
    private var skipsWikipedia: Bool { offer.map { !$0.usesWikipedia } ?? false }

    /// Backstory: new records carry topics; older ones only plain sentences (filtered the same way).
    private var stories: [GameStory] {
        if let stories = info?.stories { return stories }
        return (info?.facts ?? []).filter { MetadataService.interest($0) >= 3 }.map { GameStory(topic: "Did you know", text: $0) }
    }

    private var tabs: [Tab] {
        if isOffer { return [.overview] }
        var list: [Tab] = [.overview]
        if AchievementService.enabled && AchievementService.consoles[game.systemId] != nil { list.append(.achievements) }
        if let system, CheatService.isSupported(system, config: store.config) { list.append(.cheats) }
        list.append(.saves)
        if loadingInfo || !stories.isEmpty || !(info?.credits ?? []).isEmpty { list.append(.facts) }
        list.append(.speedruns)
        return list
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                    hero.id("top")
                    Section {
                        tabContent
                            .padding(.horizontal, Theme.pageMargin)
                            .padding(.top, 26)
                            .padding(.bottom, 70)
                            .frame(maxWidth: metrics.detailWidth, alignment: .leading)
                            .padding(.leading, lead + edgeExtra)
                            .frame(maxWidth: .infinity, alignment: columnAlignment)
                    } header: {
                        tabBar
                    }
                }
            }
            .coordinateSpace(name: "detailScroll")
            .onPreferenceChange(TabPinKey.self) { y in
                let pinned = y <= 0.5
                if pinned != tabPinned { tabPinned = pinned }
            }
            .onChange(of: nav.row) { _, row in
                withAnimation(.easeInOut(duration: 0.2)) {
                    if row < 0 { proxy.scrollTo("top", anchor: .top) } else { proxy.scrollTo("row-\(row)", anchor: .center) }
                }
            }
        }
        .overlay(alignment: .top) {
            // Back sits top right, flush with the folder button of the play bar
            HStack(spacing: 0) {
                Spacer(minLength: 0)
                backButton
            }
            .padding(.horizontal, Theme.pageMargin - 18 + 2)
            .frame(maxWidth: metrics.detailWidth)
            .padding(.leading, lead + edgeExtra)
            .frame(maxWidth: .infinity, alignment: columnAlignment)
            .padding(.top, topInset)
        }
        .themePage()
        .onAppear { adoptFreeOffer() }
        .onChange(of: game.id) { adoptFreeOffer() }
        .task(id: game.id) {
            nav.tabs = tabs
            if !tabs.contains(nav.tab) { nav.tab = .overview }
            AmbientArt.shared.show(game)
            await loadInfo(force: false)
        }
        .task(id: game.id) { await loadOfferDetail() }
        .onChange(of: isOffer) { syncTabs() }
        .onChange(of: loadingInfo) { syncTabs() }
        .task(id: game.id) { await loadAchievements(force: false) }
        .task(id: ratingKey) { await loadRating() }
        .onChange(of: AchievementService.shared.revision) { Task { await loadAchievements(force: true) } }
        .onChange(of: nav.tab) {
            if nav.tab == .speedruns && !runsLoaded { Task { await loadRuns(force: false) } }
            if nav.tab != .cheats && nav.tab != .achievements { nav.rowCount = nav.tab == .overview ? overviewIDs.count : 0 }
        }
    }

    @ViewBuilder
    private var tabContent: some View {
        switch nav.tab {
        case .overview: overview
        case .achievements: AchievementsTab(progress: achievements, loading: loadingAchievements)
        case .cheats: CheatSection(game: library.effective(game), fullPage: true)
        case .saves: SaveStateSection(game: library.effective(game))
        case .facts: factsTab
        case .speedruns: speedrunTab
        }
    }

    private var backButton: some View {
        Button { dismiss() } label: {
            HStack(spacing: 6) {
                Image(systemName: "chevron.left").font(.system(size: 13, weight: .bold))
                Text("Back")
                if controller.connectedName != nil {
                    Image(systemName: controller.glyphs.back).font(.system(size: 12, weight: .bold)).opacity(0.75)
                }
            }
            .font(Theme.font(14, .semibold))
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(.ultraThinMaterial, in: Capsule())
            .environment(\.colorScheme, .dark)
        }
        .buttonStyle(.plain).controllerFocusable()
        .foregroundStyle(.white)
        .padding(18)
        .help("Back (Esc · ⌘[ · mouse back button · Circle)")
    }

    private var tabBar: some View {
        HStack(spacing: 6) {
            ForEach(tabs) { t in
                Button { nav.tab = t; nav.row = -1 } label: {
                    TabLabel(selected: nav.tab == t) {
                        Text(t.rawValue.uppercased()).font(Theme.font(12.5, .bold)).tracking(0.6)
                        if t == .achievements, let a = achievements, a.total > 0 {
                            Text("\(a.unlocked)/\(a.total)").font(.system(size: 10.5, weight: .bold).monospacedDigit())
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Theme.accent.opacity(0.2), in: Capsule())
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .fixedSize()
                    .contentShape(Capsule())
                    .overlay(alignment: .bottom) {
                        Rectangle().fill(nav.tab == t ? Theme.accent : Color.clear)
                            .frame(height: 3)
                            .padding(.horizontal, 10)
                            .offset(y: 10)
                    }
                }
                .buttonStyle(.plain).controllerFocusable(radius: 999)
            }
            Spacer()
            if controller.connectedName != nil {
                Text("\(controller.glyphs.previousLabel) · \(controller.glyphs.nextLabel) switch tabs").font(Theme.font(11, .medium)).foregroundStyle(Theme.secondaryText)
            }
        }
        .padding(.leading, Theme.pageMargin - 10)
        .padding(.trailing, Theme.pageMargin)
        .frame(maxWidth: metrics.detailWidth)
        .padding(.leading, lead + edgeExtra)
        .frame(maxWidth: .infinity, alignment: columnAlignment)
        .padding(.top, 12)
        .padding(.bottom, 10)
        .background(alignment: .bottom) {
            Theme.page.opacity(0.94).padding(.top, -pinOffset)
        }
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.text.opacity(0.08)).frame(height: 1) }
        .background {
            GeometryReader { g in
                Color.clear.preference(key: TabPinKey.self, value: g.frame(in: .named("detailScroll")).minY)
            }
        }
        .offset(y: pinOffset)
    }

    private func loadAchievements(force: Bool) async {
        guard AchievementService.enabled, AchievementService.consoles[game.systemId] != nil else { return }
        loadingAchievements = true
        achievements = await AchievementService.shared.progress(for: library.effective(game), force: force)
        loadingAchievements = false
    }

    private func syncTabs() {
        nav.tabs = tabs
        if !tabs.contains(nav.tab) { nav.tab = .overview }
    }

    // MARK: Laden

    /// Downloaded free games opened from the library: link them to their catalogue entry, so the page shows the
    /// same text and pictures as on Free games and the box back gets them too.
    private func adoptFreeOffer() {
        guard offer == nil, game.url.deletingLastPathComponent().lastPathComponent == "Homebrew" else { return }
        SMSPowerHomebrew.shared.loadIfNeeded()
        Retrobrews.shared.loadIfNeeded()
        ArchiveGames.shared.loadIfNeeded()
        let path: String = game.url.resolvingSymlinksInPath().path
        let ops = freeOps
        for item in FreeCatalog.all(store: store, homebrew: homebrew) {
            guard let stand = ops.standIn(item), stand.url.resolvingSymlinksInPath().path == path else { continue }
            FreeOffers.shared.register(item, gameId: game.id)
            ops.registerArt(item, game: game)
            return
        }
    }

    /// SMS Power! keeps text and picture on each game's own page.
    private func loadOfferDetail() async {
        guard let offer, case .sms(let g) = offer.kind, SMSPowerHomebrew.shared.details[g.id] == nil else { return }
        _ = await SMSPowerHomebrew.shared.detail(for: g)
        FreeOffers.shared.refresh(gameId: game.id, store: store)
        if let fresh = FreeOffers.shared.items[game.id] { freeOps.registerArt(fresh, game: game) }
    }

    private func loadInfo(force: Bool) async {
        if skipsWikipedia {
            loadingInfo = false
            return
        }
        loadingInfo = true
        info = MetadataService.stored(for: game)
        if let system, store.config.metadata.enabled, force || info == nil || (info?.schema ?? 1) < MetadataService.schema {
            if force { await MetadataService.shared.invalidate(game) }
            let fresh = await MetadataService.shared.info(for: game, system: system, language: store.config.metadata.language,
                                                          minSchema: MetadataService.schema)
            if fresh != nil || force { info = fresh }
        }
        loadingInfo = false
    }

    private var ratingKey: String { game.id + "|" + (loadingInfo ? "…" : (info?.wikidataId ?? "-")) }

    /// Stars: cached value at once, then the sources in the background (after the Wikipedia info, which knows the Wikidata item).
    private func loadRating() async {
        guard !isOffer, let system else { rating = nil; return }
        let id = game.id
        rating = await RatingService.shared.cached(game)
        if loadingInfo && !skipsWikipedia { return }   // runs again once the info (with its Wikidata item) is there
        let fresh = await RatingService.shared.rating(for: game, system: system, wikidataId: info?.wikidataId)
        guard !Task.isCancelled, id == game.id, fresh != rating else { return }
        withAnimation(.easeOut(duration: 0.35)) { rating = fresh }
    }

    private func loadRuns(force: Bool) async {
        loadingRuns = true
        speedruns = await SpeedrunService.shared.info(for: game, force: force)
        loadingRuns = false
        runsLoaded = true
    }

    // MARK: Kopfbereich

    private var hero: some View {
        let accent = Color(hex: system?.accent, fallback: .indigo)
        // One background for header and play bar: the colour runs on behind the play bar and fades into the page
        let fade = LinearGradient(stops: [
            .init(color: .clear, location: 0),
            .init(color: Theme.page.opacity(0.35), location: 0.5),
            .init(color: Theme.page.opacity(0.75), location: 0.8),
            .init(color: Theme.page.opacity(0.94), location: 1)
        ], startPoint: .top, endPoint: .bottom)
        return VStack(spacing: 0) {
                HStack(alignment: .center, spacing: 32) {
                    // Left edge of the cover lines up with the Play button below (cover sits bottom-left in its box)
                    heroCover
                    VStack(alignment: .leading, spacing: 9) {
                        HStack(alignment: .center, spacing: 10) {
                            Button { actions.openSystem(game.systemId) } label: {
                                Text(eyebrow).font(Theme.eyebrow).tracking(0.6)
                            }
                            .buttonStyle(.plain).controllerFocusable()
                            .foregroundStyle(Theme.text.opacity(0.75))
                            if !isOffer, let rank = TopRank.rank(of: game, in: library) { TopRankTag(rank: rank) }
                        }
                        Text(info?.title ?? game.title)
                            .font(Theme.hero(pageWidth > 1500 ? 48 : 42))
                            .tracking(-0.5)
                            .lineLimit(2)
                            .minimumScaleFactor(0.6)
                            .fixedSize(horizontal: false, vertical: true)
                        if !metaLine.isEmpty {
                            Text(metaLine).font(Theme.font(15, .medium)).foregroundStyle(Theme.text.opacity(0.8)).lineLimit(1)
                        }
                        if let rating {
                            RatingStars(value: rating).padding(.top, 2).transition(.opacity)
                        }
                        if offer == nil { LanguagePicker(game: game) }
                    }
                    // Optical centre next to the box: a little above the geometric middle
                    .offset(y: -metrics.heroCover * 0.05)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, Theme.pageMargin)
                .frame(maxWidth: metrics.detailWidth)
                .padding(.leading, lead + edgeExtra)
                .frame(maxWidth: .infinity, alignment: columnAlignment)
                .padding(.bottom, 22)
                .frame(height: metrics.heroHeight, alignment: .bottom)
                .padding(.top, topInset)
            playBar
                .padding(.bottom, 6)
        }
        .background {
            ZStack {
                if Theme.calm {
                    CalmHeroBackdrop(game: game)
                } else {
                    LinearGradient(colors: [accent, Color.black], startPoint: .topLeading, endPoint: .bottomTrailing)
                    CoverArt(game: game, style: .glow).opacity(0.75).scaleEffect(1.4)
                }
                fade
            }
            .clipped()
            .allowsHitTesting(false)
        }
    }

    /// Animated 3D box (setting “3D box”), otherwise the flat cover card.
    @ViewBuilder private var heroCover: some View {
        if box3D {
            BoxArt3DView(game: game, height: metrics.heroCover * 1.1)
                .padding(.leading, -metrics.heroCover * 0.05)
        } else {
            CoverArt(game: game, style: .card, cardRadius: max(Theme.cornerRadius - 4, 4), cardAlignment: .bottomLeading)
                .frame(width: metrics.heroCover * 0.78, height: metrics.heroCover, alignment: .bottomLeading)
                .shadow(color: Color.black.opacity(0.45), radius: 24, y: 12)
        }
    }

    private var eyebrow: String {
        let name: String = (system?.name ?? "").uppercased()
        return offer == nil ? name : name + " · FREE GAME"
    }

    /// Steam-style bar: big Play button (or “Get” for a free game not on the Mac yet), stats, favorite.
    @ViewBuilder
    private var playBar: some View {
        if isOffer, let offer {
            OfferBar(item: offer)
                .padding(.horizontal, Theme.pageMargin)
                .frame(maxWidth: metrics.detailWidth)
                .padding(.leading, lead + edgeExtra)
                .frame(maxWidth: .infinity, alignment: columnAlignment)
                .padding(.vertical, 16)
        } else {
            ownedBar
        }
    }

    private var ownedBar: some View {
        let stats = userData.stats(game.id)
        return HStack(spacing: 30) {
            Button { actions.play(game) } label: {
                Label("Play", systemImage: "play.fill").frame(minWidth: 110)
            }
            .buttonStyle(PillButtonStyle(large: true))
            .environment(\.focusIDOverride, "detail-play")
            // Narrow window: tighter, without the progress bar – never wrapped or cut labels
            ViewThatFits(in: .horizontal) {
                barStats(stats, compact: false)
                barStats(stats, compact: true)
            }
            Spacer()
            // Heart sits close to the folder (own small group), the folder stays at the right edge
            HStack(spacing: 12) {
                Button { userData.toggleFavorite(game.id) } label: {
                    Image(systemName: userData.isFavorite(game.id) ? "heart.fill" : "heart")
                }
                .buttonStyle(PillButtonStyle(prominent: false))
                .help("Favorite (Square)")
                Button { NSWorkspace.shared.activateFileViewerSelecting([library.effective(game).url]) } label: { Image(systemName: "folder") }
                    .buttonStyle(PillButtonStyle(prominent: false))
                    .help("Show in Finder")
            }
        }
        .padding(.horizontal, Theme.pageMargin)
        .frame(maxWidth: metrics.detailWidth)
        .padding(.leading, lead + edgeExtra)
        .frame(maxWidth: .infinity, alignment: columnAlignment)
        .padding(.vertical, 16)
    }

    private func barStats(_ stats: GameStats, compact: Bool) -> some View {
        HStack(spacing: compact ? 18 : 30) {
            barStat("LAST PLAYED", stats.lastPlayed.map { $0.formatted(.relative(presentation: .named)) } ?? "Never")
            barStat("PLAY TIME", stats.playSeconds > 0 ? UserDataStore.formatPlaytime(stats.playSeconds) : "–")
            if let a = achievements, a.total > 0 {
                Button { nav.tab = .achievements } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("ACHIEVEMENTS").font(Theme.font(11, .bold)).tracking(0.6).foregroundStyle(Theme.secondaryText)
                        HStack(spacing: 8) {
                            Text("\(a.unlocked)/\(a.total)").font(Theme.font(14, .semibold)).monospacedDigit()
                            if !compact {
                                ProgressView(value: Double(a.unlocked), total: Double(max(a.total, 1)))
                                    .frame(width: 90)
                            }
                        }
                    }
                    .fixedSize()
                }
                .buttonStyle(.plain).controllerFocusable()
            }
        }
    }

    private func barStat(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(Theme.font(11, .bold)).tracking(0.6).foregroundStyle(Theme.secondaryText)
            Text(value).font(Theme.font(14, .semibold)).lineLimit(1)
        }
        .fixedSize()
    }

    private var metaLine: String {
        if info == nil, let offer {
            let genre: String? = offer.adventure?.genre
            return [offer.year, genre, offer.maker].compactMap { $0 }.joined(separator: " · ")
        }
        return [info?.year, info?.genre, info?.developer].compactMap { $0 }.joined(separator: " · ")
    }

    // MARK: Overview

    /// Sections of the left column (cheats and save states have their own tabs, facts sit on the right).
    private var overviewIDs: [String] {
        PageSectionOrder.visible(.detail, sectionOrder).filter { !["cheats", "saves", "facts"].contains($0) }
    }

    @ViewBuilder
    private var overview: some View {
        columns {
            VStack(alignment: .leading, spacing: 28) {
                if let offer, skipsWikipedia || isOffer {
                    columnHeader("About the game", source: offer.source)
                } else {
                    tabHeader("Overview", source: "Wikipedia · Wikidata") {
                        await loadInfo(force: true)
                    }
                }
                ForEach(Array(overviewIDs.enumerated()), id: \.element) { i, id in
                    overviewSection(id)
                        .padding(nav.tab == .overview && nav.row == i ? 10 : 0)
                        .background(nav.tab == .overview && nav.row == i ? Theme.accent.opacity(0.08) : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .id("row-\(i)")
                }
                footer
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if PageSectionOrder.visible(.detail, sectionOrder).contains("facts") {
                VStack(alignment: .leading, spacing: 28) {
                    columnHeader("Details")
                    if isOffer, let offer { OfferFacts(item: offer) } else { facts }
                }
                .frame(width: stacksColumns ? nil : sideColumn)
                .frame(maxWidth: stacksColumns ? .infinity : nil, alignment: .leading)
            }
        }
        .onAppear { if nav.tab == .overview { nav.rowCount = overviewIDs.count } }
    }

    /// Section of the overview – order and visibility from Settings → Pages.
    @ViewBuilder
    private func overviewSection(_ id: String) -> some View {
        switch id {
        case "summary":
            if let offer, isOffer || (info?.summary ?? "").isEmpty, !loadingInfo || skipsWikipedia {
                OfferOverview(item: offer, game: game, showsGameScreens: !isOffer)
            } else if let summary = info?.summary, !summary.isEmpty {
                VStack(alignment: .leading, spacing: 26) {
                    InEnglish(summary) { FoldingText(text: $0, lines: 4) }.id(game.id)
                    GameScreens(game: game)
                    ExoExtrasRow(game: game)
                }
            } else if loadingInfo {
                loadingRow("Loading info …")
            } else {
                VStack(alignment: .leading, spacing: 26) {
                    Text("Nobody wrote this one up yet. A true deep cut.").foregroundStyle(Theme.secondaryText)
                    GameScreens(game: game)
                    ExoExtrasRow(game: game)
                }
            }
        case "facts":
            if isOffer, let offer { OfferFacts(item: offer) } else { facts }
        case "cheats" where isOffer, "saves" where isOffer, "textures" where isOffer:
            EmptyView()
        case "cheats": CheatSection(game: library.effective(game))
        case "saves": SaveStateSection(game: library.effective(game))
        case "textures": GameTextureSection(game: game)
        default: EmptyView()
        }
    }

    private var facts: some View {
        let stats = userData.stats(game.id)
        var rows: [(String, String)] = []
        if let v = info?.developer { rows.append(("Developer", v)) }
        if let v = info?.publisher { rows.append(("Publisher", v)) }
        if let v = info?.genre { rows.append(("Genre", v)) }
        if let v = info?.year { rows.append(("Released", v)) }
        if let v = info?.players { rows.append(("Game mode", v)) }
        rows.append(("Played", stats.playCount == 0 ? "Never" : "\(stats.playCount)× · \(UserDataStore.formatPlaytime(stats.playSeconds))"))
        if let last = stats.lastPlayed { rows.append(("Recent", last.formatted(.relative(presentation: .named)))) }
        if let system, let emu = store.config.emulators[system.emulator] {
            rows.append(("Emulator", emu.name + (system.core.map { " · \($0)" } ?? "")))
            let own: SystemConfig = GameOverrides.apply(to: system, game: game)
            let mine: String = GameOverrides.has(game.id) ? " (this game)" : ""
            if emu.shaderArgs != nil { rows.append(("Shader", (ShaderPreset.find(store.config.shaderID(for: own))?.name ?? "Off") + mine)) }
        }
        let file = library.effective(game)
        rows.append(("File", file.fileName))
        if file.size > 0 { rows.append(("Size", ByteCountFormatter.string(fromByteCount: file.size, countStyle: .file))) }
        return InfoTable(rows: rows)
    }

    @ViewBuilder
    private var footer: some View {
        if let offer, isOffer {
            OfferLinks(item: offer, removable: false)
        } else {
            ownedFooter
        }
    }

    private var ownedFooter: some View {
        HStack(spacing: 12) {
            if let link = info?.wikipediaURL, let url = URL(string: link) {
                Link(destination: url) { Label("Read more", systemImage: "book") }
                    .buttonStyle(PillButtonStyle(prominent: false))
            }
            Button { NSWorkspace.shared.activateFileViewerSelecting([game.url]) } label: { Label("Show in Finder", systemImage: "folder") }
                .buttonStyle(PillButtonStyle(prominent: false))
            Button {
                Task {
                    await CoverService.shared.invalidate(game)
                    ImageLoader.shared.removeAll()
                    library.coverReloadToken += 1
                    await loadInfo(force: true)
                    if runsLoaded { await loadRuns(force: true) }
                }
            } label: { Label("Reload everything", systemImage: "arrow.clockwise") }
                .buttonStyle(PillButtonStyle(prominent: false))
                .help("Reload covers, info, trivia and speedruns from the sources")
            CoverPickerButton(game: game)
                .help("Choose your own cover for this game")
            Spacer()
            if let offer {
                OfferLinks(item: offer, removable: true)
            }
        }
    }

    // MARK: Wissenswertes

    @ViewBuilder
    private var factsTab: some View {
        let credits: [GameCredit] = info?.credits ?? []
        columns {
            VStack(alignment: .leading, spacing: 28) {
                tabHeader("Backstory", source: "Wikipedia · Wikidata") {
                    await loadInfo(force: true)
                }
                if loadingInfo {
                    loadingRow("Reading the article …")
                } else {
                    if stories.isEmpty {
                        emptyNote(symbol: "book.closed", text: "Nothing beyond the basics is known about this game – so nothing is made up here.")
                    } else {
                        BackstoryCards(stories: stories).id(game.id)
                    }
                    Text("Only sentences with real substance – how it was made, what was cut, what it led to. No AI, no filler.")
                        .font(Theme.font(12))
                        .foregroundStyle(Theme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if !credits.isEmpty {
                VStack(alignment: .leading, spacing: 28) {
                    columnHeader("Behind the game")
                    CreditsCard(credits: credits)
                }
                .frame(width: stacksColumns ? nil : sideColumn)
                .frame(maxWidth: stacksColumns ? .infinity : nil, alignment: .leading)
            }
        }
    }

    // MARK: Speedruns

    @ViewBuilder
    private var speedrunTab: some View {
        VStack(alignment: .leading, spacing: 16) {
            tabHeader("Speedruns", source: "speedrun.com") {
                await loadRuns(force: true)
            }
            if loadingRuns || !runsLoaded {
                loadingRow("Loading world records …")
            } else if let runs = speedruns {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("World records").font(Theme.font(17, .semibold))
                        Text(runs.gameName).font(Theme.font(13)).foregroundStyle(Theme.secondaryText)
                    }
                    Spacer()
                    if let link = runs.link, let url = URL(string: link) {
                        Link(destination: url) { Label("All runs", systemImage: "arrow.up.right") }
                            .buttonStyle(PillButtonStyle(prominent: false))
                    }
                }
                ForEach(runs.records, id: \.self) { record in
                    HStack(spacing: 16) {
                        Image(systemName: "stopwatch.fill")
                            .font(.system(size: 18))
                            .foregroundStyle(Theme.accent)
                            .frame(width: 36)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(record.category).font(Theme.font(15, .semibold))
                            Text([record.runner, record.date].compactMap { $0 }.joined(separator: " · "))
                                .font(Theme.font(13)).foregroundStyle(Theme.secondaryText)
                        }
                        Spacer()
                        Text(SpeedrunService.format(record.seconds))
                            .font(.system(size: 22, weight: .bold, design: .rounded).monospacedDigit())
                        if let link = record.link, let url = URL(string: link) {
                            Link(destination: url) { Image(systemName: "play.rectangle.fill").font(.system(size: 18)) }
                                .help("Watch run")
                        }
                    }
                    .padding(16)
                    .card(radius: 16)
                }
            } else {
                emptyNote(symbol: "stopwatch", text: "No world records for this one yet. Your chance?")
            }
        }
        .task {
            if !runsLoaded { await loadRuns(force: false) }
        }
    }

    // MARK: Hilfen

    /// Tab heading with source and its own “Refresh” (reloads this game only).
    private func tabHeader(_ title: String, source: String, refresh: @escaping () async -> Void) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(Theme.font(20, .bold))
            Spacer()
            Button {
                guard !refreshing else { return }
                refreshing = true
                Task {
                    await refresh()
                    refreshing = false
                }
            } label: {
                HStack(spacing: 6) {
                    if refreshing {
                        ProgressView().controlSize(.mini)
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                    Text("Refresh")
                }
            }
            .buttonStyle(PillButtonStyle(prominent: false))
            .disabled(refreshing)
            .help("Reload from the sources for this game only")
        }
    }

    /// The Back button floats at the top left. With a wide window it sits left of the pinned tabs;
    /// with a narrow one the tab bar gets a little more height so Back sits above the tabs –
    /// the tabs always stay in line with the content.
    /// Pinned tab bar: below the title strip and the Back button.
    /// LayLow v2: the column starts at the same edge as every other page instead of being centred.
    private var columnAlignment: Alignment { Theme.boxStage ? .leading : .center }
    private var edgeExtra: CGFloat { Theme.boxStage ? metrics.extraPadding : 0 }

    private var pinOffset: CGFloat { tabPinned ? topInset + 48 : 0 }

    /// Width of the right-hand column (details, credits)
    private var sideColumn: CGFloat { pageWidth > 1500 ? 380 : 330 }
    /// Narrow window: the right column moves below the left one instead of running out of the window
    private var stacksColumns: Bool { pageWidth < 960 }
    private var columns: AnyLayout {
        stacksColumns ? AnyLayout(VStackLayout(alignment: .leading, spacing: 40))
                      : AnyLayout(HStackLayout(alignment: .top, spacing: 36))
    }

    /// Heading of the right-hand column – same height as the tab headings with their “Refresh” button,
    /// so both columns start on one line.
    private func columnHeader(_ title: String, source: String? = nil) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(Theme.font(20, .bold))
            Spacer()
            Button {} label: { HStack(spacing: 6) { Image(systemName: "arrow.clockwise"); Text("Refresh") } }
                .buttonStyle(PillButtonStyle(prominent: false))
                .hidden()
                .accessibilityHidden(true)
        }
    }

    private func loadingRow(_ text: String) -> some View {
        HStack(spacing: 10) {
            ProgressView().controlSize(.small)
            Text(text).foregroundStyle(Theme.secondaryText)
        }
        .padding(.vertical, 8)
    }

    private func emptyNote(symbol: String, text: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.system(size: 22, weight: .light)).foregroundStyle(Theme.secondaryText)
            Text(text).foregroundStyle(Theme.secondaryText).fixedSize(horizontal: false, vertical: true)
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(radius: 16)
    }
}

/// Two-column table in a card.
struct InfoTable: View {
    let rows: [(String, String)]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(rows.indices, id: \.self) { i in
                HStack(alignment: .firstTextBaseline) {
                    Text(rows[i].0).font(Theme.font(14)).foregroundStyle(Theme.secondaryText).frame(width: 140, alignment: .leading)
                    Text(rows[i].1).font(Theme.font(14, .medium)).textSelection(.enabled)
                    Spacer()
                }
                .padding(.vertical, 11)
                .padding(.horizontal, 20)
                if i < rows.count - 1 { Divider().padding(.horizontal, 20) }
            }
        }
        .padding(.vertical, 9)   // 11 + 9 = 20 pt to top and bottom, like the 20 pt inset left and right
        .card()
    }
}


/// Language versions of a game: several → selectable, one → shown only.
struct LanguagePicker: View {
    @Environment(LibraryStore.self) private var library
    let game: Game

    var body: some View {
        let variants = library.variants(for: game)
        let chosen = library.chosenLanguage(for: game)
        if variants.count == 1, let only = variants.first {
            Label(only.name, systemImage: "globe")
                .font(Theme.font(13, .semibold))
                .foregroundStyle(Color.white.opacity(0.85))
                .padding(.horizontal, 11).padding(.vertical, 5)
                .background(Color.white.opacity(0.12), in: Capsule())
        } else if variants.count > 1 {
            HStack(spacing: 6) {
                Image(systemName: "globe")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.7))
                ForEach(variants) { variant in
                    let selected: Bool = variant.language == chosen
                    Button { library.choose(language: variant.language, for: game) } label: {
                        Text(variant.name)
                            .font(Theme.font(13, .semibold))
                            .foregroundStyle(selected ? Color.black : Color.white)
                            .padding(.horizontal, 11).padding(.vertical, 5)
                            .background(selected ? Color.white : Color.white.opacity(0.12), in: Capsule())
                    }
                    .buttonStyle(.plain).controllerFocusable()
                    .help(variant.game.fileName)
                }
            }
            .animation(.easeOut(duration: 0.15), value: chosen)
        }
    }
}

/// Backstory grouped by topic: a small heading per topic, the sentences below it in one card.
private struct BackstoryCards: View {
    let stories: [GameStory]

    private var topics: [String] {
        var seen = Set<String>()
        return stories.map(\.topic).filter { seen.insert($0).inserted }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            ForEach(topics, id: \.self) { topic in
                let items: [GameStory] = stories.filter { $0.topic == topic }
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Image(systemName: Self.icon(topic)).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.accent)
                        Text(topic.uppercased()).font(Theme.font(11.5, .bold)).tracking(0.8).foregroundStyle(Theme.secondaryText)
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(items.indices, id: \.self) { i in
                            if i > 0 { Rectangle().fill(Theme.text.opacity(0.07)).frame(height: 1).padding(.horizontal, 22) }
                            Text(items[i].text)
                                .font(Theme.font(15.5))
                                .lineSpacing(4)
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 22)
                            .padding(.vertical, 16)
                        }
                    }
                    .card(radius: 16)
                }
            }
        }
    }

    static func icon(_ topic: String) -> String {
        switch topic {
        case "Making of": return "hammer.fill"
        case "Music": return "music.note"
        case "Release": return "shippingbox.fill"
        case "Did you know": return "lightbulb.max.fill"
        case "Reception": return "star.bubble.fill"
        case "Legacy": return "clock.arrow.circlepath"
        default: return "book.fill"
        }
    }
}

/// People behind the game (Wikidata) – one card, a symbol per role.
private struct CreditsCard: View {
    let credits: [GameCredit]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(credits.indices, id: \.self) { i in
                if i > 0 { Divider().padding(.leading, 62) }
                HStack(spacing: 14) {
                    Image(systemName: Self.symbol(for: credits[i].label))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                        .frame(width: 32, height: 32)
                        .background(Theme.accent.opacity(0.14), in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text(credits[i].label.uppercased())
                            .font(Theme.font(10.5, .bold)).tracking(0.6)
                            .foregroundStyle(Theme.secondaryText)
                        Text(credits[i].value)
                            .font(Theme.font(14, .semibold))
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
        }
        .card(radius: 16)
    }

    static func symbol(for role: String) -> String {
        let r: String = role.lowercased()
        if r.contains("award") || r.contains("auszeichnung") { return "trophy.fill" }
        if r.contains("engine") { return "gearshape.2.fill" }
        if r.contains("direct") { return "movieclapper.fill" }
        if r.contains("produc") { return "briefcase.fill" }
        if r.contains("design") { return "pencil.and.ruler.fill" }
        if r.contains("program") { return "chevron.left.forwardslash.chevron.right" }
        if r.contains("compos") || r.contains("music") || r.contains("sound") { return "music.note" }
        if r.contains("art") || r.contains("illustr") { return "paintpalette.fill" }
        if r.contains("writ") || r.contains("story") { return "text.book.closed.fill" }
        if r.contains("series") { return "square.stack.3d.up.fill" }
        if r.contains("follow") || r.contains("successor") { return "arrow.right.circle.fill" }
        if r.contains("preced") || r.contains("previous") { return "arrow.left.circle.fill" }
        return "person.fill"
    }
}

/// Title screen and in-game screenshot under the description – only those that exist, side by side, never cropped.
struct GameScreens: View {
    @Environment(ConfigStore.self) private var store
    let game: Game
    @State private var shots: [Shot] = []

    struct Shot: Identifiable {
        let id: String
        let label: String
        let image: NSImage
    }

    var body: some View {
        HStack(alignment: .top, spacing: 18) {
            ForEach(shots) { shot in
                VStack(alignment: .leading, spacing: 9) {
                    ZStack {
                        Color.black
                        Image(nsImage: shot.image)
                            .resizable()
                            .interpolation(.none)
                            .aspectRatio(contentMode: .fit)
                    }
                    .aspectRatio(4.0 / 3.0, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
                    }
                    Text(shot.label.uppercased())
                        .font(Theme.font(11, .bold)).tracking(0.6)
                        .foregroundStyle(Theme.secondaryText)
                }
                // minWidth 0: a fitted picture would otherwise report its pixel size as its smallest width
                // and push the whole page past the window in a narrow window
                .frame(minWidth: 0, maxWidth: .infinity)
            }
            // A single picture keeps half the width instead of filling the column
            if shots.count == 1 { Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
        }
        .animation(.easeOut(duration: 0.25), value: shots.count)
        .task(id: game.id) {
            shots = []
            guard let system = store.system(game.systemId) else { return }
            var found: [Shot] = []
            for (kind, label) in [(ArtKind.title, "Title screen"), (ArtKind.snap, "In-game")] {
                if let url = await CoverService.shared.artURL(for: game, system: system, kind: kind),
                   let image = await ImageLoader.shared.image(url, maxPixel: 1600) {
                    found.append(Shot(id: kind.rawValue, label: label, image: image))
                }
            }
            // Downloaded games without database pictures: show the screens the box is made from
            if found.count < 2, let entry = HomebrewArtIndex.entry(for: game) {
                let images: [CGImage] = await HomebrewCoverMaker.shots(for: entry)
                for (i, cg) in images.prefix(2 - found.count).enumerated() {
                    found.append(Shot(id: "hb\(i)", label: "In-game", image: NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))))
                }
            } else if found.isEmpty, let url = FreeArtIndex.entry(for: game)?.shot,
                      let reply = try? await CoverService.get(url), reply.1 == 200, let image = NSImage(data: reply.0) {
                found.append(Shot(id: "free", label: "In-game", image: image))
            }
            guard !Task.isCancelled else { return }
            shots = found
        }
    }
}

/// Tab label: white inside the focus/hover glow, otherwise text colour (selected) or secondary.
private struct TabLabel<Content: View>: View {
    @Environment(\.haloLit) private var lit
    let selected: Bool
    @ViewBuilder let content: () -> Content

    var body: some View {
        HStack(spacing: 6) { content() }
            .foregroundStyle(lit ? Color.white : (selected ? Theme.text : Theme.secondaryText))
    }
}

private struct TabPinKey: PreferenceKey {
    static let defaultValue: CGFloat = 1000
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

// MARK: - Calm header background (LayLow v3)

/// Game page header: the in-game screenshot across the full width (greyscale, soft light) over a gradient
/// that comes from the cover's colour – a quiet, game-specific colour without any second hue.
private struct CalmHeroBackdrop: View {
    @Environment(ConfigStore.self) private var store
    let game: Game
    @State private var shot: CGImage?
    @State private var tint: Color = Color.clear

    private struct Loaded: Sendable {
        var shot: CGImage?
        var rgb: [Double]?
    }

    var body: some View {
        let colors: [Color] = [tint.opacity(0.95), tint.opacity(0.45), Theme.page]
        GeometryReader { geo in
            ZStack {
                Theme.page
                LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
                if let shot {
                    layer(shot, size: geo.size).transition(.opacity)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }
        .task(id: game.id) { await load() }
    }

    /// CRT look: the in-game picture in colour, scanlines with faint RGB stripes, dark vignette.
    private func layer(_ shot: CGImage, size: CGSize) -> some View {
        ZStack {
            filled(shot, size: size)
                .saturation(0.75)
                .opacity(0.62)
            HeaderPattern.tiled(HeaderPattern.scanlines)
            RadialGradient(colors: [Color.clear, Color.black.opacity(0.55)], center: .center,
                           startRadius: size.height * 0.35, endRadius: max(size.width, size.height) * 0.75)
        }
    }

    private func filled(_ image: CGImage, size: CGSize) -> some View {
        Image(decorative: image, scale: 1)
            .resizable()
            .interpolation(.medium)
            .aspectRatio(contentMode: .fill)
            .frame(width: size.width, height: size.height)
            .clipped()
    }

    private func load() async {
        guard let system = store.system(game.systemId) else { return }
        let id = game.id
        let coverURL: URL? = await CoverService.shared.coverURL(for: game, system: system, covers: store.config.covers)
        let snapURL: URL? = await CoverService.shared.artURL(for: game, system: system, kind: .snap)
        let loaded: Loaded = await Task.detached(priority: .userInitiated) {
            let s: CGImage? = snapURL.flatMap { BoxTextures.load($0, maxPixel: 1600) }
            var rgb: [Double]?
            if let image = coverURL.flatMap({ BoxTextures.load($0, maxPixel: 96) }) {
                let c: NSColor = BoxTextures.tone(BoxTextures.averageColor(image, leftStrip: false), maxBrightness: 0.7, minSaturation: 0.35)
                let srgb: NSColor = c.usingColorSpace(.sRGB) ?? c
                rgb = [Double(srgb.redComponent), Double(srgb.greenComponent), Double(srgb.blueComponent)]
            }
            return Loaded(shot: s, rgb: rgb)
        }.value
        guard !Task.isCancelled, id == game.id else { return }
        withAnimation(.easeInOut(duration: 0.6)) {
            shot = loaded.shot
            if let rgb = loaded.rgb { tint = Color(red: rgb[0], green: rgb[1], blue: rgb[2]) }
        }
    }
}

// MARK: - Description that folds after a few lines

/// Long text shown for the first lines, fading out softly at the bottom; a small round button opens and closes it.
/// The button only appears when the text is actually longer.
struct FoldingText: View {
    let text: String
    var lines: Int = 4
    @State private var open = false
    @State private var fullHeight: CGFloat = 0
    @State private var shortHeight: CGFloat = 0

    private static let fade: LinearGradient = LinearGradient(stops: [
        .init(color: Color.black, location: 0),
        .init(color: Color.black, location: 0.45),
        .init(color: Color.black.opacity(0), location: 1)
    ], startPoint: .top, endPoint: .bottom)

    private var folds: Bool { fullHeight > shortHeight + 2 }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            paragraph(text)
                .lineLimit(open ? nil : lines)
                .mask {
                    if folds && !open {
                        Self.fade
                    } else {
                        Color.black
                    }
                }
                .background {
                    // measure: full text and the folded height, invisible
                    ZStack {
                        paragraph(text).lineLimit(nil).fixedSize(horizontal: false, vertical: true)
                            .background(GeometryReader { g in Color.clear.onAppear { fullHeight = g.size.height }
                                .onChange(of: g.size.height) { _, h in fullHeight = h } })
                        paragraph(text).lineLimit(lines).fixedSize(horizontal: false, vertical: true)
                            .background(GeometryReader { g in Color.clear.onAppear { shortHeight = g.size.height }
                                .onChange(of: g.size.height) { _, h in shortHeight = h } })
                    }
                    .hidden()
                }
            if folds {
                Button {
                    withAnimation(.easeInOut(duration: 0.3)) { open.toggle() }
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 11, weight: .bold))
                        .rotationEffect(.degrees(open ? 180 : 0))
                        .foregroundStyle(Theme.text.opacity(0.8))
                        .frame(width: 30, height: 30)
                        .background(Theme.text.opacity(0.08), in: Circle())
                        .overlay(Circle().strokeBorder(Theme.text.opacity(0.12), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .controllerFocusable(radius: 100)
                .help(open ? "Show less" : "Read more")
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func paragraph(_ s: String) -> some View {
        Text(s)
            .font(Theme.font(15))
            .lineSpacing(5)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Rating stars

/// Five stars in the accent colour, half steps; unfilled ones as an outline. The source is listed under About.
struct RatingStars: View {
    let value: Double
    var size: CGFloat = 15

    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<5, id: \.self) { index in
                Image(systemName: symbol(index))
                    .font(.system(size: size, weight: .semibold))
                    .foregroundStyle(Theme.accent)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Rated \(label) out of 5"))
        .help("\(label) / 5")
    }

    private var label: String { value.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(value)) : String(format: "%.1f", value) }

    private func symbol(_ index: Int) -> String {
        let rest: Double = value - Double(index)
        if rest >= 1 { return "star.fill" }
        if rest >= 0.5 { return "star.leadinghalf.filled" }
        return "star"
    }
}

// MARK: - Header CRT pattern (game page, LayLow)

/// Small, static patterns for the header (made once, tiled by the GPU – nothing is redrawn while scrolling).
enum HeaderPattern {
    /// CRT: faint RGB aperture stripes and a dark scanline every 3 pt.
    static let scanlines: CGImage? = tile(width: 6, height: 6) { ctx in
        let stripes: [CGColor] = [CGColor(red: 1, green: 0.2, blue: 0.2, alpha: 0.07),
                                  CGColor(red: 0.2, green: 1, blue: 0.2, alpha: 0.07),
                                  CGColor(red: 0.2, green: 0.4, blue: 1, alpha: 0.07)]
        for (i, color) in stripes.enumerated() {
            ctx.setFillColor(color)
            ctx.fill(CGRect(x: i * 2, y: 0, width: 2, height: 6))
        }
        ctx.setFillColor(CGColor(gray: 0, alpha: 0.42))
        ctx.fill(CGRect(x: 0, y: 0, width: 6, height: 2))
    }

    static func tiled(_ image: CGImage?) -> some View {
        Group {
            if let image {
                Image(decorative: image, scale: 2)
                    .resizable(resizingMode: .tile)
            }
        }
        .allowsHitTesting(false)
    }

    private static func tile(width: Int, height: Int, draw: (CGContext) -> Void) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        draw(ctx)
        return ctx.makeImage()
    }
}

