import AppKit
import SwiftUI

// MARK: - One catalogue over every free source

/// The three “worlds” of the Free games portal.
enum FreeCategory: String, CaseIterable, Identifiable {
    case homebrew, adventures, archive
    var id: String { rawValue }

    var title: String {
        switch self {
        case .homebrew: return "Homebrew"
        case .adventures: return "Adventures"
        case .archive: return "Archive finds"
        }
    }
    /// For the segmented filter above the systems
    var shortTitle: String { self == .archive ? "Archive" : title }
    var tagline: String {
        switch self {
        case .homebrew: return "Brand-new games for old consoles, made by today’s scene."
        case .adventures: return "Point-and-click classics and indie gems, ready for ScummVM."
        case .archive: return "Releases their makers put on the Internet Archive – with licence."
        }
    }
    var icon: String {
        switch self {
        case .homebrew: return "hammer.fill"
        case .adventures: return "text.bubble.fill"
        case .archive: return "building.columns.fill"
        }
    }
    var tint: Color {
        switch self {
        case .homebrew: return Color(red: 0.24, green: 0.86, blue: 0.62)
        case .adventures: return Color(red: 0.98, green: 0.66, blue: 0.28)
        case .archive: return Color(red: 0.45, green: 0.62, blue: 1.0)
        }
    }
}

enum FreeKind: Hashable {
    case homebrew(HomebrewGame)
    case adventure(FreeAdventure)
    case archive(ArchiveGame)
    case sms(SMSPowerGame)
    case retrobrews(RetrobrewsGame)
}

struct FreeLink: Hashable {
    let label: String
    let icon: String
    let url: URL
}

/// A free game from any source, in one shape for cards, rooms and the game page.
struct FreeItem: Identifiable, Hashable {
    let kind: FreeKind
    let id: String
    let title: String
    let systemId: String
    /// Short system badge (GB, NES, SNES …)
    let badge: String
    let maker: String?
    let year: String?
    /// YYYY-MM-DD where known (for “Fresh releases”), otherwise ""
    let sortDate: String
    let category: FreeCategory
    /// Chip inside the room: system id, or the adventure kind
    let group: String
    let summary: String?
    let screenshots: [URL]
    let licence: String
    let source: String
    let links: [FreeLink]
    let mature: Bool
    /// DEMO / INDIE
    let tag: String?

    /// Adventures have real Wikipedia articles; homebrew titles would only find namesakes.
    var usesWikipedia: Bool { category == .adventures }

    /// One or two lines on what the game is: the first real sentence of its description (no jam notes, links or
    /// markup), else a plain line from what is known.
    var shortBlurb: String {
        var text: String = summary ?? ""
        for pattern in ["\\[([^\\]]*)\\]\\([^)]*\\)", "\\(?https?://\\S+\\)?", "[#*_`>]+", "\\s+"] {
            let template: String = pattern.hasPrefix("\\[") ? "$1" : " "
            text = text.replacingOccurrences(of: pattern, with: template, options: .regularExpression)
        }
        let sentences: [String] = text.components(separatedBy: ". ")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.lowercased().hasPrefix("this game was made for") && !$0.lowercased().hasPrefix("(demo") }
        if var first = sentences.first {
            if first.count < 60, sentences.count > 1 { first += ". " + sentences[1] }
            if !first.hasSuffix(".") && !first.hasSuffix("!") && !first.hasSuffix("?") { first += "." }
            return first
        }
        let by: String = maker.map { " by \($0)" } ?? ""
        return "A new \(badge) game\(by)\(year.map { ", \($0)" } ?? "")."
    }
    var adventure: FreeAdventure? { if case .adventure(let a) = kind { return a }; return nil }
}

@MainActor
enum FreeCatalog {
    /// Everything the portal can offer (systems that are switched off are left out).
    static func all(store: ConfigStore, homebrew: HomebrewService) -> [FreeItem] {
        var list: [FreeItem] = []
        if store.config.homebrew?.enabled ?? false {
            list += homebrew.games.compactMap { make(.homebrew($0), store: store) }
        }
        list += SMSPowerHomebrew.shared.games.compactMap { make(.sms($0), store: store) }
        list += Retrobrews.shared.games.compactMap { make(.retrobrews($0), store: store) }
        list += FreeAdventure.catalog.compactMap { make(.adventure($0), store: store) }
        list += ArchiveGames.shared.games.compactMap { make(.archive($0), store: store) }
        var seen = Set<String>()
        return list.filter { seen.insert($0.id).inserted }
    }

