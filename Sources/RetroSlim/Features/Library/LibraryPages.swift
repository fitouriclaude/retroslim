import AppKit
import SwiftUI

enum SortMode: String, CaseIterable, Identifiable {
    case title = "Title"
    case recent = "Recently played"
    case year = "Release year"
    var id: String { rawValue }
}

/// Page of a system: large heading, console photo, setup hints, grid.
struct SystemPage: View {
    @Environment(ConfigStore.self) private var store
    @Environment(LibraryStore.self) private var library
    @Environment(UserDataStore.self) private var userData
    let system: SystemConfig
    let games: [Game]
    let searching: Bool
    @Binding var selection: String?
    @Binding var columns: Int
    @Binding var sort: SortMode
    @AppStorage(SectionPage.system.key) private var sectionOrder = ""
    @State private var alphabet = AlphabetModel()

    /// The filter row and the side bar's heart narrow the grid
    private var shown: [Game] { GameFilter.apply(games, favoritesOnly: alphabet.favoritesOnly, filter: alphabet.filter, userData: userData) }

    var body: some View {
        let shown: [Game] = shown
        let alphabetOn: Bool = !searching && games.count >= AlphabetBar.threshold
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 30) {
                    header.id(AlphabetModel.topID)
                    if !searching && games.count >= GameFilterBar.threshold {
                        GameFilterBar(games: games, model: alphabet)
                    }
                    if alphabetOn {
                        AlphabetBar(games: shown, sort: $sort, proxy: proxy, model: alphabet)
                    }
                    if system.id == "scummvm" {
                        FreeGamesHint(text: "\(FreeAdventure.catalog.count) adventures, indie games and demos are free to play.", category: .adventures)
                    }
                    ForEach(PageSectionOrder.visible(.system, sectionOrder), id: \.self) { id in
                        if id == "setup" {
                            SystemSetupBanner(system: system)
                        } else if id == "games" {
                            if games.isEmpty {
                                emptyState
                            } else if shown.isEmpty {
                                favoritesEmpty
                            } else {
                                GameGrid(games: shown, selection: $selection, columns: $columns)
                            }
                        }
                    }
                }
                .padding(.horizontal, Theme.pageMargin)
                .padding(.vertical, 36)
                .pageColumn()
                .frame(maxWidth: .infinity)
            }
            .coordinateSpace(name: AlphabetBar.scrollSpace)
            .alphabetSideBar(games: shown, sort: $sort, proxy: proxy, model: alphabet, enabled: alphabetOn)
            .themePage(shared: true)
            .onChange(of: selection) {
                guard let selection else { return }
                withAnimation(.easeInOut(duration: 0.25)) { proxy.scrollTo(selection, anchor: .center) }
            }
        }
    }

    private var favoritesEmpty: some View { FilterEmpty(model: alphabet) }

    /// Narrow window: smaller logo panel and sort control, so nothing slides under the sidebar
    private var header: some View {
        ViewThatFits(in: .horizontal) {
            headerRow(panel: 320, picker: 380)
            headerRow(panel: 220, picker: 280)
        }
    }

    private func headerRow(panel: CGFloat, picker: CGFloat) -> some View {
        HStack(alignment: .center, spacing: 30) {
            VStack(alignment: .leading, spacing: 8) {
                Text(Theme.title(system.name))
                    .font(Theme.hero(54))
                    .tracking(-1)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text(subtitle)
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(Theme.secondaryText)
                Picker("Sort", selection: $sort) {
                    ForEach(SortMode.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: picker)
                .padding(.top, 10)
            }
            Spacer()
            SystemLogoPanel(system: system, radius: Theme.cornerRadius, padding: 26)
                .frame(width: panel, height: panel * 0.5625)
                .shadow(color: Theme.shadow, radius: 14, y: 5)
        }
        // Console photo, cut out and faded, behind the heading (between title and logo)
        .background(alignment: .trailing) {
            ConsoleBackdrop(system: system)
                .offset(x: -330, y: 24)
        }
    }

    private var subtitle: String {
        let count = library.games[system.id]?.count ?? 0
        let emu = store.config.emulators[system.emulator]?.name ?? system.emulator
        let core = system.core.map { " · Core \($0)" } ?? ""
        return "\(count == 1 ? "1 game" : "\(count.formatted()) games") · \(emu)\(core)"
    }

    @ViewBuilder
    private var emptyState: some View {
        if searching {
            ContentUnavailableView.search
        } else {
            VStack(spacing: 14) {
                Image(systemName: system.symbol).font(.system(size: 40, weight: .light)).foregroundStyle(Theme.secondaryText)
                Text("No \(system.name) games yet. Tragic.").font(.system(size: 22, weight: .bold))
                Text("Put your games in a folder named “\(system.folder)” inside your ROM folder. Supported: \(system.extensions.map { "." + $0 }.joined(separator: ", "))")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Theme.secondaryText)
                    .frame(maxWidth: 520)
                if let folder = LibraryScanner.defaultFolderURL(for: system, libraryFolders: store.config.libraryFolders) {
                    Button("Create and open folder") {
                        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                        NSWorkspace.shared.open(folder)
                    }
                    .buttonStyle(PillButtonStyle())
                }
            }
            .frame(maxWidth: .infinity)
            .padding(50)
            .card()
        }
    }
}

