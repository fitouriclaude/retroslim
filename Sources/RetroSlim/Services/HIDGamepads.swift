import Foundation
import GameController
import IOKit.hid

/// Generic USB/Bluetooth gamepads that macOS' GameController doesn't support (Xbox 360 style pads,
/// many no-name and retro USB pads, arcade sticks …). Buttons are mapped with the community
/// SDL GameControllerDB (downloaded once, cached), otherwise with the common standard layout.
@MainActor
final class HIDGamepads {
    struct Pad {
        let id: String
        let name: String
        let family: PadFamily
        let mapped: Bool
    }

    private struct Element {
        enum Kind { case button(Int), axis(Int), hat(Int) }
        let kind: Kind
        let min: Int
        let max: Int
    }

    /// One logical control of the SDL mapping: button, axis (with half/inversion) or hat bit.
    private enum Source {
        case button(Int)
        case axis(Int, half: Int, inverted: Bool)   // half: 0 full, 1 positive, -1 negative
        case hat(Int, mask: Int)
    }

    private final class Device {
        let id: String
        let name: String
        let vendor: Int
        let product: Int
        var elements: [IOHIDElementCookie: Element] = [:]
        var buttons: [Int: Bool] = [:]
        var axes: [Int: Float] = [:]
        var hats: [Int: Int] = [:]
        var map: [String: Source] = [:]
        var mapped = false
        var pressed: Set<String> = []
        init(id: String, name: String, vendor: Int, product: Int) {
            self.id = id; self.name = name; self.vendor = vendor; self.product = product
        }
    }

    private weak var manager: ControllerManager?
    private var hidManager: IOHIDManager?
    private var devices: [UnsafeMutableRawPointer: Device] = [:]
    private var database: [String: (name: String, mapping: [String: String])] = [:]

    var pads: [Pad] {
        devices.values.map { Pad(id: $0.id, name: $0.name, family: PadFamily.familyFor(vendor: $0.vendor, name: $0.name), mapped: $0.mapped) }
            .sorted { $0.id < $1.id }
    }

