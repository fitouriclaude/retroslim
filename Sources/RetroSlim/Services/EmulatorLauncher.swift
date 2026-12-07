import AppKit
import Foundation
import Observation

struct LaunchError: Identifiable {
    let id = UUID()
    let title: String
    let message: String
    /// Optional: emulator that's missing (for the “Set up now” button).
    var missingEmulator: String?
}

struct RunningGame {
    let game: Game
    let emulatorName: String
    let started: Date
}

/// Launches emulators as child processes, monitors them, shows the game bar and quits cleanly.
@MainActor @Observable
final class EmulatorLauncher {
    var running: RunningGame?
    var error: LaunchError?
    var notice: String?
    var session: GameSession?

    /// Called after every session (game ID, duration in seconds).
    @ObservationIgnored var onSessionEnd: ((String, TimeInterval) -> Void)?
    /// Called at start/end (for background controller monitoring).
    @ObservationIgnored var onRunningChanged: ((Bool) -> Void)?
    /// Access to the configuration (for restarts and remembered settings).
    @ObservationIgnored weak var store: ConfigStore?
    let gameBar = GameBarController()

    @ObservationIgnored private var process: Process?
    @ObservationIgnored private var stoppedByUser = false
    @ObservationIgnored private var relaunch: (Game, String)?
    /// The game was muted / turned down before a quick restart – it comes back the same
    @ObservationIgnored private var restartMuted = false
    @ObservationIgnored private var restartVolume: Double = 0
    /// Screen the game window sits on now (RetroArch) – a restart opens it there
    @ObservationIgnored private var gameScreen: NSScreen?
    /// Game mode “window”: where the player had put and sized the game window – a restart opens it right there
    @ObservationIgnored private var keepFrame: CGRect?
    /// Height of RetroArch's title bar – measured on its window (frame minus the content height it was given)
    @ObservationIgnored private var titleBar: CGFloat = 28
    @ObservationIgnored private var screenWatch: Task<Void, Never>?
    /// RetroSlim was in fullscreen when the game started: it steps out for the game and back in afterwards
    @ObservationIgnored private weak var fullscreenWindow: NSWindow?

    @ObservationIgnored private var preparing = false
    /// Esc on the launch curtain before the emulator was even started
    @ObservationIgnored private var startCancelled = false

