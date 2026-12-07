import Foundation

/// ScummVM games: ScummVM's own detection (`scummvm --detect`) names each game folder and finds its game ID.
/// Results are cached per folder (path + modification date), so a rescan doesn't ask ScummVM again.
enum ScummVMDetect {
    struct Entry: Codable, Sendable {
        var id: String?
        var title: String?
        var stamp: Double
        /// Language of the installed version (free adventures) → `--language=`
        var language: String?
    }

    private static var cacheFile: JSONFileStore<[String: Entry]> { .cache("scummvm-detect.json") }
    private static let lock = NSLock()
    private static var memory: [String: Entry]?

    private static func load() -> [String: Entry] {
        if let memory { return memory }
        let loaded = cacheFile.load() ?? [:]
        memory = loaded
        return loaded
    }

    private static func store(_ entries: [String: Entry]) {
        memory = entries
        cacheFile.save(entries)
    }

    private static func stamp(_ url: URL) -> Double {
        ((try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast).timeIntervalSince1970
    }

    /// Folder and ScummVM game ID for launching (`--path=<dir> <id>`); without a known ID ScummVM detects it itself.
    /// Known game (installed from the free adventure catalog): no detection run needed.
    static func remember(folder: URL, id: String?, title: String, language: String?) {
        lock.lock(); defer { lock.unlock() }
        var cache = load()
        cache[folder.path] = Entry(id: id, title: title, stamp: stamp(folder), language: language)
        store(cache)
    }

    /// Language of a game installed from the catalog (nil = ScummVM decides)
    static func language(for game: Game) -> String? {
        lock.lock(); defer { lock.unlock() }
        return load()[game.url.path]?.language
    }

    static func target(for game: Game) -> (dir: String, id: String?) {
        if game.url.pathExtension.lowercased() == "scummvm" {
            // libretro style: the file holds the game ID, the game files sit next to it
            let text = (try? String(contentsOf: game.url, encoding: .utf8)) ?? ""
            let id = text.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: .newlines).first ?? ""
            return (game.url.deletingLastPathComponent().path, plainId(id))
        }
        lock.lock(); defer { lock.unlock() }
        return (game.url.path, load()[game.url.path]?.id.flatMap(plainId))
    }

    /// "scumm:monkey" → "monkey" (works with every ScummVM version together with --path)
    static func plainId(_ id: String) -> String? {
        let plain = id.split(separator: ":").last.map(String.init)?.trimmingCharacters(in: .whitespaces) ?? ""
        return plain.isEmpty ? nil : plain
    }

    /// Replaces folder names with ScummVM's game names (runs during the scan, off the main thread).
    static func retitle(_ result: inout ScanResult, scummvm: URL?) {
        guard var games = result.games["scummvm"], !games.isEmpty else { return }
        lock.lock(); defer { lock.unlock() }
        var cache = load()
        var changed = false
        for (index, game) in games.enumerated() {
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: game.url.path, isDirectory: &isDir), isDir.boolValue else { continue }
            let now = stamp(game.url)
            var entry = cache[game.url.path]
            if entry?.language != nil {
                // installed from the catalog – ID and title are known; keep it even if the folder changed (saves …)
            } else if entry == nil || entry?.stamp != now, let scummvm {
                entry = detect(folder: game.url, scummvm: scummvm, stamp: now)
                cache[game.url.path] = entry
                changed = true
            }
            if let title = entry?.title, !title.isEmpty {
                games[index] = Game(id: game.id, url: game.url, title: LibraryScanner.cleanTitle(title), fileName: game.fileName,
                                    stem: game.stem, systemId: game.systemId, size: game.size, baseDir: game.baseDir)
            }
        }
        if changed { store(cache) }
        result.games["scummvm"] = games.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    private static func detect(folder: URL, scummvm: URL, stamp: Double) -> Entry {
        let output = (try? EmulatorInstaller.run(scummvm.path, ["--detect", "--path=\(folder.path)"], timeout: 20)) ?? ""
        let parsed = parse(output)
        return Entry(id: parsed?.id, title: parsed?.title, stamp: stamp, language: nil)
    }

    /// Reads the first row of ScummVM's detection table (columns are as wide as the dashes below the header).
    static func parse(_ output: String) -> (id: String, title: String)? {
        let lines = output.components(separatedBy: .newlines)
        guard let dashIndex = lines.firstIndex(where: { $0.hasPrefix("---") }) else { return nil }
        let widths = lines[dashIndex].split(separator: " ", omittingEmptySubsequences: true).map(\.count)
        guard widths.count >= 2 else { return nil }
        for line in lines[(dashIndex + 1)...] where !line.trimmingCharacters(in: .whitespaces).isEmpty {
            let chars = Array(line)
            let idEnd = min(widths[0], chars.count)
            let id = String(chars[0..<idEnd]).trimmingCharacters(in: .whitespaces)
            let titleStart = min(widths[0] + 1, chars.count)
            let titleEnd = min(titleStart + widths[1], chars.count)
            let title = String(chars[titleStart..<titleEnd]).trimmingCharacters(in: .whitespaces)
            if !id.isEmpty, !title.isEmpty { return (id, title) }
        }
        return nil
    }
}