    static func make(_ kind: FreeKind, store: ConfigStore) -> FreeItem? {
        switch kind {
        case .homebrew(let g):
            guard let sid = store.config.homebrew?.platforms[g.platform], store.system(sid) != nil else { return nil }
            var links: [FreeLink] = []
            if let site = g.website, let url = URL(string: site) { links.append(FreeLink(label: "Website", icon: "safari", url: url)) }
            return FreeItem(kind: kind, id: "hb-" + g.slug, title: g.title, systemId: sid, badge: g.platform,
                            maker: g.developer.isEmpty ? nil : g.developer, year: g.year, sortDate: g.sortDate,
                            category: .homebrew, group: sid, summary: g.description, screenshots: g.screenshotURLs,
                            licence: g.license.map(licenceLabel) ?? "Free download", source: "Homebrew Hub", links: links,
                            mature: false, tag: nil)
        case .sms(let g):
            guard store.system(g.systemId) != nil else { return nil }
            let detail = SMSPowerHomebrew.shared.details[g.id]
            let shots: [URL] = [detail?.shot, g.thumb].compactMap { $0 }.compactMap(URL.init(string:))
            return FreeItem(kind: kind, id: "smsp-" + g.id, title: g.title, systemId: g.systemId, badge: g.platform,
                            maker: g.author, year: g.year, sortDate: "", category: .homebrew, group: g.systemId,
                            summary: detail?.summary, screenshots: shots, licence: "Free release by its author",
                            source: "SMS Power!", links: g.pageURL.map { [FreeLink(label: "SMS Power!", icon: "safari", url: $0)] } ?? [],
                            mature: false, tag: nil)
        case .retrobrews(let g):
            guard store.system(g.systemId) != nil else { return nil }
            return FreeItem(kind: kind, id: "rb-" + g.id, title: g.title, systemId: g.systemId, badge: g.platform,
                            maker: g.developer, year: g.year, sortDate: g.year.map { $0 + "-01-01" } ?? "",
                            category: .homebrew, group: g.systemId, summary: g.summary, screenshots: g.shotURL.map { [$0] } ?? [],
                            licence: "Shared with the maker’s approval", source: "Retrobrews",
                            links: g.infoURL.map { [FreeLink(label: "Details & licence", icon: "doc.text", url: $0)] } ?? [],
                            mature: false, tag: nil)
        case .archive(let g):
            guard store.system(g.systemId) != nil else { return nil }
            var links: [FreeLink] = []
            if let page = g.pageURL { links.append(FreeLink(label: "archive.org", icon: "building.columns", url: page)) }
            if let lic = g.license.flatMap(URL.init(string:)) { links.append(FreeLink(label: "Licence", icon: "checkmark.seal", url: lic)) }
            return FreeItem(kind: kind, id: "ia-" + g.id, title: g.title, systemId: g.systemId,
                            badge: store.system(g.systemId)?.name.uppercased() ?? g.systemId.uppercased(),
                            maker: g.creator.isEmpty ? nil : g.creator, year: g.year, sortDate: g.year.map { $0 + "-01-01" } ?? "",
                            category: .archive, group: g.systemId, summary: g.summary, screenshots: [],
                            licence: g.licenseName ?? "Licensed", source: "Internet Archive", links: links, mature: false, tag: nil)
        case .adventure(let a):
            let tag: String? = a.kind == .demo ? "DEMO" : (a.kind == .indie ? "INDIE" : nil)
            return FreeItem(kind: kind, id: "adv-" + a.id, title: a.title, systemId: "scummvm", badge: "PC",
                            maker: a.developer, year: a.year, sortDate: "", category: .adventures, group: a.kind.rawValue,
                            summary: a.blurb, screenshots: [],
                            licence: a.kind == .demo ? "Free demo" : "Freeware, released by its makers", source: "ScummVM",
                            links: [], mature: a.mature, tag: tag)
        }
    }

    /// “CC-BY-4.0” → “CC BY 4.0”, “MIT” stays.
    static func licenceLabel(_ raw: String) -> String {
        raw.replacingOccurrences(of: "-", with: " ").trimmingCharacters(in: .whitespaces)
    }