/// Favorites, recently played, search results.
struct CollectionPage: View {
    @Environment(UserDataStore.self) private var userData
    let title: String
    let subtitle: String
    let games: [Game]
    let emptyText: String
    let emptySymbol: String
    @Binding var selection: String?
    @Binding var columns: Int
    /// Large faded art behind the heading, like the console on a system page
    var art: CollectionArt? = nil
    /// The favorites page needs no heart in its filter row
    var favoritesFilter = true
    @State private var filters = AlphabetModel()

    var body: some View {
        let shown: [Game] = GameFilter.apply(games, favoritesOnly: filters.favoritesOnly, filter: filters.filter, userData: userData)
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 30) {
                    HStack(alignment: .center) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(Theme.title(title)).font(Theme.hero(54)).tracking(-1)
                            Text(subtitle).font(.system(size: 19, weight: .medium)).foregroundStyle(Theme.secondaryText)
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: art == nil ? 0 : 150)
                    // anchored at the top: the whole heart (both lobes) stays in view, its lower half fades behind the games
                    .background(alignment: .topTrailing) {
                        if let art { CollectionArtBackdrop(art: art).offset(x: 40, y: -30) }
                    }
                    if games.count >= GameFilterBar.threshold {
                        GameFilterBar(games: games, model: filters, showFavorites: favoritesFilter)
                    }
                    if games.isEmpty {
                        VStack(spacing: 12) {
                            Image(systemName: emptySymbol).font(.system(size: 40, weight: .light)).foregroundStyle(Theme.secondaryText)
                            Text(emptyText).foregroundStyle(Theme.secondaryText).multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(50)
                        .card()
                    } else if shown.isEmpty {
                        FilterEmpty(model: filters)
                    } else {
                        GameGrid(games: shown, selection: $selection, columns: $columns, showSystem: true)
                    }
                }
                .padding(.horizontal, Theme.pageMargin)
                .padding(.vertical, 36)
                .pageColumn()
                .frame(maxWidth: .infinity)
            }
            .themePage(shared: true)
            .onChange(of: selection) {
                guard let selection else { return }
                withAnimation(.easeInOut(duration: 0.25)) { proxy.scrollTo(selection, anchor: .center) }
            }
        }
    }
}

enum CollectionArt { case heart }

/// A very large pixel heart behind the Favorites heading, faded like the console photos on the system pages,
/// with a few small pixel hearts and sparks drifting quietly around it.
struct CollectionArtBackdrop: View {
    let art: CollectionArt
    private let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

    static let heart: [String] = [
        "..XXX...XXX..",
        ".XXXXX.XXXXX.",
        "XXXXXXXXXXXXX",
        "XXXXXXXXXXXXX",
        "XXXXXXXXXXXXX",
        ".XXXXXXXXXXX.",
        "..XXXXXXXXX..",
        "...XXXXXXX...",
        "....XXXXX....",
        ".....XXX.....",
        "......X......"
    ]
    /// Shine (top left) and shade (lower right) inside the heart, in grid cells
    fileprivate static let shine: Set<[Int]> = [[1, 2], [1, 3], [2, 1], [3, 1], [2, 2]]
    fileprivate static let shade: Set<[Int]> = [[4, 11], [5, 10], [6, 9], [7, 8], [8, 7], [5, 11], [6, 10], [7, 9], [8, 8], [9, 7]]
    static let tint = Color(red: 0.96, green: 0.38, blue: 0.52)

