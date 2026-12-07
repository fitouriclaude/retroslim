import AppKit
import SwiftUI

// MARK: - Free games portal
//
// A small world of its own inside the app: a lobby (spotlight, three worlds, two short rows), rooms per world
// (one calm grid with console chips, sort and search) and “My free games” – a clear list of what's on the Mac.
// Every game opens the normal game page, with “Get” instead of “Play” until it's downloaded.

enum FreeTab: String { case discover, mine }

/// The portal's own colours – a little warmer than the rest of the app, still in its design style.
enum FreeStyle {
    static let glowA = Color(red: 0.24, green: 0.86, blue: 0.62)
    static let glowB = Color(red: 0.45, green: 0.62, blue: 1.0)
    static let glowC = Color(red: 0.98, green: 0.66, blue: 0.28)
    static let cardWidth: CGFloat = 184
    /// Status dots: ready to play / needs a one-time setup
    static let ready = Color(red: 0.37, green: 0.84, blue: 0.63)
    static let setup = Color(red: 1.0, green: 0.71, blue: 0.3)
}

struct HomebrewPage: View {
    @Environment(HomebrewService.self) private var homebrew
    @Environment(ConfigStore.self) private var store
    @Environment(LibraryStore.self) private var library
    @Environment(EmulatorInstaller.self) private var installer
    @Environment(\.gameActions) private var actions
    @AppStorage("freeTab") private var tabRaw = FreeTab.discover.rawValue
    @AppStorage("freeRoom") private var roomRaw = ""
    @State private var catalog: [FreeItem] = []
    @State private var installedIDs: Set<String> = []

    private var tab: FreeTab { FreeTab(rawValue: tabRaw) ?? .discover }
    private var room: FreeCategory? { FreeCategory(rawValue: roomRaw) }
    private var ops: FreeOps { FreeOps(store: store, library: library, homebrew: homebrew, installer: installer) }

    /// Changes whenever a source loads, installs or removes something.
    private var catalogKey: String {
        let hb: String = "\(homebrew.games.count).\(homebrew.revision)"
        let sms: String = "\(SMSPowerHomebrew.shared.games.count).\(SMSPowerHomebrew.shared.revision).\(SMSPowerHomebrew.shared.details.count)"
        let rb: String = "\(Retrobrews.shared.games.count).\(Retrobrews.shared.revision)"
        let ia: String = "\(ArchiveGames.shared.games.count).\(ArchiveGames.shared.revision)"
        let adv: String = "\(FreeAdventures.shared.revision)"
        return [hb, sms, rb, ia, adv, String(library.allGames.count)].joined(separator: "|")
    }

    private var offered: [FreeItem] { catalog.filter { !installedIDs.contains($0.id) } }
    private var mine: [FreeItem] { catalog.filter { installedIDs.contains($0.id) } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 34) {
                FreeHeader(total: catalog.count, consoles: Set(catalog.map(\.systemId)).count,
                           mineCount: mine.count, tab: $tabRaw, room: $roomRaw)
                switch tab {
                case .mine:
                    FreeMine(items: mine)
                case .discover:
                    if roomRaw.hasPrefix("sys:"), let system = store.system(String(roomRaw.dropFirst(4))) {
                        FreeRoom(category: nil, system: system, items: offered.filter { $0.systemId == system.id },
                                 installedCount: mine.filter { $0.systemId == system.id }.count, roomRaw: $roomRaw, tabRaw: $tabRaw)
                    } else if let room {
                        FreeRoom(category: room, items: offered.filter { $0.category == room },
                                 installedCount: mine.filter { $0.category == room }.count, roomRaw: $roomRaw, tabRaw: $tabRaw)
                    } else {
                        FreeLobby(items: offered, all: catalog, roomRaw: $roomRaw)
                    }
                }
            }
            .padding(.horizontal, Theme.pageMargin)
            .padding(.vertical, 34)
            .pageColumn()
            .frame(maxWidth: .infinity)
        }
        .themePage(shared: true)
        .onAppear {
            homebrew.loadIfNeeded(config: store.config.homebrew)
            ArchiveGames.shared.loadIfNeeded()
            SMSPowerHomebrew.shared.loadIfNeeded()
            Retrobrews.shared.loadIfNeeded()
            FreeAdventures.shared.loadSizesIfNeeded()
        }
        .onChange(of: catalogKey, initial: true) { rebuild() }
    }

    private func rebuild() {
        let items: [FreeItem] = FreeCatalog.all(store: store, homebrew: homebrew)
        let ops = self.ops
        catalog = items
        installedIDs = Set(items.filter { ops.isInstalled($0) }.map(\.id))
    }
}

// MARK: - Header

