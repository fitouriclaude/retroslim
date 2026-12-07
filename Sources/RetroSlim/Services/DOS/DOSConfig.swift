import Foundation

/// Turns DOSBox configs written for Windows (eXo's DOSBox ECE, GOG) into ones DOSBox Staging on the Mac understands,
/// and writes RetroSlim's own layer on top (window, shader, MIDI). Only host-side text changes – what the game sees
/// inside DOS (“C:\GAME”, PATH=…) stays exactly as written.
enum DOSConfig {
    // MARK: Files (DOS text is code page 437: read and written byte for byte)

    static func read(_ url: URL) -> String {
        guard let data = try? Data(contentsOf: url) else { return "" }
        return String(data: data, encoding: .isoLatin1) ?? ""
    }

    static func write(_ text: String, to url: URL) throws {
        guard let data = text.data(using: .isoLatin1, allowLossyConversion: true) else { return }
        try data.write(to: url, options: .atomic)
    }

    // MARK: Translation

    /// Host paths → absolute Mac paths, ECE's MIDI keys → Staging's sections.
    static func translate(_ text: String, base: URL) -> String {
        translateMIDI(rewriteHostPaths(text, base: base))
    }

    /// `.\eXoDOS\doom` (relative to the folder DOSBox runs in) → `/Volumes/…/eXo/eXoDOS/doom`, also `..\file` on mount
    /// lines (GOG). Only when the target exists: eXo also writes `.\` for paths inside DOS (“imgmount d .\cd\x.cue”
    /// after switching to C:), and those must stay as they are.
    static func rewriteHostPaths(_ text: String, base: URL) -> String {
        var lines: [String] = []
        for line in text.components(separatedBy: "\n") {
            lines.append(rewriteLine(line.hasSuffix("\r") ? String(line.dropLast()) : line, base: base))
        }
        return lines.joined(separator: "\n")
    }

    static func rewriteLine(_ line: String, base: URL) -> String {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        let command = trimmed.drop(while: { $0 == "@" }).split(separator: " ").first.map { $0.lowercased() } ?? ""
        let isMount = command == "mount" || command == "imgmount"
        // Config values: “romdir = .\mt32”, “soundfont=.\mt32\SoundCanvas.sf2”
        if !isMount, !trimmed.hasPrefix("#"), let eq = trimmed.firstIndex(of: "="), !trimmed.hasPrefix("[") {
            let key = trimmed[..<eq].trimmingCharacters(in: .whitespaces)
            let value = trimmed[trimmed.index(after: eq)...].trimmingCharacters(in: .whitespaces)
            if key.range(of: " ") == nil, value.hasPrefix(".\\") || value.hasPrefix("./"),
               let resolved = resolve(String(value.dropFirst(2)), base: base) {
                return "\(key) = \(resolved)"
            }
            return line
        }
        guard isMount else { return line }
        // Mount arguments: quoted or plain tokens, host paths start with .\ ..\ ./ ../
        var out = ""
        var token = ""
        var quoted = false
        var inQuote = false
        func flush() {
            guard !token.isEmpty || quoted else { return }
            var value = token
            if value.hasPrefix(".\\") || value.hasPrefix("./") || value.hasPrefix("..\\") || value.hasPrefix("../") || value == ".." {
                let relative = value.hasPrefix(".\\") || value.hasPrefix("./") ? String(value.dropFirst(2)) : value
                if let resolved = resolve(relative, base: base) { value = resolved }
            }
            out += (quoted || value.contains(" ")) ? "\"\(value)\"" : value
            token = ""
            quoted = false
        }
        for ch in line {
            if ch == "\"" {
                inQuote.toggle()
                quoted = true
            } else if !inQuote && (ch == " " || ch == "\t") {
                flush()
                out.append(ch)
            } else {
                token.append(ch)
            }
        }
        flush()
        return out
    }

