import AppKit
import SwiftUI

/// Detailseite eines Spiels mit Reitern: Übersicht, Wissenswertes, Speedruns, Bilder.
struct GameDetailView: View {
    enum Tab: String, CaseIterable, Identifiable {
        case overview = "Übersicht"
        case facts = "Wissenswertes"
        case speedruns = "Speedruns"
        case gallery = "Bilder"
        var id: String { rawValue }
    }

    @Environment(ConfigStore.self) private var store
    @Environment(UserDataStore.self) private var userData
    @Environment(LibraryStore.self) private var library
    @Environment(\.gameActions) private var actions
    @Environment(\.closePopup) private var dismiss
    let game: Game
    @State private var tab: Tab = .overview
    @State private var info: GameInfo?
    @State private var loadingInfo = true
    @State private var speedruns: SpeedrunInfo?
    @State private var loadingRuns = false
    @State private var runsLoaded = false
    @State private var gallery: [URL] = []
    @State private var loadingGallery = false
    @State private var galleryLoaded = false
    @State private var refreshing = false
    @AppStorage(SectionPage.detail.key) private var sectionOrder = ""

    private var system: SystemConfig? { store.system(game.systemId) }

    var body: some View {
        VStack(spacing: 0) {
            hero
            Picker("", selection: $tab) {
                ForEach(Tab.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 460)
            .padding(.top, 18)
            .padding(.bottom, 6)

            ScrollView {
                Group {
                    switch tab {
                    case .overview: overview
                    case .facts: factsTab
                    case .speedruns: speedrunTab
                    case .gallery: galleryTab
                    }
                }
                .padding(.horizontal, 36)
                .padding(.vertical, 22)
                .frame(maxWidth: .infinity, alignment: .leading)
                .animation(.easeInOut(duration: 0.25), value: tab)
            }
        }
        .frame(maxWidth: 900, maxHeight: 740)
        .themePage()
        .task(id: game.id) { await loadInfo(force: false) }
        .onChange(of: tab) {
            if tab == .speedruns && !runsLoaded { Task { await loadRuns(force: false) } }
            if tab == .gallery && !galleryLoaded { Task { await loadGallery(force: false) } }
        }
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
        return ZStack(alignment: .bottomLeading) {
            ZStack {
                LinearGradient(colors: [accent, .black], startPoint: .topLeading, endPoint: .bottomTrailing)
                CoverArt(game: game, style: .glow).opacity(0.7).scaleEffect(1.4)
                LinearGradient(colors: [.clear, .black.opacity(0.6)], startPoint: .top, endPoint: .bottom)
            }
            .frame(height: 300)
            .clipped()
            .allowsHitTesting(false)

            HStack(alignment: .bottom, spacing: 28) {
                CoverArt(game: game, style: .card, cardRadius: 14)
                    .frame(width: 224, height: 224)
                VStack(alignment: .leading, spacing: 9) {
                    Text((system?.name ?? "").uppercased())
                        .font(Theme.eyebrow)
                        .tracking(0.6)
                        .foregroundStyle(.white.opacity(0.75))
                    Text(info?.title ?? game.title)
                        .font(Theme.hero(38))
                        .tracking(-0.5)
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .minimumScaleFactor(0.6)
                        .fixedSize(horizontal: false, vertical: true)
                    if !metaLine.isEmpty {
                        Text(metaLine).font(Theme.font(15, .medium)).foregroundStyle(.white.opacity(0.8)).lineLimit(1)
                    }
                    LanguagePicker(game: game)
                    HStack(spacing: 12) {
                        Button { dismiss(); actions.play(game) } label: { Label("Spielen", systemImage: "play.fill") }
                            .buttonStyle(PillButtonStyle(large: true))
                            .keyboardShortcut(.defaultAction)
                        Button { userData.toggleFavorite(game.id) } label: {
                            Image(systemName: userData.isFavorite(game.id) ? "heart.fill" : "heart")
                        }
                        .buttonStyle(WhitePillStyle())
                        .help("Favorit")
                    }
                    .padding(.top, 4)
                }
                Spacer(minLength: 0)
            }
            .padding(30)
        }
        .frame(height: 300)
    }

    private var metaLine: String {
        [info?.year, info?.genre, info?.developer].compactMap { $0 }.joined(separator: " · ")
    }

    // MARK: Übersicht

    @ViewBuilder
    private var overview: some View {
        VStack(alignment: .leading, spacing: 28) {
            tabHeader("Übersicht", source: "Wikipedia · Wikidata") {
                await loadInfo(force: true)
            }
            ForEach(PageSectionOrder.visible(.detail, sectionOrder), id: \.self) { id in
                overviewSection(id)
            }
            footer
        }
    }

    /// Abschnitt der Übersicht – Reihenfolge und Sichtbarkeit aus Einstellungen → Seiten.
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
                loadingRow("Infos werden geladen …")
            } else {
                Text("Zu diesem Spiel gibt es keinen deutschen Wikipedia-Artikel.").foregroundStyle(Theme.secondaryText)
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
        if let v = info?.developer { rows.append(("Entwickler", v)) }
        if let v = info?.publisher { rows.append(("Publisher", v)) }
        if let v = info?.genre { rows.append(("Genre", v)) }
        if let v = info?.year { rows.append(("Erschienen", v)) }
        if let v = info?.players { rows.append(("Spielmodus", v)) }
        rows.append(("Gespielt", stats.playCount == 0 ? "Noch nie" : "\(stats.playCount)× · \(UserDataStore.formatPlaytime(stats.playSeconds))"))
        if let last = stats.lastPlayed { rows.append(("Zuletzt", last.formatted(.relative(presentation: .named)))) }
        if let system, let emu = store.config.emulators[system.emulator] {
            rows.append(("Emulator", emu.name + (system.core.map { " · \($0)" } ?? "")))
            if emu.shaderArgs != nil { rows.append(("Shader", ShaderPreset.find(store.config.shaderID(for: system))?.name ?? "Aus")) }
        }
        let file = library.effective(game)
        rows.append(("Datei", file.fileName))
        if file.size > 0 { rows.append(("Größe", ByteCountFormatter.string(fromByteCount: file.size, countStyle: .file))) }
        return InfoTable(rows: rows)
    }