    /// Items for a category's chips: (group id, label, count) in a fixed console order.
    static func groups(_ items: [FreeItem], category: FreeCategory, store: ConfigStore) -> [(id: String, label: String, count: Int)] {
        var counts: [String: Int] = [:]
        for item in items { counts[item.group, default: 0] += 1 }
        if category == .adventures {
            return FreeAdventure.Kind.allCases.compactMap { k in counts[k.rawValue].map { (k.rawValue, k.label, $0) } }
        }
        let order = ["gb", "gbc", "gba", "nes", "snes", "megadrive", "mastersystem", "gamegear", "atari2600"]
        let keys = counts.keys.sorted { (order.firstIndex(of: $0) ?? 99, $0) < (order.firstIndex(of: $1) ?? 99, $1) }
        return keys.map { ($0, store.system($0)?.name ?? $0.uppercased(), counts[$0] ?? 0) }
    }
}

// MARK: - Actions on items (install, open, play …)

enum FreeState: Equatable {
    case idle
    case working(String?, Double?)
    case failed(String)
}

@MainActor
struct FreeOps {
    let store: ConfigStore
    let library: LibraryStore
    let homebrew: HomebrewService
    let installer: EmulatorInstaller

    private var config: AppConfig { store.config }

    func isInstalled(_ item: FreeItem) -> Bool {
        switch item.kind {
        case .homebrew(let g): return homebrew.isInstalled(g, config: config)
        case .adventure(let a): return FreeAdventures.shared.isInstalled(a, config: config)
        case .archive(let g): return ArchiveGames.shared.isInstalled(g, config: config)
        case .sms(let g): return SMSPowerHomebrew.shared.isInstalled(g, config: config)
        case .retrobrews(let g): return Retrobrews.shared.isInstalled(g, config: config)
        }
    }

    func state(_ item: FreeItem) -> FreeState {
        switch item.kind {
        case .homebrew(let g):
            switch homebrew.states[g.slug] ?? .idle {
            case .loading: return .working(nil, nil)
            case .failed(let m): return .failed(m)
            default: return .idle
            }
        case .adventure(let a):
            switch FreeAdventures.shared.states[a.id] ?? .idle {
            case .queued: return .working("Waiting", nil)
            case .working(let label, let fraction): return .working(label, fraction)
            case .failed(let m): return .failed(m)
            case .idle: return .idle
            }
        case .archive(let g): return Self.simple(ArchiveGames.shared.states[g.id])
        case .sms(let g): return Self.simple(SMSPowerHomebrew.shared.states[g.id])
        case .retrobrews(let g): return Self.simple(Retrobrews.shared.states[g.id])
        }
    }

    private static func simple(_ s: ArchiveGames.State?) -> FreeState {
        switch s ?? .idle {
        case .loading: return .working(nil, nil)
        case .failed(let m): return .failed(m)
        case .idle: return .idle
        }
    }
    private static func simple(_ s: SMSPowerHomebrew.State?) -> FreeState {
        switch s ?? .idle {
        case .loading: return .working(nil, nil)
        case .failed(let m): return .failed(m)
        case .idle: return .idle
        }
    }
    private static func simple(_ s: Retrobrews.State?) -> FreeState {
        switch s ?? .idle {
        case .loading: return .working(nil, nil)
        case .failed(let m): return .failed(m)
        case .idle: return .idle
        }
    }

    func install(_ item: FreeItem) {
        let rescan: () -> Void = { [library, store] in library.scan(config: store.config) }
        switch item.kind {
        case .homebrew(let g): homebrew.install(g, config: config, onDone: rescan)
        case .adventure(let a): FreeAdventures.shared.install(a, store: store, library: library, installer: installer)
        case .archive(let g): ArchiveGames.shared.install(g, config: config, onDone: rescan)
        case .sms(let g): SMSPowerHomebrew.shared.install(g, config: config, onDone: rescan)
        case .retrobrews(let g): Retrobrews.shared.install(g, config: config, onDone: rescan)
        }
    }

    func remove(_ item: FreeItem) {
        switch item.kind {
        case .homebrew(let g): homebrew.remove(g, config: config)
        case .adventure(let a): FreeAdventures.shared.remove(a, store: store, library: library); return
        case .archive(let g): ArchiveGames.shared.remove(g, config: config)
        case .sms(let g): SMSPowerHomebrew.shared.remove(g, config: config)
        case .retrobrews(let g): Retrobrews.shared.remove(g, config: config)
        }
        library.scan(config: config)
    }

