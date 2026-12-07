import Foundation

/// Start without a BIOS wherever an emulator brings a built-in replacement (HLE BIOS).
/// If the system's BIOS is missing, the launch switches to a core that runs without it – automatically, no setting needed.
/// An own BIOS dump stays the better choice (higher compatibility) and is used as soon as it's in the BIOS folder.
enum BiosFallback {
    struct Rule: Sendable {
        let system: String
        /// Cores that refuse to start without a BIOS
        let needsBios: Set<String>
        /// Core with a built-in replacement (nil = the configured core copes on its own)
        let fallbackCore: String?
        /// Shown in the BIOS list
        let label: String
    }

    static let rules: [Rule] = [
        Rule(system: "psx", needsBios: ["swanstation", "mednafen_psx_hw", "mednafen_psx"], fallbackCore: "pcsx_rearmed",
             label: "PCSX ReARMed with its built-in BIOS"),
        Rule(system: "saturn", needsBios: ["mednafen_saturn"], fallbackCore: "yabasanshiro",
             label: "YabaSanshiro with its built-in BIOS"),
        Rule(system: "dreamcast", needsBios: [], fallbackCore: nil, label: "Flycast with its built-in BIOS"),
        Rule(system: "gba", needsBios: [], fallbackCore: nil, label: "mGBA with its built-in BIOS"),
        Rule(system: "nds", needsBios: [], fallbackCore: nil, label: "melonDS with its built-in BIOS"),
    ]

    /// How the system starts without its BIOS (nil = a BIOS dump is really required, e.g. PS2).
    static func replacement(for systemId: String) -> String? {
        rules.first { $0.system == systemId }?.label
    }

    /// Cores that may be needed in addition (installed together with the others so the fallback works offline).
    static func extraCores(for systems: [SystemConfig]) -> [String] {
        systems.compactMap { system in
            guard system.emulator == "retroarch" else { return nil }
            return rules.first { $0.system == system.id }?.fallbackCore
        }
    }

    /// Is at least one file of every required BIOS group there (by name – fast, no checksum)?
    static func biosPresent(for system: SystemConfig, config: AppConfig) -> Bool {
        let groups = BiosCheck.groups.filter { $0.system == system.id && $0.required }
        guard !groups.isEmpty else { return true }
        let dirs = Array(Set([LaunchPlanner.biosDir(for: system, config: config), LaunchPlanner.biosRoot(config: config)]))
        let files = BiosCheck.index(dirs)
        return groups.allSatisfy { group in group.options.contains { files[$0.file.lowercased()] != nil } }
    }

    /// The system to launch with and a short note for the game bar (nil = nothing changed).
    static func adjust(_ system: SystemConfig, config: AppConfig) -> (system: SystemConfig, note: String?) {
        guard let rule = rules.first(where: { $0.system == system.id }), !biosPresent(for: system, config: config) else {
            return (system, nil)
        }
        var adjusted = system
        adjusted.bios = nil   // no "BIOS missing" warning – it runs anyway
        if system.emulator == "retroarch", let core = system.core, rule.needsBios.contains(core), let fallback = rule.fallbackCore {
            adjusted.core = fallback
        }
        return (adjusted, "No \(system.name) BIOS found – using the built-in replacement")
    }
}
