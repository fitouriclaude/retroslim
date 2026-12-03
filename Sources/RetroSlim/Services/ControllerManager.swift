import Foundation
import GameController
import Observation

enum NavEvent {
    case up, down, left, right, confirm, back, details, favorite, nextSystem, previousSystem
}

/// Gamepad control (PS4/PS5, Xbox, Switch Pro, MFi).
/// While a game runs, the PS button or Share+Options is watched in the background to quit the game.
@MainActor @Observable
final class ControllerManager {
    var connectedName: String?
    var isPlayStation = false

    @ObservationIgnored var onEvent: ((NavEvent) -> Void)?
    @ObservationIgnored var onQuitRequest: (() -> Void)?
    /// PS button in game (when it doesn't quit directly): open/close the game bar
    @ObservationIgnored var onHomeInGame: (() -> Void)?
    /// Gamepad control of the game bar while it's open via the PS button
    @ObservationIgnored var onBarEvent: ((NavEvent) -> Void)?
    @ObservationIgnored var barActive: () -> Bool = { false }
    @ObservationIgnored var gameRunning = false {
        didSet { GCController.shouldMonitorBackgroundEvents = gameRunning }
    }
    @ObservationIgnored var quitWithHome = true
    @ObservationIgnored var quitWithShareOptions = true

    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var repeatTask: Task<Void, Never>?

    // MARK: Focus on the home page (rows of game tiles, moved with the D-pad)
    /// Game that has the controller focus on the home page
    var focusedID: String?
    @ObservationIgnored private(set) var focusRows: [[Game]] = []
    @ObservationIgnored private var focusRow = 0
    @ObservationIgnored private var focusColumn = 0

    func setFocusRows(_ rows: [[Game]]) {
        focusRows = rows.filter { !$0.isEmpty }
        guard let id = focusedID else { return }
        if let r = focusRows.firstIndex(where: { $0.contains { $0.id == id } }) {
            focusRow = r
            focusColumn = focusRows[r].firstIndex { $0.id == id } ?? 0
        } else {
            focusedID = nil
        }
    }

    var focusedGame: Game? {
        guard let id = focusedID else { return nil }
        for row in focusRows { if let game = row.first(where: { $0.id == id }) { return game } }
        return nil
    }

    /// Moves the home focus; returns false if there is nothing to focus.
    @discardableResult
    func moveFocus(dx: Int, dy: Int) -> Bool {
        guard !focusRows.isEmpty else { return false }
        guard focusedID != nil else {
            focusRow = 0; focusColumn = 0
            focusedID = focusRows[0][0].id
            return true
        }
        focusRow = min(max(focusRow + dy, 0), focusRows.count - 1)
        focusColumn = min(max(focusColumn + dx, 0), focusRows[focusRow].count - 1)
        focusedID = focusRows[focusRow][focusColumn].id
        return true
    }

    func clearFocus() { focusedID = nil }
    @ObservationIgnored private var lastQuit = Date.distantPast

    init() {
        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: .GCControllerDidConnect, object: nil, queue: .main) { [weak self] note in
            guard let controller = note.object as? GCController else { return }
            Task { @MainActor in self?.attach(controller) }
        })
        observers.append(nc.addObserver(forName: .GCControllerDidDisconnect, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.refreshName() }
        })
        GCController.startWirelessControllerDiscovery {}
        for controller in GCController.controllers() { attach(controller) }
    }

    private func refreshName() {
        let first = GCController.controllers().first
        connectedName = first.map { $0.vendorName ?? "Controller" }
        isPlayStation = first.map(Self.isPlayStation) ?? false
    }

    private static func isPlayStation(_ controller: GCController) -> Bool {
        if controller.extendedGamepad is GCDualShockGamepad || controller.extendedGamepad is GCDualSenseGamepad { return true }
        let name = (controller.vendorName ?? "").lowercased()
        return name.contains("dualshock") || name.contains("dualsense") || name.contains("wireless controller") || name.contains("ps4") || name.contains("ps5")
    }

    private func attach(_ controller: GCController) {
        refreshName()
        guard let pad = controller.extendedGamepad else { return }
        bind(pad.dpad.up, .up); bind(pad.dpad.down, .down)
        bind(pad.dpad.left, .left); bind(pad.dpad.right, .right)
        bind(pad.leftThumbstick.up, .up); bind(pad.leftThumbstick.down, .down)
        bind(pad.leftThumbstick.left, .left); bind(pad.leftThumbstick.right, .right)
        bind(pad.buttonA, .confirm)          // Kreuz
        bind(pad.buttonB, .back)             // Kreis
        bind(pad.buttonY, .details)          // Dreieck
        bind(pad.buttonX, .favorite)         // Quadrat
        bind(pad.rightShoulder, .nextSystem)
        bind(pad.leftShoulder, .previousSystem)

        // PS button: switch off the system gesture (Launchpad) so the app gets it
        if let home = pad.buttonHome {
            home.preferredSystemGestureState = .disabled
            home.pressedChangedHandler = { [weak self] _, _, pressed in
                guard pressed else { return }
                Task { @MainActor in self?.homePressed() }
            }
        }
        // Share + Options together
        let combo: GCControllerButtonValueChangedHandler = { [weak self, weak pad] _, _, pressed in
            guard pressed, let pad, pad.buttonMenu.isPressed, pad.buttonOptions?.isPressed == true else { return }
            Task { @MainActor in self?.comboPressed() }
        }
        pad.buttonMenu.pressedChangedHandler = { [weak self, weak pad] button, value, pressed in
            combo(button, value, pressed)
            guard pressed, pad?.buttonOptions?.isPressed != true else { return }
            Task { @MainActor in self?.send(.confirm) }
        }
        pad.buttonOptions?.pressedChangedHandler = combo
    }

    private func bind(_ button: GCControllerButtonInput, _ event: NavEvent) {
        let repeats: Bool = [.up, .down, .left, .right].contains(event)
        button.pressedChangedHandler = { [weak self] _, _, pressed in
            Task { @MainActor in
                guard let self else { return }
                if repeats { self.repeatTask?.cancel(); self.repeatTask = nil }
                guard pressed else { return }
                self.send(event)
                // Holding a direction keeps moving: after 0.4 s, then every 0.11 s
                if repeats {
                    self.repeatTask = Task { @MainActor [weak self] in
                        try? await Task.sleep(nanoseconds: 400_000_000)
                        while !Task.isCancelled {
                            self?.send(event)
                            try? await Task.sleep(nanoseconds: 110_000_000)
                        }
                    }
                }
            }
        }
    }

    private func send(_ event: NavEvent) {
        if gameRunning {
            if barActive() { onBarEvent?(event) }
            return
        }
        onEvent?(event)
    }

    private func homePressed() {
        guard gameRunning else { return }
        if quitWithHome { requestQuit() } else { onHomeInGame?() }
    }

    private func comboPressed() {
        guard gameRunning, quitWithShareOptions else { return }
        requestQuit()
    }

    private func requestQuit() {
        guard Date().timeIntervalSince(lastQuit) > 2 else { return }
        lastQuit = Date()
        onQuitRequest?()
    }
}