    /// The game as it lies (or would lie) in the library.
    func standIn(_ item: FreeItem) -> Game? {
        switch item.kind {
        case .homebrew(let g): return homebrew.libraryStandIn(for: g, config: config)
        case .adventure(let a): return FreeAdventures.shared.game(for: a, library: library, config: config)
        case .archive(let g): return ArchiveGames.shared.standIn(for: g, config: config)
        case .sms(let g): return SMSPowerHomebrew.shared.standIn(for: g, config: config)
        case .retrobrews(let g): return Retrobrews.shared.standIn(for: g, config: config)
        }
    }

    /// The scanned library entry, once installed.
    func libraryGame(_ item: FreeItem) -> Game? {
        guard isInstalled(item), let target = standIn(item) else { return nil }
        let list: [Game] = library.games[target.systemId] ?? []
        if let hit = list.first(where: { $0.id == target.id }) { return hit }
        let path = target.url.resolvingSymlinksInPath().path
        return list.first { $0.url.resolvingSymlinksInPath().path == path }
    }

    /// Opens the full game page – with “Get” while the game isn't on the Mac yet.
    func open(_ item: FreeItem, actions: GameActions) {
        guard let game = libraryGame(item) ?? standIn(item) else { return }
        FreeOffers.shared.register(item, gameId: game.id)
        registerArt(item, game: game)
        actions.details(game)
    }

    func play(_ item: FreeItem, actions: GameActions) {
        if let game = libraryGame(item) ?? standIn(item) { actions.play(game) }
    }

    /// Covers and box backs for games that aren't installed yet (the stand-in has no file to look at).
    func registerArt(_ item: FreeItem, game: Game) {
        let blurb = item.summary
        let shot = item.screenshots.dropFirst().first ?? item.screenshots.first
        switch item.kind {
        case .sms(let g):
            let detail = SMSPowerHomebrew.shared.details[g.id]
            FreeArtIndex.register(game.url.path, FreeArtIndex.Entry(cover: { await SMSPowerHomebrew.coverData(g, detail: detail) }, blurb: blurb, shot: shot))
        case .retrobrews(let g):
            FreeArtIndex.register(game.url.path, FreeArtIndex.Entry(cover: { await Retrobrews.coverData(g) }, blurb: blurb, shot: shot))
        case .archive(let g):
            FreeArtIndex.register(game.url.path, FreeArtIndex.Entry(cover: { await ArchiveGames.coverData(g) }, blurb: blurb, shot: shot))
        case .homebrew, .adventure:
            break   // Homebrew Hub: HomebrewArtIndex; adventures: the normal cover sources
        }
    }

    /// Download size before getting it: adventures know theirs, the rest is asked from the server once (HEAD).
    func size(_ item: FreeItem) -> String? {
        let meter = DownloadMeter.shared
        let bytes: Int64?
        switch item.kind {
        case .adventure(let a): bytes = FreeAdventures.shared.downloadSize(a)
        case .homebrew(let g): bytes = meter.size(of: g.file.flatMap { g.fileURL($0) })
        case .archive(let g): bytes = meter.size(of: g.fileURL(g.romFile))
        case .retrobrews(let g): bytes = meter.size(of: g.fileURL(g.romFile))
        case .sms(let g): bytes = meter.size(of: SMSPowerHomebrew.shared.details[g.id].flatMap { URL(string: $0.zip) })
        }
        return bytes.map(Bytes.text)
    }

    /// The running download of the item (bytes so far / total), keyed by the item's id.
    func meter(_ item: FreeItem) -> DownloadMeter.Progress? { DownloadMeter.shared.progress(item.id) }
}

/// Free games opened on the game page (key: the game's id) – the page shows “Get” and the source's details.
@MainActor @Observable
final class FreeOffers {
    static let shared = FreeOffers()
    private(set) var items: [String: FreeItem] = [:]
    private init() {}

    func register(_ item: FreeItem, gameId: String) { items[gameId] = item }

    /// Re-reads an item (e.g. after SMS Power! details arrived).
    func refresh(gameId: String, store: ConfigStore) {
        guard let item = items[gameId], let fresh = FreeCatalog.make(item.kind, store: store) else { return }
        items[gameId] = fresh
    }
}