    func launch(_ game: Game, system: SystemConfig, config: AppConfig, curtainUp: Bool = false) {
        guard !preparing else { return }
        // Curtain up right away (covers the cheat lookup, the emulator's window popping up and moving, its logo)
        if running == nil, !curtainUp {
            startCancelled = false
            keepFrame = nil
            // a quick restart keeps the screen the game is on: the curtain goes there too
            LaunchCurtain.shared.show(game: game, system: system,
                                      emulator: config.emulators[system.emulator]?.name ?? system.emulator,
                                      on: gameScreen,
                                      compactFrame: config.gameWindow.mode == "window"
                                        ? Self.compactCurtainFrame(on: gameScreen) : nil) { [weak self] in
                guard let self else { return }
                self.cancelStart()
            }
        }
        // RetroSlim in its own fullscreen Space: no other app's window can show up there – the emulator would open on
        // the other screen (and RetroArch would take that screen's pixel density). Step out of fullscreen behind the
        // curtain first; back in when the game ends.
        if running == nil, let window = NSApp.windows.first(where: { $0.styleMask.contains(.fullScreen) && $0.isVisible && !($0 is NSPanel) }) {
            fullscreenWindow = window
            window.toggleFullScreen(nil)
            preparing = true
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(950))
                guard let self else { return }
                self.preparing = false
                guard !self.startCancelled else { self.returnToFullscreen(); return }
                self.launch(game, system: system, config: config, curtainUp: true)
            }
            return
        }
        // DOS / Windows 3.x: unpack (first Play of an eXo game) and translate the configs before DOSBox starts
        if running == nil, system.emulator == "dosbox",
           let emu = config.emulators[system.emulator], LaunchPlanner.executable(inApp: emu.path) != nil {
            preparing = true
            let window = Self.windowGeometry(on: gameScreen)
            let unpacking = DOSLaunch.needsUnpacking(game)
            if unpacking { LaunchCurtain.shared.status("Unpacking …") }
            Task { @MainActor [weak self] in
                let result: Result<DOSLaunchSetup, Error> = await Task.detached(priority: .userInitiated) {
                    Result {
                        try DOSLaunch.prepare(game: game, system: system, config: config, window: window) { done, total in
                            guard unpacking else { return }
                            let text = "Unpacking · \(Bytes.progress(done, total))"
                            Task { @MainActor in LaunchCurtain.shared.status(text) }
                        }
                    }
                }.value
                guard let self else { return }
                self.preparing = false
                LaunchCurtain.shared.status(nil)
                switch result {
                case .success(let setup):
                    self.launchNow(game, system: system, config: config, dos: setup)
                case .failure(let error):
                    guard !self.startCancelled else { return }
                    LaunchCurtain.shared.cancel()
                    self.error = LaunchError(title: "That didn’t start", message: error.localizedDescription)
                }
            }
            return
        }
        // Fetch cheats from the database once if needed (wait a few seconds at most)
        if running == nil, CheatService.isSupported(system, config: config),
           CheatService.cached(for: game) == nil, !CheatService.knownMissing(game) {
            preparing = true
            let fetch = Task { await CheatService.shared.cheats(for: game, system: system) }
            Task { @MainActor [weak self] in
                for _ in 0..<40 {
                    if CheatService.cached(for: game) != nil || CheatService.knownMissing(game) { break }
                    try? await Task.sleep(for: .milliseconds(100))
                }
                _ = fetch
                self?.preparing = false
                self?.launchNow(game, system: system, config: config)
            }
            return
        }
        launchNow(game, system: system, config: config)
    }

    private func launchNow(_ game: Game, system baseSystem: SystemConfig, config: AppConfig, dos: DOSLaunchSetup? = nil) {
        let (system, biosNote) = BiosFallback.adjust(GameOverrides.apply(to: baseSystem, game: game), config: config)
        if SaveSync.enabled, let emu = config.emulators[system.emulator] { SaveSync.pull(game: game, system: system, emulator: emu) }
        guard !startCancelled else { return }
        guard running == nil else {
            error = LaunchError(title: "One game at a time",
                                message: "\(running?.game.title ?? "Another game") is still running. Quit it first – PS button → Quit, or Share + Options.")
            LaunchCurtain.shared.cancel()
            return
        }
        do {
            var geometry = Self.windowGeometry(on: gameScreen)
            // a restart in window mode keeps the window where it was (if it is on the screen the game opens on)
            if let frame = keepFrame, config.gameWindow.mode == "window",
               Self.screen(containingCG: frame) == (gameScreen ?? BuiltInScreenPin.appScreen) {
                geometry.merge(Self.windowGeometry(keeping: frame, titleBar: titleBar)) { $1 }
            }
            keepFrame = nil
            let plan = try LaunchPlanner.plan(game: game, system: system, config: config, extra: geometry,
                                              launchArgs: dos?.args ?? [], workingDirectory: dos?.workingDirectory)
            if let file = plan.generatedFile {
                try FileManager.default.createDirectory(at: file.url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try file.content.write(to: file.url, atomically: true, encoding: .utf8)
            }
            var patches = plan.iniPatches
            var arguments = plan.arguments
            var hdNote: String?
            // N64 with an installed HD texture pack: GLideN64 (loads HD textures) with OpenGL instead of ParaLLEl-RDP.
            // The official core shows only black with GLideN64 on the Mac – hence the bundled, fixed core.
            if system.id == "n64", system.core == "mupen64plus_next",
               let hdCore = Self.n64HDCore,
               let coreIndex = arguments.firstIndex(where: { $0.hasSuffix("/mupen64plus_next_libretro.dylib") }),
               TextureService.installedPack(for: game, emulator: "mupen64plus", config: config) != nil {
                arguments[coreIndex] = hdCore.path
                patches += Self.n64HDPatches(factor: config.factor(for: system))
                hdNote = Self.n64HDCacheExists(game: game, config: config)
                    ? "HD textures active"
                    : "HD textures are prepared on first launch – this takes a moment once"
            }
            let warnings = plan.warnings + IniPatcher.apply(patches)
            var cheats: (CheatFile, CheatLayout)?
            if let emu = config.emulators[system.emulator], emu.control == "retroarch" {
                if CheatService.isSupported(system, config: config) {
                    cheats = CheatService.prepareLaunch(game: game, system: system, emulator: emu)
                } else {
                    CheatService.clearActive()
                }
            }
            notice = warnings.isEmpty ? nil : warnings.joined(separator: "\n")

            let p = Process()
            p.executableURL = plan.executable
            p.arguments = arguments
            p.currentDirectoryURL = plan.workingDirectory ?? game.url.deletingLastPathComponent()
            p.environment = ProcessInfo.processInfo.environment.merging(plan.environment) { _, new in new }
            let errPipe = Pipe()
            p.standardError = errPipe
            // ScummVM prints its errors (unknown game, bad option) to stdout – keep them for the error message
            p.standardOutput = system.emulator == "scummvm" ? errPipe : FileHandle.nullDevice
            let buffer = OutputBuffer()
            errPipe.fileHandleForReading.readabilityHandler = { handle in
                let data = handle.availableData
                if data.isEmpty { handle.readabilityHandler = nil } else { buffer.append(data) }
            }

            let started = Date()
            let gameId = game.id
            p.terminationHandler = { [weak self] proc in
                let status = proc.terminationStatus
                let crashed = proc.terminationReason == .uncaughtSignal
                errPipe.fileHandleForReading.readabilityHandler = nil
                let tail = buffer.tail(lines: 15)
                Task { @MainActor in
                    self?.finished(gameId: gameId, status: status, crashed: crashed, tail: tail,
                                   runtime: Date().timeIntervalSince(started))
                }
            }

            stoppedByUser = false
            try p.run()
            process = p
            running = RunningGame(game: game, emulatorName: plan.emulatorName, started: started)
            onRunningChanged?(true)
            startSession(game: game, system: system, config: config, emulatorName: plan.emulatorName, cheats: cheats)
            let note: String? = hdNote ?? biosNote
            let showBar: Bool = config.gameWindow.showGameBar
            let pid = p.processIdentifier
            let targetScreen: NSScreen? = gameScreen ?? BuiltInScreenPin.appScreen
            let appScale: CGFloat? = BuiltInScreenPin.appScreen?.backingScaleFactor
            let contentHeight: CGFloat? = config.gameWindow.mode == "window" ? geometry["winH"].flatMap(Double.init).map { CGFloat($0) } : nil
            let ready: () -> Void = { [weak self] in
                guard let self, self.running != nil else { return }
                // Bar and notes only once the game is visible – on the game's screen (after “Other screen” the mouse is still on the old one)
                if system.emulator == "retroarch" { self.gameBar.gameScreen = targetScreen }
                if showBar { self.gameBar.show(autoHideAfter: 2.5) }
                if let note { self.session?.show(note) }
                if system.emulator == "retroarch" {
                    self.watchScreen(pid: pid, showBar: showBar, startScale: appScale, canSharpen: config.resume,
                                     contentHeight: contentHeight)
                }
            }
            if system.emulator == "retroarch", let link = session?.link {
                // RetroArch starts as a window on the game's screen (borderless over all of it for fullscreen) and only
                // switches to fullscreen once the game runs – its own start would flash a small window on the first screen.
                let port = config.gameWindow.retroarchPort
                let switchToFullscreen = config.gameWindow.mode == "fullscreen" && geometry["fsW"] != nil
                LaunchCurtain.shared.follow(pid: pid, isReady: {
                    await Task.detached(priority: .userInitiated) { RetroArchLink.ping(port: port) != nil }.value
                }, then: { [weak self] in
                    if let self, self.restartVolume != 0 {
                        self.session?.setVolume(self.restartVolume)   // before muting: the volume unmutes
                        self.restartVolume = 0
                    }
                    if self?.restartMuted == true {
                        self?.restartMuted = false
                        self?.session?.toggleMute()
                    }
                    guard switchToFullscreen else { try? await Task.sleep(for: .milliseconds(300)); return }
                    await Self.switchToFullscreen(pid: pid, link: link, screen: targetScreen)
                }, onReady: ready)
            } else {
                LaunchCurtain.shared.follow(pid: pid, settle: Self.settleTime(for: system.emulator), onReady: ready)
            }
        } catch {
            LaunchCurtain.shared.cancel()
            returnToFullscreen()
            let emulatorMissing = config.emulators[system.emulator].map { LaunchPlanner.executable(inApp: $0.path) == nil } ?? false
            self.error = LaunchError(title: "That didn’t start", message: error.localizedDescription,
                                     missingEmulator: emulatorMissing ? system.emulator : nil)
        }
    }

    /// RetroArch's switch to fullscreen, checked: its window has to be visible on the game's screen first (macOS may
    /// have to bring that screen's Space forward), and if the first switch gets lost it is sent once more.
    private static func switchToFullscreen(pid: pid_t, link: RetroArchLink, screen: NSScreen?) async {
        if let app = NSRunningApplication(processIdentifier: pid) {
            NSApp.yieldActivation(to: app)
            app.activate()
        }
        func frame() -> CGRect? { LaunchCurtain.mainWindowFrame(of: pid) }
        for _ in 0..<30 {
            if let f = frame(), screen == nil || Self.screen(containingCG: f) == screen { break }
            try? await Task.sleep(for: .milliseconds(100))
        }
        func isFull() -> Bool {
            guard let f = frame(), let size = (screen ?? NSScreen.main)?.frame.size else { return false }
            return abs(f.width - size.width) < 2 && abs(f.height - size.height) < 2
        }
        for attempt in 0..<2 {
            link.send("FULLSCREEN_TOGGLE")
            for _ in 0..<25 {
                try? await Task.sleep(for: .milliseconds(100))
                if isFull() {
                    try? await Task.sleep(for: .milliseconds(250))
                    return
                }
            }
            if attempt == 0, isFull() { return }
        }
    }

    /// Back into fullscreen if RetroSlim left it for the game. macOS only lets an active app go fullscreen: if another
    /// app got the focus when the game ended, RetroSlim goes back as soon as it is active again.
    private func returnToFullscreen() {
        guard let window = fullscreenWindow else { return }
        fullscreenWindow = nil
        if let fullscreenWait { NotificationCenter.default.removeObserver(fullscreenWait) }
        fullscreenWait = nil
        // The emulator's own fullscreen Space is still closing when it quits – a switch during that is dropped by macOS,
        // so wait a moment and check, a few tries
        let enter: @MainActor () -> Void = {
            Task { @MainActor in
                for _ in 0..<4 {
                    try? await Task.sleep(for: .milliseconds(900))
                    if window.styleMask.contains(.fullScreen) || !window.isVisible { return }
                    window.makeKeyAndOrderFront(nil)
                    window.toggleFullScreen(nil)
                    try? await Task.sleep(for: .milliseconds(900))
                    if window.styleMask.contains(.fullScreen) { return }
                }
            }
        }
        if NSApp.isActive { enter() }
        fullscreenWait = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil,
                                                                 queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                if let wait = self?.fullscreenWait { NotificationCenter.default.removeObserver(wait) }
                self?.fullscreenWait = nil
                guard self?.running == nil, !window.styleMask.contains(.fullScreen) else { return }
                enter()
            }
        }
        // only right after the game – later, coming back to RetroSlim shouldn't throw it into fullscreen
        let wait = fullscreenWait
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in
            guard let self, let wait, self.fullscreenWait === wait else { return }
            NotificationCenter.default.removeObserver(wait)
            self.fullscreenWait = nil
        }
    }
    @ObservationIgnored private var fullscreenWait: NSObjectProtocol?

    /// How long the emulator's window has to stand still before the curtain lifts (ScummVM shows its logo
    /// in the game window first).
    static func settleTime(for emulator: String) -> Double {
        switch emulator {
        case "scummvm": return 2.4
        case "retroarch": return 0.6
        default: return 1.0
        }
    }

    /// Bundled N64 core with the GLideN64 fix for macOS (scripts/build-n64core.sh, libretro/mupen64plus-libretro-nx#664).
    static var n64HDCore: URL? {
        guard let url = Bundle.main.resourceURL?.appendingPathComponent("cores/mupen64plus_next_hd_libretro.dylib"),
              FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
    }

    /// Finished HD texture cache (.hts) present? Without it GLideN64 builds it from the PNG files on first launch.
    static func n64HDCacheExists(game: Game, config: AppConfig) -> Bool {
        let cache = URL(fileURLWithPath: config.biosDir.expandingTilde).appendingPathComponent("Mupen64plus/cache")
        let files = (try? FileManager.default.contentsOfDirectory(atPath: cache.path)) ?? []
        return files.contains { $0.lowercased().hasSuffix(".hts") }
    }

    /// Settings for N64 games with HD textures: GLideN64 instead of ParaLLEl-RDP, OpenGL driver for the core only.
    /// The system's base settings (basePatches) switch back to ParaLLEl-RDP on every normal launch.
    static func n64HDPatches(factor: Int) -> [IniPatch] {
        let dir = "~/Library/Application Support/RetroArch/config/Mupen64Plus-Next".expandingTilde
        let opt = dir + "/Mupen64Plus-Next.opt", cfg = dir + "/Mupen64Plus-Next.cfg"
        let options: [(String, String)] = [
            ("mupen64plus-rdp-plugin", "gliden64"),
            ("mupen64plus-txHiresEnable", "True"),
            ("mupen64plus-txHiresFullAlphaChannel", "True"),
            ("mupen64plus-EnableTextureCache", "True"),
            // Convert the pack into a .hts file once and load from it as needed (instead of 1 GB+ of PNGs on every launch)
            ("mupen64plus-EnableEnhancedHighResStorage", "True"),
            ("mupen64plus-txCacheCompression", "True"),
            ("mupen64plus-ThreadedRenderer", "False"),
            ("mupen64plus-EnableNativeResFactor", String(max(1, min(factor, 8)))),
        ]
        return options.map { IniPatch(file: opt, section: "", key: $0.0, value: "\"\($0.1)\"", create: true, remove: nil) }
            + [IniPatch(file: cfg, section: "", key: "video_driver", value: "\"glcore\"", create: true, remove: nil)]
    }

    /// Set up the game bar with remote control (for RetroArch).
    private func startSession(game: Game, system: SystemConfig, config: AppConfig, emulatorName: String, cheats: (CheatFile, CheatLayout)?) {
        let window = config.gameWindow
        let canControl = config.emulators[system.emulator]?.control == "retroarch"
        let link = canControl ? RetroArchLink(port: window.retroarchPort) : nil
        let session = GameSession(game: game, system: system, emulatorName: emulatorName, link: link,
                                  shaderID: config.shaderID(for: system), factor: config.factor(for: system),
                                  fpsVisible: window.showFPS)
        if let cheats, link != nil {
            session.cheats = cheats.0.cheats
            session.cheatLayout = cheats.1
            // Switch on chosen cheats only once the game runs – applied while loading,
            // some games stay black.
            let wanted = CheatService.enabled(for: game).filter { $0 < cheats.0.entries.count }
            if !wanted.isEmpty {
                Task { @MainActor [weak session] in
                    try? await Task.sleep(for: .seconds(6))
                    session?.applyStartCheats(wanted)
                }
            }
            session.onCheatsChanged = { enabled in CheatService.setEnabled(enabled, for: game) }
        }
        if let emulator = config.emulators[system.emulator] {
            session.locateStates = { SaveStateService.find(for: game, system: system, emulator: emulator) }
        }
        session.barHint = config.emulators[system.emulator]?.barHint
        session.onQuit = { [weak self] in self?.stop() }
        session.onRestart = { [weak self] in self?.restart() }
        // Changes in the game bar are remembered for this game only
        let gameId = game.id
        session.onSaveSystemSetting = { shader, factor in GameOverrides.set(gameId, shader: shader, factor: factor) }
        session.canRewind = canControl && Rewind.systems.contains(system.id)
        self.session = session
        let barMode = canControl ? nil : config.emulators[system.emulator]?.gameBar
        if window.showGameBar, barMode != "none" { gameBar.attach(session, edgeOnly: barMode == "edge") }
    }

    /// Window size for game windows: 4:3, about 80 % of the screen height, centered.
    /// Game mode "window": the curtain covers just the app window and the spot where the game window will open
    /// (RetroArch's first small window appears inside the app window's area) – not the whole screen.
    static func compactCurtainFrame(on target: NSScreen?) -> NSRect? {
        guard let screen = target ?? BuiltInScreenPin.appScreen else { return nil }
        let geometry = windowGeometry(on: screen)
        guard let x = geometry["winX"].flatMap(Double.init), let y = geometry["raWinY"].flatMap(Double.init),
              let w = geometry["winW"].flatMap(Double.init), let h = geometry["winH"].flatMap(Double.init) else { return nil }
        var rect = NSRect(x: x, y: y, width: w, height: h)
        // RetroSlim in fullscreen steps out of it for the game – that change gets the full curtain
        if BuiltInScreenPin.appWindow?.styleMask.contains(.fullScreen) == true { return nil }
        if let app = BuiltInScreenPin.appWindow, app.screen == screen {
            rect = rect.union(app.frame)
        }
        return rect.intersection(screen.visibleFrame)
    }

    static func windowGeometry(on target: NSScreen? = nil) -> [String: String] {
        guard let screen = target ?? BuiltInScreenPin.appScreen else { return [:] }
        let visible = screen.visibleFrame
        var height = (visible.height * 0.82).rounded()
        var width = (height * 4 / 3).rounded()
        if width > visible.width * 0.92 {
            width = (visible.width * 0.92).rounded()
            height = (width * 3 / 4).rounded()
        }
        let x = (visible.midX - width / 2).rounded()
        // RetroArch counts from the top of the primary screen (global coordinates)
        let top = NSScreen.screens.first?.frame.maxY ?? screen.frame.maxY
        let y = (top - (visible.midY + height / 2)).rounded()
        // RetroArch itself places its window in AppKit coordinates (origin bottom left); for fullscreen it opens a
        // borderless window over the whole usable area first and goes fullscreen on that screen afterwards
        let cocoaY = (visible.midY - height / 2).rounded()
        return ["winX": String(Int(x)), "winY": String(Int(y)), "winW": String(Int(width)), "winH": String(Int(height)),
                "raWinY": String(Int(cocoaY)),
                "fsX": String(Int(visible.minX)), "fsY": String(Int(visible.minY)),
                "fsW": String(Int(visible.width)), "fsH": String(Int(visible.height))]
    }

    /// RetroArch's window values for a game window that should open exactly where one is now (its frame with title bar,
    /// CoreGraphics coordinates). RetroArch places the content area (bottom left, AppKit coordinates) and adds its title bar on top.
    static func windowGeometry(keeping frame: CGRect, titleBar: CGFloat) -> [String: String] {
        var content = cocoaFrame(frame)
        content.size.height -= titleBar
        return ["winX": String(Int(content.minX.rounded())), "winY": String(Int(frame.minY.rounded())),
                "winW": String(Int(content.width.rounded())), "winH": String(Int(content.height.rounded())),
                "raWinY": String(Int(content.minY.rounded()))]
    }

    /// PS button: open/close the game bar.
    func toggleGameBar() {
        guard session != nil else { return }
        gameBar.toggleFromController()
    }

    /// Quits the game cleanly so saves are written. Forcefully if needed.
    /// Esc on the launch curtain: the emulator is still starting and doesn't listen to commands yet,
    /// so it's ended directly (nothing to save at this point).
    private func cancelStart() {
        startCancelled = true
        guard let p = process, p.isRunning else { return }
        stoppedByUser = true
        let pid = p.processIdentifier
        if let app = NSRunningApplication(processIdentifier: pid) { app.terminate() } else { p.terminate() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            if p.isRunning { kill(pid, SIGKILL) }
        }
    }

    func stop() {
        guard let p = process, p.isRunning else { return }
        stoppedByUser = true
        // Take the focus while the click on the bar still counts as the user's – once the emulator is gone, macOS
        // hands it to whichever app is next (windowed or not), and RetroSlim couldn't go back into fullscreen from behind
        NSApp.activate()
        let pid = p.processIdentifier
        if let link = session?.link {
            link.send("QUIT")
        } else if let app = NSRunningApplication(processIdentifier: pid) {
            app.terminate()
        } else {
            p.terminate()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
            if p.isRunning {
                if let app = NSRunningApplication(processIdentifier: pid) { app.terminate() } else { p.terminate() }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 9) {
            if p.isRunning { kill(pid, SIGKILL) }
        }
    }

    /// RetroArch's Vulkan view keeps the pixel density it was created with – always that of the screen RetroSlim's
    /// window is on (measured with RetroArch 1.22.2; neither focus nor a fullscreen toggle changes it). When the game
    /// window is moved to a screen with another density (Retina 2× ↔ external 1×), the picture would sit small in a
    /// corner – so once the window has been let go there, the game restarts on that screen by itself: behind the
    /// curtain, same spot and size, the state resumes. Without resume a restart would lose the progress: only a hint.
    private func watchScreen(pid: pid_t, showBar: Bool, startScale knownScale: CGFloat?, canSharpen: Bool, contentHeight: CGFloat?) {
        screenWatch?.cancel()
        screenWatch = Task { @MainActor [weak self] in
            // the density of RetroSlim's screen at the start, not of the screen the game window is first seen on
            var startScale: CGFloat? = knownScale
            var hinted: CGFloat?
            var lastFrame: CGRect?
            var resting = 0
            while !Task.isCancelled {
                if let frame = LaunchCurtain.mainWindowFrame(of: pid), let screen = Self.screen(containingCG: frame), let self {
                    let scale = screen.backingScaleFactor
                    if startScale == nil { startScale = scale }
                    // first look at a fresh window: its title bar is what it has beyond the content height asked for
                    if lastFrame == nil, let contentHeight, (1..<80).contains(frame.height - contentHeight) {
                        self.titleBar = frame.height - contentHeight
                    }
                    self.gameScreen = screen
                    self.gameBar.gameScreen = screen
                    // let go and resting: no mouse button held, same spot as a moment ago
                    resting = frame == lastFrame && NSEvent.pressedMouseButtons == 0 ? resting + 1 : 0
                    lastFrame = frame
                    if scale == startScale {
                        hinted = nil
                    } else if canSharpen, let window = BuiltInScreenPin.appWindow, !window.styleMask.contains(.fullScreen) {
                        if resting >= 2 {
                            self.sharpenHere()
                            return
                        }
                    } else if hinted != scale {
                        hinted = scale
                        if showBar { self.gameBar.show(autoHideAfter: 6) }
                        self.session?.show("New screen, new pixels – move RetroSlim here and start again for a sharp picture", for: 6)
                    }
                }
                try? await Task.sleep(for: .milliseconds(400))
            }
        }
    }

    /// Screen holding the middle of a window frame in CoreGraphics coordinates (origin top left of the primary screen).
    static func screen(containingCG frame: CGRect) -> NSScreen? {
        guard let primaryTop = NSScreen.screens.first?.frame.maxY else { return nil }
        let center = CGPoint(x: frame.midX, y: primaryTop - frame.midY)
        return NSScreen.screens.first { NSMouseInRect(center, $0.frame, false) }
    }

    /// Screen frame of a window given in CoreGraphics coordinates (origin top left of the primary screen).
    static func cocoaFrame(_ frame: CGRect) -> NSRect {
        let primaryTop = NSScreen.screens.first?.frame.maxY ?? frame.maxY
        return NSRect(x: frame.minX, y: primaryTop - frame.maxY, width: frame.width, height: frame.height)
    }

    /// Quit the game and relaunch it with the current settings (the game state resumes automatically).
    /// The curtain goes up first and covers both: the game closing and coming back.
    func restart() {
        guard let running, let store, let system = store.system(running.game.systemId) else { return }
        relaunch = (running.game, running.game.systemId)
        restartMuted = session?.muted ?? false
        restartVolume = session?.volume ?? 0
        startCancelled = false
        screenWatch?.cancel()
        screenWatch = nil
        // The restart stays on the game's screen – unless its density differs from RetroSlim's: RetroArch would draw
        // small there, so the game comes back sharp on RetroSlim's screen instead
        if let screen = gameScreen, screen.backingScaleFactor != BuiltInScreenPin.appScreen?.backingScaleFactor { gameScreen = nil }
        let config = store.config
        var compact: NSRect? = config.gameWindow.mode == "window" ? Self.compactCurtainFrame(on: gameScreen) : nil
        // … and over the game window where it is now – it comes back right there
        let current = process.flatMap { LaunchCurtain.mainWindowFrame(of: $0.processIdentifier) }
        keepFrame = config.gameWindow.mode == "window" ? current : nil
        if let rect = compact, let frame = current,
           let screen = gameScreen ?? BuiltInScreenPin.appScreen, Self.screen(containingCG: frame) == screen {
            compact = rect.union(Self.cocoaFrame(frame)).intersection(screen.visibleFrame)
        }
        LaunchCurtain.shared.show(game: running.game, system: system,
                                  emulator: config.emulators[system.emulator]?.name ?? system.emulator,
                                  on: gameScreen, compactFrame: compact) { [weak self] in self?.cancelStart() }
        stop()
    }

    /// The game window was moved to a screen with another pixel density: RetroSlim's window follows it (RetroArch
    /// takes the density of the screen RetroSlim's window is on when it starts), then a quick restart brings the game
    /// back sharp on that screen – same spot, the state resumes.
    private func sharpenHere() {
        guard running != nil, let screen = gameScreen, let window = BuiltInScreenPin.appWindow,
              !window.styleMask.contains(.fullScreen) else { return }
        if window.screen != screen {
            let area = screen.visibleFrame
            var frame = window.frame
            frame.size = NSSize(width: min(frame.width, area.width), height: min(frame.height, area.height))
            frame.origin = NSPoint(x: (area.midX - frame.width / 2).rounded(), y: (area.midY - frame.height / 2).rounded())
            window.setFrame(frame, display: false)
        }
        restart()
    }

    private func finished(gameId: String, status: Int32, crashed: Bool, tail: String, runtime: TimeInterval) {
        let info = running
        running = nil
        process = nil
        screenWatch?.cancel()
        screenWatch = nil
        let pending = relaunch
        relaunch = nil
        // a restart keeps its curtain and the game's screen – unless Esc called it off
        let restarting = pending != nil && !startCancelled
        if !restarting {
            gameScreen = nil
            keepFrame = nil
            restartMuted = false
            restartVolume = 0
            LaunchCurtain.shared.cancel()
        }
        gameBar.detach()
        session?.link?.close()
        session = nil
        onRunningChanged?(false)
        if runtime > 5 { onSessionEnd?(gameId, runtime) }
        if SaveSync.enabled, let game = info?.game, let store, let system = store.system(game.systemId),
           let emu = store.config.emulators[system.emulator] {
            Task.detached(priority: .utility) { SaveSync.push(game: game, system: system, emulator: emu) }
        }

        if restarting, let pending {
            let game = pending.0
            if let store, let system = store.system(pending.1) {
                Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .milliseconds(600))
                    guard let self else { return }
                    // Esc on the curtain in the meantime: back to RetroSlim
                    guard !self.startCancelled else {
                        self.gameScreen = nil
                        NSApp.activate()
                        self.returnToFullscreen()
                        return
                    }
                    self.launch(game, system: system, config: store.config, curtainUp: true)
                }
                return
            }
            gameScreen = nil
            LaunchCurtain.shared.cancel()
        }

        NSApp.activate(ignoringOtherApps: true)
        returnToFullscreen()
        guard !stoppedByUser, status != 0 || crashed else { return }
        // Known harmless RetroArch crash (Vulkan/MoltenVK) when closing the window after playing
        if runtime > 15, tail.contains("mutex lock failed") || tail.contains("Memory leaked in class allocator") { return }

        var message = "Game: \(info?.game.title ?? "–")\n"
        message += crashed ? "The emulator crashed (signal \(status)).\n" : "Exit code: \(status)\n"
        if runtime < 3 { message += "The emulator quit immediately – usually a BIOS or core is missing, or the game format is not supported.\n" }
        if !tail.isEmpty { message += "\nLast output:\n\(tail)" }
        error = LaunchError(title: "\(info?.emulatorName ?? "Emulator") exited with an error", message: message)
    }
}

/// Thread-safe buffer for stderr (max. 64 KB).
final class OutputBuffer: @unchecked Sendable {
    private var data = Data()
    private let lock = NSLock()

    func append(_ chunk: Data) {
        lock.lock(); defer { lock.unlock() }
        data.append(chunk)
        if data.count > 65_536 { data.removeFirst(data.count - 65_536) }
    }

    func tail(lines: Int) -> String {
        lock.lock(); defer { lock.unlock() }
        let text = String(decoding: data, as: UTF8.self)
        return text.split(separator: "\n", omittingEmptySubsequences: true).suffix(lines).joined(separator: "\n")
    }
}