    var body: some View {
        // Still picture (user 6.12.: the floating cost ~15 % CPU while the page was open)
        let t: Double = 0
        Canvas { c, size in
                let cell: CGFloat = 34
                let w: CGFloat = cell * 13
                let origin = CGPoint(x: size.width - w - 40, y: 6 + CGFloat(sin(t * 0.6)) * 4)
                Self.drawHeart(c, origin: origin, cell: cell, alpha: 0.16)
                // a few small hearts and sparks around it, slowly rising and fading
                let smalls: [(CGFloat, CGFloat, CGFloat, Double)] = [(-120, 250, 7, 0), (-60, 40, 5, 2.1), (-170, 120, 4, 4.3), (40, 330, 5, 1.2), (-210, 300, 3, 3.3)]
                for (dx, dy, k, phase) in smalls {
                    let cycle: Double = (t * 0.12 + phase / 6).truncatingRemainder(dividingBy: 1)
                    let rise: CGFloat = CGFloat(cycle) * 40
                    let fade: Double = sin(cycle * .pi)
                    Self.drawHeart(c, origin: CGPoint(x: origin.x + dx, y: origin.y + dy - rise), cell: k, alpha: 0.22 * fade)
                }
                let sparks: [(CGFloat, CGFloat, Double)] = [(-40, 200, 0.4), (470, 90, 1.7), (-150, 70, 2.9), (440, 300, 4.1)]
                for (dx, dy, phase) in sparks {
                    let on: Double = max(0, sin(t * 0.9 + phase))
                    let p = CGPoint(x: origin.x + dx, y: origin.y + dy)
                    var spark = Path()
                    spark.addRect(CGRect(x: p.x - 2, y: p.y - 8, width: 4, height: 16))
                    spark.addRect(CGRect(x: p.x - 8, y: p.y - 2, width: 16, height: 4))
                    c.fill(spark, with: .color(Self.tint.opacity(0.25 * on)))
                }
        }
        .frame(width: 760, height: 420)
        .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.55), .init(color: .clear, location: 1)],
                             startPoint: .top, endPoint: .bottom))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    static func drawHeart(_ c: GraphicsContext, origin: CGPoint, cell: CGFloat, alpha: Double) {
        guard alpha > 0.005 else { return }
        // Three fills per heart instead of one per cell (≈ 100): the page drew ~600 rectangles 20 times a second
        let paths = cachedPaths[cell] ?? HeartPaths(cell: cell)
        c.fill(paths.body.offsetBy(dx: origin.x, dy: origin.y), with: .color(tint.opacity(alpha)))
        c.fill(paths.shade.offsetBy(dx: origin.x, dy: origin.y), with: .color(tint.opacity(alpha * 0.55)))
        c.fill(paths.shine.offsetBy(dx: origin.x, dy: origin.y), with: .color(.white.opacity(alpha * 1.3)))
    }

    /// The heart's cells at one cell size, grouped by colour (cells never overlap, so one fill per group looks the same).
    struct HeartPaths {
        var body = Path(), shine = Path(), shade = Path()
        init(cell: CGFloat) {
            let side = cell - max(cell * 0.06, 0.5)
            for (row, line) in CollectionArtBackdrop.heart.enumerated() {
                for (col, ch) in line.enumerated() where ch == "X" {
                    let r = CGRect(x: CGFloat(col) * cell, y: CGFloat(row) * cell, width: side, height: side)
                    if CollectionArtBackdrop.shine.contains([row, col]) { shine.addRect(r) }
                    else if CollectionArtBackdrop.shade.contains([row, col]) { shade.addRect(r) }
                    else { body.addRect(r) }
                }
            }
        }
    }
    private static let cachedPaths: [CGFloat: HeartPaths] = Dictionary(uniqueKeysWithValues: [3, 4, 5, 7, 34].map { ($0, HeartPaths(cell: $0)) })
}

/// Warnings and one-click setup for a system (missing emulator/core, experimental).
struct SystemSetupBanner: View {
    @Environment(ConfigStore.self) private var store
    @Environment(EmulatorInstaller.self) private var installer
    let system: SystemConfig

