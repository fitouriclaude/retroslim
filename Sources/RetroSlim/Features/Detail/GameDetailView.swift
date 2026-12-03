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
    let game: Game
    @State private var info: GameInfo?
    @State private var loadingInfo = true
    @State private var speedruns: SpeedrunInfo?
    @State private var loadingRuns = false
    @State private var runsLoaded = false
    @State private var gallery: [URL] = []
    @State private var loadingGallery = false
    @State private var galleryLoaded = false
    @State private var refreshing = false
    @State private var achievements: RAGameProgress?
    @State private var loadingAchievements = false
    @AppStorage(SectionPage.detail.key) private var sectionOrder = ""

    private var system: SystemConfig? { store.system(game.systemId) }

    private var tabs: [Tab] {
        var list: [Tab] = [.overview]
        if AchievementService.enabled && AchievementService.consoles[game.systemId] != nil { list.append(.achievements) }
        if let system, CheatService.isSupported(system, config: store.config) { list.append(.cheats) }
        list += [.saves, .gallery, .facts, .speedruns]
        return list
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                    hero.id("top")
                    Section {
                        tabContent
                            .padding(.horizontal, 44)
                            .padding(.top, 26)
                            .padding(.bottom, 70)
                            .frame(maxWidth: 1100, alignment: .leading)
                            .frame(maxWidth: .infinity)
                    } header: {
                        tabBar
                    }
                }
            }
            .onChange(of: nav.row) { _, row in
                withAnimation(.easeInOut(duration: 0.2)) {
                    if row < 0 { proxy.scrollTo("top", anchor: .top) } else { proxy.scrollTo("row-\(row)", anchor: .center) }
                }
            }
        }
        .overlay(alignment: .topLeading) { backButton }
        .themePage()
        .task(id: game.id) {
            nav.tabs = tabs
            if !tabs.contains(nav.tab) { nav.tab = .overview }
            AmbientArt.shared.show(game)
            await loadInfo(force: false)
        }
        .task(id: game.id) { await loadAchievements(force: false) }
        .onChange(of: AchievementService.shared.revision) { Task { await loadAchievements(force: true) } }
        .onChange(of: nav.tab) {
            if nav.tab == .speedruns && !runsLoaded { Task { await loadRuns(force: false) } }
            if nav.tab == .gallery && !galleryLoaded { Task { await loadGallery(force: false) } }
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
        case .gallery: galleryTab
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
        HStack(spacing: 22) {
            ForEach(tabs) { t in
                Button { nav.tab = t; nav.row = -1 } label: {
                    VStack(spacing: 8) {
                        HStack(spacing: 6) {
                            Text(t.rawValue.uppercased()).font(Theme.font(12.5, .bold)).tracking(0.6)
                            if t == .achievements, let a = achievements, a.total > 0 {
                                Text("\(a.unlocked)/\(a.total)").font(.system(size: 10.5, weight: .bold).monospacedDigit())
                                    .padding(.horizontal, 6).padding(.vertical, 2)
                                    .background(Theme.accent.opacity(0.2), in: Capsule())
                            }
                        }
                        .foregroundStyle(nav.tab == t ? Theme.text : Theme.secondaryText)
                        Rectangle().fill(nav.tab == t ? Theme.accent : Color.clear).frame(height: 3)
                    }
                    .fixedSize()
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).controllerFocusable()
            }
            Spacer()
            if controller.connectedName != nil {
                Text("\(controller.glyphs.previousLabel) · \(controller.glyphs.nextLabel) switch tabs").font(Theme.font(11, .medium)).foregroundStyle(Theme.secondaryText)
            }
        }
        .padding(.horizontal, 44)
        .frame(maxWidth: 1100)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 88)
        .padding(.top, 30)
        .background(Theme.page.opacity(0.94))
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.text.opacity(0.08)).frame(height: 1) }
    }

    private func loadAchievements(force: Bool) async {
        guard AchievementService.enabled, AchievementService.consoles[game.systemId] != nil else { return }
        loadingAchievements = true
        achievements = await AchievementService.shared.progress(for: library.effective(game), force: force)
        loadingAchievements = false
    }

    // MARK: Laden

    private func loadInfo(force: Bool) async {
        loadingInfo = true
        info = MetadataService.stored(for: game)
        if let system, store.config.metadata.enabled, force || info == nil || (info?.schema ?? 1) < 2 {
            if force { await MetadataService.shared.invalidate(game) }
            let fresh = await MetadataService.shared.info(for: game, system: system, language: store.config.metadata.language)
            if fresh != nil || force { info = fresh }
        }
        loadingInfo = false
    }

    private func loadGallery(force: Bool) async {
        guard let system else { galleryLoaded = true; return }
        if force { await GalleryService.shared.invalidate(game) }
        if let stored = GalleryService.stored(for: game), !force {
            gallery = stored
            galleryLoaded = true
            return
        }
        loadingGallery = true
        if info == nil { info = MetadataService.stored(for: game) }
        let found: [URL] = await GalleryService.shared.images(for: game, system: system, wikidataId: info?.wikidataId,
                                                              sgdbKey: store.config.covers.steamGridDBKey)
        withAnimation(.easeOut(duration: 0.25)) { gallery = found }
        loadingGallery = false
        galleryLoaded = true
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
        let fade: [Color] = [Color.clear, Theme.page.opacity(0.55), Theme.page]
        return VStack(spacing: 0) {
            ZStack(alignment: .bottomLeading) {
                ZStack {
                    LinearGradient(colors: [accent, Color.black], startPoint: .topLeading, endPoint: .bottomTrailing)
                    CoverArt(game: game, style: .glow).opacity(0.75).scaleEffect(1.4)
                    LinearGradient(colors: fade, startPoint: .top, endPoint: .bottom)
                }
                .frame(height: 330)
                .clipped()
                .allowsHitTesting(false)

                HStack(alignment: .bottom, spacing: 30) {
                    CoverArt(game: game, style: .card, cardRadius: max(Theme.cornerRadius - 4, 4))
                        .frame(width: 240, height: 240)
                        .shadow(color: Color.black.opacity(0.45), radius: 24, y: 12)
                    VStack(alignment: .leading, spacing: 9) {
                        Button { actions.openSystem(game.systemId) } label: {
                            Text((system?.name ?? "").uppercased()).font(Theme.eyebrow).tracking(0.6)
                        }
                        .buttonStyle(.plain).controllerFocusable()
                        .foregroundStyle(Theme.text.opacity(0.75))
                        Text(info?.title ?? game.title)
                            .font(Theme.hero(42))
                            .tracking(-0.5)
                            .lineLimit(2)
                            .minimumScaleFactor(0.6)
                            .fixedSize(horizontal: false, vertical: true)
                        if !metaLine.isEmpty {
                            Text(metaLine).font(Theme.font(15, .medium)).foregroundStyle(Theme.text.opacity(0.8)).lineLimit(1)
                        }
                        LanguagePicker(game: game)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 44)
                .frame(maxWidth: 1100)
                .frame(maxWidth: .infinity)
                .padding(.bottom, 24)
            }
            .frame(height: 330)
            playBar
        }
    }

    /// Steam-style bar: big Play button, last played, play time, achievements, favorite.
    private var playBar: some View {
        let stats = userData.stats(game.id)
        return HStack(spacing: 30) {
            Button { actions.play(game) } label: {
                Label("Play", systemImage: "play.fill").frame(minWidth: 110)
            }
            .buttonStyle(PillButtonStyle(large: true))
            .environment(\.focusIDOverride, "detail-play")
            barStat("LAST PLAYED", stats.lastPlayed.map { $0.formatted(.relative(presentation: .named)) } ?? "Never")
            barStat("PLAY TIME", stats.playSeconds > 0 ? UserDataStore.formatPlaytime(stats.playSeconds) : "–")
            if let a = achievements, a.total > 0 {
                Button { nav.tab = .achievements } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("ACHIEVEMENTS").font(Theme.font(11, .bold)).tracking(0.6).foregroundStyle(Theme.secondaryText)
                        HStack(spacing: 8) {
                            Text("\(a.unlocked)/\(a.total)").font(Theme.font(14, .semibold)).monospacedDigit()
                            ProgressView(value: Double(a.unlocked), total: Double(max(a.total, 1)))
                                .frame(width: 90)
                        }
                    }
                }
                .buttonStyle(.plain).controllerFocusable()
            }
            Spacer()
            Button { userData.toggleFavorite(game.id) } label: {
                Image(systemName: userData.isFavorite(game.id) ? "heart.fill" : "heart")
            }
            .buttonStyle(PillButtonStyle(prominent: false))
            .help("Favorite (Square)")
            Button { NSWorkspace.shared.activateFileViewerSelecting([library.effective(game).url]) } label: { Image(systemName: "folder") }
                .buttonStyle(PillButtonStyle(prominent: false))
                .help("Show in Finder")
        }
        .padding(.horizontal, 44)
        .frame(maxWidth: 1100)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .background(Theme.card.opacity(0.6))
    }

    private func barStat(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(Theme.font(11, .bold)).tracking(0.6).foregroundStyle(Theme.secondaryText)
            Text(value).font(Theme.font(14, .semibold)).lineLimit(1)
        }
    }

    private var metaLine: String {
        [info?.year, info?.genre, info?.developer].compactMap { $0 }.joined(separator: " · ")
    }

    // MARK: Overview

    /// Sections of the left column (cheats and save states have their own tabs, facts sit on the right).
    private var overviewIDs: [String] {
        PageSectionOrder.visible(.detail, sectionOrder).filter { !["cheats", "saves", "facts"].contains($0) }
    }

    @ViewBuilder
    private var overview: some View {
        HStack(alignment: .top, spacing: 36) {
            VStack(alignment: .leading, spacing: 28) {
                tabHeader("Overview", source: "Wikipedia · Wikidata") {
                    await loadInfo(force: true)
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
                VStack(alignment: .leading, spacing: 14) {
                    Text("Details").font(Theme.font(20, .bold))
                    facts
                }
                .frame(width: 330)
            }
        }
        .onAppear { if nav.tab == .overview { nav.rowCount = overviewIDs.count } }
    }

    /// Section of the overview – order and visibility from Settings → Pages.
    @ViewBuilder
    private func overviewSection(_ id: String) -> some View {
        switch id {
        case "summary":
            if let summary = info?.summary, !summary.isEmpty {
                Text(summary)
                    .font(Theme.font(15))
                    .lineSpacing(5)
                    .textSelection(.enabled)
            } else if loadingInfo {
                loadingRow("Loading info …")
            } else {
                Text("There is no Wikipedia article for this game.").foregroundStyle(Theme.secondaryText)
            }
        case "facts": facts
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

    private var footer: some View {
        HStack(spacing: 12) {
            if let link = info?.wikipediaURL, let url = URL(string: link) {
                Link(destination: url) { Label("Wikipedia", systemImage: "book") }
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
            Spacer()
        }
    }

    // MARK: Wissenswertes

    @ViewBuilder
    private var factsTab: some View {
        VStack(alignment: .leading, spacing: 22) {
            tabHeader("Trivia", source: "Wikipedia · Wikidata") {
                await loadInfo(force: true)
            }
            if loadingInfo {
                loadingRow("Looking for trivia …")
            } else {
                let items = info?.facts ?? []
                if items.isEmpty {
                    emptyNote(symbol: "lightbulb", text: "Wikipedia has no matching sections for this game yet.")
                } else {
                    FactsList(items: items)
                        .id(game.id)
                }
                if let credits = info?.credits, !credits.isEmpty {
                    Text("Behind the game").font(Theme.font(20, .bold)).padding(.top, 6)
                    InfoTable(rows: credits.map { ($0.label, $0.value) })
                }
                Text("Sources: Wikipedia and Wikidata – always straight from the articles, no AI.")
                    .font(Theme.font(12))
                    .foregroundStyle(Theme.secondaryText)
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
                loadingRow("Loading world records from speedrun.com …")
            } else if let runs = speedruns {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("World records").font(Theme.font(17, .semibold))
                        Text(runs.gameName).font(Theme.font(13)).foregroundStyle(Theme.secondaryText)
                    }
                    Spacer()
                    if let link = runs.link, let url = URL(string: link) {
                        Link(destination: url) { Label("speedrun.com", systemImage: "arrow.up.right") }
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
                Text("Source: speedrun.com (updated weekly).")
                    .font(Theme.font(12)).foregroundStyle(Theme.secondaryText)
            } else {
                emptyNote(symbol: "stopwatch", text: "No records for this game on speedrun.com.")
            }
        }
        .task {
            if !runsLoaded { await loadRuns(force: false) }
        }
    }

    // MARK: Images

    @ViewBuilder
    private var galleryTab: some View {
        VStack(alignment: .leading, spacing: 18) {
            tabHeader("Images", source: "libretro archive · Wikimedia Commons · SteamGridDB") {
                await CoverService.shared.invalidate(game)
                ImageLoader.shared.removeAll()
                library.coverReloadToken += 1
                await loadGallery(force: true)
            }
            if loadingGallery && gallery.isEmpty {
                loadingRow("Looking for images …")
            } else if gallery.isEmpty {
                emptyNote(symbol: "photo.on.rectangle", text: "No further images found for this game.")
            } else {
                // Size as before (two side by side), further images scroll sideways
                ScrollView(.horizontal, showsIndicators: true) {
                    HStack(spacing: 18) {
                        ForEach(gallery, id: \.self) { url in shot(url) }
                    }
                    .padding(.bottom, 10)
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                CoverArt(game: game, style: .card, cardRadius: 14, cardAlignment: .topLeading)
                    .frame(width: 220, height: 293)
                Text("Cover").font(Theme.font(12, .medium)).foregroundStyle(Theme.secondaryText)
            }
        }
    }

    /// An image shown completely (never cropped) in a fixed 4:3 area – as large as before.
    private func shot(_ url: URL) -> some View {
        ZStack {
            Color.black
            AsyncFileImage(url: url, maxPixel: 900, contentMode: .fit, smooth: false)
        }
        .frame(width: 368, height: 276)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    // MARK: Hilfen

    /// Tab heading with source and its own “Refresh” (reloads this game only).
    private func tabHeader(_ title: String, source: String, refresh: @escaping () async -> Void) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(Theme.font(20, .bold))
            Text(source).font(Theme.font(12)).foregroundStyle(Theme.secondaryText)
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
                if i < rows.count - 1 { Divider().padding(.leading, 20) }
            }
        }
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

/// Compact trivia: one card, items with fine separators; with many only the first three, the rest expandable.
private struct FactsList: View {
    let items: [String]
    @State private var expanded = false
    private let preview = 3

    var body: some View {
        let shown: [String] = expanded ? items : Array(items.prefix(preview))
        VStack(alignment: .leading, spacing: 0) {
            ForEach(shown.indices, id: \.self) { i in
                if i > 0 { Divider().opacity(0.5) }
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Circle().fill(Theme.accent).frame(width: 6, height: 6).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 }
                    Text(shown[i])
                        .font(Theme.font(14))
                        .lineSpacing(3)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 11)
            }
            if items.count > preview {
                Divider().opacity(0.5)
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { expanded.toggle() }
                } label: {
                    Label(expanded ? "Show less" : "Show all \(items.count)",
                          systemImage: expanded ? "chevron.up" : "chevron.down")
                        .font(Theme.font(13, .semibold))
                        .foregroundStyle(Theme.accent)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain).controllerFocusable()
                .padding(.vertical, 10)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(radius: 16)
    }
}
