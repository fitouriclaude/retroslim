import AppKit
import Foundation
import Observation

/// One save state as the slot shelf shows it: RetroArch's preview image and when it was written.
struct StateThumb: Equatable {
    var image: NSImage?
    var date: Date
    static func == (a: StateThumb, b: StateThumb) -> Bool { a.date == b.date && (a.image == nil) == (b.image == nil) }
}

/// State and actions of the game bar for the running game.
@MainActor @Observable
final class GameSession {
    let game: Game
    let system: SystemConfig
    let emulatorName: String
    /// Line in the slim bar (emulators without remote control)
    var barHint: String?
    /// nil = emulator without remote control (quit only)
    let link: RetroArchLink?

    var paused = false
    var fastForward = false
    var canRewind = false
    var fpsVisible: Bool
    var muted = false
    var volume: Double = 0          // dB, 0 = normal
    var slot = 0
    var shaderID: String
    var factor: Int
    var toast: String?
    var hovering = false { didSet { if !hovering { hint = nil } } }
    /// The one control whose name shows above the bar (one at a time, so none lingers)
    var hint: String?
    /// Slot shelf above the bar: pick where to save or what to load (with preview images)
    enum Shelf { case save, load }
    var shelf: Shelf?
    var states: [Int: StateThumb] = [:]
    static let shelfSlots: [Int] = Array(0...5)
    /// Finds this game's save files (set by the launcher; knows the emulator's folders)
    @ObservationIgnored var locateStates: (() -> [SaveStateService.Found])?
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
    /// The bar is being dragged (false = let go) – the controller moves its window
    @ObservationIgnored var onBarDrag: (_ ended: Bool, _ translation: CGSize) -> Void = { _, _ in }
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

    func toggleFastForward() {
        link?.send("FAST_FORWARD")
        fastForward.toggle()
        show(fastForward ? "Fast forward on" : "Normal speed")
    }

    /// ⏪ / ⏩ in the bar, like a player – also while paused: a click moves exactly one frame,
    /// holding steps slowly, then faster, then plays through (normal, then 2×) until the button comes up.
    enum Spool { case rewind, forward }
    var spooling: Spool?
    @ObservationIgnored private var spoolTimer: DispatchSourceTimer?
    @ObservationIgnored private var spoolTask: Task<Void, Never>?
    /// The game was running before the press – it runs again after the release
    @ObservationIgnored private var spoolResumes = false
    /// Pause between single frames while held: slow at first, then easing up to RetroArch's command pace
    static let spoolSteps: [Int] = [400, 260, 190, 140, 110, 90, 75, 60, 50, 50, 50, 50, 50, 50, 50, 50, 50, 50]

    func startSpool(_ kind: Spool) {
        guard spooling == nil, let link else { return }
        spooling = kind
        spoolResumes = !paused
        if !paused { link.send("PAUSE_TOGGLE"); paused = true }
        spoolTimer = Self.spoolTimer(link: link, rewind: false) { [weak self] in
            Task { @MainActor in self?.stopSpool() }
        }
        spoolTask = Task { [weak self] in
            self?.spoolStep(kind)
            for gap in Self.spoolSteps {
                try? await Task.sleep(for: .milliseconds(gap))
                guard !Task.isCancelled else { return }
                self?.spoolStep(kind)
            }
            // still held: play through – rewinding right away (2×), forward first at normal speed, then 2×
            guard !Task.isCancelled, let self else { return }
            self.link?.send("PAUSE_TOGGLE", after: Self.settle)
            self.paused = false
            try? await Task.sleep(for: .milliseconds(Self.settle + 60))
            guard !Task.isCancelled else { return }
            if kind == .rewind {
                self.spoolTimer?.cancel()
                if let link = self.link {
                    self.spoolTimer = Self.spoolTimer(link: link, rewind: true) { [weak self] in
                        Task { @MainActor in self?.stopSpool() }
                    }
                }
                return
            }
            try? await Task.sleep(for: .milliseconds(1000))
            guard !Task.isCancelled, !self.fastForward else { return }
            self.link?.send("FAST_FORWARD")
            self.fastForward = true
        }
    }

    /// A rewind step on a paused game lets RetroArch run 3 frames and pause itself again, and a frame with
    /// REWIND skips its pause key – a pause toggle right after rewinding got lost. So it waits this long (ms).
    static let settle = 150