    private var footer: some View {
        HStack(spacing: 12) {
            if let link = info?.wikipediaURL, let url = URL(string: link) {
                Link(destination: url) { Label("Wikipedia", systemImage: "book") }
                    .buttonStyle(PillButtonStyle(prominent: false))
            }
            Button { NSWorkspace.shared.activateFileViewerSelecting([game.url]) } label: { Label("Im Finder zeigen", systemImage: "folder") }
                .buttonStyle(PillButtonStyle(prominent: false))
            Button {
                Task {
                    await CoverService.shared.invalidate(game)
                    ImageLoader.shared.removeAll()
                    library.coverReloadToken += 1
                    await loadInfo(force: true)
                    if runsLoaded { await loadRuns(force: true) }
                }
            } label: { Label("Alles neu laden", systemImage: "arrow.clockwise") }
                .buttonStyle(PillButtonStyle(prominent: false))
                .help("Cover, Infos, Wissenswertes und Speedruns neu von den Quellen laden")
            Spacer()
        }
    }

    // MARK: Wissenswertes

    @ViewBuilder
    private var factsTab: some View {
        VStack(alignment: .leading, spacing: 22) {
            tabHeader("Wissenswertes", source: "Wikipedia · Wikidata") {
                await loadInfo(force: true)
            }
            if loadingInfo {
                loadingRow("Wissenswertes wird gesucht …")
            } else {
                let items = info?.facts ?? []
                if items.isEmpty {
                    emptyNote(symbol: "lightbulb", text: "Für dieses Spiel gibt es in Wikipedia noch keine passenden Abschnitte.")
                } else {
                    FactsList(items: items)
                        .id(game.id)
                }
                if let credits = info?.credits, !credits.isEmpty {
                    Text("Hinter dem Spiel").font(Theme.font(20, .bold)).padding(.top, 6)
                    InfoTable(rows: credits.map { ($0.label, $0.value) })
                }
                Text("Quellen: Wikipedia und Wikidata – immer direkt aus den Artikeln, ohne KI.")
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
                loadingRow("Weltrekorde werden von speedrun.com geladen …")
            } else if let runs = speedruns {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Weltrekorde").font(Theme.font(17, .semibold))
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
                                .help("Lauf ansehen")
                        }
                    }
                    .padding(16)
                    .card(radius: 16)
                }
                Text("Quelle: speedrun.com (wird wöchentlich aktualisiert).")
                    .font(Theme.font(12)).foregroundStyle(Theme.secondaryText)
            } else {
                emptyNote(symbol: "stopwatch", text: "Für dieses Spiel sind auf speedrun.com keine Rekorde eingetragen.")
            }
        }
        .task {
            if !runsLoaded { await loadRuns(force: false) }
        }
    }

    // MARK: Bilder

    @ViewBuilder
    private var galleryTab: some View {
        VStack(alignment: .leading, spacing: 18) {
            tabHeader("Bilder", source: "libretro-Archiv · Wikimedia Commons · SteamGridDB") {
                await CoverService.shared.invalidate(game)
                ImageLoader.shared.removeAll()
                library.coverReloadToken += 1
                await loadGallery(force: true)
            }
            if loadingGallery && gallery.isEmpty {
                loadingRow("Bilder werden gesucht …")
            } else if gallery.isEmpty {
                emptyNote(symbol: "photo.on.rectangle", text: "Zu diesem Spiel wurden keine weiteren Bilder gefunden.")
            } else {
                // Größe wie bisher (zwei nebeneinander), weitere Bilder seitlich scrollbar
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

    /// Ein Bild vollständig (nie beschnitten) in fester 4:3-Fläche – so groß wie bisher.
    private func shot(_ url: URL) -> some View {
        ZStack {
            Color.black
            AsyncFileImage(url: url, maxPixel: 900, contentMode: .fit, smooth: false)
        }
        .frame(width: 368, height: 276)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    // MARK: Hilfen

    /// Überschrift eines Reiters mit Quelle und eigenem „Aktualisieren“ (lädt nur dieses Spiel neu).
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
                    Text("Aktualisieren")
                }
            }
            .buttonStyle(PillButtonStyle(prominent: false))
            .disabled(refreshing)
            .help("Nur für dieses Spiel neu von den Quellen laden")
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

/// Zweispaltige Tabelle in einer Karte.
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


/// Sprachfassungen eines Spiels: mehrere → wählbar, eine → nur angezeigt.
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
                    .buttonStyle(.plain)
                    .help(variant.game.fileName)
                }
            }
            .animation(.easeOut(duration: 0.15), value: chosen)
        }
    }
}

/// Wissenswertes kompakt: eine Karte, Punkte mit feinen Trennlinien; bei vielen nur die ersten drei, Rest aufklappbar.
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
                    Label(expanded ? "Weniger anzeigen" : "Alle \(items.count) anzeigen",
                          systemImage: expanded ? "chevron.up" : "chevron.down")
                        .font(Theme.font(13, .semibold))
                        .foregroundStyle(Theme.accent)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.vertical, 10)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(radius: 16)
    }
}
