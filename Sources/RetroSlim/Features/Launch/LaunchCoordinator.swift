import AppKit
import Observation
import SwiftUI

/// Everything between “the user wants to play” and the running game, plus the app's start-up wiring
/// (Foundation 2026; this lived in RootView before).
///
/// - `play(_:)`: language version, per-game settings, BIOS replacement, missing RetroArch core first
/// - Bonus Round: picks the line-up and holds the running show
/// - `start(...)`: connects launcher, controller and library once (session end → play time, scan → enrichment …)
///
/// The views only call it; a later own libretro player or a user-added emulator plugs in here (and in
/// `EmulatorLauncher`), not in the window layouts.
@MainActor @Observable
final class LaunchCoordinator {
    /// Bonus Round: the little award show running above the window
    var reveal: BonusRoundShow?
    @ObservationIgnored private var picking = false
    @ObservationIgnored private var started = false

    struct Services {
        let store: ConfigStore
        let library: LibraryStore
        let launcher: EmulatorLauncher
        let controller: ControllerManager
        let userData: UserDataStore
        let enrichment: EnrichmentService
        let installer: EmulatorInstaller
        let skins: SkinManager
        let news: NewsService
        let homebrew: HomebrewService
    }

    @ObservationIgnored private var services: Services?
    @ObservationIgnored private var router: AppRouter?

    // MARK: Play

    func play(_ chosen: Game) {
        guard let s = services else { return }
        // Launch the chosen language version (playtime counts for the merged entry)
        let game = s.library.effective(chosen)
        guard let system = s.store.system(game.systemId) else { return }
        router?.selection = chosen.id
        // Core that will actually run (per-game choice, built-in BIOS replacement when the BIOS is missing)
        let effective = BiosFallback.adjust(GameOverrides.apply(to: system, game: game), config: s.store.config).system
        // Emulator still on its way (first start keeps downloading in the background): start as soon as it's in
        if let emu = s.store.config.emulators[effective.emulator], LaunchPlanner.executable(inApp: emu.path) == nil, s.installer.isBusy {
            s.launcher.notice = "\(emu.name) is still on its way – \(game.title) starts the moment it’s in."
            Task {
                while s.installer.isBusy { try? await Task.sleep(for: .milliseconds(300)) }
                s.launcher.notice = nil
                if LaunchPlanner.executable(inApp: s.store.config.emulators[effective.emulator]?.path ?? "") != nil {
                    self.play(chosen)
                } else {
                    s.launcher.launch(game, system: system, config: s.store.config)   // shows the error with a hint
                }
            }
            return
        }
        // If the RetroArch core is missing, it's downloaded first and the game launched afterwards
        if effective.emulator == "retroarch", let core = effective.core,
           FileManager.default.fileExists(atPath: (s.store.config.emulators["retroarch"]?.path ?? "").expandingTilde),
           !EmulatorInstaller.coreInstalled(core, config: s.store.config) {
            s.launcher.notice = "Fetching the \(system.name) core first – one moment …"
            Task {
                if await s.installer.ensureCore(core, store: s.store) {
                    s.launcher.notice = nil
                    s.launcher.launch(game, system: system, config: s.store.config)
                } else {
                    s.launcher.launch(game, system: system, config: s.store.config)   // shows the error with a hint
                }
            }
            return
        }
        s.launcher.launch(game, system: system, config: s.store.config)
    }

    // MARK: Bonus Round

    /// Random game – a short award show above the window, the game page opens underneath.
    func surprise() {
        guard let s = services, reveal == nil, !picking else { return }
        let all = s.library.allGames
        guard !all.isEmpty else { return }
        picking = true
        Task {
            // your game first, then five more (the wheel, earlier-or-later); the house holds the weakest one
            let lineup: [Game] = await RandomPick.lineup(from: all, count: 8)
            guard let game = lineup.first else { picking = false; return }
            let house: Game = await RandomPick.booby(from: all, avoiding: game) ?? lineup.last ?? game
            picking = false
            guard reveal == nil else { return }
            reveal = BonusRoundShow(yours: game, house: house, lineup: lineup)
        }
    }

    /// The show picked a game: its page opens behind the fading curtain, then the show leaves.
    func bonusRoundWon(_ won: Game, linger: Double) {
        guard let show = reveal else { return }
        router?.openDetail(won)
        let id = show.id
        DispatchQueue.main.asyncAfter(deadline: .now() + linger) { [weak self] in
            guard let self, self.reveal?.id == id else { return }
            withAnimation(.easeOut(duration: 0.15)) { self.reveal = nil }
        }
    }

    // MARK: Start-up

    /// Pages in sidebar order (controller L1/R1).
    func routeOrder() -> [Route] {
        guard let s = services else { return [.home] }
        return AppRouter.order(config: s.store.config, systems: Self.systemsWithGames(config: s.store.config, library: s.library),
                               controllerConnected: s.controller.connectedName != nil)
    }

