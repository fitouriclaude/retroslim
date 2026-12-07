import Foundation

/// What DOSBox Staging gets for one start: the prepared config files (as arguments) and the folder it runs in.
struct DOSLaunchSetup: Sendable {
    var args: [String]
    var workingDirectory: URL
}

/// Gets a DOS / Windows 3.x game ready for DOSBox Staging – before the emulator starts, off the main thread.
/// - eXo collections: unpack the game's config (if still packed) and the game itself on first Play, translate eXo's
///   Windows/DOSBox-ECE config for Staging on the Mac (host paths, MIDI, our window and shader).
/// - GOG DOS games: their own DOSBox configs, host paths fixed.
/// - Any other DOS folder: the right program is picked automatically (no setup, install or config tools).
enum DOSLaunch {
    typealias ProgressHandler = @Sendable (_ done: Int64, _ total: Int64) -> Void

    /// Folder for prepared configs (rewritten on every start, never edited by hand).
    static var confFolder: URL { AppPaths.caches.appendingPathComponent("dosbox", isDirectory: true) }

    /// Play has to unpack first (shows the progress on the curtain).
    static func needsUnpacking(_ game: Game) -> Bool {
        guard let match = ExoLibrary.shared.match(for: game) else { return false }
        return !ExoCollection.isDirectory(ExoCollection.gameDir(root: match.root, kind: match.kind, entry: match.entry))
    }

    static func prepare(game: Game, system: SystemConfig, config: AppConfig, window: [String: String],
                        progress: @escaping ProgressHandler) throws -> DOSLaunchSetup {
        try FileManager.default.createDirectory(at: confFolder, withIntermediateDirectories: true)
        if let match = ExoLibrary.shared.match(for: game) {
            return try prepareExo(match, system: system, config: config, window: window, progress: progress)
        }
        return try prepareFolder(game: game, system: system, config: config, window: window)
    }

    // MARK: eXo

    private static func prepareExo(_ match: ExoLibrary.Match, system: SystemConfig, config: AppConfig, window: [String: String],
                                   progress: @escaping ProgressHandler) throws -> DOSLaunchSetup {
        let fm = FileManager.default
        let eXoDir = match.root.appendingPathComponent("eXo", isDirectory: true)
        let configDir = ExoCollection.configDir(root: match.root, kind: match.kind, entry: match.entry)
        if findConf(in: configDir) == nil { try unpackConfig(match) }
        guard let conf = findConf(in: configDir) else {
            throw SimpleError("eXo’s setup for “\(match.entry.title)” isn’t in the collection.\n\nExpected it in \(configDir.path.abbreviatingTilde). Is the collection complete?")
        }
        let gameDir = ExoCollection.gameDir(root: match.root, kind: match.kind, entry: match.entry)
        if !ExoCollection.isDirectory(gameDir) {
            let zip = ExoCollection.zip(root: match.root, kind: match.kind, entry: match.entry)
            guard fm.fileExists(atPath: zip.path) else {
                throw SimpleError("The game’s archive is missing:\n\(zip.path.abbreviatingTilde)")
            }
            try unpack(zip, into: ExoCollection.gamesFolder(root: match.root, kind: match.kind), progress: progress)
        }
        if ExoCollection.isDirectory(gameDir) { DOSConfig.fixBatchFiles(in: gameDir, base: eXoDir) }

        let original = DOSConfig.read(conf)
        let translated = DOSConfig.translate(original, base: eXoDir)
        let name = "\(match.kind.systemId)-\(match.entry.shortcode.normalizedKey)"
        let gameConf = confFolder.appendingPathComponent("\(name).conf")
        try DOSConfig.write(translated, to: gameConf)
        let ours = confFolder.appendingPathComponent("\(name)-retroslim.conf")
        try DOSConfig.write(DOSConfig.overrides(system: system, config: config, window: window, gameConf: translated,
                                                extraRoots: [eXoDir]), to: ours)
        return DOSLaunchSetup(args: ["--working-dir", eXoDir.path, "--conf", gameConf.path, "--conf", ours.path],
                              workingDirectory: eXoDir)
    }