    var body: some View {
        let emulator = store.config.emulators[system.emulator]
        let installed = emulator.map { LaunchPlanner.executable(inApp: $0.path) != nil } ?? false
        let coreMissing: Bool = {
            guard installed, let core = system.core, let emu = emulator else { return false }
            let dir = (emu.coresDir ?? "").expandingTilde
            return !FileManager.default.fileExists(atPath: "\(dir)/\(core)_libretro.dylib")
        }()
        let biosHints = LaunchPlanner.biosWarnings(for: system, vars: LaunchPlanner.variables(for: system, config: store.config))

        VStack(spacing: 12) {
            if let emulator, !installed || coreMissing {
                banner(icon: "arrow.down.circle.fill", color: Theme.blue,
                       title: installed ? "Core “\(system.core ?? "")” is missing" : "\(emulator.name) is not installed yet",
                       text: "One click downloads everything needed from the official source and sets up the PS4 controller.") {
                    if installer.isBusy {
                        InstallerProgress().frame(width: 300)
                    } else {
                        Button("Set up now") {
                            installer.startSetUp(systems: [system], store: store)
                        }
                        .buttonStyle(PillButtonStyle())
                    }
                }
                if case .failed(let message) = installer.state(system.emulator) {
                    Text(message).font(.callout).foregroundStyle(.red).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            if let emulator, emulator.experimental == true, let warning = emulator.warning {
                banner(icon: "exclamationmark.triangle.fill", color: .orange, title: "Experimental", text: warning) { EmptyView() }
            }
            if !biosHints.isEmpty {
                banner(icon: "cpu", color: .purple, title: "BIOS required", text: biosHints.joined(separator: "\n")) {
                    Button("Open BIOS folder") {
                        let url = URL(fileURLWithPath: LaunchPlanner.biosDir(for: system, config: store.config), isDirectory: true)
                        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
                        NSWorkspace.shared.open(url)
                    }
                    .buttonStyle(PillButtonStyle(prominent: false))
                }
            }
        }
    }

    private func banner<Accessory: View>(icon: String, color: Color, title: String, text: String,
                                          @ViewBuilder accessory: () -> Accessory) -> some View {
        HStack(alignment: .center, spacing: 16) {
            Image(systemName: icon).font(.system(size: 24)).foregroundStyle(color)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 16, weight: .semibold))
                Text(text).font(.system(size: 13)).foregroundStyle(Theme.secondaryText).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            accessory()
        }
        .padding(20)
        .card(radius: 16)
    }
}

/// All games of all systems, filterable by system and sortable.
struct AllGamesPage: View {
    @Environment(ConfigStore.self) private var store
    @Environment(LibraryStore.self) private var library
    @Environment(UserDataStore.self) private var userData
    @State private var alphabet = AlphabetModel()
    let games: [Game]
    @Binding var filter: String
    @Binding var selection: String?
    @Binding var columns: Int
    @Binding var sort: SortMode

    private var systems: [SystemConfig] {
        store.config.systems.filter { $0.enabled && !(library.games[$0.id]?.isEmpty ?? true) }
    }

    var body: some View {
        let shown: [Game] = GameFilter.apply(games, favoritesOnly: alphabet.favoritesOnly, filter: alphabet.filter, userData: userData)
        let alphabetOn: Bool = games.count >= AlphabetBar.threshold
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("All games.").font(Theme.hero(54)).tracking(-1)
                        Text("\(games.count.formatted()) of \(library.totalCount.formatted()) titles")
                            .font(Theme.font(19, .medium))
                            .foregroundStyle(Theme.secondaryText)
                    }
                    FlowLayout(spacing: 8, lineSpacing: 8) {
                        chip("All", count: library.totalCount, selected: filter == "all") { filter = "all" }
                        ForEach(systems) { system in
                            chip(system.name, count: library.games[system.id]?.count ?? 0, selected: filter == system.id) { filter = system.id }
                        }
                    }
                    Picker("Sort", selection: $sort) {
                        ForEach(SortMode.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 380)
                    if games.count >= GameFilterBar.threshold {
                        GameFilterBar(games: games, model: alphabet)
                    }
                    if alphabetOn {
                        AlphabetBar(games: shown, sort: $sort, proxy: proxy, model: alphabet)
                    }
                    if shown.isEmpty && !games.isEmpty {
                        FilterEmpty(model: alphabet)
                    } else {
                        GameGrid(games: shown, selection: $selection, columns: $columns, showSystem: true)
                    }
                }
                .padding(.horizontal, Theme.pageMargin)
                .padding(.vertical, 36)
                .pageColumn()
                .frame(maxWidth: .infinity)
                .id(AlphabetModel.topID)
            }
            .coordinateSpace(name: AlphabetBar.scrollSpace)
            .alphabetSideBar(games: shown, sort: $sort, proxy: proxy, model: alphabet, enabled: alphabetOn)
            .themePage(shared: true)
            .onChange(of: selection) {
                guard let selection else { return }
                withAnimation(.easeInOut(duration: 0.25)) { proxy.scrollTo(selection, anchor: .center) }
            }
        }
    }

    private func chip(_ title: String, count: Int, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(title)
                Text(count.formatted()).foregroundStyle(selected ? .white.opacity(0.75) : Theme.secondaryText)
            }
            .font(Theme.font(13, .medium))
            .fixedSize()
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .foregroundStyle(selected ? Color.white : Theme.text)
            .background(selected ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Theme.card), in: Capsule())
            .overlay(Capsule().strokeBorder(Color.black.opacity(selected ? 0 : 0.08), lineWidth: 0.5))
        }
        .buttonStyle(.plain).controllerFocusable()
    }
}

