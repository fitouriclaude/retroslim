import AppKit
import Foundation

struct LaunchPlan {
    var emulatorName: String
    var executable: URL
    var arguments: [String]
    var environment: [String: String]
    var iniPatches: [IniPatch]
    /// Datei, die vor dem Start geschrieben wird (z. B. RetroArch --appendconfig).
    var generatedFile: (url: URL, content: String)?
    var warnings: [String]
}

/// Baut aus Konfiguration + Spiel den konkreten Kommandozeilenaufruf. Rein funktional, daher testbar.
enum LaunchPlanner {
    // MARK: Emulator finden

    static func executable(inApp path: String) -> URL? {
        let expanded = path.expandingTilde
        if expanded.hasSuffix(".app") {
            guard let bundle = Bundle(path: expanded), let exe = bundle.executableURL,
                  FileManager.default.isExecutableFile(atPath: exe.path) else { return nil }
            return exe
        }
        return FileManager.default.isExecutableFile(atPath: expanded) ? URL(fileURLWithPath: expanded) : nil
    }

    /// Kompatibilität: prüft nur den konfigurierten Pfad.
    static func resolveExecutable(_ path: String) -> URL? { executable(inApp: path) }

    /// Sucht einen Emulator: konfigurierter Pfad → /Applications, ~/Applications → Bundle-ID → Spotlight.
    /// Gibt den Pfad der .app (bzw. Binary) zurück.
    static func locate(_ emu: EmulatorConfig) -> String? {
        if executable(inApp: emu.path) != nil { return emu.path }
        let fm = FileManager.default
        let names = emu.appNames ?? []
        for dir in ["/Applications", AppPaths.userApplications.path, "/Applications/Emulators", "\(AppPaths.userApplications.path)/Emulators"] {
            for name in names where !name.contains("*") {
                let candidate = "\(dir)/\(name)"
                if fm.fileExists(atPath: candidate), executable(inApp: candidate) != nil { return candidate.abbreviatingTilde }
            }
        }
        var queries: [String] = []
        for id in emu.bundleIds ?? [] {
            queries.append("kMDItemCFBundleIdentifier == '\(id.replacingOccurrences(of: "'", with: ""))'")
        }
        for name in names {
            queries.append("kMDItemContentType == 'com.apple.application-bundle' && kMDItemFSName == '\(name.replacingOccurrences(of: "'", with: ""))'c")
        }
        for query in queries {
            for path in spotlight(query) where executable(inApp: path) != nil && !path.contains("/.Trash/") && !path.hasPrefix("/Volumes/") {
                return path.abbreviatingTilde
            }
        }
        return nil
    }

    private static func spotlight(_ query: String) -> [String] {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/mdfind")
        p.arguments = [query]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: data, as: UTF8.self).split(separator: "\n").map(String.init)
    }

    // MARK: Startaufruf

    /// BIOS-Hauptordner: der eingestellte Ordner, sonst ein Ordner „BIOS“ in oder neben einem ROM-Ordner
    /// bzw. im Projektordner „Retro-Emulator“. Zählt nur echte BIOS-Dateien – Texturen, Hinweise o. Ä. nicht.
    static func biosRoot(config: AppConfig) -> String {
        let configured = config.biosDir.expandingTilde
        var candidates = [configured]
        for folder in config.libraryFolders {
            let library = URL(fileURLWithPath: folder.expandingTilde, isDirectory: true)
            candidates.append(library.appendingPathComponent("BIOS").path)
            candidates.append(library.deletingLastPathComponent().appendingPathComponent("BIOS").path)
        }
        if includeProjectFolder {
            let home = FileManager.default.homeDirectoryForCurrentUser
            candidates.append(home.appendingPathComponent("Desktop/Retro-Emulator/BIOS").path)
        }
        return candidates.first(where: containsBIOS) ?? configured
    }

    /// Im Selbsttest aus, damit echte Ordner des Nutzers die Prüfung nicht beeinflussen.
    static var includeProjectFolder = true

    /// Ordner, die beim Prüfen auf BIOS-Dateien nicht zählen (von Emulatoren angelegt oder Hinweise).
    private static let nonBIOSNames: Set<String> = ["mupen64plus", "hires_texture", "lies mich.txt", "readme.txt", "desktop.ini", "thumbs.db"]

    /// Enthält der Ordner (oder ein direkter Unterordner) mindestens eine BIOS-Datei?
    static func containsBIOS(_ path: String) -> Bool {
        let fm = FileManager.default
        func entries(_ dir: String) -> [String] {
            ((try? fm.contentsOfDirectory(atPath: dir)) ?? []).filter { !$0.hasPrefix(".") && !nonBIOSNames.contains($0.lowercased()) }
        }
        for item in entries(path) {
            let full = (path as NSString).appendingPathComponent(item)
            var isDir: ObjCBool = false
            fm.fileExists(atPath: full, isDirectory: &isDir)
            if !isDir.boolValue { return true }
            if entries(full).contains(where: { name in
                var sub: ObjCBool = false
                fm.fileExists(atPath: (full as NSString).appendingPathComponent(name), isDirectory: &sub)
                return !sub.boolValue || !entries((full as NSString).appendingPathComponent(name)).isEmpty
            }) { return true }
        }
        return false
    }

    /// BIOS-Ordner eines Systems: Unterordner mit der System-ID (z. B. BIOS/ps2), falls vorhanden, sonst der Hauptordner.
    static func biosDir(for system: SystemConfig, config: AppConfig) -> String {
        let root = biosRoot(config: config)
        let sub = (root as NSString).appendingPathComponent(system.id)
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: sub, isDirectory: &isDir), isDir.boolValue { return sub }
        return root
    }