    /// The game's “dosbox.conf” (any .conf as a fallback).
    static func findConf(in dir: URL) -> URL? {
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil,
                                                                  options: [.skipsHiddenFiles])) ?? []
        let confs = files.filter { $0.pathExtension.lowercased() == "conf" }
            .sorted { $0.lastPathComponent.lowercased() < $1.lastPathComponent.lowercased() }
        return confs.first { $0.lastPathComponent.lowercased() == "dosbox.conf" } ?? confs.first
    }

    /// eXo v6 ships the per-game configs packed (“Content/!DOSmetadata.zip”) until its setup ran – just this game's.
    private static func unpackConfig(_ match: ExoLibrary.Match) throws {
        let zip = match.root.appendingPathComponent(match.kind.metaZip)
        guard FileManager.default.fileExists(atPath: zip.path),
              let list = Tool.run("/usr/bin/unzip", ["-Z1", zip.path], timeout: 60) else { return }
        let needle = "\(match.kind.metaFolder)/\(match.entry.shortcode)/".lowercased()
        let entries = list.split(separator: "\n").map(String.init).filter {
            let lower = $0.lowercased()
            return lower.hasPrefix(needle) || lower.contains("/" + needle)
        }
        guard let first = entries.first?.lowercased() else { return }
        // Entries are stored from the games folder (“!dos/…”) or from higher up (“eXo/eXoDOS/!dos/…”):
        // unpack from the folder where that prefix lands in eXo/<folder>
        let games = ExoCollection.gamesFolder(root: match.root, kind: match.kind)
        var target = games
        if !first.hasPrefix(needle), let range = first.range(of: "/" + needle) {
            let prefix = String(first[..<range.lowerBound])
            var base = games
            for _ in prefix.split(separator: "/") { base = base.deletingLastPathComponent() }
            target = base
        }
        guard Tool.run("/usr/bin/unzip", ["-o", "-qq", zip.path] + entries + ["-d", target.path], timeout: 120) != nil else {
            throw SimpleError("Couldn’t unpack eXo’s setup for “\(match.entry.title)”.\n\nIs the collection folder writable?")
        }
    }

    /// Unpacks a game zip with live progress (“12 MB / 40 MB”).
    static func unpack(_ zip: URL, into folder: URL, progress: @escaping ProgressHandler) throws {
        guard let listing = Tool.run("/usr/bin/unzip", ["-l", zip.path], timeout: 60) else {
            throw SimpleError("The game’s archive can’t be read:\n\(zip.lastPathComponent)\n\nIt may be damaged – download it again from eXo.")
        }
        let sizes = parseListing(listing)
        let total = sizes.values.reduce(0, +)
        let counter = ByteCounter()
        progress(0, total)
        let result = Tool.run("/usr/bin/unzip", ["-o", zip.path], timeout: 3600, currentDirectory: folder) { line in
            // “  inflating: doom/DOOM.WAD” / “ extracting: …”
            guard let colon = line.firstIndex(of: ":") else { return }
            let name = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            if let size = sizes[name] { progress(counter.add(size), total) }
        }
        guard result != nil else {
            throw SimpleError("Unpacking “\(zip.lastPathComponent)” failed.\n\nEnough space on the drive, and is the collection folder writable?")
        }
        progress(total, total)
    }

    /// `unzip -l` → entry name : size
    static func parseListing(_ listing: String) -> [String: Int64] {
        var sizes: [String: Int64] = [:]
        for line in listing.split(separator: "\n") {
            let parts = line.split(separator: " ", maxSplits: 3, omittingEmptySubsequences: true)
            guard parts.count == 4, let size = Int64(parts[0]), parts[1].contains("-"), parts[2].contains(":") else { continue }
            sizes[parts[3].trimmingCharacters(in: .whitespaces)] = size
        }
        return sizes
    }

    private final class ByteCounter: @unchecked Sendable {
        private let lock = NSLock()
        private var done: Int64 = 0
        func add(_ bytes: Int64) -> Int64 {
            lock.lock(); defer { lock.unlock() }
            done += bytes
            return done
        }
    }

    // MARK: Own folders and GOG

    private static func prepareFolder(game: Game, system: SystemConfig, config: AppConfig,
                                      window: [String: String]) throws -> DOSLaunchSetup {
        let folder = game.url.hasDirectoryPath || ExoCollection.isDirectory(game.url) ? game.url : game.url.deletingLastPathComponent()
        let name = "folder-\(String(UInt(bitPattern: folder.path.stableHash), radix: 36))"
        let ours = confFolder.appendingPathComponent("\(name)-retroslim.conf")

        // GOG: dosbox<Game>.conf + dosbox<Game>_single.conf, paths relative to its DOSBOX folder
        if let gog = GOGDOS.configs(in: folder) {
            var args = ["--working-dir", gog.workingDirectory.path]
            var combined = ""
            for (index, conf) in gog.configs.enumerated() {
                let text = DOSConfig.translate(DOSConfig.read(conf), base: gog.workingDirectory)
                combined += text
                let out = confFolder.appendingPathComponent("\(name)-gog\(index).conf")
                try DOSConfig.write(text, to: out)
                args += ["--conf", out.path]
            }
            try DOSConfig.write(DOSConfig.overrides(system: system, config: config, window: window, gameConf: combined,
                                                    extraRoots: [folder]), to: ours)
            return DOSLaunchSetup(args: args + ["--conf", ours.path], workingDirectory: gog.workingDirectory)
        }

        // A config of its own next to the game
        if let conf = findConf(in: folder) {
            let text = DOSConfig.translate(DOSConfig.read(conf), base: folder)
            let out = confFolder.appendingPathComponent("\(name).conf")
            try DOSConfig.write(text, to: out)
            try DOSConfig.write(DOSConfig.overrides(system: system, config: config, window: window, gameConf: text,
                                                    extraRoots: [folder]), to: ours)
            return DOSLaunchSetup(args: ["--working-dir", folder.path, "--conf", out.path, "--conf", ours.path],
                                  workingDirectory: folder)
        }

        // Just the files: start the game's program (Staging mounts its folder as C: and quits with it)
        guard let program = StartProgram.pick(in: folder) else {
            throw SimpleError("No program to start in “\(folder.lastPathComponent)”.\n\nRetroSlim looks for the game’s .exe, .com or .bat (setup and install tools are skipped).")
        }
        try DOSConfig.write(DOSConfig.overrides(system: system, config: config, window: window, gameConf: "",
                                                extraRoots: [folder]), to: ours)
        return DOSLaunchSetup(args: ["--working-dir", folder.path, "--conf", ours.path, program.path], workingDirectory: folder)
    }
}

