import AppKit
import CoreHaptics
import Foundation
import GameController
import Observation

enum NavEvent {
    case up, down, left, right, confirm, back, details, favorite, nextSystem, previousSystem
    /// L2/R2: previous/next letter in long game lists
    case previousLetter, nextLetter
    /// Options/Menu/+ button: search with the on-screen keyboard
    case search
}

/// Controller family – decides glyphs, layout and emulator presets.
enum PadFamily: String {
    case playstation, xbox, nintendo, generic

    var label: String {
        switch self {
        case .playstation: return "PlayStation"
        case .xbox: return "Xbox"
        case .nintendo: return "Nintendo"
        case .generic: return "Gamepad"
        }
    }

    var icon: String {
        switch self {
        case .playstation: return "playstation.logo"
        case .xbox: return "xbox.logo"
        default: return "gamecontroller.fill"
        }
    }
}

/// Symbols and names of the buttons as printed on the connected controller.
struct PadGlyphs: Equatable {
    var confirm: String, back: String, play: String, favorite: String
    var previous: String, next: String, menu: String, home: String
    var previousLabel: String, nextLabel: String, homeLabel: String, confirmLabel: String, backLabel: String

    static func fallback(_ family: PadFamily) -> PadGlyphs {
        switch family {
        case .playstation:
            return PadGlyphs(confirm: "xmark.circle", back: "circle.circle", play: "triangle.circle", favorite: "square.circle",
                             previous: "l1.rectangle.roundedbottom", next: "r1.rectangle.roundedbottom", menu: "line.3.horizontal.circle",
                             home: "playstation.logo", previousLabel: "L1", nextLabel: "R1", homeLabel: "PS", confirmLabel: "Cross", backLabel: "Circle")
        case .nintendo:
            return PadGlyphs(confirm: "a.circle", back: "b.circle", play: "x.circle", favorite: "y.circle",
                             previous: "l.rectangle.roundedbottom", next: "r.rectangle.roundedbottom", menu: "plus.circle",
                             home: "house.circle", previousLabel: "L", nextLabel: "R", homeLabel: "Home", confirmLabel: "A", backLabel: "B")
        case .xbox, .generic:
            return PadGlyphs(confirm: "a.circle", back: "b.circle", play: "y.circle", favorite: "x.circle",
                             previous: "lb.rectangle.roundedbottom", next: "rb.rectangle.roundedbottom", menu: "line.3.horizontal.circle",
                             home: family == .xbox ? "xbox.logo" : "house.circle", previousLabel: "LB", nextLabel: "RB",
                             homeLabel: family == .xbox ? "Xbox" : "Home", confirmLabel: "A", backLabel: "B")
        }
    }
}

/// A connected controller as shown in the controller management.
struct PadInfo: Identifiable, Equatable {
    let id: String
    var name: String
    var family: PadFamily
    var kind: String
    var battery: Float?
    var charging: Bool
    var player: Int
    var hasLight: Bool
    var hasHaptics: Bool
    var viaHID: Bool
}

/// Controller management: every controller macOS knows (PlayStation 4/5, Xbox One/Series, Switch Pro, Joy-Con,
/// MFi, many 8BitDo) through GameController, plus generic USB/Bluetooth pads through IOKit HID with the
/// SDL GameControllerDB mappings (`HIDGamepads`). Glyphs, layout (Nintendo: A confirms) and emulator presets
/// follow the controller in use automatically.
@MainActor @Observable
final class ControllerManager {
    var connectedName: String?
    var pads: [PadInfo] = []
    /// Family and glyphs of the controller used last
    var family: PadFamily = .playstation
    var glyphs: PadGlyphs = .fallback(.playstation)

    // Button test (controller management)
    var testing = false
    var testState: [String: Float] = [:]
    var testSticks: [String: CGPoint] = [:]
    var testOrder: [String] = []