    static func variables(for system: SystemConfig, config: AppConfig) -> [String: String] {
        var vars = baseVariables(config: config)
        vars["bios"] = biosDir(for: system, config: config)
        return vars
    }

    static func baseVariables(config: AppConfig) -> [String: String] {
        let factor = max(1, config.upscaling.factor)
        return [
            "factor": String(factor),
            "w4x3": String(640 * factor),
            "h4x3": String(480 * factor),
            "shader": config.upscaling.retroarchShader.expandingTilde,
            "bios": biosRoot(config: config),
            "resume": config.resume ? "true" : "false",
        ]
    }

    static func plan(game: Game, system: SystemConfig, config: AppConfig, extra: [String: String] = [:]) throws -> LaunchPlan {
        guard let emu = config.emulators[system.emulator] else {
            throw SimpleError("Emulator „\(system.emulator)“ ist in config.json nicht definiert.")
        }
        guard let exe = executable(inApp: emu.path) else {
            throw SimpleError("\(emu.name) ist nicht installiert.\n\nTipp: Einstellungen → Emulatoren → „Installieren“ – oder auf der Systemseite „\(emu.name) installieren“ klicken.")
        }
        guard FileManager.default.fileExists(atPath: game.url.path) else {
            throw SimpleError("Die Spieldatei existiert nicht mehr:\n\(game.url.path)")
        }

        var vars = variables(for: system, config: config).merging(extra) { _, new in new }
        let window = config.gameWindow
        let fullscreen = window.mode == "fullscreen"
        vars["fullscreen"] = fullscreen ? "true" : "false"
        vars["Fullscreen"] = fullscreen ? "True" : "False"
        vars["port"] = String(window.retroarchPort)
        vars["fps"] = window.showFPS ? "true" : "false"
        vars["factor"] = String(config.factor(for: system))
        vars["w4x3"] = String(640 * config.factor(for: system))
        vars["h4x3"] = String(480 * config.factor(for: system))
        for (key, fallback) in [("winX", "120"), ("winY", "80"), ("winW", "1280"), ("winH", "960")] where vars[key] == nil {
            vars[key] = fallback
        }
        // Fenstergröße für Qt-Programme (PCSX2): gespeicherte Fenstergeometrie im Qt-Format
        vars["qtGeometry"] = IniPatcher.qtGeometry(x: Int(vars["winX"] ?? "") ?? 120, y: Int(vars["winY"] ?? "") ?? 80,
                                        width: Int(vars["winW"] ?? "") ?? 1280, height: Int(vars["winH"] ?? "") ?? 960)
        vars["romDir"] = game.url.deletingLastPathComponent().path
        vars["romName"] = game.stem
        var warnings = biosWarnings(for: system, vars: vars)

        if let core = system.core {
            let coresDir = (emu.coresDir ?? "").expandingTilde
            let corePath = core.hasSuffix(".dylib") ? core.expandingTilde : "\(coresDir)/\(core)_libretro.dylib"
            guard FileManager.default.fileExists(atPath: corePath) else {
                throw SimpleError("Der RetroArch-Core „\(core)“ fehlt.\n\nEinstellungen → Emulatoren → RetroArch → „Cores laden“ installiert ihn automatisch.")
            }
            vars["core"] = corePath
            vars["coresDir"] = coresDir
        }

        var upscaleArgs: [String] = []
        var patches: [IniPatch] = (emu.basePatches ?? []) + (system.basePatches ?? [])
        if config.upscaling.enabled && system.upscale != false {
            upscaleArgs = emu.upscaleArgs ?? []
            patches += (emu.iniPatches ?? []) + (system.iniPatches ?? [])
        }

        // Shader (nur Emulatoren mit shaderArgs, z. B. RetroArch)
        var shaderArgs: [String] = []
        if let args = emu.shaderArgs, let preset = ShaderPreset.find(config.shaderID(for: system)), let path = preset.fullPath() {
            if FileManager.default.fileExists(atPath: path) {
                vars["shader"] = path
                shaderArgs = args
            } else {
                warnings.append("Shader „\(preset.name)“ ist noch nicht installiert – Start ohne Shader. (Einstellungen → Emulatoren → RetroArch → „Zusatzdateien laden“)")
            }
        }
        let fullscreenArgs = fullscreen ? (emu.fullscreenArgs ?? []) : []
        if config.controller.profile != "none" {
            patches += emu.controllerPatches?[config.controller.profile] ?? []
        }
        patches = patches.map {
            IniPatch(file: expand($0.file, vars).expandingTilde, section: $0.section, key: $0.key,
                     value: expand($0.value, vars), create: $0.create, remove: $0.remove)
        }

        var generated: (url: URL, content: String)?
        if let append = emu.appendConfig {
            let url = AppPaths.support.appendingPathComponent("generated/\(system.emulator).cfg")
            var lines = append.keys.sorted().map { key -> String in
                var value = expand(append[key] ?? "", vars)
                if value.hasPrefix("~") { value = value.expandingTilde }
                return "\(key) = \"\(value)\""
            }
            // Cheats: RetroArch lädt beim Start <Ordner>/<Core>/<ROM>.cht (legt CheatService ab, alle aus); eingeschaltet wird im Spiel
            if emu.control == "retroarch" {
                lines += ["cheat_database_path = \"\(CheatService.activeFolder.path)\"",
                          "apply_cheats_after_load = \"false\"",
                          "apply_cheats_after_toggle = \"true\""]
            }
            generated = (url, lines.joined(separator: "\n") + "\n")
            vars["appendconfig"] = url.path
        }

        // {rom} zuletzt ersetzen, damit Sonderzeichen im Dateinamen nichts verändern
        func expandAll(_ s: String) -> String { expand(s, vars).replacingOccurrences(of: "{rom}", with: game.url.path) }

        var args: [String] = []
        for arg in emu.args {
            switch arg {
            case "{upscale}": args += upscaleArgs.map(expandAll)
            case "{shaderArgs}": args += shaderArgs.map(expandAll)
            case "{fullscreenArgs}": args += fullscreenArgs.map(expandAll)
            case "{extra}": args += (system.extraArgs ?? []).map(expandAll)
            default:
                let value = expandAll(arg)
                if !value.isEmpty && !(value.hasPrefix("{") && value.hasSuffix("}")) { args.append(value) }
            }
        }
        if !emu.args.contains(where: { $0.contains("{rom}") }) { args.append(game.url.path) }

        var env: [String: String] = [:]
        for (k, v) in emu.env ?? [:] { env[k] = expandAll(v) }

        return LaunchPlan(emulatorName: emu.name, executable: exe, arguments: args, environment: env,
                          iniPatches: patches, generatedFile: generated, warnings: warnings)
    }

