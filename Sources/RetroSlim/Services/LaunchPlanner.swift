import AppKit
import Foundation

struct LaunchPlan {
    var emulatorName: String
    var executable: URL
    var arguments: [String]
    var environment: [String: String]
    var iniPatches: [IniPatch]
    /// File written before launch (e.g. RetroArch --appendconfig).
    var generatedFile: (url: URL, content: String)?
    var warnings: [String]
    /// Folder the emulator starts in (DOSBox: eXo configs name host paths relative to the collection's “eXo” folder)
    var workingDirectory: URL? = nil
}

/// Builds the concrete command line from configuration + game. Purely functional, hence testable.
enum LaunchPlanner {
    /// RetroArch as a quiet engine room: Vulkan (RetroArch 1.22's Metal driver on macOS 14+ hangs a few seconds in –
    /// its display link sits on a view that's never in the window, so nothing wakes the main loop; Vulkan keeps
    /// running. Vulkan fixes its pixel density when the window is created, so the game window opens straight on its
    /// screen and a move to a screen with other density gets a restart hint, see EmulatorLauncher.watchScreen),
    /// shaders switched on (they only apply when enabled), no load animation, no chatter. What's left – achievement unlocks
    /// and the rare important note – shows small at the bottom. The RetroArch menu has no controller combo
    /// (the app's game bar does that job); F1 still opens it for experts.
    static let quietRetroArchLines: [String] = [
        "video_driver = \"vulkan\"",
        "video_shader_enable = \"true\"",
        "menu_show_load_content_animation = \"false\"",
        "menu_widget_scale_auto = \"false\"",
        "menu_widget_scale_factor = \"0.62\"",
        "menu_widget_scale_factor_windowed = \"0.62\"",
        "video_font_size = \"16\"",
        "video_msg_pos_x = \"0.025\"",
        "video_msg_pos_y = \"0.04\"",
        "notification_show_cheats_applied = \"false\"",
        "notification_show_patch_applied = \"false\"",
        "notification_show_save_state = \"false\"",
        "notification_show_screenshot = \"false\"",
        "notification_show_screenshot_flash = \"0\"",
        "notification_show_fast_forward = \"false\"",
        "notification_show_refresh_rate = \"false\"",
        "notification_show_set_initial_disk = \"false\"",
        "notification_show_disk_control = \"false\"",
        "notification_show_autoconfig_fails = \"false\"",
        "notification_show_netplay_extra = \"false\"",
        "cheevos_visibility_summary = \"0\"",
        "cheevos_visibility_account = \"false\"",
        "cheevos_visibility_progress_tracker = \"false\"",
        "cheevos_visibility_lboard_start = \"false\"",
        "cheevos_visibility_lboard_submit = \"false\"",
        "cheevos_visibility_lboard_cancel = \"false\"",
        "cheevos_visibility_lboard_trackers = \"false\"",
        "cheevos_challenge_indicators = \"false\"",
        "cheevos_appearance_anchor = \"5\"",
        "input_menu_toggle_gamepad_combo = \"0\""
    ]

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

    /// Finds an emulator: configured path → /Applications, ~/Applications → bundle ID → Spotlight.
    /// Returns the path of the .app (or binary).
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

    /// Main BIOS folder: the configured folder, otherwise a “BIOS” folder in or next to a ROM folder
    /// or in the project folder “Retro-Emulator”. Only real BIOS files count – not textures, notes etc.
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

    /// Off in the self-test so the user's real folders don't affect the check.
    static var includeProjectFolder = true

    /// Folders that don't count when checking for BIOS files (created by emulators, or notes).
    private static let nonBIOSNames: Set<String> = ["mupen64plus", "hires_texture", "lies mich.txt", "readme.txt", "desktop.ini", "thumbs.db"]

    /// Does the folder (or a direct subfolder) contain at least one BIOS file?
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

    /// A system's BIOS folder: subfolder with the system ID (e.g. BIOS/ps2) if present, otherwise the main folder.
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

