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

    @ObservationIgnored private var preparing = false

    func launch(_ game: Game, system: SystemConfig, config: AppConfig) {
        guard !preparing else { return }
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

    private func launchNow(_ game: Game, system baseSystem: SystemConfig, config: AppConfig) {
        let system = GameOverrides.apply(to: baseSystem, game: game)
        if SaveSync.enabled, let emu = config.emulators[system.emulator] { SaveSync.pull(game: game, system: system, emulator: emu) }
        guard running == nil else {
            error = LaunchError(title: "A game is already running",
                                message: "Quit \(running?.game.title ?? "the running game") first (PS button → Quit, or Share + Options).")
            return
        }
        do {
            let plan = try LaunchPlanner.plan(game: game, system: system, config: config, extra: Self.windowGeometry())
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
            p.currentDirectoryURL = game.url.deletingLastPathComponent()
            p.environment = ProcessInfo.processInfo.environment.merging(plan.environment) { _, new in new }
            p.standardOutput = FileHandle.nullDevice

            let errPipe = Pipe()
            p.standardError = errPipe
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
            if let hdNote { session?.show(hdNote) }
        } catch {
            let emulatorMissing = config.emulators[system.emulator].map { LaunchPlanner.executable(inApp: $0.path) == nil } ?? false
            self.error = LaunchError(title: "Can’t launch", message: error.localizedDescription,
                                     missingEmulator: emulatorMissing ? system.emulator : nil)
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
        session.onQuit = { [weak self] in self?.stop() }
        session.onRestart = { [weak self] in self?.restart() }
        // Changes in the game bar are remembered for this game only
        let gameId = game.id
        session.onSaveSystemSetting = { shader, factor in GameOverrides.set(gameId, shader: shader, factor: factor) }
        session.canRewind = canControl && Rewind.systems.contains(system.id)
        self.session = session
        if window.showGameBar { gameBar.attach(session) }
    }

    /// Window size for game windows: 4:3, about 80 % of the screen height, centered.
    static func windowGeometry() -> [String: String] {
        guard let screen = NSScreen.main else { return [:] }
        let visible = screen.visibleFrame
        var height = (visible.height * 0.82).rounded()
        var width = (height * 4 / 3).rounded()
        if width > visible.width * 0.92 {
            width = (visible.width * 0.92).rounded()
            height = (width * 3 / 4).rounded()
        }
        let x = (visible.midX - width / 2).rounded()
        // RetroArch counts from the top
        let y = (screen.frame.maxY - (visible.midY + height / 2)).rounded()
        return ["winX": String(Int(x)), "winY": String(Int(y)), "winW": String(Int(width)), "winH": String(Int(height))]
    }

    /// PS button: open/close the game bar.
    func toggleGameBar() {
        guard session != nil else { return }
        gameBar.toggleFromController()
    }

    /// Quits the game cleanly so saves are written. Forcefully if needed.
    func stop() {
        guard let p = process, p.isRunning else { return }
        stoppedByUser = true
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

    /// Quit the game and relaunch it with the current settings (the game state resumes automatically).
    func restart() {
        guard let running else { return }
        relaunch = (running.game, running.game.systemId)
        stop()
    }

    private func finished(gameId: String, status: Int32, crashed: Bool, tail: String, runtime: TimeInterval) {
        let info = running
        running = nil
        process = nil
        gameBar.detach()
        session?.link?.close()
        session = nil
        onRunningChanged?(false)
        if runtime > 5 { onSessionEnd?(gameId, runtime) }
        if SaveSync.enabled, let game = info?.game, let store, let system = store.system(game.systemId),
           let emu = store.config.emulators[system.emulator] {
            Task.detached(priority: .utility) { SaveSync.push(game: game, system: system, emulator: emu) }
        }

        if let pending = relaunch {
            relaunch = nil
            let game = pending.0
            if let store, let system = store.system(pending.1) {
                Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .milliseconds(600))
                    self?.launch(game, system: system, config: store.config)
                }
                return
            }
        }

        NSApp.activate(ignoringOtherApps: true)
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