// MARK: - GOG

enum GOGDOS {
    struct Setup {
        var configs: [URL]
        var workingDirectory: URL
    }

    /// GOG's DOS releases start DOSBox from their “DOSBOX” folder with “dosbox<Game>.conf” + “…_single.conf”.
    static func configs(in folder: URL) -> Setup? {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil,
                                                                  options: [.skipsHiddenFiles])) ?? []
        guard let single = files.first(where: {
            let name = $0.lastPathComponent.lowercased()
            return name.hasPrefix("dosbox") && name.hasSuffix("_single.conf")
        }) else { return nil }
        let baseName = single.lastPathComponent.replacingOccurrences(of: "_single.conf", with: ".conf", options: .caseInsensitive)
        let base = files.first { $0.lastPathComponent.lowercased() == baseName.lowercased() }
        let dosboxDir = files.first { $0.lastPathComponent.lowercased() == "dosbox" && ExoCollection.isDirectory($0) }
        return Setup(configs: [base, single].compactMap { $0 }, workingDirectory: dosboxDir ?? folder)
    }
}

// MARK: - Picking the program to start

enum StartProgram {
    /// Words that mark tools, not the game.
    static let skipWords = ["setup", "install", "instal", "config", "uninst", "readme", "patch", "dos4gw", "cwsdpmi",
                            "pmode", "dos32a", "sound", "setsound", "drivers", "catalog", "order", "register", "update",
                            "vesa", "univbe", "mouse", "unzip", "pkunzip", "lha", "arj", "debug", "help"]

    /// The game's program: the name closest to the folder, then the biggest executable near the top.
    static func pick(in folder: URL) -> URL? {
        candidates(in: folder).max { score($0, folder: folder) < score($1, folder: folder) }
    }

    static func candidates(in folder: URL) -> [URL] {
        guard let enumerator = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.fileSizeKey],
                                                              options: [.skipsHiddenFiles]) else { return [] }
        var found: [URL] = []
        for case let url as URL in enumerator {
            if enumerator.level > 2 { enumerator.skipDescendants(); continue }
            let ext = url.pathExtension.lowercased()
            guard ["exe", "com", "bat"].contains(ext) else { continue }
            let stem = url.deletingPathExtension().lastPathComponent.lowercased()
            if skipWords.contains(where: { stem.contains($0) }) { continue }
            found.append(url)
        }
        return found
    }

    static func score(_ url: URL, folder: URL) -> Double {
        let stem = url.deletingPathExtension().lastPathComponent.normalizedKey
        let folderKey = LibraryScanner.cleanTitle(folder.lastPathComponent).normalizedKey
        var score = 0.0
        if !stem.isEmpty, stem == folderKey { score += 60 }
        else if !stem.isEmpty, folderKey.hasPrefix(stem) || stem.hasPrefix(folderKey) { score += 30 }
        else if stem.count >= 3, folderKey.contains(stem) { score += 15 }
        let depth = url.pathComponents.count - folder.pathComponents.count - 1
        score -= Double(depth) * 12
        switch url.pathExtension.lowercased() {
        case "bat": score += ["start", "play", "run", "go", "game"].contains(stem) ? 25 : 4
        case "exe": score += 8
        default: score += 5
        }
        let size = Double((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        score += min(size / 100_000, 12)
        return score
    }
}
