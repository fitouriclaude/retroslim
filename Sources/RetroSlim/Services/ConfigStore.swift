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
            loadError = "config.json is invalid – using defaults.\n\(Self.describe(error))"
        } catch {
            loadError = "Could not read config.json: \(error.localizedDescription)"
        }
        lastModified = modificationDate()
    }

    /// Replace older configurations with the new one (library folders and API key are kept).
    private func migrateIfNeeded() throws {
        let data = try Data(contentsOf: configURL)
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        let version = object["version"] as? Int ?? 0
        guard version < AppConfig.currentVersion else { return }

        var fresh = DefaultConfig.make()
        // Take over own settings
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
                // From version 6 the Nintendo DS is off by default (can be switched on again in Settings)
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
        fresh.metadata.language = "en" // App is English only
        if let root = object["libraryRoot"] as? String {
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: root.expandingTilde, isDirectory: &isDir), isDir.boolValue {
                fresh.libraryFolders = [root]
            }
        }
        if let covers = object["covers"] as? [String: Any], let key = covers["steamGridDBKey"] as? String {
            fresh.covers.steamGridDBKey = key
        }
        // Take over game window settings (mode, game bar, shader, FPS)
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

    /// Reloads when the file was changed externally (e.g. in a text editor).
    func reloadIfChangedOnDisk() {
        if modificationDate() != lastModified { load() }
    }

    func save() {
        guard loadError == nil, !SettingsBackup.isBusy else { return } // don't overwrite the user's broken file / a reset in progress
        do {
            try encode(config).write(to: configURL, options: .atomic)
            lastModified = modificationDate()
        } catch {
            loadError = "Saving failed: \(error.localizedDescription)"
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
        case .keyNotFound(let key, let ctx): return "Field “\(key.stringValue)” missing at \(path(ctx))"
        case .typeMismatch(_, let ctx), .valueNotFound(_, let ctx): return "Wrong type at \(path(ctx))"
        case .dataCorrupted(let ctx): return "Invalid JSON: \(ctx.debugDescription)"
        @unknown default: return error.localizedDescription
        }
    }
}