/// Quiet page heading like every other page: eyebrow with the numbers, title, one line; tabs and refresh on the right.
private struct FreeHeader: View {
    @Environment(HomebrewService.self) private var homebrew
    @Environment(ConfigStore.self) private var store
    let total: Int
    let consoles: Int
    let mineCount: Int
    @Binding var tab: String
    @Binding var room: String

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .bottom, spacing: 24) {
                titleBlock
                Spacer(minLength: 16)
                tools
            }
            VStack(alignment: .leading, spacing: 18) {
                titleBlock
                tools
            }
        }
    }

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(eyebrow).font(Theme.eyebrow).tracking(1.6).foregroundStyle(Theme.accent).lineLimit(1)
            Text(Theme.title("Free games.")).font(Theme.hero(54)).tracking(-1).lineLimit(1)
            Text("New games for old consoles. Free, legal and ready in one click.")
                .font(Theme.font(17, .medium))
                .foregroundStyle(Theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var eyebrow: String {
        guard total > 0 else { return "FREE GAMES · LOADING …" }
        return "FREE GAMES · \(total) GAMES · \(consoles) SYSTEMS"
    }

    private var tools: some View {
        HStack(spacing: 8) {
            FreeTabButton(title: "Discover", icon: "sparkles", count: nil, selected: tab == FreeTab.discover.rawValue) {
                withAnimation(.easeInOut(duration: 0.2)) {
                    if tab == FreeTab.discover.rawValue { room = "" }
                    tab = FreeTab.discover.rawValue
                }
            }
            FreeTabButton(title: "My free games", icon: "checkmark.circle.fill", count: mineCount, selected: tab == FreeTab.mine.rawValue) {
                withAnimation(.easeInOut(duration: 0.2)) { tab = FreeTab.mine.rawValue }
            }
            refreshButton
        }
        .fixedSize()
    }

    private var refreshButton: some View {
        Button {
            homebrew.refresh(config: store.config.homebrew)
            ArchiveGames.shared.refresh()
            SMSPowerHomebrew.shared.refresh()
            Retrobrews.shared.refresh()
        } label: {
            ZStack {
                if homebrew.isLoading {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: "arrow.clockwise").font(.system(size: 13, weight: .bold))
                }
            }
            .frame(width: 38, height: 38)
            .background(Theme.text.opacity(0.06), in: Circle())
            .contentShape(Circle())
        }
        .buttonStyle(.plain).controllerFocusable(radius: 19)
        .disabled(homebrew.isLoading)
        .help(homebrew.isLoading ? "Checking … \(Int(homebrew.progress * 100)) %" : (homebrew.lastResult ?? "Check all sources for new games"))
    }
}

private struct FreeTabButton: View {
    let title: String
    let icon: String
    let count: Int?
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon).font(.system(size: 12, weight: .semibold))
                Text(title).font(Theme.font(14, .semibold))
                if let count, count > 0 {
                    Text("\(count)").font(.system(size: 12, weight: .bold).monospacedDigit())
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background((selected ? Theme.onAccent : Theme.text).opacity(0.18), in: Capsule())
                }
            }
            .padding(.horizontal, 15).padding(.vertical, 9)
            .foregroundStyle(selected ? Theme.onAccent : Theme.text)
            .background(selected ? Theme.accent : Theme.text.opacity(hovering ? 0.09 : 0.06), in: Capsule())
        }
        .buttonStyle(.plain).controllerFocusable(radius: 999)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
    }
}

/// Is the system's emulator (and core) on this Mac? Same test as the setup banner of a system page.
@MainActor
enum FreeReadiness {
    static func ready(_ system: SystemConfig?, store: ConfigStore) -> Bool {
        guard let system, let emulator = store.config.emulators[system.emulator],
              LaunchPlanner.executable(inApp: emulator.path) != nil else { return false }
        guard let core = system.core else { return true }
        let dir: String = (emulator.coresDir ?? "").expandingTilde
        return FileManager.default.fileExists(atPath: "\(dir)/\(core)_libretro.dylib")
    }

    /// “RetroArch · Genesis Plus GX”, or just the emulator's name
    static func engine(_ system: SystemConfig?, store: ConfigStore) -> String {
        guard let system else { return "–" }
        let emu: String = store.config.emulators[system.emulator]?.name ?? system.emulator
        if let core = system.core { return Self.coreName(core) }
        return emu
    }

    /// genesis_plus_gx → Genesis Plus GX
    static func coreName(_ core: String) -> String {
        let special: [String: String] = ["genesis_plus_gx": "Genesis Plus GX", "mgba": "mGBA", "snes9x": "Snes9x", "fceumm": "FCEUmm",
                                          "mesen": "Mesen", "gambatte": "Gambatte", "mednafen_pce_fast": "Beetle PCE Fast",
                                          "mednafen_pce": "Beetle PCE", "mupen64plus_next": "Mupen64Plus-Next", "picodrive": "PicoDrive",
                                          "flycast": "Flycast", "nestopia": "Nestopia", "bsnes": "bsnes", "sameboy": "SameBoy"]
        if let hit = special[core] { return hit }
        return core.split(separator: "_").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
    }
}

// MARK: - Lobby

