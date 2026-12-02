import AppKit
import Foundation
import Observation

struct LaunchError: Identifiable {
    let id = UUID()
    let title: String
    let message: String
    /// Optional: Emulator, der fehlt (für den Button „Jetzt einrichten“).
    var missingEmulator: String?
}

struct RunningGame {
    let game: Game
    let emulatorName: String
    let started: Date
}

/// Startet Emulatoren als Kindprozess, überwacht sie, zeigt die Spielleiste und beendet sauber.
@MainActor @Observable
final class EmulatorLauncher {
    var running: RunningGame?
    var error: LaunchError?
    var notice: String?
    var session: GameSession?

    /// Wird nach jeder Sitzung aufgerufen (Spiel-ID, Dauer in Sekunden).
    @ObservationIgnored var onSessionEnd: ((String, TimeInterval) -> Void)?
    /// Wird beim Start/Ende aufgerufen (für Controller-Überwachung im Hintergrund).
    @ObservationIgnored var onRunningChanged: ((Bool) -> Void)?
    /// Zugriff auf die Konfiguration (für Neustarts und gemerkte Einstellungen).
    @ObservationIgnored weak var store: ConfigStore?
    let gameBar = GameBarController()

    @ObservationIgnored private var process: Process?
    @ObservationIgnored private var stoppedByUser = false
    @ObservationIgnored private var relaunch: (Game, String)?

    @ObservationIgnored private var preparing = false

