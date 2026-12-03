import Foundation
import Observation

/// State and actions of the game bar for the running game.
@MainActor @Observable
final class GameSession {
    let game: Game
    let system: SystemConfig
    let emulatorName: String
    /// nil = emulator without remote control (quit only)
    let link: RetroArchLink?

    var paused = false
    var fastForward = false
    var canRewind = false
    var rewinding = false
    @ObservationIgnored private var rewindTask: Task<Void, Never>?
    var fpsVisible: Bool
    var muted = false
    var volume: Double = 0          // dB, 0 = normal
    var slot = 0
    var shaderID: String
    var factor: Int
    var toast: String?
    var hovering = false
    /// Visible area of the bar (with hint) in the window – the window only takes clicks there
    @ObservationIgnored var contentFrame: CGRect = .zero
    /// The game's cheats (loaded in RetroArch) and which are active
    var cheats: [CheatEntry] = []
    var enabledCheats: Set<Int> = []
    /// Position of the cheat pointer in RetroArch (starts at 0 after loading)
    @ObservationIgnored private var cheatPointer = 0
    /// Positions of each cheat in the file RetroArch loaded
    @ObservationIgnored var cheatLayout: CheatLayout?
    @ObservationIgnored var onCheatsChanged: ((Set<Int>) -> Void)?
    /// Button focused with the controller (only when the bar was opened with the PS button)
    var focus: Int?

    @ObservationIgnored var onQuit: () -> Void = {}
    @ObservationIgnored var onRestart: () -> Void = {}
    @ObservationIgnored var onSaveSystemSetting: ((String?, Int?) -> Void)?
    @ObservationIgnored private var toastTask: Task<Void, Never>?

    var canControl: Bool { link != nil }

    init(game: Game, system: SystemConfig, emulatorName: String, link: RetroArchLink?, shaderID: String, factor: Int, fpsVisible: Bool) {
        self.game = game
        self.system = system
        self.emulatorName = emulatorName
        self.link = link
        self.shaderID = shaderID
        self.factor = factor
        self.fpsVisible = fpsVisible
    }

    // MARK: Aktionen

    func togglePause() {
        link?.send("PAUSE_TOGGLE")
        paused.toggle()
        show(paused ? "Paused" : "Resumed")
    }

    func saveState() {
        link?.send("SAVE_STATE")
        show("Saved to slot \(slot)")
    }

    func loadState() {
        link?.send("LOAD_STATE")
        show("Slot \(slot) loaded")
    }

    func changeSlot(_ delta: Int) {
        let target = min(max(slot + delta, 0), 9)
        guard target != slot else { return }
        link?.send(delta > 0 ? "STATE_SLOT_PLUS" : "STATE_SLOT_MINUS", times: abs(target - slot))
        slot = target
        show("Slot \(slot)")
    }

    /// Rewinds a few seconds: RetroArch steps back one granularity per frame while REWIND arrives.
    func rewind() {
        guard canRewind, !rewinding else { return }
        rewinding = true
        show("Rewinding …")
        rewindTask = Task { @MainActor [weak self] in
            for _ in 0..<120 {
                guard let self, !Task.isCancelled else { return }
                self.link?.send("REWIND")
                try? await Task.sleep(nanoseconds: 16_000_000)
            }
            self?.rewinding = false
        }
    }

    func toggleFastForward() {
        link?.send("FAST_FORWARD")
        fastForward.toggle()
        show(fastForward ? "Fast forward on" : "Normal speed")
    }

    func screenshot() {
        link?.send("SCREENSHOT")
        show("Screenshot saved")
    }

    func toggleFullscreen() {
        link?.send("FULLSCREEN_TOGGLE")
    }

    func toggleFPS() {
        link?.send("FPS_TOGGLE")
        fpsVisible.toggle()
    }

    func reset() {
        link?.send("RESET")
        show("Restarted")
    }

    func openMenu() {
        link?.send("MENU_TOGGLE")
    }

    func toggleMute() {
        link?.send("MUTE")
        muted.toggle()
    }

