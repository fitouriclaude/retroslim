import Foundation

/// Gesamte Konfiguration – wird aus config.json gelesen.
/// Alles, was Pfade, Systeme, Emulatoren und Controller betrifft, steht dort und nicht im Code.
struct AppConfig: Codable, Equatable {
    static let currentVersion = 14

    var version: Int
    var hinweise: [String]?
    var libraryFolders: [String]
    var ignoreFolders: [String]
    var biosDir: String
    var appearance: String          // "light" | "dark" | "system"
    var resume: Bool                // Spielstand beim Beenden sichern und beim Start fortsetzen
    var upscaling: UpscalingConfig
    /// Spielfenster, Shader, Spielleiste (optional für ältere Konfigurationen).
    var game: GameWindowConfig?
    var controller: ControllerConfig
    var covers: CoverConfig
    var metadata: MetadataConfig
    var textures: TextureConfig
    /// Retronews (optional für ältere Konfigurationen)
    var news: NewsConfig?
    /// Homebrew-Bereich (freie Spiele aus Homebrew Hub)
    var homebrew: HomebrewConfig?
    var emulators: [String: EmulatorConfig]
    var systems: [SystemConfig]
}

struct EmulatorConfig: Codable, Equatable {
    var name: String
    /// Pfad zur .app oder direkt zur ausführbaren Datei. Wird automatisch gesucht, wenn er nicht stimmt.
    var path: String
    /// Mögliche App-Namen für die Suche (Spotlight), Platzhalter * erlaubt.
    var appNames: [String]?
    var bundleIds: [String]?
    var args: [String]
    var coresDir: String?
    /// Download-Vorlage für RetroArch-Cores, {core} = Core-Name.
    var coreUrlTemplate: String?
    var upscaleArgs: [String]?
    /// Eingefügt bei {shaderArgs}, wenn ein Shader gewählt ist ({shader} = Pfad zur Shader-Datei)
    var shaderArgs: [String]?
    /// Eingefügt bei {fullscreenArgs}, wenn im Vollbild gestartet wird
    var fullscreenArgs: [String]?
    /// "retroarch" = Steuerung über Netzwerkbefehle (Pause, Speichern, Shader …)
    var control: String?
    /// Nur bei aktivem Upscaling.
    var iniPatches: [IniPatch]?
    /// Immer beim Start (z. B. BIOS-Ordner, Bestätigungsdialoge aus).
    var basePatches: [IniPatch]?
    /// Pro Controller-Profil (z. B. "ps4").
    var controllerPatches: [String: [IniPatch]]?
    /// Wird als Datei erzeugt und über {appendconfig} übergeben (RetroArch-Format: key = "value").
    var appendConfig: [String: String]?
    /// Zusatzdateien (Zip), die bei Bedarf in einen Ordner entpackt werden.
    var assets: [EmulatorAsset]?
    var env: [String: String]?
    var experimental: Bool?
    var warning: String?
    var install: InstallSpec?
}

struct EmulatorAsset: Codable, Equatable, Hashable {
    var name: String
    var url: String
    var targetDir: String
}

/// Woher der Installer die aktuelle Version lädt.
struct InstallSpec: Codable, Equatable {
    /// "github" | "page" | "versioned" | "url"
    var type: String
    var repo: String?
    var assetPattern: String?
    var url: String?
    var linkPattern: String?
    var versionsUrl: String?
    var versionPattern: String?
    var urlTemplate: String?
    var fallbackUrl: String?
}

/// Setzt beim Start einen Wert in einer INI-/CFG-Datei des Emulators.
struct IniPatch: Codable, Equatable, Hashable {
    var file: String
    var section: String   // "" = ohne Abschnitt (z. B. RetroArch-.opt-Dateien)
    var key: String
    var value: String
    /// Datei anlegen, wenn sie fehlt.
    var create: Bool?
    /// Schlüssel entfernen statt setzen (frühere Einstellung zurücknehmen)
    var remove: Bool?
}

struct UpscalingConfig: Codable, Equatable {
    var enabled: Bool
    var factor: Int
    var retroarchShader: String
}

struct GameWindowConfig: Codable, Equatable {
    /// "window" = normales Fenster mit Rahmen (Vollbild über die Spielleiste), "fullscreen" = direkt Vollbild
    var mode: String
    /// Schwebende Spielleiste mit Pause, Speichern, Shader … anzeigen
    var showGameBar: Bool
    /// Standard-Shader, wenn das System keinen eigenen hat (ID aus `ShaderPreset`)
    var defaultShader: String
    /// Bildfrequenz anzeigen
    var showFPS: Bool
    /// Netzwerk-Port für die RetroArch-Steuerung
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
    /// Reihenfolge der Quellen: "local", "libretro", "steamgriddb", "screenscraper"
    var sources: [String]
    var steamGridDBKey: String
    var screenScraper: ScreenScraperConfig
}

struct ScreenScraperConfig: Codable, Equatable {
    var devId: String
    var devPassword: String
    var user: String
    var password: String
}

struct HomebrewConfig: Codable, Equatable {
    var enabled: Bool
    /// Such-Schnittstelle von Homebrew Hub
    var api: String
    var pageSize: Int
    /// Plattform aus Homebrew Hub → System-ID der App
    var platforms: [String: String]
    /// Handverlesene Höhepunkte (Slugs)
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
    /// Kurzname für Symbole, z. B. „SNES“
    var short: String?
    /// Standard-Unterordner (für „Ordner anlegen“).
    var folder: String
    /// Ordnernamen, an denen das System erkannt wird (Groß-/Kleinschreibung und Sonderzeichen egal).
    var aliases: [String]?
    var extensions: [String]
    var emulator: String
    var core: String?
    var options: [EmulatorOption]?
    var libretroName: String?
    var screenScraperId: Int?
    var wikiTitle: String?
    var wikidataPlatform: String?
    /// Eigene Logo-Dateien auf Wikimedia Commons (der Reihe nach versucht), sonst Wikidata-Logo
    var logoFiles: [String]?
    /// Optische Größe des Logos angleichen (1 = normal)
    var logoScale: Double?
    var enabled: Bool
    /// BIOS-Prüfung (nur Warnung). "a|b" = eine der Dateien, Endung "/" = Ordner darf nicht leer sein.
    var bios: [String]?
    var extraArgs: [String]?
    /// Ordner gilt als Spiel, wenn diese Datei darin liegt (z. B. PS3: PS3_GAME/USRDIR/EBOOT.BIN).
    var directoryMarker: String?
    var upscale: Bool?
    var iniPatches: [IniPatch]?
    /// Immer beim Start (z. B. Grafiktreiber für Cores, die OpenGL brauchen)
    var basePatches: [IniPatch]?
    /// Shader dieses Systems (ID aus `ShaderPreset`), sonst Standard aus `game.defaultShader`
    var shader: String?
    /// Interne Auflösung dieses Systems, sonst `upscaling.factor`
    var factor: Int?

    var shortName: String { short ?? String(name.prefix(4)).uppercased() }
}

extension String {
    var expandingTilde: String { (self as NSString).expandingTildeInPath }
    var abbreviatingTilde: String { (self as NSString).abbreviatingWithTildeInPath }
    /// Kleinbuchstaben, nur Buchstaben und Ziffern – für tolerante Vergleiche.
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

    /// Einmalig: Daten aus der Zeit als „RetroLauncher“ übernehmen. Der alte Ordner wird verschoben und
    /// durch einen Verweis ersetzt, damit gespeicherte Pfade (z. B. in config.json) weiter stimmen.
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
