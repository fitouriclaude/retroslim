import Foundation
import Observation

/// First start, design “A · One Button”: one click, then RetroSlim works through an honest live list
/// (games → BIOS → emulators → covers → favorites from other launchers) and ends on the shelf.
/// Emulator downloads keep running in the background once the rest is done; a game whose emulator is still
/// on its way starts as soon as it's in (`LaunchCoordinator.play`).
@MainActor @Observable
final class FirstRunSetup {
    enum Phase: Equatable { case welcome, running, done }
    enum StepID: Int, CaseIterable, Identifiable {
        case games, bios, emulators, info, imports
        var id: Int { rawValue }
    }

    struct Step: Equatable {
        var title: String
        var state: SetupState = .waiting
        var value = ""
    }

    struct Services {
        let store: ConfigStore
        let library: LibraryStore
        let installer: EmulatorInstaller
        let userData: UserDataStore
    }

    var phase: Phase = .welcome
    var steps: [StepID: Step] = FirstRunSetup.freshSteps
    /// Results for the last screen
    var gameCount = 0
    var systemCount = 0
    var favoritesKept = 0
    var emulatorsReady = 0
    var bios = AutoSetup.BiosSummary()
    /// Emulators still downloading when the list was done
    var stillDownloading: [String] = []
    var failedEmulators: [String] = []
    /// Covers for the shelf at the end
    var shelf: [Game] = []
    /// Nothing found anywhere → the last screen offers a folder or free games
    var noGames = false

    @ObservationIgnored private var emulatorWatch: Task<Void, Never>?

    static var freshSteps: [StepID: Step] {
        [.games: Step(title: "Looking for your games"),
         .bios: Step(title: "Finding BIOS files"),
         .emulators: Step(title: "Installing emulators"),
         .info: Step(title: "Fetching covers and info"),
         .imports: Step(title: "Bringing over your favorites")]
    }

    func step(_ id: StepID) -> Step { steps[id] ?? Step(title: "") }

    private func set(_ id: StepID, _ state: SetupState, value: String? = nil) {
        steps[id]?.state = state
        if let value { steps[id]?.value = value }
    }

    /// 0…1 for the bar above the list: finished steps, plus the share of emulators already in place.
    func progress(installerProgress: Double?) -> Double {
        var total = 0.0
        for id in StepID.allCases {
            switch step(id).state {
            case .waiting: break
            case .working:
                if id == .emulators, emulatorTotal > 0 {
                    let share = (Double(emulatorsReady) + (installerProgress ?? 0)) / Double(emulatorTotal)
                    total += 0.2 * min(share, 0.95)
                } else {
                    total += 0.08
                }
            case .done, .note, .needsYou: total += 0.2
            }
        }
        return min(total, 1)
    }

    @ObservationIgnored private var emulatorTotal = 0

    // MARK: The run

    /// `chosen`: folders picked by hand (“Choose folders myself” / “Show me where”); nil = look around by itself.
    func start(chosen: [String]? = nil, _ s: Services) {
        guard phase != .running else { return }
        emulatorWatch?.cancel()
        steps = Self.freshSteps
        noGames = false
        stillDownloading = []
        failedEmulators = []
        favoritesKept = 0
        phase = .running
        Task { await run(chosen: chosen, s) }
    }