    func launch(_ game: Game, system: SystemConfig, config: AppConfig) {
        guard !preparing else { return }
        // Cheats bei Bedarf einmalig aus der Datenbank holen (höchstens ein paar Sekunden warten)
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

    private func launchNow(_ game: Game, system: SystemConfig, config: AppConfig) {
        guard running == nil else {
            error = LaunchError(title: "Es läuft bereits ein Spiel",
                                message: "Beende zuerst \(running?.game.title ?? "das laufende Spiel") (PS-Taste → Beenden oder Share + Options).")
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
            // N64 mit installiertem HD-Texturpaket: GLideN64 (lädt HD-Texturen) mit OpenGL statt ParaLLEl-RDP.
            // Der offizielle Core zeigt mit GLideN64 auf dem Mac nur Schwarz – deshalb der mitgelieferte, korrigierte Core.
            if system.id == "n64", system.core == "mupen64plus_next",
               let hdCore = Self.n64HDCore,
               let coreIndex = arguments.firstIndex(where: { $0.hasSuffix("/mupen64plus_next_libretro.dylib") }),
               TextureService.installedPack(for: game, emulator: "mupen64plus", config: config) != nil {
                arguments[coreIndex] = hdCore.path
                patches += Self.n64HDPatches(factor: config.factor(for: system))
                hdNote = Self.n64HDCacheExists(game: game, config: config)
                    ? "HD-Texturen aktiv"
                    : "HD-Texturen werden beim ersten Start vorbereitet – das dauert einmalig etwas"
            }
            let warnings = plan.warnings + IniPatcher.apply(patches)
            var cheats: CheatFile?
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
            self.error = LaunchError(title: "Start nicht möglich", message: error.localizedDescription,
                                     missingEmulator: emulatorMissing ? system.emulator : nil)
        }
    }

    /// Mitgelieferter N64-Core mit GLideN64-Fix für macOS (scripts/build-n64core.sh, libretro/mupen64plus-libretro-nx#664).
    static var n64HDCore: URL? {
        guard let url = Bundle.main.resourceURL?.appendingPathComponent("cores/mupen64plus_next_hd_libretro.dylib"),
              FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
    }

    /// Fertiger HD-Texturcache (.hts) vorhanden? Ohne ihn baut GLideN64 ihn beim ersten Start aus den PNG-Dateien.
    static func n64HDCacheExists(game: Game, config: AppConfig) -> Bool {
        let cache = URL(fileURLWithPath: config.biosDir.expandingTilde).appendingPathComponent("Mupen64plus/cache")
        let files = (try? FileManager.default.contentsOfDirectory(atPath: cache.path)) ?? []
        return files.contains { $0.lowercased().hasSuffix(".hts") }
    }

    /// Einstellungen für N64-Spiele mit HD-Texturen: GLideN64 statt ParaLLEl-RDP, OpenGL-Treiber nur für den Core.
    /// Die Grundeinstellungen des Systems (basePatches) stellen bei jedem normalen Start wieder ParaLLEl-RDP ein.
    static func n64HDPatches(factor: Int) -> [IniPatch] {
        let dir = "~/Library/Application Support/RetroArch/config/Mupen64Plus-Next".expandingTilde
        let opt = dir + "/Mupen64Plus-Next.opt", cfg = dir + "/Mupen64Plus-Next.cfg"
        let options: [(String, String)] = [
            ("mupen64plus-rdp-plugin", "gliden64"),
            ("mupen64plus-txHiresEnable", "True"),
            ("mupen64plus-txHiresFullAlphaChannel", "True"),
            ("mupen64plus-EnableTextureCache", "True"),
            // Paket einmal in eine .hts-Datei umwandeln und danach bei Bedarf nachladen (statt 1 GB+ PNG bei jedem Start)
            ("mupen64plus-EnableEnhancedHighResStorage", "True"),
            ("mupen64plus-txCacheCompression", "True"),
            ("mupen64plus-ThreadedRenderer", "False"),
            ("mupen64plus-EnableNativeResFactor", String(max(1, min(factor, 8)))),
        ]
        return options.map { IniPatch(file: opt, section: "", key: $0.0, value: "\"\($0.1)\"", create: true, remove: nil) }
            + [IniPatch(file: cfg, section: "", key: "video_driver", value: "\"glcore\"", create: true, remove: nil)]
    }

    /// Spielleiste mit Fernsteuerung (bei RetroArch) einrichten.
    private func startSession(game: Game, system: SystemConfig, config: AppConfig, emulatorName: String, cheats: CheatFile?) {
        let window = config.gameWindow
        let canControl = config.emulators[system.emulator]?.control == "retroarch"
        let link = canControl ? RetroArchLink(port: window.retroarchPort) : nil
        let session = GameSession(game: game, system: system, emulatorName: emulatorName, link: link,
                                  shaderID: config.shaderID(for: system), factor: config.factor(for: system),
                                  fpsVisible: window.showFPS)
        if let cheats, link != nil {
            session.cheats = cheats.cheats
            // Gewählte Cheats erst einschalten, wenn das Spiel läuft – beim Laden angewendet
            // bleibt bei manchen Spielen das Bild schwarz.
            let wanted = CheatService.enabled(for: game).filter { $0 < cheats.entries.count }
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
        let systemId = system.id
        session.onSaveSystemSetting = { [weak self] shader, factor in
            guard let store = self?.store, let index = store.config.systems.firstIndex(where: { $0.id == systemId }) else { return }
            if let shader { store.config.systems[index].shader = shader }
            if let factor { store.config.systems[index].factor = factor }
            store.save()
        }
        self.session = session
        if window.showGameBar { gameBar.attach(session) }
    }

    /// Fenstergröße für Spielfenster: 4:3, ca. 80 % der Bildschirmhöhe, mittig.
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
        // RetroArch zählt von oben
        let y = (screen.frame.maxY - (visible.midY + height / 2)).rounded()
        return ["winX": String(Int(x)), "winY": String(Int(y)), "winW": String(Int(width)), "winH": String(Int(height))]
    }

    /// PS-Taste: Spielleiste öffnen/schließen.
    func toggleGameBar() {
        guard session != nil else { return }
        gameBar.toggleFromController()
    }

    /// Beendet das Spiel sauber, damit Spielstände gesichert werden. Notfalls hart.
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

    /// Spiel beenden und mit aktuellen Einstellungen neu starten (Spielstand wird automatisch fortgesetzt).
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
        // Bekannter harmloser Absturz von RetroArch (Vulkan/MoltenVK) beim Schließen des Fensters nach dem Spielen
        if runtime > 15, tail.contains("mutex lock failed") || tail.contains("Memory leaked in class allocator") { return }

        var message = "Spiel: \(info?.game.title ?? "–")\n"
        message += crashed ? "Der Emulator ist abgestürzt (Signal \(status)).\n" : "Exit-Code: \(status)\n"
        if runtime < 3 { message += "Der Emulator hat sich sofort beendet – oft fehlen BIOS, Core oder das Spielformat wird nicht unterstützt.\n" }
        if !tail.isEmpty { message += "\nLetzte Ausgabe:\n\(tail)" }
        error = LaunchError(title: "\(info?.emulatorName ?? "Emulator") wurde mit Fehler beendet", message: message)
    }
}

/// Thread-sicherer Puffer für stderr (max. 64 KB).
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