    @ObservationIgnored var onEvent: ((NavEvent) -> Void)?
    @ObservationIgnored var onQuitRequest: (() -> Void)?
    @ObservationIgnored var onHomeInGame: (() -> Void)?
    @ObservationIgnored var onBarEvent: ((NavEvent) -> Void)?
    @ObservationIgnored var barActive: () -> Bool = { false }
    @ObservationIgnored var gameRunning = false {
        didSet { GCController.shouldMonitorBackgroundEvents = gameRunning }
    }
    @ObservationIgnored var quitWithHome = true
    @ObservationIgnored var quitWithShareOptions = true

    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var repeatTask: Task<Void, Never>?
    @ObservationIgnored private var dpadDir: NavEvent?
    @ObservationIgnored private var stickDir: NavEvent?
    @ObservationIgnored private var heldDir: NavEvent?
    @ObservationIgnored private var lastQuit = Date.distantPast
    @ObservationIgnored private var lastBack = Date.distantPast
    @ObservationIgnored private var padGlyphs: [String: (PadFamily, PadGlyphs, String)] = [:]
    @ObservationIgnored private var activeID: String?
    /// One haptic engine per controller, kept while it's connected (a new engine per menu step was costly)
    @ObservationIgnored private var hapticEngines: [String: CHHapticEngine] = [:]
    @ObservationIgnored private(set) var hid: HIDGamepads?

    // MARK: Settings (UserDefaults)