/// Cover/back art for stand-ins of free games that aren't installed yet (key: file path).
enum FreeArtIndex {
    struct Entry: Sendable {
        let cover: @Sendable () async -> Data?
        let blurb: String?
        let shot: URL?
    }
    private static let lock = NSLock()
    private static var entries: [String: Entry] = [:]

    static func register(_ path: String, _ entry: Entry) {
        lock.lock(); entries[path] = entry; lock.unlock()
    }

    static func entry(for game: Game) -> Entry? {
        lock.lock(); defer { lock.unlock() }
        return entries[game.url.path]
    }
}

// MARK: - Shared controls

/// Get / progress / Play for any free game.
struct FreeGetButton: View {
    @Environment(ConfigStore.self) private var store
    @Environment(LibraryStore.self) private var library
    @Environment(HomebrewService.self) private var homebrew
    @Environment(EmulatorInstaller.self) private var installer
    @Environment(\.gameActions) private var actions
    let item: FreeItem
    var large = false
    var compact = false

    private var ops: FreeOps { FreeOps(store: store, library: library, homebrew: homebrew, installer: installer) }

    var body: some View {
        switch ops.state(item) {
        case .working(let label, let fraction):
            progress(label, fraction, meter: ops.meter(item))
        case .idle, .failed:
            if ops.isInstalled(item) {
                Button { ops.play(item, actions: actions) } label: { Label("Play", systemImage: "play.fill").frame(minWidth: large ? 110 : nil) }
                    .buttonStyle(PillButtonStyle(large: large))
                    .environment(\.focusIDOverride, large ? "detail-play" : nil)
            } else {
                Button { ops.install(item) } label: {
                    Label(getTitle, systemImage: "arrow.down.circle.fill").frame(minWidth: large ? 110 : nil)
                }
                .buttonStyle(PillButtonStyle(large: large))
                .environment(\.focusIDOverride, large ? "detail-play" : nil)
                .help("Download for free and add to your library")
            }
        }
    }

    private var getTitle: String {
        guard !compact, let size = ops.size(item) else { return "Get" }
        return "Get · " + size
    }

    @ViewBuilder
    private func progress(_ label: String?, _ stepFraction: Double?, meter: DownloadMeter.Progress?) -> some View {
        let fraction: Double? = meter?.fraction ?? stepFraction
        if compact {
            ZStack {
                Circle().stroke(Theme.text.opacity(0.12), lineWidth: 3)
                if let fraction {
                    Circle().trim(from: 0, to: fraction).stroke(Theme.accent, style: StrokeStyle(lineWidth: 3, lineCap: .round)).rotationEffect(.degrees(-90))
                } else {
                    ProgressView().controlSize(.mini)
                }
            }
            .frame(width: 24, height: 24)
            .help([label ?? "Downloading", meter?.text].compactMap { $0 }.joined(separator: " · "))
        } else {
            // the bytes when the download runs (“203 MB / 1.6 GB”), otherwise the step (“Unpacking …”)
            DownloadStatus(progress: meter, label: meter == nil ? (label ?? "Downloading") : label,
                           barWidth: large ? 160 : 90)
                .frame(minHeight: large ? 44 : 30)
        }
    }
}

/// The item's cover, from its own source (built from its screenshot, the archive's box, or the normal sources).
struct FreeCover: View {
    @Environment(ConfigStore.self) private var store
    @Environment(LibraryStore.self) private var library
    @Environment(HomebrewService.self) private var homebrew
    @Environment(EmulatorInstaller.self) private var installer
    let item: FreeItem

    var body: some View {
        let ops = FreeOps(store: store, library: library, homebrew: homebrew, installer: installer)
        if let game = ops.libraryGame(item) {
            TileFace(game: game)
        } else {
            switch item.kind {
            case .homebrew(let g): HomebrewCoverImage(game: g)
            case .sms(let g): SMSPowerCover(game: g)
            case .retrobrews(let g): RetrobrewsCover(game: g)
            case .archive(let g): ArchiveCoverImage(game: g)
            case .adventure:
                if let game = ops.standIn(item) { TileFace(game: game) } else { CoverPlaceholderArt(title: item.title) }
            }
        }
    }
}
