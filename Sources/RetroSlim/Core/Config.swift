import Foundation

/// Complete configuration – read from config.json.
/// Everything about paths, systems, emulators and controllers lives there, not in code.
struct AppConfig: Codable, Equatable {
    static let currentVersion = 30

    var version: Int
    var hinweise: [String]?
    var libraryFolders: [String]
    var ignoreFolders: [String]
    var biosDir: String
    var appearance: String          // "light" | "dark" | "system"
    var resume: Bool                // save state on quit and resume on launch
    var upscaling: UpscalingConfig
    /// Game window, shader, game bar (optional for older configurations).
    var game: GameWindowConfig?
    var controller: ControllerConfig
    var covers: CoverConfig
    var metadata: MetadataConfig
    var textures: TextureConfig
    /// Retro news (optional for older configurations)
    var news: NewsConfig?
    /// Homebrew section (free games from Homebrew Hub)
    var homebrew: HomebrewConfig?
    /// Where updated catalogs come from (Settings → Updates); optional for older configurations
    var updates: UpdatesConfig?
    var emulators: [String: EmulatorConfig]
    var systems: [SystemConfig]
}

struct EmulatorConfig: Codable, Equatable {
    var name: String
    /// Path to the .app or straight to the executable. Searched automatically if it's wrong.
    var path: String
    /// Possible app names for the search (Spotlight), wildcard * allowed.
    var appNames: [String]?
    var bundleIds: [String]?
    var args: [String]
    var coresDir: String?
    /// Download template for RetroArch cores, {core} = core name.
    var coreUrlTemplate: String?
    var upscaleArgs: [String]?
    /// Inserted at {shaderArgs} when a shader is chosen ({shader} = path to the shader file)
    var shaderArgs: [String]?
    /// Inserted at {fullscreenArgs} when launching in fullscreen
    var fullscreenArgs: [String]?
    /// "retroarch" = control via network commands (pause, save, shader …)
    var control: String?
    /// Only with upscaling on.
    var iniPatches: [IniPatch]?
    /// Always at launch (e.g. BIOS folder, confirmation dialogs off).
    var basePatches: [IniPatch]?
    /// Per controller profile (e.g. "ps4").
    var controllerPatches: [String: [IniPatch]]?
    /// Written as a file and passed via {appendconfig} (RetroArch format: key = "value").
    var appendConfig: [String: String]?
    /// Extra files (zip) that are extracted into a folder when needed.
    var assets: [EmulatorAsset]?
    var env: [String: String]?
    var experimental: Bool?
    var warning: String?
    var install: InstallSpec?
    /// Game bar for emulators RetroSlim can't steer: "edge" = only when the mouse comes to the bar (games played
    /// with the mouse), "none" = no bar (the emulator brings its own menu). Default: the bar on every mouse move.
    var gameBar: String?
    /// Short line in the slim bar, e.g. the emulator's own fullscreen key.
    var barHint: String?
}

struct EmulatorAsset: Codable, Equatable, Hashable {
    var name: String
    var url: String
    var targetDir: String
}

/// Where the installer downloads the latest version from.
/// Settings → Updates: `catalogUrl` with {name} = catalog name (news-feeds, top-games …).
struct UpdatesConfig: Codable, Equatable {
    var catalogUrl: String
}

struct InstallSpec: Codable, Equatable {
    /// "github" | "page" | "versioned" | "url"
    var type: String
    var repo: String?
    var assetPattern: String?
    var url: String?
    var linkPattern: String?
    var versionsUrl: String?
    /// "versioned": versions on the list page; "page": the version inside the download link (group 1).
    /// Without it, the first number in the link's path counts (dolphin-2512-universal.dmg → 2512).
    var versionPattern: String?
    var urlTemplate: String?
    var fallbackUrl: String?
}

/// Sets a value in an emulator's INI/CFG file at launch.
struct IniPatch: Codable, Equatable, Hashable {
    var file: String
    var section: String   // "" = no section (e.g. RetroArch .opt files)
    var key: String
    var value: String
    /// Create the file if it's missing.
    var create: Bool?
    /// Remove the key instead of setting it (revert an earlier setting)
    var remove: Bool?
}

struct UpscalingConfig: Codable, Equatable {
    var enabled: Bool
    var factor: Int
    var retroarchShader: String
}

struct GameWindowConfig: Codable, Equatable {
    /// "window" = normal framed window (fullscreen via the game bar), "fullscreen" = straight to fullscreen
    var mode: String
    /// Show the floating game bar with pause, save, shader …
    var showGameBar: Bool
    /// Default shader when the system has none of its own (ID from `ShaderPreset`)
    var defaultShader: String
    /// Show frame rate
    var showFPS: Bool
    /// Network port for RetroArch control
    var retroarchPort: Int

    static let standard = GameWindowConfig(mode: "window", showGameBar: true, defaultShader: "crt-guest", showFPS: false, retroarchPort: 55355)
}

extension AppConfig {
    var gameWindow: GameWindowConfig { game ?? .standard }
}