// MARK: - Alphabet jump bar

extension Notification.Name {
    /// Controller L2/R2: jump to the previous/next letter (object: Int step)
    static let alphabetStep = Notification.Name("RetroSlim.alphabetStep")
}

/// Shared state of a page's alphabet bars: which letter was jumped to, whether the bar at the top has
/// scrolled away (then the slim side bar takes over) and the favorites-only switch of the side bar.
@MainActor @Observable
final class AlphabetModel {
    var active: String?
    var showSide = false
    var favoritesOnly = false
    /// Genre, decade and played filters of the filter row above the bar
    var filter = GameFilter()
    @ObservationIgnored var pending: String?
    @ObservationIgnored private var hoverJump: Task<Void, Never>?

    static let topID = "alphabet-page-top"

    func tap(_ letter: String, games: [Game], sort: Binding<SortMode>, proxy: ScrollViewProxy) {
        // A letter without games takes you to the next one that has some (else the one before)
        let firsts = AlphabetBar.firstIDs(games)
        let letters = AlphabetBar.letters
        let start: Int = letters.firstIndex(of: letter) ?? 0
        let after: String? = letters[start...].first { firsts[$0] != nil }
        let before: String? = letters[..<start].last { firsts[$0] != nil }
        guard let l = after ?? before else { return }
        if sort.wrappedValue != .title {
            pending = l
            sort.wrappedValue = .title
        } else {
            jump(l, games: games, proxy: proxy, animated: true)
        }
    }

    /// Hovering no longer moves the list.
    func hover(_ l: String?, games: [Game], sort: SortMode, proxy: ScrollViewProxy) {
        // Hovering only shows the wave and the letter bubble; the list moves on a click (user 6.12.)
        hoverJump?.cancel()
        hoverJump = nil
    }

    func jump(_ l: String, games: [Game], proxy: ScrollViewProxy, animated: Bool) {
        guard let id = AlphabetBar.firstIDs(games)[l] else { return }
        active = l
        if animated {
            withAnimation(.easeInOut(duration: 0.35)) { proxy.scrollTo(id, anchor: .top) }
        } else {
            proxy.scrollTo(id, anchor: .top)
        }
    }

    func step(_ delta: Int, games: [Game], sort: Binding<SortMode>, proxy: ScrollViewProxy) {
        let first = AlphabetBar.firstIDs(games)
        let available = AlphabetBar.letters.filter { first[$0] != nil }
        guard !available.isEmpty else { return }
        let target: String
        if let active, sort.wrappedValue == .title, let i = available.firstIndex(of: active) {
            target = available[min(max(i + delta, 0), available.count - 1)]
        } else {
            target = delta > 0 ? available[0] : available[available.count - 1]
        }
        tap(target, games: games, sort: sort, proxy: proxy)
    }
}

/// Dock wave: the letter under the pointer grows to at most 1.9×, its neighbours a little less.
private func dockScale(distance: CGFloat, reach: CGFloat) -> CGFloat {
    let k: CGFloat = max(0, 1 - distance / reach)
    return 1 + 0.9 * k * k
}

/// # A–Z above long game grids: a click jumps smoothly to the first game of that letter (switches to title order
/// if needed); hovering only shows the wave. Letters without games are dimmed – a click there goes to the next letter. The letters swell like the
/// Dock under the pointer. Once the bar scrolls away, the slim side bar (AlphabetSideBar) takes over.
/// L2/R2 on the controller step through the letters.
struct AlphabetBar: View {
    let games: [Game]
    @Binding var sort: SortMode
    let proxy: ScrollViewProxy
    let model: AlphabetModel
    @State private var pointer: CGFloat?

