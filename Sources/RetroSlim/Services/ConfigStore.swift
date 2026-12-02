import AppKit
import Foundation
import Observation

@MainActor @Observable
final class ConfigStore {
    var config: AppConfig
    var loadError: String?
    let configURL: URL
    @ObservationIgnored private var lastModified: Date?

    init() {
        configURL = AppPaths.support.appendingPathComponent("config.json")
        config = DefaultConfig.make()
        load()
    }

    func load() {
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: configURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            if !fm.fileExists(atPath: configURL.path) {
                try Data(DefaultConfig.json.utf8).write(to: configURL, options: .atomic)
            }
            try migrateIfNeeded()
            let data = try Data(contentsOf: configURL)
            let decoded = try JSONDecoder().decode(AppConfig.self, from: data)
            if decoded != config { config = decoded }
            loadError = nil
        } catch let error as DecodingError {
            loadError = "config.json ist fehlerhaft – Standardwerte aktiv.\n\(Self.describe(error))"
        } catch {
            loadError = "config.json konnte nicht gelesen werden: \(error.localizedDescription)"
        }
        lastModified = modificationDate()
    }

    /// Ältere Konfigurationen durch die neue ersetzen (Bibliotheksordner und API-Key bleiben erhalten).
    private func migrateIfNeeded() throws {
        let data = try Data(contentsOf: configURL)
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        let version = object["version"] as? Int ?? 0
        guard version < AppConfig.currentVersion else { return }

        var fresh = DefaultConfig.make()
        // Eigene Einstellungen übernehmen
        if let folders = object["libraryFolders"] as? [String] { fresh.libraryFolders = folders }
        if let bios = object["biosDir"] as? String { fresh.biosDir = bios }
        if let appearance = object["appearance"] as? String { fresh.appearance = appearance }
        if let resume = object["resume"] as? Bool { fresh.resume = resume }
        if let emulators = object["emulators"] as? [String: Any] {
            for (key, value) in emulators {
                if let path = (value as? [String: Any])?["path"] as? String, fresh.emulators[key] != nil {
                    fresh.emulators[key]?.path = path
                }
            }
        }
        if let systems = object["systems"] as? [[String: Any]] {
            for old in systems {
                guard let id = old["id"] as? String, let index = fresh.systems.firstIndex(where: { $0.id == id }) else { continue }
                // Ab Version 6 ist der Nintendo DS standardmäßig aus (in den Einstellungen wieder einschaltbar)
                if let enabled = old["enabled"] as? Bool, !(id == "nds" && version < 6) { fresh.systems[index].enabled = enabled }
                if let emulator = old["emulator"] as? String, fresh.emulators[emulator] != nil {
                    fresh.systems[index].emulator = emulator
                    fresh.systems[index].core = old["core"] as? String
                }
                if let shader = old["shader"] as? String { fresh.systems[index].shader = shader }
                if let factor = old["factor"] as? Int { fresh.systems[index].factor = factor }
            }
        }
        if let upscaling = object["upscaling"] as? [String: Any] {
            if let enabled = upscaling["enabled"] as? Bool { fresh.upscaling.enabled = enabled }
            if let factor = upscaling["factor"] as? Int { fresh.upscaling.factor = factor }
        }
        if let metadata = object["metadata"] as? [String: Any], let language = metadata["language"] as? String {
            fresh.metadata.language = language
        }
        if let root = object["libraryRoot"] as? String {
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: root.expandingTilde, isDirectory: &isDir), isDir.boolValue {
                fresh.libraryFolders = [root]
            }
        }
        if let covers = object["covers"] as? [String: Any], let key = covers["steamGridDBKey"] as? String {
            fresh.covers.steamGridDBKey = key
        }
        // Spielfenster-Einstellungen (Modus, Spielleiste, Shader, FPS) übernehmen
        if let game = object["game"], let data = try? JSONSerialization.data(withJSONObject: game),
           let old = try? JSONDecoder().decode(GameWindowConfig.self, from: data) {
            fresh.game = old
        }
        if let controller = object["controller"], let data = try? JSONSerialization.data(withJSONObject: controller),
           let old = try? JSONDecoder().decode(ControllerConfig.self, from: data) {
            fresh.controller = old
        }
        try encode(fresh).write(to: configURL, options: .atomic)
    }

    /// Lädt neu, wenn die Datei extern geändert wurde (z. B. im Texteditor).
    func reloadIfChangedOnDisk() {
        if modificationDate() != lastModified { load() }
    }

    func save() {
        guard loadError == nil else { return } // fehlerhafte Datei des Nutzers nicht überschreiben
        do {
            try encode(config).write(to: configURL, options: .atomic)
            lastModified = modificationDate()
        } catch {
            loadError = "Speichern fehlgeschlagen: \(error.localizedDescription)"
        }
    }

    func resetToDefaults() {
        let folders = config.libraryFolders
        config = DefaultConfig.make()
        config.libraryFolders = folders
        loadError = nil
        save()
    }

    func system(_ id: String) -> SystemConfig? { config.systems.first { $0.id == id } }

    func revealInFinder() { NSWorkspace.shared.activateFileViewerSelecting([configURL]) }
    func openInEditor() { NSWorkspace.shared.open(configURL) }

    private func encode(_ config: AppConfig) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes, .sortedKeys]
        return try encoder.encode(config)
    }

    private func modificationDate() -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: configURL.path))?[.modificationDate] as? Date
    }

    private static func describe(_ error: DecodingError) -> String {
        func path(_ ctx: DecodingError.Context) -> String {
            ctx.codingPath.map { key in key.intValue.map { "\($0)" } ?? key.stringValue }.joined(separator: ".")
        }
        switch error {
        case .keyNotFound(let key, let ctx): return "Feld „\(key.stringValue)“ fehlt bei \(path(ctx))"
        case .typeMismatch(_, let ctx), .valueNotFound(_, let ctx): return "Falscher Typ bei \(path(ctx))"
        case .dataCorrupted(let ctx): return "Ungültiges JSON: \(ctx.debugDescription)"
        @unknown default: return error.localizedDescription
        }
    }
}