    static func plan(game: Game, system: SystemConfig, config: AppConfig, extra: [String: String] = [:],
                     launchArgs: [String] = [], workingDirectory: URL? = nil) throws -> LaunchPlan {
        guard let emu = config.emulators[system.emulator] else {
            throw SimpleError("Emulator “\(system.emulator)” is not defined in config.json.")
        }
        guard let exe = executable(inApp: emu.path) else {
            throw SimpleError("\(emu.name) isn’t installed yet.\n\nOne click on “Set up now” and RetroSlim fetches it from the official site.")
        }
        guard FileManager.default.fileExists(atPath: game.url.path) else {
            throw SimpleError("The game file has gone missing:\n\(game.url.path)\n\nMoved or renamed? A rescan (⌘R) sorts it out.")
        }

        var vars = variables(for: system, config: config).merging(extra) { _, new in new }
        let window = config.gameWindow
        let fullscreen = window.mode == "fullscreen"
        vars["fullscreen"] = fullscreen ? "true" : "false"
        vars["Fullscreen"] = fullscreen ? "True" : "False"
        vars["port"] = String(window.retroarchPort)
        vars["fps"] = window.showFPS ? "true" : "false"
        vars["padName"] = ControllerManager.sdlName
        vars["factor"] = String(config.factor(for: system))
        vars["w4x3"] = String(640 * config.factor(for: system))
        vars["h4x3"] = String(480 * config.factor(for: system))
        for (key, fallback) in [("winX", "120"), ("winY", "80"), ("winW", "1280"), ("winH", "960")] where vars[key] == nil {
            vars[key] = fallback
        }
        // RetroArch: always starts in a window – framed, or borderless over the whole screen for fullscreen (RetroSlim
        // switches it to fullscreen once the game runs, on that screen; RetroArch's own start goes to the first screen
        // and plays its zoom from a small window).
        let fs = fullscreen && vars["fsW"] != nil
        vars["raX"] = fs ? vars["fsX"] : vars["winX"]
        vars["raY"] = fs ? vars["fsY"] : (vars["raWinY"] ?? vars["winY"])
        vars["raW"] = fs ? vars["fsW"] : vars["winW"]
        vars["raH"] = fs ? vars["fsH"] : vars["winH"]
        // fullscreen starts borderless over the screen; window mode is a normal macOS window (move, resize, minimize)
        vars["raDecorations"] = fs ? "false" : "true"
        vars["raFullscreen"] = fullscreen && !fs ? "true" : "false"
        // Window size for Qt programs (PCSX2): stored window geometry in Qt format
        vars["qtGeometry"] = IniPatcher.qtGeometry(x: Int(vars["winX"] ?? "") ?? 120, y: Int(vars["winY"] ?? "") ?? 80,
                                        width: Int(vars["winW"] ?? "") ?? 1280, height: Int(vars["winH"] ?? "") ?? 960)
        // The same for QSettings ini files (Dolphin's Qt.ini “[renderwidget] geometry”): @ByteArray(\x01\xd9…)
        vars["qtGeometryIni"] = IniPatcher.qtByteArray(vars["qtGeometry"] ?? "")
        vars["romDir"] = game.url.deletingLastPathComponent().path
        vars["romName"] = game.stem
        if (system.gameFolders == true && system.emulator == "scummvm") || game.url.pathExtension.lowercased() == "scummvm" {
            let target = ScummVMDetect.target(for: game)
            vars["gameDir"] = target.dir
            vars["scummTarget"] = target.id ?? "--auto-detect"
            // Catalog games: start in the downloaded language (English versions don't need it)
            if let language = ScummVMDetect.language(for: game), language != "en" { vars["scummLang"] = "--language=\(language)" }
        }
        var warnings = biosWarnings(for: system, vars: vars)

        if let core = system.core {
            let coresDir = (emu.coresDir ?? "").expandingTilde
            let corePath = core.hasSuffix(".dylib") ? core.expandingTilde : "\(coresDir)/\(core)_libretro.dylib"
            guard FileManager.default.fileExists(atPath: corePath) else {
                throw SimpleError("The RetroArch core “\(core)” is missing.\n\nSettings → Emulators → RetroArch → “Download cores” installs it automatically.")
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

        // Shader (only emulators with shaderArgs, e.g. RetroArch)
        var shaderArgs: [String] = []
        if let args = emu.shaderArgs, let preset = ShaderPreset.find(config.shaderID(for: system)), let path = preset.fullPath() {
            if FileManager.default.fileExists(atPath: path) {
                vars["shader"] = path
                shaderArgs = args
            } else {
                warnings.append("Shader “\(preset.name)” is not installed yet – starting without shader. (Settings → Emulators → RetroArch → “Download assets”)")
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
            // Cheats: at launch RetroArch loads <folder>/<core>/<ROM>.cht (put there by CheatService, all off); they're switched on in game
            if emu.control == "retroarch" {
                lines += ["cheat_database_path = \"\(CheatService.activeFolder.path)\"",
                          "apply_cheats_after_load = \"false\"",
                          "apply_cheats_after_toggle = \"true\"",
                          "savestate_thumbnail_enable = \"true\""]
                lines += AchievementService.retroArchLines()
                lines += Self.quietRetroArchLines
                // Developer machine only: RetroArch log next to the build helper (diagnosis of cheats etc.)
                let devLogs = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("RetroLauncherDev/logs")
                if FileManager.default.fileExists(atPath: devLogs.path) {
                    lines += ["log_to_file = \"true\"", "log_to_file_timestamp = \"false\"", "log_verbosity = \"true\"",
                              "frontend_log_level = \"0\"", "libretro_log_level = \"0\"", "log_dir = \"\(devLogs.path)\""]
                }
                if Rewind.systems.contains(system.id) && !AchievementService.hardcoreActive {
                    lines += ["rewind_enable = \"true\"", "rewind_granularity = \"2\"", "rewind_buffer_size = \"40\""]
                }
                if Rewind.systems.contains(system.id) {
                    let autoconfig = expand(append["joypad_autoconfig_dir"] ?? "", vars).expandingTilde
                    lines += RetroArchHold.lines(autoconfigDir: autoconfig, device: ControllerManager.sdlName)
                }
            }
            generated = (url, lines.joined(separator: "\n") + "\n")
            vars["appendconfig"] = url.path
        }

        // Replace {rom} last so special characters in the file name change nothing
        func expandAll(_ s: String) -> String { expand(s, vars).replacingOccurrences(of: "{rom}", with: game.url.path) }

        var args: [String] = []
        for arg in emu.args {
            switch arg {
            case "{upscale}": args += upscaleArgs.map(expandAll)
            case "{shaderArgs}": args += shaderArgs.map(expandAll)
            case "{fullscreenArgs}": args += fullscreenArgs.map(expandAll)
            case "{extra}": args += (system.extraArgs ?? []).map(expandAll)
            case "{launchArgs}": args += launchArgs
            default:
                let value = expandAll(arg)
                if !value.isEmpty && !(value.hasPrefix("{") && value.hasSuffix("}")) { args.append(value) }
            }
        }
        // Append the game unless the arguments already name it ({rom}, or {gameDir} for ScummVM – the target must be last there)
        if !emu.args.contains(where: { $0.contains("{rom}") || $0.contains("{gameDir}") || $0 == "{launchArgs}" }) { args.append(game.url.path) }

        var env: [String: String] = [:]
        for (k, v) in emu.env ?? [:] { env[k] = expandAll(v) }

        return LaunchPlan(emulatorName: emu.name, executable: exe, arguments: args, environment: env,
                          iniPatches: patches, generatedFile: generated, warnings: warnings, workingDirectory: workingDirectory)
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
                let hint = names.isEmpty ? "BIOS files" : names.joined(separator: " or ")
                warnings.append("BIOS for \(system.name) is missing: \(hint). Put your BIOS file in the BIOS folder (Settings → General).")
            }
        }
        return warnings
    }
}

/// Sets keys in INI files (changes only the affected lines).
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
                warnings.append("Upscaling: \((file as NSString).lastPathComponent) doesn’t exist yet. Launch the emulator once, then the setting applies.")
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
                warnings.append("\((file as NSString).lastPathComponent) could not be changed (\(error.localizedDescription)).")
            }
        }
        return warnings
    }

    /// Returns true if something changed.
    /// Window geometry like QWidget::saveGeometry (Qt 6, version 3.0), Base64 – that's how PCSX2 remembers its window size.
    /// x/y = top left corner of the window (incl. title bar), counted from the top.
    static func qtGeometry(x: Int, y: Int, width: Int, height: Int, titleBar: Int = 28) -> String {
        var data = Data()
        func u32(_ v: UInt32) { withUnsafeBytes(of: v.bigEndian) { data.append(contentsOf: $0) } }
        func i32(_ v: Int) { withUnsafeBytes(of: Int32(truncatingIfNeeded: v).bigEndian) { data.append(contentsOf: $0) } }
        func u16(_ v: UInt16) { withUnsafeBytes(of: v.bigEndian) { data.append(contentsOf: $0) } }
        func rect(_ x: Int, _ y: Int, _ w: Int, _ h: Int) { i32(x); i32(y); i32(x + w - 1); i32(y + h - 1) }
        u32(0x01D9D0CB)
        u16(3); u16(0)
        rect(x, y, width, height + titleBar)          // Rahmen
        rect(x, y + titleBar, width, height)          // normal geometry
        // Qt moves a restored window onto the screen with this number – it has to be the game's screen, otherwise
        // PCSX2 opened on the first screen (6.12., second monitor). Qt's order matches NSScreen.screens (primary first).
        let primaryTop = NSScreen.screens.first?.frame.maxY ?? 0
        let center = NSPoint(x: CGFloat(x + width / 2), y: primaryTop - CGFloat(y + height / 2))
        let index = NSScreen.screens.firstIndex { NSMouseInRect(center, $0.frame, false) } ?? 0
        i32(index)                                    // screen
        data.append(0); data.append(0)                // not maximized, not fullscreen
        i32(Int(NSScreen.screens.indices.contains(index) ? NSScreen.screens[index].frame.width : (NSScreen.main?.frame.width ?? 1920)))
        rect(x, y + titleBar, width, height)          // Geometrie
        return data.base64EncodedString()
    }

    /// Base64 → QSettings' own ini spelling of a QByteArray. Every byte as \xHH: Qt reads hex digits greedily, and the
    /// next byte always starts with a backslash, so no digit can run into the escape before it.
    static func qtByteArray(_ base64: String) -> String {
        guard let data = Data(base64Encoded: base64) else { return "" }
        return "@ByteArray(" + data.map { String(format: "\\x%x", $0) }.joined() + ")"
    }

    /// Removes a key (e.g. an earlier setting that's being reverted).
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