/// Stage, systems, one row of fresh releases, sources – nothing more.
private struct FreeLobby: View {
    @Environment(HomebrewService.self) private var homebrew
    @Environment(ConfigStore.self) private var store
    let items: [FreeItem]
    let all: [FreeItem]
    @Binding var roomRaw: String
    @AppStorage(SectionPage.homebrew.key) private var sectionOrder = ""
    @AppStorage("freeKind") private var kindRaw = ""

    var body: some View {
        let spot: [FreeItem] = spotlight
        let spotIDs: Set<String> = Set(spot.map(\.id))
        let fresh: [FreeItem] = Array(items.filter { !$0.sortDate.isEmpty && !spotIDs.contains($0.id) }
            .sorted { $0.sortDate > $1.sortDate }.prefix(10))
        VStack(alignment: .leading, spacing: 48) {
            ForEach(PageSectionOrder.visible(.homebrew, sectionOrder), id: \.self) { id in
                switch id {
                case "spotlight": if !spot.isEmpty { FreeSpotlight(items: spot) }
                case "systems": systems
                case "fresh": row("Fresh releases", "The newest games from the scene. One row, that’s all.", fresh)
                default: EmptyView()
                }
            }
            if all.isEmpty { FreeLoadingNote() }
            FreeElsewhereSection()
            sources
        }
    }

    // MARK: Systems

    private var kind: FreeCategory? { FreeCategory(rawValue: kindRaw) }

    private var systems: some View {
        let pool: [FreeItem] = kind.map { k in all.filter { $0.category == k } } ?? all
        let order: [String] = store.config.systems.map(\.id)
        let ids: [String] = Set(pool.map(\.systemId)).sorted { (order.firstIndex(of: $0) ?? 99) < (order.firstIndex(of: $1) ?? 99) }
        return VStack(alignment: .leading, spacing: 18) {
            SectionHeader(title: Theme.title("Systems"), subtitle: "Pick a console – you see right away whether it’s ready to play.") {
                Picker("Kind", selection: $kindRaw) {
                    Text("All").tag("")
                    ForEach(FreeCategory.allCases) { Text($0.shortTitle).tag($0.rawValue) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), spacing: 14)], alignment: .leading, spacing: 14) {
                ForEach(ids, id: \.self) { id in
                    let mineAll: [FreeItem] = pool.filter { $0.systemId == id }
                    let offered: [FreeItem] = items.filter { $0.systemId == id && (kind == nil || $0.category == kind) }
                    FreeSystemTile(system: store.system(id), systemId: id, offered: offered, all: mineAll) {
                        withAnimation(.easeInOut(duration: 0.25)) { roomRaw = "sys:" + id }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func row(_ title: String, _ subtitle: String, _ list: [FreeItem]) -> some View {
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                SectionHeader(title: Theme.title(title), subtitle: subtitle)
                PagedRow(items: list, spacing: 14, itemWidth: FreeStyle.cardWidth, stretches: true) { item in
                    FreeCard(item: item, fill: true, blurb: true)
                }
                .padding(.horizontal, -14)
            }
        }
    }

    private var sources: some View {
        HStack(spacing: 22) {
            Text("Sources").foregroundStyle(Theme.secondaryText)
            ForEach(["SMS Power", "Retrobrews", "itch.io", "Internet Archive", "ScummVM"], id: \.self) { name in
                Text(name).font(Theme.font(13, .semibold)).foregroundStyle(Theme.text.opacity(0.85))
            }
            Spacer(minLength: 12)
            Label("Straight from their makers, 100 % legal", systemImage: "checkmark.seal.fill")
                .font(Theme.font(13, .semibold))
                .foregroundStyle(FreeStyle.ready)
                .legalInfo()
        }
        .font(Theme.font(13))
        .lineLimit(1)
        .padding(.horizontal, 22).padding(.vertical, 16)
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.text.opacity(0.08), lineWidth: 1))
    }

    /// Hand-picked homebrew and the adventure classics, alternating.
    private var editorsPicks: [FreeItem] {
        let highlightIDs: [String] = homebrew.highlights(config: store.config.homebrew).map { "hb-" + $0.slug }
        let byID: [String: FreeItem] = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let hb: [FreeItem] = highlightIDs.compactMap { byID[$0] }
        let adv: [FreeItem] = items.filter { $0.adventure?.kind == .classic }
        let rb: [FreeItem] = items.filter { if case .retrobrews = $0.kind { return true }; return false }
        return Self.interleave([hb, adv, Array(rb.prefix(4))])
    }

    /// Up to six big moments: hand-picked homebrew and classic adventures with a description.
    private var spotlight: [FreeItem] {
        Array(editorsPicks.filter { !($0.summary ?? "").isEmpty }.prefix(6))
    }

    static func interleave(_ lists: [[FreeItem]]) -> [FreeItem] {
        var out: [FreeItem] = []
        let longest: Int = lists.map(\.count).max() ?? 0
        for i in 0..<longest {
            for list in lists where i < list.count { out.append(list[i]) }
        }
        return out
    }
}