    private func run(chosen: [String]?, _ s: Services) async {
        let store = s.store
        let library = s.library

        // 1 · Games
        var began = Date()
        set(.games, .working("Checking the usual places …"))
        if let chosen, !chosen.isEmpty {
            var folders = store.config.libraryFolders
            for path in chosen where !folders.contains(path) { folders.append(path) }
            store.config.libraryFolders = folders
            store.save()
        } else if store.config.libraryFolders.isEmpty {
            let systems = store.config.systems
            let ignore = store.config.ignoreFolders
            let found = await Task.detached(priority: .userInitiated) {
                AutoSetup.suggestFolders(systems: systems, ignoreFolders: ignore)
            }.value
            if !found.isEmpty {
                store.config.libraryFolders = found
                store.save()
            }
        }
        let folders = store.config.libraryFolders
        if folders.isEmpty {
            await hold(since: began, 1.1)
            set(.games, .needsYou("Nothing yet. Either you hid them well, or you’re starting fresh."))
            await finishEmpty()
            return
        }
        set(.games, .working("Reading \(Self.place(folders)) …"))
        await scanAndWait(s)
        // Systems that are switched off but have games (e.g. 3DS, Wii U) – switched on
        let systems = store.config.systems
        let ignore = store.config.ignoreFolders
        let extra = await Task.detached(priority: .userInitiated) {
            AutoSetup.disabledSystemsWithGames(folders: folders, systems: systems, ignoreFolders: ignore)
        }.value
        if !extra.isEmpty {
            for id in extra {
                if let index = store.config.systems.firstIndex(where: { $0.id == id }) { store.config.systems[index].enabled = true }
            }
            store.save()
            await scanAndWait(s, force: true)
        }
        let withGames = store.config.systems.filter { $0.enabled && !(library.games[$0.id]?.isEmpty ?? true) }
        gameCount = library.totalCount
        systemCount = withGames.count
        await hold(since: began, 1.2)
        if gameCount == 0 {
            set(.games, .needsYou("\(Self.placeTitle(folders)) looks empty to me."))
            await finishEmpty()
            return
        }
        set(.games, .done("\(Self.placeTitle(folders)) · \(systemCount) system\(systemCount == 1 ? "" : "s")"),
            value: "\(gameCount.formatted()) game\(gameCount == 1 ? "" : "s")")

        // 3 · Emulators – start now, keep going while the other steps run
        startEmulators(withGames, s)

        // 2 · BIOS
        began = Date()
        set(.bios, .working("Checking the usual hiding spots …"))
        let config = store.config
        let found = await Task.detached(priority: .utility) { () -> String? in
            if LaunchPlanner.containsBIOS(LaunchPlanner.biosRoot(config: config)) { return nil }
            return AutoSetup.suggestBiosDir(libraryFolders: config.libraryFolders)
        }.value
        if let found {
            store.config.biosDir = found
            store.save()
        }
        let ids = Set(withGames.map(\.id))
        let configNow = store.config
        bios = await Task.detached(priority: .utility) { AutoSetup.biosSummary(config: configNow, systemsWithGames: ids) }.value
        await hold(since: began, 0.9)
        let biosPlace = LaunchPlanner.biosRoot(config: store.config).abbreviatingTilde
        if bios.total == 0 {
            set(.bios, .done("Your systems don’t need any. Lucky you."), value: "")
        } else if !bios.blocking.isEmpty {
            set(.bios, .note("\(Self.list(bios.blocking)) need\(bios.blocking.count == 1 ? "s" : "") the real thing – Settings → BIOS shows which."),
                value: "\(bios.found) / \(bios.total)")
        } else if bios.missing > 0 {
            set(.bios, .done(bios.found > 0 ? "In \(biosPlace) · built-in stand-ins do the rest" : "None found – built-in stand-ins step in"),
                value: "\(bios.found) / \(bios.total)")
        } else {
            set(.bios, .done("In \(biosPlace)"), value: "\(bios.found) / \(bios.total)")
        }

        // 4 · Covers and info: the library pass started with the scan and runs on in the background
        began = Date()
        set(.info, .working("Asking the internet nicely …"))
        await hold(since: began, 0.9)
        set(.info, .done("Keeps going in the background – browse meanwhile"))

        // 5 · Favorites and play time from other launchers
        began = Date()
        await importFromOtherLaunchers(s)
        await hold(since: began, 0.8)

        // Emulators: wait a little longer, then let them finish in the background
        // (short: nobody should sit and watch a download bar – their games start once the emulator is in)
        let deadline = Date().addingTimeInterval(8)
        while case .working = step(.emulators).state, Date() < deadline {
            try? await Task.sleep(for: .milliseconds(250))
        }
        if case .working = step(.emulators).state {
            stillDownloading = pendingEmulatorNames(s)
            set(.emulators, .working(stillDownloading.isEmpty ? "Finishing up in the background" : "\(Self.list(stillDownloading)) still downloading – no need to wait"))
        }
        shelf = Self.pickShelf(library: library, userData: s.userData)
        try? await Task.sleep(for: .milliseconds(350))
        phase = .done
    }

    private func finishEmpty() async {
        noGames = true
        gameCount = 0
        try? await Task.sleep(for: .milliseconds(700))
        phase = .done
    }