    static let letters: [String] = ["#"] + (65...90).compactMap { UnicodeScalar($0).map { String(Character($0)) } }
    /// Minimum list length for the bar
    static let threshold = 40
    static let scrollSpace = "alphabet-scroll"

    static func letter(for title: String) -> String {
        let folded = title.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en"))
        guard let scalar = folded.unicodeScalars.first(where: { CharacterSet.alphanumerics.contains($0) }) else { return "#" }
        let s = String(Character(scalar)).uppercased()
        return s.count == 1 && s >= "A" && s <= "Z" ? s : "#"
    }

    /// First game id per letter, in list order.
    static func firstIDs(_ games: [Game]) -> [String: String] {
        var out: [String: String] = [:]
        for game in games {
            let l = letter(for: game.title)
            if out[l] == nil { out[l] = game.id }
            if out.count == letters.count { break }
        }
        return out
    }

    var body: some View {
        let firsts = Self.firstIDs(games)
        // Spans the whole column, so it lines up with the header and the grid on both sides
        GeometryReader { geo in
            let inner: CGFloat = geo.size.width - 16
            let keyW: CGFloat = inner / CGFloat(Self.letters.count)
            HStack(spacing: 0) {
                ForEach(Array(Self.letters.enumerated()), id: \.element) { index, l in
                    let center: CGFloat = 8 + (CGFloat(index) + 0.5) * keyW
                    let scale: CGFloat = pointer.map { dockScale(distance: abs($0 - center), reach: 80) } ?? 1
                    AlphabetKey(letter: l, enabled: firsts[l] != nil, active: model.active == l && sort == .title, scale: scale, anchor: .bottom) {
                        model.tap(l, games: games, sort: $sort, proxy: proxy)
                    }
                    .frame(maxWidth: .infinity)
                    .zIndex(Double(scale))
                }
            }
            .padding(.horizontal, 8)
            .frame(width: geo.size.width, height: geo.size.height)
            .onContinuousHover(coordinateSpace: .local) { phase in
                switch phase {
                case .active(let point):
                    pointer = point.x
                    let index: Int = min(max(Int((point.x - 8) / max(keyW, 1)), 0), Self.letters.count - 1)
                    let l: String = Self.letters[index]
                    model.hover(firsts[l] != nil ? l : nil, games: games, sort: sort, proxy: proxy)
                case .ended:
                    pointer = nil
                    model.hover(nil, games: games, sort: sort, proxy: proxy)
                }
            }
            .animation(.easeOut(duration: 0.12), value: pointer)
        }
        .frame(height: 34)
        .frame(maxWidth: .infinity)
        .background(Capsule().fill(Theme.text.opacity(0.04)))
        .overlay(Capsule().strokeBorder(Theme.text.opacity(0.07), lineWidth: 1))
        // Hand over to the side bar once this bar has left the top of the scroll view
        .background {
            GeometryReader { geo in
                let gone: Bool = geo.frame(in: .named(Self.scrollSpace)).maxY < 0
                Color.clear
                    .onAppear { model.showSide = gone }
                    .onChange(of: gone) { _, now in withAnimation(.easeOut(duration: 0.25)) { model.showSide = now } }
            }
        }
        .onChange(of: sort) {
            guard let l = model.pending else { return }
            model.pending = nil
            DispatchQueue.main.async { model.jump(l, games: games, proxy: proxy, animated: true) }
        }
        .onReceive(NotificationCenter.default.publisher(for: .alphabetStep)) { note in
            model.step(note.object as? Int ?? 1, games: games, sort: $sort, proxy: proxy)
        }
    }
}

/// Slim bar at the right edge while the list scrolls: favorites switch and “to the top”, then # A–Z with the
/// same Dock wave; a bubble beside it shows the letter under the pointer.
struct AlphabetSideBar: View {
    let games: [Game]
    @Binding var sort: SortMode
    let proxy: ScrollViewProxy
    let model: AlphabetModel
    @State private var pointer: CGFloat?
    @State private var hovered: String?

    private static let keyH: CGFloat = 19