/// One console, calm like the system cards on Home: only the logo, centred with even proportions; below it how many
/// free games and whether it's ready to play (the engine in the tooltip).
private struct FreeSystemTile: View {
    @Environment(ConfigStore.self) private var store
    @Environment(\.colorScheme) private var colorScheme
    let system: SystemConfig?
    let systemId: String
    let offered: [FreeItem]
    let all: [FreeItem]
    let open: () -> Void
    @State private var hovering = false

    var body: some View {
        let ready: Bool = FreeReadiness.ready(system, store: store)
        let count: Int = offered.isEmpty ? all.count : offered.count
        let dark: Bool = colorScheme == .dark
        let dot: Color = ready ? FreeStyle.ready : FreeStyle.setup
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        Button(action: open) {
            Color.clear
                .aspectRatio(2.4, contentMode: .fit)
                .overlay {
                    GeometryReader { geo in
                        Group {
                            if let system {
                                SystemLogo(system: system, padding: 0)
                            } else {
                                Text(systemId.uppercased()).font(Theme.font(18, .heavy)).foregroundStyle(Theme.text)
                            }
                        }
                        .frame(width: geo.size.width * 0.6, height: geo.size.height * 0.3)
                        .position(x: geo.size.width / 2, y: geo.size.height * 0.45)
                    }
                }
                .overlay(alignment: .bottom) {
                    HStack(spacing: 6) {
                        Text(offered.isEmpty ? "\(count) in your library" : (count == 1 ? "1 game" : "\(count) games"))
                            .monospacedDigit()
                            .foregroundStyle(Theme.secondaryText)
                        Spacer(minLength: 8)
                        Circle().fill(dot).frame(width: 6, height: 6)
                        Text(ready ? "Ready" : "Needs setup").foregroundStyle(Theme.secondaryText)
                    }
                    .font(Theme.font(12, .semibold))
                    .lineLimit(1)
                    .padding(.horizontal, 14).padding(.bottom, 10)
                }
                .background {
                    shape.fill(Theme.card)
                        .overlay(shape.fill(LinearGradient(colors: [Color.white.opacity(dark ? 0.035 : 0.25), .clear],
                                                           startPoint: .topLeading, endPoint: .bottomTrailing)))
                }
                .overlay(shape.strokeBorder(hovering ? Theme.accent.opacity(0.6) : (dark ? Color.white.opacity(0.07) : Color.black.opacity(0.07)), lineWidth: 1))
                .clipShape(shape)
                .shadow(color: Theme.accent.opacity(hovering ? 0.35 : 0), radius: 15, y: 12)
                .offset(y: hovering ? -2 : 0)
                .contentShape(shape)
                .animation(.easeOut(duration: 0.18), value: hovering)
        }
        .buttonStyle(.plain).controllerFocusable(radius: 14)
        .onHover { hovering = $0 }
        .help(system.map { "Free games for \($0.name) · \(FreeReadiness.engine(system, store: store))" } ?? "")
    }
}

// MARK: - Stage

/// The big stage: one game at a time with its cover, below the buttons the same pager as on Home, at the bottom
/// a technical strip – what runs it, licence, source and whether it's ready to play.
private struct FreeSpotlight: View {
    @Environment(ConfigStore.self) private var store
    @Environment(LibraryStore.self) private var library
    @Environment(HomebrewService.self) private var homebrew
    @Environment(EmulatorInstaller.self) private var installer
    @Environment(\.gameActions) private var actions
    let items: [FreeItem]
    @State private var index = 0
    @State private var hovering = false
    @State private var bandWidth: CGFloat = 900

    private static let height: CGFloat = 470
    private static let stripHeight: CGFloat = 64

    /// Cover side: what's left next to the text column, 150…280 pt.
    private var coverSide: CGFloat { min(280, max(150, bandWidth - 96 - 460 - 60)) }