    /// Nintendo controllers: the button labeled A confirms (like on the Switch)
    static var nintendoConfirmA: Bool {
        get { UserDefaults.standard.object(forKey: "nintendoConfirmA") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "nintendoConfirmA") }
    }
    /// 0 precise, 1 normal, 2 fast
    static var stickSpeed: Int {
        get { UserDefaults.standard.object(forKey: "stickSpeed") as? Int ?? 1 }
        set { UserDefaults.standard.set(newValue, forKey: "stickSpeed") }
    }
    static var navHaptics: Bool {
        get { UserDefaults.standard.bool(forKey: "navHaptics") }
        set { UserDefaults.standard.set(newValue, forKey: "navHaptics") }
    }
    /// SDL name of the active controller for emulators that bind a device by name (Dolphin)
    nonisolated static var sdlName: String { UserDefaults.standard.string(forKey: "padSDLName") ?? "PS4 Controller" }


    // MARK: Setup

    init() {
        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: .GCControllerDidConnect, object: nil, queue: .main) { [weak self] note in
            guard let controller = note.object as? GCController else { return }
            Task { @MainActor in self?.attach(controller) }
        })
        observers.append(nc.addObserver(forName: .GCControllerDidDisconnect, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        })
        GCController.startWirelessControllerDiscovery {}
        for controller in GCController.controllers() { attach(controller) }
        hid = HIDGamepads(manager: self)
        // Battery levels change slowly – refresh now and then
        Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 30_000_000_000)
                guard let self else { return }
                self.refresh()
            }
        }
    }

    private static func key(_ c: GCController) -> String { "gc-" + String(UInt(bitPattern: ObjectIdentifier(c).hashValue)) }

    /// Refreshes the list of connected controllers (GameController + HID).
    func refresh() {
        var list: [PadInfo] = []
        for (i, c) in GCController.controllers().enumerated() where c.extendedGamepad != nil {
            let family = Self.family(of: c)
            list.append(PadInfo(id: Self.key(c), name: c.vendorName ?? family.label, family: family, kind: c.productCategory,
                                battery: c.battery.map { $0.batteryLevel }, charging: c.battery?.batteryState == .charging,
                                player: i + 1, hasLight: c.light != nil, hasHaptics: c.haptics != nil, viaHID: false))
        }
        for pad in hid?.pads ?? [] {
            list.append(PadInfo(id: pad.id, name: pad.name, family: pad.family, kind: pad.mapped ? "USB / Bluetooth (GameControllerDB)" : "USB / Bluetooth (standard layout)",
                                battery: nil, charging: false, player: list.count + 1, hasLight: false, hasHaptics: false, viaHID: true))
        }
        if pads != list { pads = list }
        let name: String? = list.first?.name
        if connectedName != name { connectedName = name }
        if list.isEmpty == false, activeID == nil || !list.contains(where: { $0.id == activeID }) { setActive(list[0].id) }
    }

    nonisolated static func family(of c: GCController) -> PadFamily {
        if c.extendedGamepad is GCDualShockGamepad || c.extendedGamepad is GCDualSenseGamepad { return .playstation }
        if c.extendedGamepad is GCXboxGamepad { return .xbox }
        return family(name: c.productCategory + " " + (c.vendorName ?? ""))
    }

    nonisolated static func family(name: String) -> PadFamily {
        let s = name.lowercased()
        if ["dualshock", "dualsense", "playstation", "ps3", "ps4", "ps5", "sony"].contains(where: { s.contains($0) }) { return .playstation }
        if ["xbox", "xinput", "microsoft"].contains(where: { s.contains($0) }) { return .xbox }
        if ["switch", "joy-con", "nintendo", "pro controller", "snes", "nes ", "gamecube", "wii"].contains(where: { s.contains($0) }) { return .nintendo }
        return .generic
    }

    /// SDL device name (Dolphin binds controllers by this name)
    nonisolated static func sdlName(for c: GCController, family: PadFamily) -> String {
        let s = (c.productCategory + " " + (c.vendorName ?? "")).lowercased()
        switch family {
        case .playstation: return c.extendedGamepad is GCDualSenseGamepad || s.contains("dualsense") ? "PS5 Controller" : "PS4 Controller"
        case .xbox: return s.contains("series") ? "Xbox Series X Controller" : "Xbox One Controller"
        case .nintendo:
            if s.contains("joy-con") { return "Nintendo Switch Joy-Con (L/R)" }
            return "Nintendo Switch Pro Controller"
        case .generic: return c.vendorName ?? "Controller"
        }
    }

    private func attach(_ c: GCController) {
        guard let pad = c.extendedGamepad else { refresh(); return }
        let id = Self.key(c)
        let family = Self.family(of: c)

        // Nintendo: the button labeled “A” confirms (GameController reports buttons by position)
        let southLabel: String = pad.buttonA.sfSymbolsName ?? ""
        let swap: Bool = family == .nintendo && Self.nintendoConfirmA && (southLabel.isEmpty || southLabel.hasPrefix("b"))
        let confirm: GCControllerButtonInput = swap ? pad.buttonB : pad.buttonA
        let back: GCControllerButtonInput = swap ? pad.buttonA : pad.buttonB

        bind(confirm, .confirm, id)
        bind(back, .back, id)
        bind(pad.buttonY, .details, id)
        bind(pad.buttonX, .favorite, id)
        bind(pad.rightShoulder, .nextSystem, id)
        bind(pad.leftShoulder, .previousSystem, id)
        bind(pad.rightTrigger, .nextLetter, id)
        bind(pad.leftTrigger, .previousLetter, id)
        pad.dpad.valueChangedHandler = { [weak self] _, x, y in
            Task { @MainActor in self?.setActive(id); self?.dpadMoved(x, y) }
        }
        pad.leftThumbstick.valueChangedHandler = { [weak self] _, x, y in
            Task { @MainActor in self?.setActive(id); self?.stickMoved(x, y) }
        }
        pad.rightThumbstick.valueChangedHandler = { _, x, y in BoxStick.set(x, y) }   // turns the 3D box
        if let home = pad.buttonHome {
            home.preferredSystemGestureState = .disabled
            home.pressedChangedHandler = { [weak self] _, _, pressed in
                guard pressed else { return }
                Task { @MainActor in self?.setActive(id); self?.homePressed() }
            }
        }
        // Options/Menu + Share/View together quit a game; Options alone opens the search
        let combo: GCControllerButtonValueChangedHandler = { [weak self, weak pad] _, _, pressed in
            guard pressed, let pad, pad.buttonMenu.isPressed, pad.buttonOptions?.isPressed == true else { return }
            Task { @MainActor in self?.comboPressed() }
        }
        pad.buttonMenu.pressedChangedHandler = { [weak self, weak pad] button, value, pressed in
            combo(button, value, pressed)
            guard pressed, pad?.buttonOptions?.isPressed != true else { return }
            Task { @MainActor in self?.setActive(id); self?.send(.search) }
        }
        pad.buttonOptions?.pressedChangedHandler = combo
        pad.valueChangedHandler = { [weak self] gamepad, _ in
            Task { @MainActor in
                guard let self, self.testing else { return }
                self.updateTest(from: gamepad)
            }
        }

        // Glyphs as printed on this controller (from GameController), fallback per family
        var g = PadGlyphs.fallback(family)
        func symbol(_ button: GCControllerElement?, _ fallback: String) -> String {
            guard let name = button?.sfSymbolsName, NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil else { return fallback }
            return name
        }
        g.confirm = symbol(confirm, g.confirm)
        g.back = symbol(back, g.back)
        g.play = symbol(pad.buttonY, g.play)
        g.favorite = symbol(pad.buttonX, g.favorite)
        g.previous = symbol(pad.leftShoulder, g.previous)
        g.next = symbol(pad.rightShoulder, g.next)
        g.menu = symbol(pad.buttonMenu, g.menu)
        g.home = symbol(pad.buttonHome, g.home)
        padGlyphs[id] = (family, g, Self.sdlName(for: c, family: family))

        // Player number and light bar in the theme color
        let index: Int = GCController.controllers().firstIndex(of: c) ?? 0
        c.playerIndex = GCControllerPlayerIndex(rawValue: min(index, 3)) ?? .index1
        applyLight(c)
        setActive(id)
        refresh()
    }

    /// Light bar (DualShock 4 / DualSense) in the accent color of the theme.
    func applyLight(_ c: GCController? = nil) {
        let skin = ActiveSkin.accent
        let color = SkinColor.nsColor(skin.dark ?? skin.light).usingColorSpace(.sRGB) ?? .white
        let gc = GCColor(red: Float(color.redComponent), green: Float(color.greenComponent), blue: Float(color.blueComponent))
        for controller in c.map({ [$0] }) ?? GCController.controllers() { controller.light?.color = gc }
    }

    /// The controller used last decides glyphs and family.
    func setActive(_ id: String) {
        guard activeID != id else { return }
        activeID = id
        if let entry = padGlyphs[id] {
            family = entry.0
            glyphs = entry.1
            UserDefaults.standard.set(entry.2, forKey: "padSDLName")
            UserDefaults.standard.set(entry.0.rawValue, forKey: "padFamily")
        } else if let pad = hid?.pads.first(where: { $0.id == id }) {
            family = pad.family
            glyphs = .fallback(pad.family)
            UserDefaults.standard.set(pad.name, forKey: "padSDLName")
            UserDefaults.standard.set(pad.family.rawValue, forKey: "padFamily")
        }
    }

    /// Re-bind after a layout setting changed.
    func reattachAll() {
        padGlyphs = [:]
        activeID = nil
        for controller in GCController.controllers() { attach(controller) }
        hid?.remapAll()
        refresh()
    }

    // MARK: Input from HID pads (generic controllers)

    func hidButton(_ event: NavEvent?, pressed: Bool, padID: String) {
        guard pressed else { return }
        setActive(padID)
        if let event { send(event) }
    }

    func hidHome(padID: String) { setActive(padID); homePressed() }
    func hidCombo() { comboPressed() }
    func hidDpad(_ x: Float, _ y: Float, padID: String) { setActive(padID); dpadMoved(x, y) }
    func hidStick(_ x: Float, _ y: Float, padID: String) { setActive(padID); stickMoved(x, y) }

    // MARK: Directions

    private func dpadMoved(_ x: Float, _ y: Float) {
        dpadDir = Self.direction(x: x, y: y, current: dpadDir, enter: 0.5, exit: 0.3, dominance: 1.0)
        updateHeld()
    }

    private func stickMoved(_ x: Float, _ y: Float) {
        let enter: Float = [0.65, 0.55, 0.45][min(max(Self.stickSpeed, 0), 2)]
        stickDir = Self.direction(x: x, y: y, current: stickDir, enter: enter, exit: enter - 0.23, dominance: 1.3)
        updateHeld()
    }

    /// Direction from an axis pair: dead zone `enter`, keeps the current direction until it falls below `exit`
    /// (no flicker), a new direction only when its axis clearly dominates (diagonals don't jump sideways).
    nonisolated static func direction(x: Float, y: Float, current: NavEvent?, enter: Float, exit: Float, dominance: Float) -> NavEvent? {
        let ax: Float = abs(x)
        let ay: Float = abs(y)
        if let current {
            let along: Float
            let across: Float
            switch current {
            case .up: along = y; across = ax
            case .down: along = -y; across = ax
            case .right: along = x; across = ay
            case .left: along = -x; across = ay
            default: along = 0; across = 0
            }
            if along > exit && across < max(along, enter) * 1.6 { return current }
        }
        guard max(ax, ay) >= enter else { return nil }
        if ay >= ax * dominance { return y > 0 ? .up : .down }
        if ax >= ay * dominance { return x > 0 ? .right : .left }
        return nil
    }

    private func updateHeld() {
        let wanted: NavEvent? = dpadDir ?? stickDir
        guard wanted != heldDir else { return }
        heldDir = wanted
        repeatTask?.cancel()
        repeatTask = nil
        guard let wanted else { return }
        send(wanted)
        let speed: Int = min(max(Self.stickSpeed, 0), 2)
        let first: UInt64 = [450_000_000, 380_000_000, 300_000_000][speed]
        let step: UInt64 = [160_000_000, 130_000_000, 95_000_000][speed]
        repeatTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: first)
            var count = 0
            while !Task.isCancelled {
                guard let self, self.heldDir == wanted else { return }
                self.send(wanted)
                count += 1
                try? await Task.sleep(nanoseconds: count > 6 ? step * 6 / 10 : step)
            }
        }
    }

    private func bind(_ button: GCControllerButtonInput, _ event: NavEvent, _ id: String) {
        button.pressedChangedHandler = { [weak self] _, _, pressed in
            guard pressed else { return }
            Task { @MainActor in
                self?.setActive(id)
                self?.send(event)
            }
        }
    }

    private func send(_ event: NavEvent) {
        if testing {
            // Button test: Circle/B twice quickly ends it
            if event == .back {
                if Date().timeIntervalSince(lastBack) < 0.6 { testing = false }
                lastBack = Date()
            }
            return
        }
        if gameRunning {
            if barActive() { onBarEvent?(event) }
            return
        }
        if Self.navHaptics, [.up, .down, .left, .right].contains(event) { tick() }
        onEvent?(event)
    }

    private func homePressed() {
        if testing { testing = false; return }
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

    // MARK: Haptics

    /// Short rumble – “Identify” in the controller management.
    func rumble(_ padID: String, strong: Bool = true) {
        guard let c = GCController.controllers().first(where: { Self.key($0) == padID }) else { return }
        play(on: c, intensity: strong ? 1 : 0.35, duration: strong ? 0.35 : 0.05)
        if strong, let light = c.light {
            let old = light.color
            light.color = GCColor(red: 1, green: 1, blue: 1)
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 450_000_000)
                light.color = old
            }
        }
    }

    private func tick() {
        guard let id = activeID, let c = GCController.controllers().first(where: { Self.key($0) == id }) else { return }
        play(on: c, intensity: 0.3, duration: 0.03)
    }

    private func play(on c: GCController, intensity: Float, duration: TimeInterval) {
        let key: String = Self.key(c)
        let event = CHHapticEvent(eventType: .hapticContinuous,
                                  parameters: [CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity)],
                                  relativeTime: 0, duration: duration)
        // a stopped engine (controller asleep, audio reset) is replaced once
        for _ in 0..<2 {
            guard let engine = hapticEngine(for: c, key: key) else { return }
            do {
                let player = try engine.makePlayer(with: CHHapticPattern(events: [event], parameters: []))
                try player.start(atTime: CHHapticTimeImmediate)
                return
            } catch {
                hapticEngines[key] = nil
            }
        }
    }

    private func hapticEngine(for c: GCController, key: String) -> CHHapticEngine? {
        if let engine = hapticEngines[key] { return engine }
        guard let engine = c.haptics?.createEngine(withLocality: .default) else { return nil }
        // stops by itself when idle and starts again with the next player
        engine.isAutoShutdownEnabled = true
        engine.stoppedHandler = { [weak self] _ in
            Task { @MainActor in self?.hapticEngines[key] = nil }
        }
        engine.resetHandler = { [weak engine] in try? engine?.start() }
        do { try engine.start() } catch { return nil }
        hapticEngines[key] = engine
        return engine
    }

    // MARK: Button test

    func startTest() {
        testState = [:]
        testSticks = [:]
        testOrder = []
        testing = true
        if let id = activeID, let c = GCController.controllers().first(where: { Self.key($0) == id }), let pad = c.extendedGamepad {
            updateTest(from: pad)
        }
    }

    private func updateTest(from pad: GCExtendedGamepad) {
        guard let profile = pad.controller?.physicalInputProfile else { return }
        var state: [String: Float] = [:]
        for (name, button) in profile.buttons { state[button.sfSymbolsName ?? name] = button.value }
        var sticks: [String: CGPoint] = [:]
        for (name, dpad) in profile.dpads where name.lowercased().contains("stick") || name.lowercased().contains("thumb") {
            sticks[name] = CGPoint(x: CGFloat(dpad.xAxis.value), y: CGFloat(dpad.yAxis.value))
        }
        if testOrder.isEmpty { testOrder = state.keys.sorted() }
        testState = state
        testSticks = sticks
    }

    /// Button test values from a HID pad (logical names).
    func hidTest(_ state: [String: Float], sticks: [String: CGPoint]) {
        guard testing else { return }
        if testOrder.isEmpty { testOrder = state.keys.sorted() }
        testState = state
        testSticks = sticks
    }
}