    /// One frame: RetroArch's frame advance, or one rewind step (both work on a paused game)
    private func spoolStep(_ kind: Spool) {
        link?.send(kind == .rewind ? "REWIND" : "FRAMEADVANCE")
    }

    func stopSpool() {
        guard spooling != nil else { return }
        spoolTask?.cancel()
        spoolTask = nil
        spoolTimer?.cancel()
        spoolTimer = nil
        if fastForward { link?.send("FAST_FORWARD"); fastForward = false }
        let pause = !spoolResumes
        if pause != paused { link?.send("PAUSE_TOGGLE", after: Self.settle); paused = pause }
        spooling = nil
    }

    /// RetroArch rewinds only in frames that saw REWIND (it forgets commands after each frame), so it gets one
    /// more often than frames come. Also watches the mouse: a release we didn't hear about still stops spooling.
    nonisolated private static func spoolTimer(link: RetroArchLink, rewind: Bool, released: @escaping @Sendable () -> Void) -> DispatchSourceTimer {
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "retroslim.spool", qos: .userInteractive))
        timer.schedule(deadline: .now(), repeating: .milliseconds(rewind ? 6 : 50), leeway: .milliseconds(1))
        timer.setEventHandler { [weak timer] in
            if !CGEventSource.buttonState(.combinedSessionState, button: .left) {
                timer?.cancel()   // stops itself even if the session is gone
                released()
                return
            }
            if rewind { link.sendNow("REWIND") }
        }
        timer.resume()
        return timer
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
    /// Touching the volume while muted brings the sound back, like any player.
    func setVolume(_ value: Double) {
        if muted { toggleMute() }
        let steps = Int(((value - volume) / 0.5).rounded())
        guard steps != 0 else { return }
        link?.send(steps > 0 ? "VOLUME_UP" : "VOLUME_DOWN", times: abs(steps))
        volume += Double(steps) * 0.5
    }

    /// The volume as RetroArch shows it on screen: its bar and percent are the linear gain (-6 dB = 50 %).
    static let quietestGain = pow(10, -30.0 / 20)
    var volumeGain: Double {
        get { pow(10, volume / 20) }
        set { setVolume(20 * log10(min(max(newValue, Self.quietestGain), 1))) }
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

    // MARK: Slot shelf

    func toggleShelf(_ mode: Shelf) {
        if shelf == mode { shelf = nil; return }
        refreshStates()
        shelf = mode
    }

    /// Saves into / loads from the chosen slot and closes the shelf.
    func useSlot(_ target: Int) {
        guard let mode = shelf else { return }
        if target != slot {
            link?.send(target > slot ? "STATE_SLOT_PLUS" : "STATE_SLOT_MINUS", times: abs(target - slot))
            slot = target
        }
        shelf = nil
        switch mode {
        case .save:
            saveState()
            // RetroArch writes the preview a moment after the state
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(1.2))
                self?.refreshStates()
            }
        case .load:
            guard states[target] != nil else { show("Slot \(target) is empty"); return }
            loadState()
        }
    }

    func refreshStates() {
        guard let found = locateStates?() else { return }
        var result: [Int: StateThumb] = [:]
        var images: [Int: URL] = [:]
        for item in found where item.isState && !item.suffix.contains("auto") {
            let core: String = item.suffix.replacingOccurrences(of: ".png", with: "")
            let number: Int = core == "state" ? 0 : Int(core.dropFirst(5)) ?? -1
            guard Self.shelfSlots.contains(number) else { continue }
            if item.suffix.hasSuffix(".png") {
                images[number] = item.url
            } else {
                let date: Date = (try? item.url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
                result[number] = StateThumb(image: nil, date: date)
            }
        }
        for (number, url) in images where result[number] != nil {
            result[number]?.image = NSImage(contentsOf: url)
        }
        states = result
    }

    func show(_ message: String, for seconds: Double = 1.8) {
        toast = message
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled { self?.toast = nil }
        }
    }

    // MARK: Controller operation of the bar

    /// Order of the buttons for gamepad control.
    var controllerActions: [(String, () -> Void)] {
        var list: [(String, () -> Void)] = []
        if canControl {
            list.append(("Pause", { [weak self] in self?.togglePause() }))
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