    var body: some View {
        let item: FreeItem = items[min(index, items.count - 1)]
        let ops = FreeOps(store: store, library: library, homebrew: homebrew, installer: installer)
        let system: SystemConfig? = store.system(item.systemId)
        ZStack(alignment: .topLeading) {
            // Filled image as an overlay of a flexible view – it may never set the band's width
            Color.clear.overlay {
                PixelImage(url: item.screenshots.first, contentMode: .fill)
                    .blur(radius: 40).opacity(0.55).scaleEffect(1.3)
            }
            .clipped()
            .allowsHitTesting(false)
            LinearGradient(colors: [.black.opacity(0.94), .black.opacity(0.7), .black.opacity(0.15)], startPoint: .leading, endPoint: .trailing)
            LinearGradient(colors: [.black.opacity(0.85), .clear], startPoint: .bottom, endPoint: .center)
            HStack(alignment: .top, spacing: 0) {
                VStack(alignment: .leading, spacing: 12) {
                    Text(["SPOTLIGHT", system?.name ?? item.badge, item.category.title].joined(separator: " · ").uppercased())
                        .font(Theme.eyebrow).tracking(2).foregroundStyle(Theme.accent)
                    Text(item.title)
                        .font(Theme.hero(46)).tracking(-0.8).foregroundStyle(.white)
                        .lineLimit(2).minimumScaleFactor(0.5)
                    Text([item.maker, item.year].compactMap { $0 }.joined(separator: " · "))
                        .font(Theme.font(15, .medium)).foregroundStyle(.white.opacity(0.75))
                    if let text = item.summary {
                        Text(text).font(Theme.font(14.5)).foregroundStyle(.white.opacity(0.72)).lineLimit(2)
                    }
                    HStack(spacing: 12) {
                        FreeGetButton(item: item, large: true)
                        Button("More about it") { ops.open(item, actions: actions) }
                            .buttonStyle(WhitePillStyle())
                            .controllerFocusable(radius: 999)
                    }
                    .padding(.top, 6)
                    .environment(\.colorScheme, .dark)
                    if items.count > 1 {
                        HeroPager(index: $index, paused: hovering, count: items.count, farewellLead: 0)
                            .padding(.top, 14)
                            .environment(\.colorScheme, .dark)
                    }
                }
                .frame(maxWidth: 480, alignment: .leading)
                .id("text-" + item.id)
                .transition(.opacity.combined(with: .offset(y: 8)))
                Spacer(minLength: 40)
                cover(item, ops: ops)
                    .padding(.top, 8)
            }
            .padding(.horizontal, 48)
            .padding(.top, 40)
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            VStack {
                Spacer()
                strip(item, system: system)
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity)
        .frame(height: Self.height)
        .background {
            GeometryReader { geo in
                Color.clear
                    .onAppear { bandWidth = geo.size.width.rounded() }
                    .onChange(of: geo.size.width) { _, new in if abs(new - bandWidth) >= 1 { bandWidth = new.rounded() } }
            }
        }
        .background(Color.black)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .onHover { hovering = $0 }
    }

    /// The cover standing on a soft pool of light, turned a little towards the text.
    private func cover(_ item: FreeItem, ops: FreeOps) -> some View {
        FreeCover(item: item)
            .frame(width: coverSide, height: coverSide)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .shadow(color: .black.opacity(0.6), radius: 26, x: 18, y: 22)
            .rotation3DEffect(.degrees(hovering ? -6 : -14), axis: (x: 0, y: 1, z: 0), perspective: 0.6)
            .background(alignment: .bottom) {
                Ellipse()
                    .fill(RadialGradient(colors: [Theme.accent.opacity(0.45), .clear], center: .center, startRadius: 0, endRadius: coverSide * 0.6))
                    .frame(width: coverSide * 1.4, height: 46)
                    .blur(radius: 6)
                    .offset(y: 30)
            }
            .animation(.spring(response: 0.5, dampingFraction: 0.8), value: hovering)
            .id("cover-" + item.id)
            .transition(.opacity)
            .onTapGesture { ops.open(item, actions: actions) }
            .padding(.trailing, 40)
    }

    private func strip(_ item: FreeItem, system: SystemConfig?) -> some View {
        let ready: Bool = FreeReadiness.ready(system, store: store)
        let cells: [(String, String)] = [
            ("Runs with", FreeReadiness.engine(system, store: store)),
            ("System", system?.name ?? item.badge),
            ("Licence", item.licence.isEmpty ? "Free" : item.licence),
            ("Source", item.source)
        ]
        return HStack(spacing: 0) {
            ForEach(cells.indices, id: \.self) { i in
                cell(cells[i].0) { Text(cells[i].1) }
                Rectangle().fill(Color.white.opacity(0.07)).frame(width: 1)
            }
            cell("Status") {
                HStack(spacing: 7) {
                    Circle().fill(ready ? FreeStyle.ready : FreeStyle.setup).frame(width: 7, height: 7)
                        .shadow(color: (ready ? FreeStyle.ready : FreeStyle.setup).opacity(0.8), radius: 4)
                    Text(ready ? "Ready to play" : "Set up on first start")
                }
            }
        }
        .frame(height: Self.stripHeight)
        .background(.ultraThinMaterial.opacity(0.6))
        .background(Color.black.opacity(0.35))
        .overlay(alignment: .top) { Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1) }
        .environment(\.colorScheme, .dark)
        .id("strip-" + item.id)
    }

    private func cell<Content: View>(_ label: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label.uppercased()).font(.system(size: 10, weight: .semibold)).tracking(1.4).foregroundStyle(.white.opacity(0.5))
            content().font(Theme.font(13.5, .semibold)).foregroundStyle(.white).lineLimit(1)
        }
        .padding(.horizontal, 22)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Soft glow in the app's accent behind the Home card – the portal now wears the app's colours.
private struct FreeBackdrop: View {
    var body: some View {
        ZStack {
            Theme.text.opacity(0.045)
            RadialGradient(colors: [Theme.accent.opacity(0.22), .clear], center: .topLeading, startRadius: 10, endRadius: 520)
            RadialGradient(colors: [Theme.accent.opacity(0.10), .clear], center: .bottomTrailing, startRadius: 10, endRadius: 420)
        }
        .allowsHitTesting(false)
    }
}