    /// Scans the library and waits until it's done. The view's folder change may already have started a scan.
    private func scanAndWait(_ s: Services, force: Bool = false) async {
        try? await Task.sleep(for: .milliseconds(80))
        if force || !s.library.isScanning { s.library.scan(config: s.store.config) }
        while s.library.isScanning { try? await Task.sleep(for: .milliseconds(150)) }
    }

    // MARK: Emulators

    private func neededEmulators(_ systems: [SystemConfig], _ s: Services) -> [String] {
        Array(Set(systems.map(\.emulator))).sorted().filter { s.store.config.emulators[$0] != nil }
    }

    private func isInstalled(_ key: String, _ s: Services) -> Bool {
        s.store.config.emulators[key].map { LaunchPlanner.executable(inApp: $0.path) != nil } ?? false
    }

    private func pendingEmulatorNames(_ s: Services) -> [String] {
        watchedKeys.filter { !isInstalled($0, s) }.compactMap { s.store.config.emulators[$0]?.name }
    }

    @ObservationIgnored private var watchedKeys: [String] = []

    private func startEmulators(_ systems: [SystemConfig], _ s: Services) {
        let keys = neededEmulators(systems, s)
        watchedKeys = keys
        emulatorTotal = keys.count
        emulatorsReady = keys.filter { isInstalled($0, s) }.count
        let names = keys.compactMap { s.store.config.emulators[$0]?.name }
        guard !keys.isEmpty else {
            set(.emulators, .done("Nothing to install for these systems."), value: "")
            return
        }
        set(.emulators, .working(Self.list(names)), value: "\(emulatorsReady) / \(keys.count)")
        if !s.installer.isBusy { s.installer.startSetUp(systems: systems, store: s.store) }
        emulatorWatch = Task { [weak self] in
            let began = Date()
            // Give the installer a moment to pick up its work
            try? await Task.sleep(for: .milliseconds(400))
            while s.installer.isBusy {
                guard let self, !Task.isCancelled else { return }
                self.emulatorsReady = keys.filter { self.isInstalled($0, s) }.count
                let line = s.installer.statusLine
                self.set(.emulators, .working(line.isEmpty || line == "Preparing …" ? Self.list(names) : line),
                         value: "\(self.emulatorsReady) / \(keys.count)")
                try? await Task.sleep(for: .milliseconds(300))
            }
            guard let self, !Task.isCancelled else { return }
            await self.hold(since: began, 1.0)
            let ready = keys.filter { self.isInstalled($0, s) }
            self.emulatorsReady = ready.count
            for key in ready { UpdateCenter.shared.noteInstalled(key, path: s.store.config.emulators[key]?.path ?? "") }
            let failed = keys.filter { !self.isInstalled($0, s) }.compactMap { s.store.config.emulators[$0]?.name }
            self.failedEmulators = failed
            self.stillDownloading = []
            if failed.isEmpty {
                let fresh = keys.contains { if case .done(let t) = s.installer.state($0) { return t == "Installed" } else { return false } }
                self.set(.emulators, .done(fresh ? "From the official sites, into ~/Applications" : "Everything’s already here. Show-off."),
                         value: "\(ready.count) / \(keys.count)")
            } else {
                self.set(.emulators, .note("\(Self.list(failed)) didn’t make it – Settings → Updates has a retry."),
                         value: "\(ready.count) / \(keys.count)")
            }
        }
    }

    // MARK: Import

    private func importFromOtherLaunchers(_ s: Services) async {
        let openEmu = ImportService.openEmuAvailable
        let esde = ImportService.esdeAvailable
        let sources = [openEmu ? "OpenEmu" : nil, esde ? "ES-DE" : nil].compactMap { $0 }
        set(.imports, .working(sources.isEmpty ? "Looking for other launchers …" : "From \(Self.list(sources)) …"))
        // Only once per Mac – running the assistant again must not add play counts twice
        let importKey = "autoImportDone"
        guard !UserDefaults.standard.bool(forKey: importKey) else {
            set(.imports, .done("Already brought over earlier."), value: "")
            return
        }
        guard !sources.isEmpty else {
            set(.imports, .done("No other launcher here – fresh start it is."), value: "")
            return
        }
        UserDefaults.standard.set(true, forKey: importKey)
        var files: [String: String] = [:]
        for game in s.library.allGames { files[game.fileName.lowercased()] = game.id }
        for (fileId, primary) in s.library.primaryOf { files[(fileId as NSString).lastPathComponent.lowercased()] = primary }
        var matched = 0
        for fromOpenEmu in [true, false] where fromOpenEmu ? openEmu : esde {
            let entries = await Task.detached(priority: .utility) {
                fromOpenEmu ? ImportService.openEmuEntries() : ImportService.esdeEntries()
            }.value
            matched += s.userData.importEntries(entries, files: files)
        }
        favoritesKept = matched
        if matched > 0 {
            set(.imports, .done("From \(Self.list(sources)) – your old launcher won’t miss them"), value: "\(matched) kept")
        } else {
            set(.imports, .done("\(Self.list(sources)) had nothing that matches these games."), value: "")
        }
    }