    /// Volume in dB (-30 … 0). RetroArch changes it by 0.5 dB per command.
    func setVolume(_ value: Double) {
        let steps = Int(((value - volume) / 0.5).rounded())
        guard steps != 0 else { return }
        link?.send(steps > 0 ? "VOLUME_UP" : "VOLUME_DOWN", times: abs(steps))
        volume += Double(steps) * 0.5
    }

    /// Switch shader immediately and remember it for this game.
    func setShader(_ preset: ShaderPreset) {
        shaderID = preset.id
        onSaveSystemSetting?(preset.id, nil)
        if let path = preset.fullPath() {
            link?.send("SET_SHADER \(path)")
        } else {
            link?.send("SHADER_TOGGLE")   // older versions: shader off
        }
        show("Shader: \(preset.name)")
    }

    /// Change the internal resolution – takes effect after a quick restart (the game state is kept).
    func setFactor(_ value: Int) {
        guard value != factor else { return }
        factor = value
        onSaveSystemSetting?(nil, value)
        show("Resolution \(value)× – restarting game …")
        onRestart()
    }

    /// Toggle a cheat: move RetroArch's pointer to the cheat, then toggle.
    func toggleCheat(_ cheat: CheatEntry) {
        guard let link, cheats.indices.contains(cheat.index) else { return }
        let count: Int = max(cheatLayout?.total ?? cheats.count, 1)
        for target in cheatLayout?.positions[cheat.index] ?? [cheat.index] {
            let forward = (target - cheatPointer + count) % count
            let backward = (cheatPointer - target + count) % count
            if forward <= backward {
                link.send("CHEAT_INDEX_PLUS", times: forward)
            } else {
                link.send("CHEAT_INDEX_MINUS", times: backward)
            }
            cheatPointer = target
            link.send("CHEAT_TOGGLE")
        }
        if enabledCheats.contains(cheat.index) {
            enabledCheats.remove(cheat.index)
            show("Cheat off: \(cheat.title)")
        } else {
            enabledCheats.insert(cheat.index)
            show("Cheat on: \(cheat.title)")
        }
        onCheatsChanged?(enabledCheats)
    }

    /// Switch on the cheats chosen at launch (without saving the selection again).
    func applyStartCheats(_ indices: Set<Int>) {
        let callback = onCheatsChanged
        onCheatsChanged = nil
        for cheat in cheats where indices.contains(cheat.index) && !enabledCheats.contains(cheat.index) { toggleCheat(cheat) }
        onCheatsChanged = callback
        show(indices.count == 1 ? "1 cheat active" : "\(indices.count) cheats active")
    }

    func disableAllCheats() {
        for cheat in cheats where enabledCheats.contains(cheat.index) { toggleCheat(cheat) }
        show("All cheats off")
    }

    func quit() { onQuit() }

    func show(_ message: String) {
        toast = message
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.8))
            if !Task.isCancelled { self?.toast = nil }
        }
    }

    // MARK: Controller operation of the bar

    /// Order of the buttons for gamepad control.
    var controllerActions: [(String, () -> Void)] {
        var list: [(String, () -> Void)] = []
        if canControl {
            list.append(("Pause", { [weak self] in self?.togglePause() }))
            if canRewind { list.append(("Rewind", { [weak self] in self?.rewind() })) }
            list.append(("Fast forward", { [weak self] in self?.toggleFastForward() }))
            list.append(("Save", { [weak self] in self?.saveState() }))
            list.append(("Load", { [weak self] in self?.loadState() }))
            list.append(("Fullscreen", { [weak self] in self?.toggleFullscreen() }))
        }
        list.append(("Quit", { [weak self] in self?.quit() }))
        return list
    }

    func moveFocus(_ delta: Int) {
        let count = controllerActions.count
        guard count > 0 else { return }
        focus = ((focus ?? 0) + delta + count) % count
    }

    func activateFocus() {
        let actions = controllerActions
        guard let focus, actions.indices.contains(focus) else { return }
        actions[focus].1()
    }
}