private struct FreeLoadingNote: View {
    var body: some View {
        HStack(spacing: 10) {
            ProgressView().controlSize(.small)
            Text("Loading the catalogues … only this once, promise.").foregroundStyle(Theme.secondaryText)
        }
        .frame(maxWidth: .infinity)
        .padding(40)
    }
}

// MARK: - Room (one world)

private struct FreeRoom: View {
    @Environment(ConfigStore.self) private var store
    /// A world (Homebrew, Adventures, Archive) – or nil for one console's room
    let category: FreeCategory?
    var system: SystemConfig? = nil
    let items: [FreeItem]
    let installedCount: Int
    @Binding var roomRaw: String
    @Binding var tabRaw: String
    @AppStorage("freeGroup") private var group = ""
    @AppStorage("freeSort") private var sortRaw = "newest"
    @State private var query = ""

    private var groups: [(id: String, label: String, count: Int)] {
        guard let category else { return [] }
        return FreeCatalog.groups(items, category: category, store: store)
    }

    private var shown: [FreeItem] {
        let validGroup: Bool = groups.contains { $0.id == group }
        var list: [FreeItem] = validGroup ? items.filter { $0.group == group } : items
        let q: String = query.trimmingCharacters(in: .whitespaces)
        if !q.isEmpty {
            list = list.filter { $0.title.localizedCaseInsensitiveContains(q) || ($0.maker ?? "").localizedCaseInsensitiveContains(q) }
        }
        if sortRaw == "az" {
            return list.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        }
        return list.sorted { ($0.sortDate, $1.title) > ($1.sortDate, $0.title) }
    }

    var body: some View {
        let list: [FreeItem] = shown
        VStack(alignment: .leading, spacing: 22) {
            heading
            if list.isEmpty {
                Text(items.isEmpty ? "Loading …" : "Nothing found.")
                    .foregroundStyle(Theme.secondaryText)
                    .frame(maxWidth: .infinity).padding(50)
            } else {
                // Flexible columns: the grid fills the column edge to edge, like the header above it
                LazyVGrid(columns: [GridItem(.adaptive(minimum: FreeStyle.cardWidth), spacing: 18)],
                          alignment: .leading, spacing: 20) {
                    ForEach(list) { item in FreeCard(item: item, fill: true) }
                }
            }
            if installedCount > 0 {
                Button {
                    withAnimation { tabRaw = FreeTab.mine.rawValue }
                } label: {
                    Label("\(installedCount) of these \(installedCount == 1 ? "is" : "are") already in your library – see My free games",
                          systemImage: "checkmark.circle")
                        .font(Theme.font(13, .medium))
                        .foregroundStyle(Theme.secondaryText)
                }
                .buttonStyle(.plain).controllerFocusable()
            }
            #if PRIVATE_FEATURES
            if category == .archive { ArchiveSearchSection().padding(.top, 20) }
            #endif
        }
    }

    /// Title and tools side by side; in a narrow window the tools move to their own line below.
    private var heading: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 14) {
                titleBlock
                Spacer(minLength: 16)
                sortAndSearch
            }
            VStack(alignment: .leading, spacing: 14) {
                titleBlock
                sortAndSearch
            }
        }
    }

    private var titleBlock: some View {
        HStack(alignment: .center, spacing: 14) {
            Button {
                withAnimation(.easeInOut(duration: 0.25)) { roomRaw = "" }
            } label: {
                Image(systemName: "chevron.left").font(.system(size: 14, weight: .bold))
                    .frame(width: 34, height: 34)
                    .background(Theme.text.opacity(0.07), in: Circle())
            }
            .buttonStyle(.plain).controllerFocusable(radius: 17)
            .help("Back to all free games")
            if let category {
                Image(systemName: category.icon).font(.system(size: 22, weight: .semibold)).foregroundStyle(category.tint)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(Theme.title(category?.title ?? system?.name ?? "")).font(Theme.font(28, .bold)).lineLimit(1)
                Text(tagline).font(Theme.font(14)).foregroundStyle(Theme.secondaryText).lineLimit(1)
            }
            .fixedSize()
        }
    }

    private var tagline: String {
        if let category { return category.tagline }
        let ready: Bool = FreeReadiness.ready(system, store: store)
        return "\(items.count) free \(items.count == 1 ? "game" : "games") · \(FreeReadiness.engine(system, store: store)) · " + (ready ? "ready to play" : "set up on first start")
    }

    private var sortAndSearch: some View {
        HStack(spacing: 8) {
            if groups.count > 1 { groupMenu }
            Picker("", selection: $sortRaw) {
                Text("Newest").tag("newest")
                Text("A–Z").tag("az")
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(Theme.secondaryText)
                TextField("Search", text: $query).textFieldStyle(.plain).frame(width: 150)
            }
            .padding(.horizontal, 12).padding(.vertical, 7)
            .background(Theme.text.opacity(0.06), in: Capsule())
        }
    }

    /// One compact menu instead of a long chip row (nothing runs out of the window).
    private var groupMenu: some View {
        let current: (id: String, label: String, count: Int)? = groups.first { $0.id == group }
        let allLabel: String = category == .adventures ? "All kinds" : "All systems"
        return Menu {
            Button("\(allLabel) (\(items.count))") { group = "" }
            Divider()
            ForEach(groups, id: \.id) { g in
                Button("\(g.label) (\(g.count))") { group = g.id }
            }
        } label: {
            Label(current.map { "\($0.label) · \($0.count)" } ?? allLabel, systemImage: current.map { groupIcon($0.id) } ?? "line.3.horizontal.decrease.circle")
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(Theme.text.opacity(0.06), in: Capsule())
        .help("Filter by system")
    }

    private func groupIcon(_ id: String) -> String {
        if let kind = FreeAdventure.Kind(rawValue: id) { return kind.icon }
        return "gamecontroller.fill"
    }
}

