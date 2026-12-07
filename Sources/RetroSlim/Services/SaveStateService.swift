import AppKit
import Foundation
import UniformTypeIdentifiers

/// Saves (save data and save states) of RetroArch games: find, export and import.
/// RetroArch stores them as “<ROM name>.srm” or “<ROM name>.state1” … – depending on the settings
/// right in the saves folder, in a subfolder per core or next to the game.
enum SaveStateService {
    struct Found: Hashable, Sendable {
        let url: URL
        /// Suffix after the ROM name, e.g. “srm”, “state1”, “state.auto”
        let suffix: String
        var isState: Bool { suffix.hasPrefix("state") }
    }

    /// Suffixes that belong to a game (save data and save states including the preview image)
    private static let pattern = try? NSRegularExpression(
        pattern: #"\.((srm|sav|rtc|eep|mpk|fla|sra|bkr|bcr|smpc|ldci)|state[0-9]*(\.auto)?(\.png)?)$"#, options: [.caseInsensitive])

    static func suffix(of fileName: String) -> String? {
        guard let regex = pattern else { return nil }
        let range = NSRange(fileName.startIndex..., in: fileName)
        guard let match = regex.firstMatch(in: fileName, range: range), let r = Range(match.range, in: fileName) else { return nil }
        return String(fileName[r].dropFirst()).lowercased()
    }

    // MARK: RetroArch settings

    private static var retroArchConfig: [String: String] {
        let file = URL(fileURLWithPath: "~/Library/Application Support/RetroArch/config/retroarch.cfg".expandingTilde)
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return [:] }
        var values: [String: String] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: "=", maxSplits: 1)
            guard parts.count == 2 else { continue }
            values[parts[0].trimmingCharacters(in: .whitespaces)] = CheatFile.unquote(parts[1].trimmingCharacters(in: .whitespaces))
        }
        return values
    }

    /// Folder RetroArch writes to for this game (save data or save states).
    static func targetFolder(for game: Game, system: SystemConfig, emulator: EmulatorConfig, states: Bool) -> URL {
        let cfg = retroArchConfig
        let key = states ? "savestate_directory" : "savefile_directory"
        let fallback = states ? "~/Library/Application Support/RetroArch/states" : "~/Library/Application Support/RetroArch/saves"
        let raw = cfg[key] ?? fallback
        let romDir = game.url.deletingLastPathComponent()
        if raw.isEmpty || raw == "default" { return romDir }
        var folder = URL(fileURLWithPath: raw.expandingTilde, isDirectory: true)
        let sortCore = (cfg[states ? "sort_savestates_enable" : "sort_savefiles_enable"] ?? "false") == "true"
        let sortContent = (cfg[states ? "sort_savestates_by_content_enable" : "sort_savefiles_by_content_enable"] ?? "false") == "true"
        if sortContent { folder.appendPathComponent(romDir.lastPathComponent, isDirectory: true) }
        if sortCore, let core = system.core, let name = CheatService.coreNames(core: core, emulator: emulator).first {
            folder.appendPathComponent(name, isDirectory: true)
        }
        return folder
    }

    /// All saves of a game.
    static func find(for game: Game, system: SystemConfig, emulator: EmulatorConfig) -> [Found] {
        let fm = FileManager.default
        let stem = game.url.deletingPathExtension().lastPathComponent
        var folders: [URL] = [game.url.deletingLastPathComponent()]
        for states in [false, true] {
            let target = targetFolder(for: game, system: system, emulator: emulator, states: states)
            folders.append(target)
            // also search without sorting or with another sorting
            let base = URL(fileURLWithPath: (retroArchConfig[states ? "savestate_directory" : "savefile_directory"]
                ?? (states ? "~/Library/Application Support/RetroArch/states" : "~/Library/Application Support/RetroArch/saves")).expandingTilde, isDirectory: true)
            folders.append(base)
            if let core = system.core {
                for name in CheatService.coreNames(core: core, emulator: emulator) { folders.append(base.appendingPathComponent(name, isDirectory: true)) }
            }
            folders.append(base.appendingPathComponent(game.url.deletingLastPathComponent().lastPathComponent, isDirectory: true))
        }
        var seen = Set<String>()
        var result: [Found] = []
        for folder in folders where seen.insert(folder.standardizedFileURL.path).inserted {
            let files = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
            for file in files {
                let name = file.lastPathComponent
                guard name.hasPrefix(stem + "."), let suffix = suffix(of: name),
                      name.count == stem.count + 1 + suffix.count else { continue }
                result.append(Found(url: file, suffix: suffix))
            }
        }
        return result.sorted { $0.url.lastPathComponent < $1.url.lastPathComponent }
    }

    // MARK: Export

    /// Back up saves as ZIP (folders “saves” and “states”).
    @MainActor
    static func export(_ found: [Found], game: Game) async -> String? {
        guard !found.isEmpty else { return "No saves yet." }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(game.title) – Saves.zip".replacingOccurrences(of: "/", with: "-")
        panel.allowedContentTypes = [.zip]
        panel.message = "Export saves of “\(game.title)”"
        guard panel.runModal() == .OK, let destination = panel.url else { return nil }
        let folderName: String = game.url.deletingPathExtension().lastPathComponent
        // copying and zipping off the main thread
        return await Task.detached(priority: .userInitiated) { () -> String in
            let fm = FileManager.default
            let temp = fm.temporaryDirectory.appendingPathComponent("retroslim-export-\(UUID().uuidString)", isDirectory: true)
            defer { try? fm.removeItem(at: temp) }
            let root = temp.appendingPathComponent(folderName, isDirectory: true)
            do {
                for item in found {
                    let sub = root.appendingPathComponent(item.isState ? "states" : "saves", isDirectory: true)
                    try fm.createDirectory(at: sub, withIntermediateDirectories: true)
                    let target = sub.appendingPathComponent(item.url.lastPathComponent)
                    if !fm.fileExists(atPath: target.path) { try fm.copyItem(at: item.url, to: target) }
                }
                if fm.fileExists(atPath: destination.path) { try fm.removeItem(at: destination) }
                try run("/usr/bin/ditto", ["-c", "-k", "--keepParent", root.path, destination.path])
                return "\(found.count) files exported."
            } catch {
                return "Export failed: \(error.localizedDescription)"
            }
        }.value
    }

    // MARK: Import

    /// Take over saves from a ZIP file or single files. The files get this game's ROM name
    /// and land where RetroArch looks for them. Existing ones are replaced after confirmation.
    @MainActor
    static func importFiles(for game: Game, system: SystemConfig, emulator: EmulatorConfig) -> String? {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.message = "Choose a ZIP file or saves (.srm, .sav, .state …) for “\(game.title)”"
        panel.prompt = "Import"
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return nil }
        let fm = FileManager.default
        let temp = fm.temporaryDirectory.appendingPathComponent("retroslim-import-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: temp) }
        var files: [URL] = []
        do {
            try fm.createDirectory(at: temp, withIntermediateDirectories: true)
            for url in panel.urls {
                if url.pathExtension.lowercased() == "zip" {
                    let out = temp.appendingPathComponent(UUID().uuidString, isDirectory: true)
                    try run("/usr/bin/ditto", ["-x", "-k", url.path, out.path])
                    if let walker = fm.enumerator(at: out, includingPropertiesForKeys: [.isRegularFileKey]) {
                        for case let file as URL in walker where !file.path.contains("__MACOSX") && !file.lastPathComponent.hasPrefix("._") {
                            files.append(file)
                        }
                    }
                } else {
                    files.append(url)
                }
            }
        } catch {
            return "Could not read file: \(error.localizedDescription)"
        }
        let usable = files.compactMap { file -> (URL, String)? in
            guard let suffix = suffix(of: file.lastPathComponent) else { return nil }
            return (file, suffix)
        }
        guard !usable.isEmpty else { return "No matching saves found (.srm, .sav, .state …)." }

        let stem = game.url.deletingPathExtension().lastPathComponent
        let existing = find(for: game, system: system, emulator: emulator)
        let saveFolder = existing.first { !$0.isState }?.url.deletingLastPathComponent()
            ?? targetFolder(for: game, system: system, emulator: emulator, states: false)
        let stateFolder = existing.first { $0.isState }?.url.deletingLastPathComponent()
            ?? targetFolder(for: game, system: system, emulator: emulator, states: true)
        let plan = usable.map { file, suffix -> (URL, URL) in
            let folder = suffix.hasPrefix("state") ? stateFolder : saveFolder
            let same = existing.first { $0.suffix == suffix }?.url
            return (file, same ?? folder.appendingPathComponent("\(stem).\(suffix)"))
        }
        let replacing = plan.filter { fm.fileExists(atPath: $0.1.path) }.count
        if replacing > 0 {
            let alert = NSAlert()
            alert.messageText = "Replace existing saves?"
            alert.informativeText = "\(replacing) existing file\(replacing == 1 ? "" : "s") of “\(game.title)” will be replaced by the imported ones."
            alert.addButton(withTitle: "Replace")
            alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        }
        do {
            for (source, target) in plan {
                try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                if fm.fileExists(atPath: target.path) { try fm.removeItem(at: target) }
                try fm.copyItem(at: source, to: target)
            }
            return "\(plan.count) file\(plan.count == 1 ? "" : "s") imported."
        } catch {
            return "Import failed: \(error.localizedDescription)"
        }
    }

    private static func run(_ tool: String, _ args: [String]) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try p.run()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw SimpleError("\(URL(fileURLWithPath: tool).lastPathComponent) reports error \(p.terminationStatus)") }
    }

    /// Search for saves online (GameFAQs collects saves for many games).
    static func onlineSearchURL(for game: Game) -> URL? {
        var components = URLComponents(string: "https://gamefaqs.gamespot.com/search")
        components?.queryItems = [URLQueryItem(name: "game", value: game.title)]
        return components?.url
    }
}
