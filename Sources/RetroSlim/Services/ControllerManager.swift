import Foundation
import GameController
import Observation

enum NavEvent {
    case up, down, left, right, confirm, back, details, favorite, nextSystem, previousSystem
}

/// Gamepad-Bedienung (PS4/PS5, Xbox, Switch Pro, MFi).
/// Während ein Spiel läuft, wird im Hintergrund auf die PS-Taste bzw. Share+Options gehört, um das Spiel zu beenden.
@MainActor @Observable
final class ControllerManager {
    var connectedName: String?
    var isPlayStation = false

    @ObservationIgnored var onEvent: ((NavEvent) -> Void)?
    @ObservationIgnored var onQuitRequest: (() -> Void)?
    /// PS-Taste im Spiel (wenn sie nicht direkt beendet): Spielleiste öffnen/schließen
    @ObservationIgnored var onHomeInGame: (() -> Void)?
    /// Steuerung der Spielleiste per Gamepad, solange sie per PS-Taste geöffnet ist
    @ObservationIgnored var onBarEvent: ((NavEvent) -> Void)?
    @ObservationIgnored var barActive: () -> Bool = { false }
    @ObservationIgnored var gameRunning = false {
        didSet { GCController.shouldMonitorBackgroundEvents = gameRunning }
    }
    @ObservationIgnored var quitWithHome = true
    @ObservationIgnored var quitWithShareOptions = true

    @ObservationIgnored private var observers: [NSObjectProtocol] = []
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

        // PS-Taste: Systemgeste (Launchpad) abschalten, damit die App sie bekommt
        if let home = pad.buttonHome {
            home.preferredSystemGestureState = .disabled
            home.pressedChangedHandler = { [weak self] _, _, pressed in
                guard pressed else { return }
                Task { @MainActor in self?.homePressed() }
            }
        }
        // Share + Options gleichzeitig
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
        button.pressedChangedHandler = { [weak self] _, _, pressed in
            guard pressed else { return }
            Task { @MainActor in self?.send(event) }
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