// MARK: - Card

/// Compact card: cover, title, system and maker; “Get” on hover. A click opens the game page.
struct FreeCard: View {
    @Environment(ConfigStore.self) private var store
    @Environment(LibraryStore.self) private var library
    @Environment(HomebrewService.self) private var homebrew
    @Environment(EmulatorInstaller.self) private var installer
    @Environment(\.gameActions) private var actions
    let item: FreeItem
    /// In a grid: take the column's width instead of the fixed row width
    var fill = false
    /// Fresh releases: one or two lines on what the game is
    var blurb = false
    @State private var hovering = false

    var body: some View {
        let ops = FreeOps(store: store, library: library, homebrew: homebrew, installer: installer)
        let busy: Bool = { if case .working = ops.state(item) { return true }; return false }()
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            FreeCover(item: item)
                .aspectRatio(1, contentMode: .fit)
                .frame(maxWidth: fill ? .infinity : FreeStyle.cardWidth - 28)
                .scaleEffect(hovering ? 1.03 : 1, anchor: .bottom)
                .padding(14)
                .overlay(alignment: .topLeading) {
                    if let tag = item.tag {
                        Text(tag).font(.system(size: 9.5, weight: .heavy)).tracking(0.5)
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6).padding(.vertical, 2.5)
                            .background(item.category.tint.opacity(0.9), in: Capsule())
                            .padding(10)
                    }
                }
            Rectangle().fill(Theme.text.opacity(0.06)).frame(height: 1)
            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title).font(Theme.font(13.5, .semibold)).foregroundStyle(Theme.text).lineLimit(1)
                    HStack(spacing: 5) {
                        Text(item.badge).font(.system(size: 9, weight: .bold)).tracking(0.5)
                            .foregroundStyle(Theme.text.opacity(0.75))
                            .padding(.horizontal, 4).padding(.vertical, 1)
                            .overlay(RoundedRectangle(cornerRadius: 3, style: .continuous).strokeBorder(Theme.text.opacity(0.25), lineWidth: 1))
                        Text(item.maker ?? item.badge).font(Theme.font(11.5, .medium)).foregroundStyle(Theme.secondaryText).lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if hovering || busy { FreeGetButton(item: item, compact: true).transition(.opacity) }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(height: 54)
            if blurb {
                Text(item.shortBlurb)
                    .font(Theme.font(12))
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(2)
                    .lineSpacing(1.5)
                    .frame(maxWidth: .infinity, minHeight: 34, alignment: .topLeading)
                    .padding(.horizontal, 12)
                    .padding(.top, -4)
                    .padding(.bottom, 12)
            }
        }
        .frame(width: fill ? nil : FreeStyle.cardWidth)
        .frame(maxWidth: fill ? .infinity : nil)
        .background(shape.fill(Theme.text.opacity(hovering ? 0.07 : 0.035)))
        .overlay(shape.strokeBorder(Theme.text.opacity(hovering ? 0.14 : 0.06), lineWidth: 1))
        .clipShape(shape)
        .animation(.easeOut(duration: 0.18), value: hovering)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .controllerFocusable(id: item.id, primary: { ops.open(item, actions: actions) })
        .onTapGesture { ops.open(item, actions: actions) }
        .help(item.title)
    }
}

// MARK: - My free games

private struct FreeMine: View {
    @Environment(ConfigStore.self) private var store
    let items: [FreeItem]