    init(manager: ControllerManager) {
        self.manager = manager
        loadDatabase()
        let hm = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let usages: [Int] = [kHIDUsage_GD_GamePad, kHIDUsage_GD_Joystick, kHIDUsage_GD_MultiAxisController]
        let matching: [[String: Int]] = usages.map { [kIOHIDDeviceUsagePageKey: kHIDPage_GenericDesktop, kIOHIDDeviceUsageKey: $0] }
        IOHIDManagerSetDeviceMatchingMultiple(hm, matching as CFArray)
        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(hm, { context, _, _, device in
            guard let context else { return }
            let me = Unmanaged<HIDGamepads>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { me.added(device) }
        }, context)
        IOHIDManagerRegisterDeviceRemovalCallback(hm, { context, _, _, device in
            guard let context else { return }
            let me = Unmanaged<HIDGamepads>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { me.removed(device) }
        }, context)
        IOHIDManagerScheduleWithRunLoop(hm, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        IOHIDManagerOpen(hm, IOOptionBits(kIOHIDOptionsTypeNone))
        hidManager = hm
    }

    // MARK: Devices

    private func added(_ device: IOHIDDevice) {
        // Controllers that GameController handles (PlayStation, Xbox One/Series, Switch …) are not doubled
        if GCController.supportsHIDDevice(device) { return }
        let key = Unmanaged.passUnretained(device).toOpaque()
        guard devices[key] == nil else { return }
        let vendor = (IOHIDDeviceGetProperty(device, kIOHIDVendorIDKey as CFString) as? Int) ?? 0
        let product = (IOHIDDeviceGetProperty(device, kIOHIDProductIDKey as CFString) as? Int) ?? 0
        let name = (IOHIDDeviceGetProperty(device, kIOHIDProductKey as CFString) as? String) ?? "USB Gamepad"
        let pad = Device(id: String(format: "hid-%04lx-%04lx-%ld", vendor, product, devices.count), name: name, vendor: vendor, product: product)
        readElements(device, into: pad)
        applyMapping(pad)
        devices[key] = pad
        IOHIDDeviceRegisterInputValueCallback(device, { context, _, sender, value in
            guard let context, let sender else { return }
            let me = Unmanaged<HIDGamepads>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { me.input(value, device: sender) }
        }, Unmanaged.passUnretained(self).toOpaque())
        manager?.refresh()
    }

    private func removed(_ device: IOHIDDevice) {
        devices[Unmanaged.passUnretained(device).toOpaque()] = nil
        manager?.refresh()
    }

    /// Buttons, axes and hats indexed like SDL on macOS (sorted by HID usage).
    private func readElements(_ device: IOHIDDevice, into pad: Device) {
        guard let list = IOHIDDeviceCopyMatchingElements(device, nil, IOOptionBits(kIOHIDOptionsTypeNone)) as? [IOHIDElement] else { return }
        var buttons: [(Int, IOHIDElement)] = []
        var axes: [(Int, IOHIDElement)] = []
        var hats: [(Int, IOHIDElement)] = []
        for element in list {
            let type = IOHIDElementGetType(element)
            guard type == kIOHIDElementTypeInput_Button || type == kIOHIDElementTypeInput_Misc || type == kIOHIDElementTypeInput_Axis else { continue }
            let page = Int(IOHIDElementGetUsagePage(element))
            let usage = Int(IOHIDElementGetUsage(element))
            if page == kHIDPage_Button {
                buttons.append((usage, element))
            } else if page == kHIDPage_GenericDesktop {
                switch usage {
                case kHIDUsage_GD_X...kHIDUsage_GD_Wheel: axes.append((usage, element))
                case kHIDUsage_GD_Hatswitch: hats.append((usage, element))
                case kHIDUsage_GD_DPadUp...kHIDUsage_GD_DPadLeft: buttons.append((0x10000 + usage, element))
                default: break
                }
            } else if page == kHIDPage_Simulation && (usage == kHIDUsage_Sim_Accelerator || usage == kHIDUsage_Sim_Brake) {
                axes.append((0x100 + usage, element))
            }
        }
        func add(_ entries: [(Int, IOHIDElement)], _ make: (Int) -> Element.Kind) {
            var seen = Set<IOHIDElementCookie>()
            for (i, entry) in entries.sorted(by: { $0.0 < $1.0 }).enumerated() {
                let cookie = IOHIDElementGetCookie(entry.1)
                guard !seen.contains(cookie) else { continue }
                seen.insert(cookie)
                pad.elements[cookie] = Element(kind: make(i), min: IOHIDElementGetLogicalMin(entry.1), max: IOHIDElementGetLogicalMax(entry.1))
            }
        }
        add(buttons) { .button($0) }
        add(axes) { .axis($0) }
        add(hats) { .hat($0) }
    }

    // MARK: Mapping

    private func applyMapping(_ pad: Device) {
        let key = String(format: "%04lx:%04lx", pad.vendor, pad.product)
        let mapping: [String: String]
        if let entry = database[key] {
            mapping = entry.mapping
            pad.mapped = true
        } else {
            // Standard layout of most DirectInput pads
            mapping = ["a": "b1", "b": "b2", "x": "b0", "y": "b3", "leftshoulder": "b4", "rightshoulder": "b5",
                       "back": "b8", "start": "b9", "guide": "b12", "leftx": "a0", "lefty": "a1",
                       "dpup": "h0.1", "dpright": "h0.2", "dpdown": "h0.4", "dpleft": "h0.8"]
            pad.mapped = false
        }
        var map: [String: Source] = [:]
        for (target, raw) in mapping {
            if let source = Self.parse(raw) { map[target] = source }
        }
        pad.map = map
    }

    func remapAll() { for pad in devices.values { applyMapping(pad) } }

    private static func parse(_ raw: String) -> Source? {
        var s = Substring(raw)
        var half = 0
        if s.hasPrefix("+") { half = 1; s = s.dropFirst() } else if s.hasPrefix("-") { half = -1; s = s.dropFirst() }
        var inverted = false
        if s.hasSuffix("~") { inverted = true; s = s.dropLast() }
        if s.hasPrefix("b"), let n = Int(s.dropFirst()) { return .button(n) }
        if s.hasPrefix("a"), let n = Int(s.dropFirst()) { return .axis(n, half: half, inverted: inverted) }
        if s.hasPrefix("h") {
            let parts = s.dropFirst().split(separator: ".")
            if parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]) { return .hat(h, mask: m) }
        }
        return nil
    }

    // MARK: Input

    private func input(_ value: IOHIDValue, device: UnsafeMutableRawPointer) {
        guard let pad = devices[device] else { return }
        let element = IOHIDValueGetElement(value)
        guard let info = pad.elements[IOHIDElementGetCookie(element)] else { return }
        let raw = IOHIDValueGetIntegerValue(value)
        switch info.kind {
        case .button(let i): pad.buttons[i] = raw != 0
        case .axis(let i):
            let span = Float(max(info.max - info.min, 1))
            pad.axes[i] = (Float(raw - info.min) / span) * 2 - 1
        case .hat(let i):
            // 8 positions starting at "up", clockwise; anything outside = centred
            let pos = raw - info.min
            let bits: [Int] = [1, 3, 2, 6, 4, 12, 8, 9]
            pad.hats[i] = (pos >= 0 && pos < 8 && info.max - info.min >= 7) ? bits[pos] : 0
        }
        dispatch(pad)
    }

    private func value(_ target: String, _ pad: Device) -> Float {
        guard let source = pad.map[target] else { return 0 }
        switch source {
        case .button(let i): return pad.buttons[i] == true ? 1 : 0
        case .hat(let h, let mask): return (pad.hats[h] ?? 0) & mask != 0 ? 1 : 0
        case .axis(let i, let half, let inverted):
            var v = pad.axes[i] ?? 0
            if inverted { v = -v }
            if half == 1 { return max(v, 0) }
            if half == -1 { return max(-v, 0) }
            return v
        }
    }

    private func dispatch(_ pad: Device) {
        guard let manager else { return }
        let names: [(String, NavEvent?)] = [("a", .confirm), ("b", .back), ("y", .details), ("x", .favorite),
                                            ("leftshoulder", .previousSystem), ("rightshoulder", .nextSystem),
                                            ("lefttrigger", .previousLetter), ("righttrigger", .nextLetter),
                                            ("start", .search), ("guide", nil), ("back", nil)]
        var now = Set<String>()
        for (name, _) in names where value(name, pad) > 0.5 { now.insert(name) }
        for (name, event) in names where now.contains(name) && !pad.pressed.contains(name) {
            if name == "guide" { manager.hidHome(padID: pad.id) } else { manager.hidButton(event, pressed: true, padID: pad.id) }
        }
        if now.contains("back") && now.contains("start") && !(pad.pressed.contains("back") && pad.pressed.contains("start")) {
            manager.hidCombo()
        }
        pad.pressed = now
        let dx: Float = value("dpright", pad) - value("dpleft", pad)
        let dy: Float = value("dpup", pad) - value("dpdown", pad)
        manager.hidDpad(dx, dy, padID: pad.id)
        manager.hidStick(value("leftx", pad), -value("lefty", pad), padID: pad.id)
        if manager.testing {
            var state: [String: Float] = [:]
            for name in ["a", "b", "x", "y", "leftshoulder", "rightshoulder", "lefttrigger", "righttrigger", "back", "start", "guide",
                         "leftstick", "rightstick", "dpup", "dpdown", "dpleft", "dpright"] where pad.map[name] != nil {
                state[name.uppercased()] = abs(value(name, pad))
            }
            let sticks: [String: CGPoint] = [
                "Left stick": CGPoint(x: CGFloat(value("leftx", pad)), y: CGFloat(-value("lefty", pad))),
                "Right stick": CGPoint(x: CGFloat(value("rightx", pad)), y: CGFloat(-value("righty", pad))),
            ]
            manager.hidTest(state, sticks: sticks)
        }
    }

    // MARK: SDL GameControllerDB

    private static var databaseFile: URL { AppPaths.caches.appendingPathComponent("gamecontrollerdb.txt") }

    private func loadDatabase() {
        let file = Self.databaseFile
        if let text = try? String(contentsOf: file, encoding: .utf8) { database = Self.parseDatabase(text) }
        let age = (try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate).map { -$0.timeIntervalSinceNow } ?? .infinity
        guard age > 30 * 86_400 else { return }
        Task { @MainActor in
            guard let url = URL(string: "https://raw.githubusercontent.com/mdqinc/SDL_GameControllerDB/master/gamecontrollerdb.txt"),
                  let (data, response) = try? await URLSession.shared.data(from: url),
                  (response as? HTTPURLResponse)?.statusCode == 200,
                  let text = String(data: data, encoding: .utf8), text.contains("platform:Mac OS X") else { return }
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: file)
            self.database = Self.parseDatabase(text)
            self.remapAll()
            self.manager?.refresh()
        }
    }

    /// Mac entries by "vendor:product" (from the SDL GUID, little endian).
    nonisolated static func parseDatabase(_ text: String) -> [String: (name: String, mapping: [String: String])] {
        var result: [String: (name: String, mapping: [String: String])] = [:]
        for line in text.split(separator: "\n") where line.contains("platform:Mac OS X") && !line.hasPrefix("#") {
            let fields = line.split(separator: ",", omittingEmptySubsequences: false)
            guard fields.count > 2, fields[0].count == 32 else { continue }
            let guid = Array(fields[0])
            func le(_ at: Int) -> Int? {
                guard let lo = Int(String(guid[at..<at + 2]), radix: 16), let hi = Int(String(guid[at + 2..<at + 4]), radix: 16) else { return nil }
                return hi << 8 | lo
            }
            guard let vendor = le(8), let product = le(16), vendor != 0 else { continue }
            var mapping: [String: String] = [:]
            for field in fields.dropFirst(2) {
                let pair = field.split(separator: ":", maxSplits: 1)
                if pair.count == 2 { mapping[String(pair[0])] = String(pair[1]) }
            }
            let key = String(format: "%04lx:%04lx", vendor, product)
            if result[key] == nil { result[key] = (String(fields[1]), mapping) }
        }
        return result
    }
}

extension PadFamily {
    static func familyFor(vendor: Int, name: String) -> PadFamily {
        switch vendor {
        case 0x054C: return .playstation
        case 0x045E: return .xbox
        case 0x057E: return .nintendo
        default: return ControllerManager.family(name: name)
        }
    }
}