struct ControllerConfig: Codable, Equatable {
    /// "ps4" | "none"
    var profile: String
    var quitWithHomeButton: Bool
    var quitWithShareOptions: Bool
}

struct CoverConfig: Codable, Equatable {
    /// Order of sources: "local", "libretro", "launchbox", "hasheous", "steamgriddb"
    var sources: [String]
    var steamGridDBKey: String
}

struct HomebrewConfig: Codable, Equatable {
    var enabled: Bool
    /// Homebrew Hub search API
    var api: String
    var pageSize: Int
    /// Homebrew Hub platform → app system ID
    var platforms: [String: String]
    /// Hand-picked highlights (slugs)
    var highlights: [String]
}

struct MetadataConfig: Codable, Equatable {
    var enabled: Bool
    var language: String
}

struct TextureConfig: Codable, Equatable {
    var enabled: Bool
    var packs: [TexturePack]
}

struct TexturePack: Codable, Equatable, Hashable, Identifiable {
    var id: String
    var name: String
    var url: String
    var targetDir: String
    var unzip: Bool
}

struct EmulatorOption: Codable, Equatable, Hashable {
    var label: String
    var emulator: String
    var core: String?
}

struct SystemConfig: Codable, Equatable, Hashable, Identifiable {
    var id: String
    var name: String
    var symbol: String
    var accent: String?
    /// Short name for symbols, e.g. “SNES”
    var short: String?
    /// Default subfolder (for “Create folder”).
    var folder: String
    /// Folder names that identify the system (case and special characters don't matter).
    var aliases: [String]?
    var extensions: [String]
    var emulator: String
    var core: String?
    var options: [EmulatorOption]?
    var libretroName: String?
    /// Platform name in the LaunchBox Games Database
    var launchBoxPlatform: String?
    var wikiTitle: String?
    var wikidataPlatform: String?
    /// Own logo files on Wikimedia Commons (tried in order), otherwise the Wikidata logo
    var logoFiles: [String]?
    /// Adjust the logo's visual size (1 = normal)
    var logoScale: Double?
    /// "light": only the light parts of the logo count as ink (logos with dark outlines, e.g. ScummVM)
    var logoInk: String?
    var enabled: Bool
    /// BIOS check (warning only). "a|b" = one of the files, trailing "/" = folder must not be empty.
    var bios: [String]?
    var extraArgs: [String]?
    /// A folder counts as a game if this file is inside (e.g. PS3: PS3_GAME/USRDIR/EBOOT.BIN).
    var directoryMarker: String?
    /// Every folder with files inside the system folder is one game (ScummVM: the folder is the game).
    var gameFolders: Bool?
    /// eXo collection layout for this system (eXoDOS, eXoWin3x) – found and read in place
    var exo: ExoSpec?
    /// Free games for this system that only their makers' stores hand out (links, never downloads by RetroSlim)
    var freeElsewhere: [FreeElsewhere]?
    var upscale: Bool?
    var iniPatches: [IniPatch]?
    /// Always at launch (e.g. video driver for cores that need OpenGL)
    var basePatches: [IniPatch]?
    /// This system's shader (ID from `ShaderPreset`), otherwise the default from `game.defaultShader`
    var shader: String?
    /// This system's internal resolution, otherwise `upscaling.factor`
    var factor: Int?

}

extension String {
    var expandingTilde: String { (self as NSString).expandingTildeInPath }
    var abbreviatingTilde: String { (self as NSString).abbreviatingWithTildeInPath }
    /// Lower case, letters and digits only – for tolerant comparisons.
    var normalizedKey: String {
        String(lowercased().folding(options: .diacriticInsensitive, locale: nil).unicodeScalars
            .filter { CharacterSet.alphanumerics.contains($0) }.map { Character($0) })
    }
}

struct SimpleError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

enum AppPaths {
    static var support: URL {
        _ = migrated
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("RetroSlim", isDirectory: true)
    }
    static var caches: URL {
        _ = migrated
        return FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("RetroSlim", isDirectory: true)
    }

    /// Once: take over data from the “RetroLauncher” days. The old folder is moved and
    /// replaced by a link so stored paths (e.g. in config.json) keep working.
    private static let migrated: Void = {
        let fm = FileManager.default
        for base in [fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0],
                     fm.urls(for: .cachesDirectory, in: .userDomainMask)[0]] {
            let old = base.appendingPathComponent("RetroLauncher", isDirectory: true)
            let new = base.appendingPathComponent("RetroSlim", isDirectory: true)
            let oldIsLink = (try? fm.destinationOfSymbolicLink(atPath: old.path)) != nil
            guard !oldIsLink, fm.fileExists(atPath: old.path), !fm.fileExists(atPath: new.path) else { continue }
            do {
                try fm.moveItem(at: old, to: new)
                try fm.createSymbolicLink(at: old, withDestinationURL: new)
            } catch {
                continue
            }
        }
    }()
    static var userApplications: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true)
    }
}

/// A free game on its maker's or store's own page (e.g. GOG), shown in Free games as a link.
struct FreeElsewhere: Codable, Equatable, Hashable, Sendable {
    var title: String
    var year: String?
    var store: String
    var url: String
    var note: String?
}