    var body: some View {
        let order: [String] = store.config.systems.map(\.id)
        let bySystem: [String: [FreeItem]] = Dictionary(grouping: items, by: \.systemId)
        let systems: [String] = bySystem.keys.sorted { (order.firstIndex(of: $0) ?? 99) < (order.firstIndex(of: $1) ?? 99) }
        if items.isEmpty {
            VStack(spacing: 12) {
                Image(systemName: "gift").font(.system(size: 38, weight: .light)).foregroundStyle(Theme.secondaryText)
                Text("No free games here yet").font(Theme.font(20, .bold))
                Text("Have a look under Discover – one click on Get and it’s yours. Free never felt so legal.")
                    .foregroundStyle(Theme.secondaryText)
            }
            .frame(maxWidth: .infinity)
            .padding(60)
        } else {
            VStack(alignment: .leading, spacing: 30) {
                ForEach(systems, id: \.self) { id in
                    let list: [FreeItem] = (bySystem[id] ?? []).sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text(store.system(id)?.name ?? id).font(Theme.font(18, .bold))
                            Text("\(list.count)").font(Theme.font(13, .semibold)).foregroundStyle(Theme.secondaryText)
                        }
                        VStack(spacing: 0) {
                            ForEach(list.indices, id: \.self) { i in
                                if i > 0 { Divider().padding(.leading, 96) }
                                FreeMineRow(item: list[i])
                            }
                        }
                        .card(radius: 16)
                    }
                }
            }
        }
    }
}

private struct FreeMineRow: View {
    @Environment(ConfigStore.self) private var store
    @Environment(LibraryStore.self) private var library
    @Environment(HomebrewService.self) private var homebrew
    @Environment(EmulatorInstaller.self) private var installer
    @Environment(\.gameActions) private var actions
    let item: FreeItem
    @State private var hovering = false
    @State private var confirm = false

    var body: some View {
        let ops = FreeOps(store: store, library: library, homebrew: homebrew, installer: installer)
        HStack(spacing: 16) {
            FreeCover(item: item).frame(width: 64, height: 64)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title).font(Theme.font(15, .semibold)).lineLimit(1)
                Text([item.maker, item.year].compactMap { $0 }.joined(separator: " · "))
                    .font(Theme.font(12.5)).foregroundStyle(Theme.secondaryText).lineLimit(1)
            }
            Spacer()
            Button { confirm = true } label: { Image(systemName: "trash") }
                .buttonStyle(PillButtonStyle(prominent: false))
                .opacity(hovering ? 1 : 0.35)
                .help("Move to the Trash")
            Button { ops.play(item, actions: actions) } label: { Label("Play", systemImage: "play.fill") }
                .buttonStyle(PillButtonStyle())
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(Theme.text.opacity(hovering ? 0.04 : 0))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .controllerFocusable(id: "mine-" + item.id, primary: { ops.open(item, actions: actions) })
        .onTapGesture { ops.open(item, actions: actions) }
        .confirmationDialog("Remove “\(item.title)”?", isPresented: $confirm) {
            Button("Move to Trash", role: .destructive) { ops.remove(item) }
        } message: {
            Text("Save states and settings stay. You can get the game again any time.")
        }
    }
}

// MARK: - Home card

/// Compact door to the portal on Home: one line, three covers, no rows of tiles.
struct FreeGamesCard: View {
    @Environment(HomebrewService.self) private var homebrew
    @Environment(ConfigStore.self) private var store
    @Environment(\.gameActions) private var actions
    @AppStorage("freeTab") private var tabRaw = FreeTab.discover.rawValue
    @AppStorage("freeRoom") private var roomRaw = ""
    @State private var hovering = false

    var body: some View {
        let picks: [FreeItem] = homebrew.highlights(config: store.config.homebrew).prefix(3)
            .compactMap { FreeCatalog.make(.homebrew($0), store: store) }
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        Button {
            tabRaw = FreeTab.discover.rawValue
            roomRaw = ""
            actions.openHomebrew()
        } label: {
            HStack(spacing: 24) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("FREE GAMES").font(Theme.eyebrow).tracking(1.6).foregroundStyle(Theme.accent)
                    Text(Theme.title("New games for old consoles")).font(Theme.font(22, .bold))
                    Text("Homebrew, classic adventures and archive finds – free and legal, one click away.")
                        .font(Theme.font(14)).foregroundStyle(Theme.secondaryText)
                    HStack(spacing: 6) {
                        Text("Explore free games").font(Theme.font(14, .semibold))
                        Image(systemName: "arrow.right").font(.system(size: 12, weight: .bold)).offset(x: hovering ? 3 : 0)
                    }
                    .foregroundStyle(Theme.accent)
                    .padding(.top, 6)
                }
                Spacer(minLength: 0)
                HStack(spacing: -26) {
                    ForEach(picks.indices, id: \.self) { i in
                        FreeCover(item: picks[i]).frame(width: 104, height: 104)
                            .rotationEffect(.degrees(Double(i - 1) * 6), anchor: .bottom)
                            .zIndex(i == 1 ? 1 : 0)
                    }
                }
                .allowsHitTesting(false)
            }
            .padding(.horizontal, 28).padding(.vertical, 22)
            .background { FreeBackdrop() }
            .clipShape(shape)
            .overlay(shape.strokeBorder(Theme.text.opacity(hovering ? 0.16 : 0.08), lineWidth: 1))
        }
        .buttonStyle(.plain).controllerFocusable(radius: 22)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.18), value: hovering)
        .onAppear { homebrew.loadIfNeeded(config: store.config.homebrew) }
    }
}