    var body: some View {
        let firsts = AlphabetBar.firstIDs(games)
        VStack(spacing: 4) {
            quick(model.favoritesOnly ? "heart.fill" : "heart", on: model.favoritesOnly,
                  help: model.favoritesOnly ? "Show all games" : "Only favorites") {
                withAnimation(.easeInOut(duration: 0.2)) { model.favoritesOnly.toggle() }
            }
            quick("arrow.up", on: false, help: "Back to the top") {
                withAnimation(.easeInOut(duration: 0.35)) { proxy.scrollTo(AlphabetModel.topID, anchor: .top) }
            }
            Rectangle().fill(Theme.text.opacity(0.1)).frame(width: 18, height: 1).padding(.vertical, 4)
            VStack(spacing: 1) {
                ForEach(Array(AlphabetBar.letters.enumerated()), id: \.element) { index, l in
                    let center: CGFloat = (CGFloat(index) + 0.5) * (Self.keyH + 1)
                    let scale: CGFloat = pointer.map { dockScale(distance: abs($0 - center), reach: 64) } ?? 1
                    AlphabetKey(letter: l, enabled: firsts[l] != nil, active: model.active == l && sort == .title,
                                scale: scale, anchor: .trailing, compact: true) {
                        model.tap(l, games: games, sort: $sort, proxy: proxy)
                    }
                    .frame(width: 24, height: Self.keyH)
                    .zIndex(Double(scale))
                }
            }
            .onContinuousHover(coordinateSpace: .local) { phase in
                switch phase {
                case .active(let point):
                    pointer = point.y
                    let index: Int = min(max(Int(point.y / (Self.keyH + 1)), 0), AlphabetBar.letters.count - 1)
                    let l: String = AlphabetBar.letters[index]
                    hovered = firsts[l] != nil ? l : nil
                    model.hover(hovered, games: games, sort: sort, proxy: proxy)
                case .ended:
                    pointer = nil
                    hovered = nil
                    model.hover(nil, games: games, sort: sort, proxy: proxy)
                }
            }
            .overlay(alignment: .topLeading) {
                if let hovered, let index = AlphabetBar.letters.firstIndex(of: hovered) {
                    Text(hovered)
                        .font(Theme.font(28, .heavy))
                        .foregroundStyle(.white)
                        .frame(width: 54, height: 54)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.accent))
                        .shadow(color: Theme.accent.opacity(0.5), radius: 15, y: 10)
                        .offset(x: -70, y: (CGFloat(index) + 0.5) * (Self.keyH + 1) - 27)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.12), value: pointer)
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 4)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.text.opacity(0.08), lineWidth: 1))
        .shadow(color: .black.opacity(0.35), radius: 15, y: 10)
    }

    private func quick(_ symbol: String, on: Bool, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(on ? Color.white : Theme.secondaryText)
                .frame(width: 26, height: 26)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(on ? Theme.accent.opacity(0.45) : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

extension View {
    /// Side alphabet bar on the right of a long game page, shown once the top bar has scrolled away.
    func alphabetSideBar(games: [Game], sort: Binding<SortMode>, proxy: ScrollViewProxy, model: AlphabetModel, enabled: Bool) -> some View {
        overlay(alignment: .trailing) {
            if enabled && model.showSide {
                AlphabetSideBar(games: games, sort: sort, proxy: proxy, model: model)
                    .padding(.trailing, 10)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
    }
}

private struct AlphabetKey: View {
    let letter: String
    let enabled: Bool
    let active: Bool
    var scale: CGFloat = 1
    var anchor: UnitPoint = .center
    var compact = false
    let action: () -> Void

    var body: some View {
        let lifted: Bool = scale > 1.05 && enabled
        let fill: Color = active ? Theme.accent : .clear
        let ink: Color = active ? Color.white : Theme.text.opacity(enabled ? (lifted ? 1 : 0.72) : 0.2)
        Button(action: action) {
            Text(letter)
                .font(Theme.font(compact ? 11.5 : 12.5, .semibold))
                .monospacedDigit()
                .foregroundStyle(ink)
                .frame(minWidth: compact ? 19 : 17, maxWidth: 24, minHeight: compact ? 19 : 26, maxHeight: compact ? 19 : 26)
                .background(Circle().fill(fill))
                .scaleEffect(enabled ? scale : 1, anchor: anchor)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(enabled ? "Jump to \(letter)" : "No games starting with \(letter) – jumps to the next letter")
        .controllerFocusable(radius: 13)
    }
}
