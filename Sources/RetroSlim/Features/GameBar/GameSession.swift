import Foundation
import Observation

/// Zustand und Aktionen der Spielleiste für das laufende Spiel.
@MainActor @Observable
final class GameSession {
    let game: Game
    let system: SystemConfig
    let emulatorName: String
    /// nil = Emulator ohne Fernsteuerung (nur Beenden möglich)
    let link: RetroArchLink?

    var paused = false
    var fastForward = false
    var fpsVisible: Bool
    var muted = false
    var volume: Double = 0          // dB, 0 = normal
    var slot = 0
    var shaderID: String
    var factor: Int
    var toast: String?
    var hovering = false
    /// Sichtbarer Bereich der Leiste (mit Hinweis) im Fenster – nur dort nimmt das Fenster Klicks an
    @ObservationIgnored var contentFrame: CGRect = .zero
    /// Cheats des Spiels (in RetroArch geladen) und welche gerade aktiv sind
    var cheats: [CheatEntry] = []
    var enabledCheats: Set<Int> = []
    /// Position des Cheat-Zeigers in RetroArch (beginnt nach dem Laden bei 0)
    @ObservationIgnored private var cheatPointer = 0
    @ObservationIgnored var onCheatsChanged: ((Set<Int>) -> Void)?
    /// Mit dem Controller fokussierter Knopf (nur wenn die Leiste per PS-Taste geöffnet wurde)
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
        show(paused ? "Pausiert" : "Weiter geht’s")
    }

    func saveState() {
        link?.send("SAVE_STATE")
        show("Gespeichert in Slot \(slot)")
    }

    func loadState() {
        link?.send("LOAD_STATE")
        show("Slot \(slot) geladen")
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
        show(fastForward ? "Vorspulen an" : "Normale Geschwindigkeit")
    }

    func screenshot() {
        link?.send("SCREENSHOT")
        show("Bildschirmfoto gespeichert")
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
        show("Neu gestartet")
    }

    func openMenu() {
        link?.send("MENU_TOGGLE")
    }

    func toggleMute() {
        link?.send("MUTE")
        muted.toggle()
    }

    /// Lautstärke in dB (-30 … 0). RetroArch ändert pro Befehl um 0,5 dB.
    func setVolume(_ value: Double) {
        let steps = Int(((value - volume) / 0.5).rounded())
        guard steps != 0 else { return }
        link?.send(steps > 0 ? "VOLUME_UP" : "VOLUME_DOWN", times: abs(steps))
        volume += Double(steps) * 0.5
    }

    /// Shader sofort wechseln und für dieses System merken.
    func setShader(_ preset: ShaderPreset) {
        shaderID = preset.id
        onSaveSystemSetting?(preset.id, nil)
        if let path = preset.fullPath() {
            link?.send("SET_SHADER \(path)")
        } else {
            link?.send("SHADER_TOGGLE")   // ältere Versionen: Shader aus
        }
        show("Shader: \(preset.name)")
    }

    /// Interne Auflösung ändern – wirkt nach einem kurzen Neustart (Spielstand bleibt erhalten).
    func setFactor(_ value: Int) {
        guard value != factor else { return }
        factor = value
        onSaveSystemSetting?(nil, value)
        show("Auflösung \(value)× – Spiel startet neu …")
        onRestart()
    }

    /// Cheat ein- oder ausschalten: Zeiger in RetroArch auf den Cheat bewegen, dann umschalten.
    func toggleCheat(_ cheat: CheatEntry) {
        guard let link, cheats.indices.contains(cheat.index) else { return }
        let count = cheats.count
        let forward = (cheat.index - cheatPointer + count) % count
        let backward = (cheatPointer - cheat.index + count) % count
        if forward <= backward {
            link.send("CHEAT_INDEX_PLUS", times: forward)
        } else {
            link.send("CHEAT_INDEX_MINUS", times: backward)
        }
        cheatPointer = cheat.index
        link.send("CHEAT_TOGGLE")
        if enabledCheats.contains(cheat.index) {
            enabledCheats.remove(cheat.index)
            show("Cheat aus: \(cheat.title)")
        } else {
            enabledCheats.insert(cheat.index)
            show("Cheat an: \(cheat.title)")
        }
        onCheatsChanged?(enabledCheats)
    }

    /// Beim Start gewählte Cheats einschalten (ohne die Auswahl erneut zu speichern).
    func applyStartCheats(_ indices: Set<Int>) {
        let callback = onCheatsChanged
        onCheatsChanged = nil
        for cheat in cheats where indices.contains(cheat.index) && !enabledCheats.contains(cheat.index) { toggleCheat(cheat) }
        onCheatsChanged = callback
        show(indices.count == 1 ? "1 Cheat aktiv" : "\(indices.count) Cheats aktiv")
    }

    func disableAllCheats() {
        for cheat in cheats where enabledCheats.contains(cheat.index) { toggleCheat(cheat) }
        show("Alle Cheats aus")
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

    // MARK: Controller-Bedienung der Leiste

    /// Reihenfolge der Knöpfe für die Steuerung mit dem Gamepad.
    var controllerActions: [(String, () -> Void)] {
        var list: [(String, () -> Void)] = []
        if canControl {
            list.append(("Pause", { [weak self] in self?.togglePause() }))
            list.append(("Vorspulen", { [weak self] in self?.toggleFastForward() }))
            list.append(("Speichern", { [weak self] in self?.saveState() }))
            list.append(("Laden", { [weak self] in self?.loadState() }))
            list.append(("Vollbild", { [weak self] in self?.toggleFullscreen() }))
        }
        list.append(("Beenden", { [weak self] in self?.quit() }))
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