    // MARK: Helpers

    /// Lets a step stay on screen long enough to be read.
    private func hold(since start: Date, _ seconds: Double) async {
        let rest = seconds - Date().timeIntervalSince(start)
        if rest > 0 { try? await Task.sleep(for: .seconds(rest)) }
    }

    /// “~/ROMs”, “your drive “Stick””, “3 folders”
    static func place(_ folders: [String]) -> String {
        guard folders.count == 1, let folder = folders.first else { return "\(folders.count) folders" }
        if AutoSetup.isOnExternalDrive(folder) {
            let parts = folder.split(separator: "/")
            if parts.count >= 2 { return "your drive “\(parts[1])”" }
        }
        return folder.abbreviatingTilde
    }

    static func placeTitle(_ folders: [String]) -> String {
        let text = place(folders)
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    /// “A”, “A and B”, “A, B and C”
    static func list(_ items: [String]) -> String {
        guard items.count > 1 else { return items.first ?? "" }
        return items.dropLast().joined(separator: ", ") + " and " + (items.last ?? "")
    }

    /// Up to eight boxes for the shelf: favorites first, then one game per system in turn (biggest systems first).
    static func pickShelf(library: LibraryStore, userData: UserDataStore) -> [Game] {
        let all = library.allGames
        var picked = all.filter { userData.isFavorite($0.id) }.shuffled().prefix(3).map { $0 }
        let systems = library.games.filter { !$0.value.isEmpty }.sorted { $0.value.count > $1.value.count }
        let pools = systems.map { $0.value.shuffled() }
        var round = 0
        while picked.count < 8 && pools.contains(where: { round < $0.count }) {
            for pool in pools where picked.count < 8 && round < pool.count {
                let game = pool[round]
                if !picked.contains(where: { $0.id == game.id }) { picked.append(game) }
            }
            round += 1
        }
        return picked
    }

    // MARK: Style samples (snapshot mode)

    static func demo(_ phase: Phase, games: [Game]) -> FirstRunSetup {
        let model = FirstRunSetup()
        model.phase = phase
        model.gameCount = 1284
        model.systemCount = 14
        model.favoritesKept = 38
        model.emulatorsReady = 4
        model.emulatorTotal = 5
        model.steps[.games] = Step(title: "Looking for your games", state: .done("~/ROMs · 14 systems"), value: "1,284 games")
        model.steps[.bios] = Step(title: "Finding BIOS files", state: .done("In ~/Library/…/RetroArch/system · built-in stand-ins do the rest"), value: "23 / 26")
        model.steps[.emulators] = Step(title: "Installing emulators", state: .working("PCSX2: 203 MB of 1.6 GB …"), value: "4 / 5")
        model.steps[.info] = Step(title: "Fetching covers and info", state: .working("Asking the internet nicely …"))
        model.bios = AutoSetup.BiosSummary(found: 23, total: 26, blocking: [])
        model.stillDownloading = phase == .done ? ["PCSX2"] : []
        model.shelf = Array(games.shuffled().prefix(8))
        return model
    }
}

// MARK: Setup checklist

enum SetupState: Equatable {
    case waiting
    case working(String)
    case done(String)
    /// Fine as it is, just worth knowing
    case note(String)
    /// Only here the user has to do something
    case needsYou(String)

    var text: String {
        switch self {
        case .waiting: return ""
        case .working(let t), .done(let t), .note(let t), .needsYou(let t): return t
        }
    }

    var isFinished: Bool {
        switch self {
        case .done, .note, .needsYou: return true
        case .waiting, .working: return false
        }
    }
}
