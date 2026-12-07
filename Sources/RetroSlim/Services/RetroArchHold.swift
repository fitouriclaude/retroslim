import Foundation

/// Rewind and fast forward as held buttons (like OpenEmu): RetroArch rewinds as long as its hotkey is held.
/// The network command REWIND only steps back a single frame – the bar sends it faster than frames come while ⏪ is held.
/// L2 rewinds, R2 fast-forwards (keyboard: R / L) – both are unused by the rewind systems' cores.
enum RetroArchHold {
    /// Button names for the bar, matching the controller family used last.
    static var rewindLabel: String { label(left: true) }
    static var fastForwardLabel: String { label(left: false) }

    private static func label(left: Bool) -> String {
        switch UserDefaults.standard.string(forKey: "padFamily") ?? "playstation" {
        case "xbox": return left ? "LT" : "RT"
        case "nintendo": return left ? "ZL" : "ZR"
        default: return left ? "L2" : "R2"
        }
    }

    /// appendconfig lines. The L2/R2 binding is taken from RetroArch's autoconfig profile of the controller,
    /// so it fits every pad RetroArch knows (fallback: the mfi driver's L2/R2 buttons 12/13).
    static func lines(autoconfigDir: String, device: String?) -> [String] {
        let profile = Self.profile(dir: autoconfigDir, device: device)
        let l2 = binding("l2", in: profile) ?? (kind: "btn", value: "12")
        let r2 = binding("r2", in: profile) ?? (kind: "btn", value: "13")
        return ["input_rewind = \"r\"",
                "input_hold_fast_forward = \"l\"",
                "input_rewind_\(l2.kind) = \"\(l2.value)\"",
                "input_hold_fast_forward_\(r2.kind) = \"\(r2.value)\""]
    }

    /// Picks the profile of the mfi driver (RetroArch's joypad driver on macOS): same device name, else the generic mFi one.
    static func profile(dir: String, device: String?) -> [String: String] {
        let folder = URL(fileURLWithPath: dir).appendingPathComponent("mfi")
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        let profiles: [[String: String]] = files.filter { $0.pathExtension == "cfg" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
            .compactMap { url in (try? String(contentsOf: url, encoding: .utf8)).map(parse) }
        let usable = profiles.filter { binding("l2", in: $0) != nil }
        let name = device?.lowercased() ?? ""
        if !name.isEmpty, let match = usable.first(where: { ($0["input_device"] ?? "").lowercased() == name }) { return match }
        if let generic = usable.first(where: { ($0["input_device"] ?? "").lowercased().contains("mfi") }) { return generic }
        return usable.first ?? [:]
    }

    static func parse(_ text: String) -> [String: String] {
        var result: [String: String] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: "=", maxSplits: 1)
            guard parts.count == 2 else { continue }
            let key = parts[0].trimmingCharacters(in: .whitespaces)
            let value = parts[1].trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            if !key.hasPrefix("#") { result[key] = value }
        }
        return result
    }

    static func binding(_ name: String, in profile: [String: String]) -> (kind: String, value: String)? {
        for kind in ["btn", "axis"] {
            if let value = profile["input_\(name)_\(kind)"], !value.isEmpty, value != "nul" { return (kind, value) }
        }
        return nil
    }
}