    /// Enabled systems that have games – the sidebar's system list.
    static func systemsWithGames(config: AppConfig, library: LibraryStore) -> [SystemConfig] {
        let list = config.systems.filter { $0.enabled && !(library.games[$0.id]?.isEmpty ?? true) }
        return list.isEmpty && library.hasScanned ? [] : list
    }

    /// Controller and arrow keys → router.
    func handle(_ event: NavEvent) {
        guard let s = services, let router else { return }
        router.handle(event, launcher: s.launcher, bonusRoundRunning: reveal != nil, routes: { routeOrder() },
                      play: { play($0) }, toggleFavorite: { s.userData.toggleFavorite($0) })
    }

    func applyControllerSettings() {
        guard let s = services else { return }
        s.controller.quitWithHome = s.store.config.controller.quitWithHomeButton
        s.controller.quitWithShareOptions = s.store.config.controller.quitWithShareOptions
    }

    /// Wires launcher, controller and library together and starts the first scan – once per app run.
    func start(_ services: Services, router: AppRouter) {
        guard !started else { return }
        started = true
        self.services = services
        self.router = router
        let s = services
        s.launcher.onSessionEnd = { id, seconds in
            let primary = s.library.primaryId(for: id)
            s.userData.recordPlay(primary, seconds: seconds)
            if let game = s.library.allGames.first(where: { $0.id == primary }) {
                Task {
                    let unlocked = await AchievementService.shared.sessionEnded(game)
                    if unlocked > 0 { s.launcher.notice = "🏆 \(unlocked) new achievement\(unlocked == 1 ? "" : "s") unlocked in \(game.title)." }
                }
            }
        }
        // Mouse back button closes the game page
        NSEvent.addLocalMonitorForEvents(matching: .otherMouseDown) { event in
            guard event.buttonNumber == 3, router.detailGame != nil else { return event }
            router.closeDetail()
            return nil
        }
        s.launcher.onRunningChanged = { running in s.controller.gameRunning = running }
        s.controller.onQuitRequest = { s.launcher.stop() }
        s.controller.onEvent = { [weak self] event in self?.handle(event) }
        s.launcher.store = s.store
        // PS button in game opens the game bar; there the gamepad controls the buttons
        s.controller.onHomeInGame = { s.launcher.toggleGameBar() }
        s.controller.barActive = { s.launcher.gameBar.isVisible && s.launcher.session?.focus != nil }
        s.controller.onBarEvent = { event in
            guard let session = s.launcher.session else { return }
            switch event {
            case .left, .previousSystem: session.moveFocus(-1)
            case .right, .nextSystem: session.moveFocus(1)
            case .confirm: session.activateFocus()
            case .back: s.launcher.toggleGameBar()
            default: break
            }
        }
        s.skins.reload(libraryFolders: s.store.config.libraryFolders)
        // Locally stored SteamGridDB key (never in the repository) – take it over once
        if s.store.config.covers.steamGridDBKey.isEmpty && !LocalSecrets.steamGridDBKey.isEmpty {
            s.store.config.covers.steamGridDBKey = LocalSecrets.steamGridDBKey
            s.store.save()
            CoverService.clearMisses()   // new source: look again for covers not found so far
        }
        applyControllerSettings()
        // Once: remove old “not found” markers from the time of the cover server outage
        let generationKey = "cacheGeneration"
        if UserDefaults.standard.integer(forKey: generationKey) < 3 {
            CoverService.clearMisses()
            MetadataService.clearMisses()
            UserDefaults.standard.set(3, forKey: generationKey)
        }
        s.library.onScanFinished = {
            s.userData.merge(primaryOf: s.library.primaryOf)
            // Put homebrew games where the system's games already are
            var folders: [String: URL] = [:]
            for (system, games) in s.library.games {
                if let dir = games.map(\.baseDir).first(where: { $0.lastPathComponent != "Homebrew" }) { folders[system] = dir }
            }
            s.homebrew.knownFolders = folders
            ArchiveGames.shared.knownFolders = folders
            SMSPowerHomebrew.shared.knownFolders = folders
            Retrobrews.shared.knownFolders = folders
            // Arcade: real titles instead of short names – load the database once, then rescan
            if !(s.library.games["arcade"]?.isEmpty ?? true) && !ArcadeNames.isAvailable {
                Task {
                    if await ArcadeNames.download() { s.library.scan(config: s.store.config) }
                }
            }
            s.enrichment.start(games: s.library.allGames, config: s.store.config)
            AchievementService.shared.matchLibrary(s.library.allGames)
        }
        s.installer.detectAll(store: s.store)
        s.news.refreshIfStale(config: s.store.config.news)
        s.homebrew.loadIfNeeded(config: s.store.config.homebrew)
        if !s.store.config.libraryFolders.isEmpty { s.library.scan(config: s.store.config) }
        // Settings → Updates: RetroSlim itself (Sparkle) and the daily look at emulators, cores and lists
        AppUpdater.shared.start()
        UpdateCenter.shared.launchRoutine(store: s.store, installer: s.installer, launcher: s.launcher)
    }
}