    /// Relative host path (backslashes allowed) → existing absolute path, case-insensitive like Windows.
    /// No trailing slash: DOSBox would refuse to mount “…/eXoDOS/”.
    static func resolve(_ relative: String, base: URL) -> String? {
        let parts = relative.split(whereSeparator: { $0 == "\\" || $0 == "/" }).map(String.init)
        var current = base.standardizedFileURL
        if parts.isEmpty { return current.path }
        let fm = FileManager.default
        for part in parts {
            if part == "." { continue }
            if part == ".." { current = current.deletingLastPathComponent(); continue }
            let direct = current.appendingPathComponent(part)
            if fm.fileExists(atPath: direct.path) { current = direct; continue }
            guard let entries = try? fm.contentsOfDirectory(atPath: current.path),
                  let match = entries.first(where: { $0.caseInsensitiveCompare(part) == .orderedSame }) else { return nil }
            current = current.appendingPathComponent(match)
        }
        return fm.fileExists(atPath: current.path) ? current.path : nil
    }

    /// DOSBox ECE keeps MT-32/FluidSynth settings in [midi] (“mt32.romdir”, “fluid.soundfont”); Staging has its own
    /// [mt32] and [fluidsynth] sections. ECE-only tuning keys go, “mididevice = default” becomes “auto”.
    static func translateMIDI(_ text: String) -> String {
        let lower = text.lowercased()
        guard lower.contains("mt32.") || lower.contains("fluid.") || lower.contains("mididevice") else { return text }
        var section = ""
        var romdir: String?
        var soundfont: String?
        var out: [String] = []
        for line in text.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("[") {
                section = trimmed.lowercased()
                out.append(line)
                continue
            }
            if section == "[midi]", !trimmed.hasPrefix("#"), let eq = trimmed.firstIndex(of: "=") {
                let key = trimmed[..<eq].trimmingCharacters(in: .whitespaces).lowercased()
                let value = trimmed[trimmed.index(after: eq)...].trimmingCharacters(in: .whitespaces)
                if key == "mt32.romdir" { romdir = value; continue }
                if key == "fluid.soundfont" { soundfont = value; continue }
                if key.hasPrefix("mt32.") || key.hasPrefix("fluid.") { continue }
                if key == "mididevice", value.lowercased() == "default" { out.append("mididevice = auto"); continue }
            }
            out.append(line)
        }
        let sections = Set(out.map { $0.trimmingCharacters(in: .whitespaces).lowercased() })
        if let romdir, !sections.contains("[mt32]") { out += ["", "[mt32]", "romdir = \(romdir)"] }
        if let soundfont, !sections.contains("[fluidsynth]") { out += ["", "[fluidsynth]", "soundfont = \(soundfont)"] }
        return out.joined(separator: "\n") + "\n"
    }

    /// Value of `key` in `[section]` (last one wins, like DOSBox).
    static func value(_ text: String, section: String, key: String) -> String? {
        var current = ""
        var found: String?
        for line in text.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("[") { current = trimmed.lowercased(); continue }
            guard current == "[\(section.lowercased())]", !trimmed.hasPrefix("#"), let eq = trimmed.firstIndex(of: "=") else { continue }
            if trimmed[..<eq].trimmingCharacters(in: .whitespaces).lowercased() == key.lowercased() {
                found = trimmed[trimmed.index(after: eq)...].trimmingCharacters(in: .whitespaces)
            }
        }
        return found
    }

    // MARK: Game batch files

    /// eXo's multi-disc games mount their CD images from .bat files with Windows host paths (“imgmount d
    /// .\eXoDOS\game\cd1.cue”); on the Mac the backslashes aren't separators. Rewritten once to `./…` (relative to
    /// the eXo folder DOSBox runs in), only where the file exists.
    static func fixBatchFiles(in gameDir: URL, base: URL) {
        guard let enumerator = FileManager.default.enumerator(at: gameDir, includingPropertiesForKeys: nil,
                                                              options: [.skipsHiddenFiles]) else { return }
        for case let url as URL in enumerator {
            if enumerator.level > 2 { enumerator.skipDescendants(); continue }
            guard url.pathExtension.lowercased() == "bat" else { continue }
            let text = read(url)
            guard text.contains(".\\") else { continue }
            var changed = false
            let lines = text.components(separatedBy: "\n").map { raw -> String in
                let cr = raw.hasSuffix("\r")
                let line = cr ? String(raw.dropLast()) : raw
                let command = line.trimmingCharacters(in: .whitespaces).drop(while: { $0 == "@" })
                    .split(separator: " ").first.map { $0.lowercased() } ?? ""
                guard command == "mount" || command == "imgmount", line.contains(".\\") else { return raw }
                let fixed = relativeHostPaths(line, base: base)
                if fixed != line { changed = true }
                return fixed + (cr ? "\r" : "")
            }
            if changed { try? write(lines.joined(separator: "\n"), to: url) }
        }
    }

    /// `.\a\b` → `./a/b` for tokens that exist below `base`.
    private static func relativeHostPaths(_ line: String, base: URL) -> String {
        var result = line
        let pattern = #"\.\\[^\s"]+"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return line }
        let matches = regex.matches(in: line, range: NSRange(line.startIndex..., in: line)).reversed()
        for match in matches {
            guard let range = Range(match.range, in: result) else { continue }
            let token = String(result[range])
            guard resolve(String(token.dropFirst(2)), base: base) != nil else { continue }
            result.replaceSubrange(range, with: "./" + token.dropFirst(2).replacingOccurrences(of: "\\", with: "/"))
        }
        return result
    }

    // MARK: RetroSlim's layer

    /// Window or fullscreen like every other game, RetroSlim's shader choice, MT-32 ROMs and a soundfont if the
    /// game's config names none (BIOS folder, or what the collection brings).
    static func overrides(system: SystemConfig, config: AppConfig, window: [String: String], gameConf: String,
                          extraRoots: [URL]) -> String {
        var lines: [String] = ["# Written by RetroSlim on every start - changes here are overwritten.", "[sdl]"]
        let fullscreen = config.gameWindow.mode == "fullscreen"
        lines.append("fullscreen = \(fullscreen)")
        if let w = window["winW"], let h = window["winH"] { lines.append("window_size = \(w)x\(h)") }
        if let x = window["winX"], let y = window["winY"] { lines.append("window_position = \(x),\(y)") }
        lines += ["", "[render]", "shader = \(shader(for: config.shaderID(for: system)))"]
        let fm = FileManager.default
        if value(gameConf, section: "mt32", key: "romdir") == nil, let roms = mt32ROMs(config: config, roots: extraRoots) {
            lines += ["", "[mt32]", "romdir = \(roms)"]
        }
        if value(gameConf, section: "fluidsynth", key: "soundfont") == nil {
            let candidates = extraRoots.flatMap { [$0.appendingPathComponent("mt32/SoundCanvas.sf2"),
                                                   $0.appendingPathComponent("SoundCanvas.sf2")] }
            if let font = candidates.first(where: { fm.fileExists(atPath: $0.path) }) {
                lines += ["", "[fluidsynth]", "soundfont = \(font.path)"]
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// RetroSlim's shader choice in Staging's words.
    static func shader(for id: String) -> String {
        if id.contains("crt") { return "crt-auto" }
        if id == "scalefx" || id == "xbrz" { return "scaler/xbr-lv3" }
        return "sharp"
    }

    /// A folder with MT-32 ROMs: the BIOS folder (“mt32”, “dos/mt32”), else the collection's own.
    static func mt32ROMs(config: AppConfig, roots: [URL]) -> String? {
        let bios = URL(fileURLWithPath: LaunchPlanner.biosRoot(config: config), isDirectory: true)
        let candidates = [bios.appendingPathComponent("mt32"), bios.appendingPathComponent("dos/mt32"),
                          bios.appendingPathComponent("MT-32")] + roots.map { $0.appendingPathComponent("mt32") }
        let fm = FileManager.default
        for dir in candidates {
            let files = (try? fm.contentsOfDirectory(atPath: dir.path)) ?? []
            if files.contains(where: { $0.lowercased().hasSuffix(".rom") }) { return dir.path }
        }
        return nil
    }
}