    static func expand(_ s: String, _ vars: [String: String]) -> String {
        var result = s
        for (key, value) in vars { result = result.replacingOccurrences(of: "{\(key)}", with: value) }
        return result
    }

    static func biosWarnings(for system: SystemConfig, vars: [String: String]) -> [String] {
        let fm = FileManager.default
        var warnings: [String] = []
        for entry in system.bios ?? [] {
            let options = expand(entry, vars).split(separator: "|").map { String($0).trimmingCharacters(in: .whitespaces) }
            let ok = options.contains { option in
                let path = option.expandingTilde
                if option.hasSuffix("/") {
                    let items = (try? fm.contentsOfDirectory(atPath: path))?.filter { !$0.hasPrefix(".") } ?? []
                    return !items.isEmpty
                }
                return fm.fileExists(atPath: path)
            }
            if !ok {
                let names = options.map { ($0 as NSString).lastPathComponent }.filter { !$0.isEmpty }
                let hint = names.isEmpty ? "BIOS-Dateien" : names.joined(separator: " oder ")
                warnings.append("BIOS für \(system.name) fehlt: \(hint). Eigene BIOS-Datei in den BIOS-Ordner legen (Einstellungen → Allgemein).")
            }
        }
        return warnings
    }
}

/// Setzt Schlüssel in INI-Dateien (ändert nur die betroffenen Zeilen).
enum IniPatcher {
    @discardableResult
    static func apply(_ patches: [IniPatch]) -> [String] {
        var warnings: [String] = []
        var order: [String] = []
        var byFile: [String: [IniPatch]] = [:]
        for p in patches {
            if byFile[p.file] == nil { order.append(p.file) }
            byFile[p.file, default: []].append(p)
        }
        let fm = FileManager.default
        for file in order {
            let filePatches = byFile[file] ?? []
            let exists = fm.fileExists(atPath: file)
            if !exists && !filePatches.contains(where: { $0.create == true }) {
                warnings.append("Upscaling: \((file as NSString).lastPathComponent) existiert noch nicht. Den Emulator einmal starten, danach greift die Einstellung.")
                continue
            }
            do {
                var lines: [String] = []
                if exists {
                    lines = try String(contentsOfFile: file, encoding: .utf8).components(separatedBy: "\n")
                } else {
                    try fm.createDirectory(atPath: (file as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
                }
                var changed = !exists
                for p in filePatches where exists || p.create == true {
                    if p.remove == true { if remove(&lines, section: p.section, key: p.key) { changed = true } }
                    else if set(&lines, section: p.section, key: p.key, value: p.value) { changed = true }
                }
                guard changed else { continue }
                var text = lines.joined(separator: "\n")
                if !text.hasSuffix("\n") { text += "\n" }
                try text.write(toFile: file, atomically: true, encoding: .utf8)
            } catch {
                warnings.append("\((file as NSString).lastPathComponent) konnte nicht geändert werden (\(error.localizedDescription)).")
            }
        }
        return warnings
    }

    /// Gibt true zurück, wenn sich etwas geändert hat.
    /// Fenstergeometrie wie QWidget::saveGeometry (Qt 6, Version 3.0), Base64 – so merkt sich PCSX2 die Fenstergröße.
    /// x/y = linke obere Ecke des Fensters (inkl. Titelleiste), von oben gezählt.
    static func qtGeometry(x: Int, y: Int, width: Int, height: Int, titleBar: Int = 28) -> String {
        var data = Data()
        func u32(_ v: UInt32) { withUnsafeBytes(of: v.bigEndian) { data.append(contentsOf: $0) } }
        func i32(_ v: Int) { withUnsafeBytes(of: Int32(truncatingIfNeeded: v).bigEndian) { data.append(contentsOf: $0) } }
        func u16(_ v: UInt16) { withUnsafeBytes(of: v.bigEndian) { data.append(contentsOf: $0) } }
        func rect(_ x: Int, _ y: Int, _ w: Int, _ h: Int) { i32(x); i32(y); i32(x + w - 1); i32(y + h - 1) }
        u32(0x01D9D0CB)
        u16(3); u16(0)
        rect(x, y, width, height + titleBar)          // Rahmen
        rect(x, y + titleBar, width, height)          // normale Geometrie
        i32(0)                                        // Bildschirm
        data.append(0); data.append(0)                // nicht maximiert, kein Vollbild
        i32(Int(NSScreen.main?.frame.width ?? 1920))
        rect(x, y + titleBar, width, height)          // Geometrie
        return data.base64EncodedString()
    }

    /// Entfernt einen Schlüssel (z. B. eine frühere Einstellung, die zurückgenommen wird).
    static func remove(_ lines: inout [String], section: String, key: String) -> Bool {
        var inSection = section.isEmpty
        for i in lines.indices {
            let t = lines[i].trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("[") && t.hasSuffix("]") {
                if inSection && !section.isEmpty { return false }
                inSection = String(t.dropFirst().dropLast()) == section
                continue
            }
            guard inSection, let eq = t.firstIndex(of: "=") else { continue }
            if t[..<eq].trimmingCharacters(in: .whitespaces) == key {
                lines.remove(at: i)
                return true
            }
        }
        return false
    }

    static func set(_ lines: inout [String], section: String, key: String, value: String) -> Bool {
        var inSection = section.isEmpty
        var sectionFound = section.isEmpty
        var insertAt: Int?
        for i in lines.indices {
            let t = lines[i].trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("[") && t.hasSuffix("]") {
                if inSection { insertAt = i; break }
                inSection = String(t.dropFirst().dropLast()) == section
                if inSection { sectionFound = true }
                continue
            }
            guard inSection, let eq = t.firstIndex(of: "=") else { continue }
            if t[..<eq].trimmingCharacters(in: .whitespaces) == key {
                let current = t[t.index(after: eq)...].trimmingCharacters(in: .whitespaces)
                if current == value { return false }
                lines[i] = "\(key) = \(value)"
                return true
            }
        }
        let newLine = "\(key) = \(value)"
        if sectionFound {
            var idx = insertAt ?? lines.count
            while idx > 0, lines[idx - 1].trimmingCharacters(in: .whitespaces).isEmpty { idx -= 1 }
            lines.insert(newLine, at: idx)
        } else {
            while let last = lines.last, last.trimmingCharacters(in: .whitespaces).isEmpty { lines.removeLast() }
            if !lines.isEmpty { lines.append("") }
            lines.append("[\(section)]")
            lines.append(newLine)
        }
        return true
    }
}
