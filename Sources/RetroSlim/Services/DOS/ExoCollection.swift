import Foundation

// eXo collections (eXoDOS, eXoWin3x) the user already has on disk – read in place, nothing is copied and nothing is
// downloaded. A collection folder holds “eXo/<eXoDOS|eXoWin3x>” (game zips + “!dos”/“!win3x” configs), its LaunchBox
// catalogue (“xml/…”, or still packed in “Content/…Metadata.zip”) and usually Images/Manuals/Videos/Music.
// No setup run: the catalogue is read straight from the zip, a game's config and files are unpacked on first Play.

/// Where a kind of eXo collection keeps its things – data in default-config.json (`systems[].exo`), so a new eXo
/// release with other names needs a config update, not a new app.
struct ExoSpec: Codable, Equatable, Hashable, Sendable {
    /// eXo/<folder> – game zips and unpacked game folders
    var folder: String
    /// eXo/<folder>/<metaFolder>/<shortcode>/dosbox.conf
    var metaFolder: String
    /// LaunchBox platform (XML name, Images/<platform>/…)
    var platform: String
    /// Catalogue XML on disk, first one found wins
    var xmlFiles: [String]
    /// Catalogue still packed (eXo v6 before its setup ran)
    var catalogZip: String
    /// Per-game configs still packed
    var metaZip: String
}

/// One kind of eXo collection RetroSlim plays (both run in DOSBox Staging).
struct ExoKind: Sendable, Hashable {
    let systemId: String
    let spec: ExoSpec
    var folder: String { spec.folder }
    var metaFolder: String { spec.metaFolder }
    var platform: String { spec.platform }
    var xmlFiles: [String] { spec.xmlFiles }
    var catalogZip: String { spec.catalogZip }
    var metaZip: String { spec.metaZip }

    /// Built-in fallbacks (eXoDOS v5/v6, eXoWin3x v2) until the configuration is read.
    static let builtIn: [ExoKind] = [
        ExoKind(systemId: "dos", spec: ExoSpec(folder: "eXoDOS", metaFolder: "!dos", platform: "MS-DOS",
                xmlFiles: ["xml/all/MS-DOS.xml", "xml/MS-DOS.xml", "Data/Platforms/MS-DOS.xml"],
                catalogZip: "Content/XODOSMetadata.zip", metaZip: "Content/!DOSmetadata.zip")),
        ExoKind(systemId: "win3x", spec: ExoSpec(folder: "eXoWin3x", metaFolder: "!win3x", platform: "Windows 3x",
                xmlFiles: ["xml/Windows 3x.xml", "xml/all/Windows 3x.xml", "Data/Platforms/Windows 3x.xml"],
                catalogZip: "Content/XOWin3xMetadata.zip", metaZip: "Content/!Win3Xmetadata.zip"))
    ]

    private static let lock = NSLock()
    nonisolated(unsafe) private static var configured: [ExoKind]?

    /// Kinds from the configuration (systems with an `exo` block), built-ins until it's known.
    static var all: [ExoKind] {
        lock.lock(); defer { lock.unlock() }
        return configured ?? builtIn
    }

    static func configure(_ systems: [SystemConfig]) {
        let kinds = systems.compactMap { system in system.exo.map { ExoKind(systemId: system.id, spec: $0) } }
        lock.lock()
        configured = kinds.isEmpty ? nil : kinds
        lock.unlock()
    }

    static func forSystem(_ id: String) -> ExoKind? { all.first { $0.systemId == id } }
}

/// A game from the collection's LaunchBox catalogue.
struct ExoEntry: Codable, Sendable, Hashable {
    var title: String
    /// Name of eXo's launch .bat and the game zip, without extension: “Doom (1993)”
    var launchName: String
    /// Game folder inside eXo/<folder>: “doom”
    var shortcode: String
    var year: String?
    var developer: String?
    var publisher: String?
    var genre: String?
    var series: String?
    var notes: String?
    var rating: Double?
    var players: String?
}

enum ExoCollection {
    // MARK: Finding collections

    /// Kinds present in a collection folder (empty: not a collection).
    static func kinds(at root: URL) -> [ExoKind] {
        let eXo = root.appendingPathComponent("eXo", isDirectory: true)
        guard isDirectory(eXo) else { return [] }
        return ExoKind.all.filter { isDirectory(eXo.appendingPathComponent($0.folder, isDirectory: true)) }
    }

    static func isRoot(_ url: URL) -> Bool { !kinds(at: url).isEmpty }

    /// The collection folder `url` is, or lies inside (picked “eXo” or “eXo/eXoDOS” by mistake – fine too).
    static func root(containing url: URL) -> URL? {
        var current = url.standardizedFileURL
        for _ in 0..<4 {
            if isRoot(current) { return URL(fileURLWithPath: current.path, isDirectory: true) }
            let parent = current.deletingLastPathComponent()
            if parent.path == current.path { break }
            current = parent
        }
        return nil
    }

    /// Collections anywhere on this Mac's indexed drives (Spotlight, a second at most). Already added ones are left out.
    static func discover(excluding known: [String]) -> [URL] {
        let names = ["XODOSMetadata.zip", "XOWin3xMetadata.zip", "MS-DOS.xml", "Windows 3x.xml"]
        let query = names.map { "kMDItemFSName == '\($0)'" }.joined(separator: " || ")
        let output = Tool.run("/usr/bin/mdfind", [query], timeout: 6) ?? ""
        var found: [URL] = []
        for line in output.split(separator: "\n") {
            guard let root = root(containing: URL(fileURLWithPath: String(line)).deletingLastPathComponent()),
                  !found.contains(root) else { continue }
            let covered = known.contains { folder in
                let base = URL(fileURLWithPath: folder.expandingTilde).standardizedFileURL.path
                return root.path == base || root.path.hasPrefix(base + "/")
            }
            if !covered { found.append(root) }
        }
        return found
    }

    // MARK: Catalogue

    /// The catalogue XML: on disk, or unpacked once from Content/…Metadata.zip into the cache.
    static func catalogXML(root: URL, kind: ExoKind) -> URL? {
        let fm = FileManager.default
        for path in kind.xmlFiles {
            let url = root.appendingPathComponent(path)
            if fm.fileExists(atPath: url.path) { return url }
        }
        let zip = root.appendingPathComponent(kind.catalogZip)
        guard fm.fileExists(atPath: zip.path) else { return nil }
        let target = cacheFolder.appendingPathComponent("\(key(root, kind)).xml")
        if let cached = modified(target), let source = modified(zip), cached >= source { return target }
        guard let list = Tool.run("/usr/bin/unzip", ["-Z1", zip.path]),
              let entry = list.split(separator: "\n").map(String.init)
                .first(where: { $0 == "\(kind.platform).xml" || $0.hasSuffix("/\(kind.platform).xml") }) else { return nil }
        try? fm.createDirectory(at: cacheFolder, withIntermediateDirectories: true)
        guard Tool.run("/usr/bin/unzip", ["-p", zip.path, entry], output: target) != nil else { return nil }
        return target
    }

    private struct CachedCatalog: Codable {
        var stamp: String
        var entries: [ExoEntry]
    }

    /// All games of one kind (parsed once, kept until the XML changes).
    static func entries(root: URL, kind: ExoKind) -> [ExoEntry] {
        guard let xml = catalogXML(root: root, kind: kind) else { return [] }
        let stamp = "\(modified(xml)?.timeIntervalSince1970 ?? 0)-\(size(xml))"
        let cache = cacheFolder.appendingPathComponent("\(key(root, kind)).plist")
        if let data = try? Data(contentsOf: cache),
           let stored = try? PropertyListDecoder().decode(CachedCatalog.self, from: data), stored.stamp == stamp {
            return stored.entries
        }
        guard let data = try? Data(contentsOf: xml) else { return [] }
        let entries = ExoCatalogParser.parse(data, platform: kind.platform)
        if let encoded = try? PropertyListEncoder().encode(CachedCatalog(stamp: stamp, entries: entries)) {
            BackgroundWriter.write(encoded, to: cache)
        }
        return entries
    }

    // MARK: Paths of one game

    static func gamesFolder(root: URL, kind: ExoKind) -> URL {
        root.appendingPathComponent("eXo", isDirectory: true).appendingPathComponent(kind.folder, isDirectory: true)
    }

    static func zip(root: URL, kind: ExoKind, entry: ExoEntry) -> URL {
        gamesFolder(root: root, kind: kind).appendingPathComponent(entry.launchName + ".zip")
    }

    static func gameDir(root: URL, kind: ExoKind, entry: ExoEntry) -> URL {
        gamesFolder(root: root, kind: kind).appendingPathComponent(entry.shortcode, isDirectory: true)
    }

    static func configDir(root: URL, kind: ExoKind, entry: ExoEntry) -> URL {
        gamesFolder(root: root, kind: kind).appendingPathComponent(kind.metaFolder, isDirectory: true)
            .appendingPathComponent(entry.shortcode, isDirectory: true)
    }

    // MARK: Helpers

    static var cacheFolder: URL { AppPaths.caches.appendingPathComponent("exo", isDirectory: true) }

    private static func key(_ root: URL, _ kind: ExoKind) -> String {
        "\(kind.systemId)-\(String(UInt(bitPattern: root.path.stableHash), radix: 36))"
    }

    static func isDirectory(_ url: URL) -> Bool {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
    }

    static func modified(_ url: URL) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }

    static func size(_ url: URL) -> Int64 {
        ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)?.int64Value ?? 0
    }
}

// MARK: - LaunchBox XML

/// Reads `<Game>` records of a LaunchBox platform XML (eXo's catalogue). Tolerant: unknown fields are skipped,
/// records without a launch path are dropped (they can't be played).
final class ExoCatalogParser: NSObject, XMLParserDelegate {
    private let platform: String
    private var entries: [ExoEntry] = []
    private var fields: [String: String]?
    private var text = ""

    private init(platform: String) { self.platform = platform }

    static func parse(_ data: Data, platform: String) -> [ExoEntry] {
        let delegate = ExoCatalogParser(platform: platform)
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.parse()
        return delegate.entries
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
                attributes: [String: String] = [:]) {
        if name == "Game" { fields = [:] }
        text = ""
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        guard fields != nil else { return }
        if name == "Game" {
            if let fields, let entry = Self.entry(fields, platform: platform) { entries.append(entry) }
            fields = nil
        } else {
            let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty { fields?[name] = value }
        }
        text = ""
    }

    static func entry(_ f: [String: String], platform: String) -> ExoEntry? {
        guard let title = f["Title"], let path = f["ApplicationPath"] else { return nil }
        if let p = f["Platform"], p != platform { return nil }
        let parts = path.split(whereSeparator: { $0 == "\\" || $0 == "/" }).map(String.init).filter { $0 != "." }
        guard parts.count >= 2, !parts.contains("..") else { return nil }
        let last = parts[parts.count - 1]
        let shortcode = parts[parts.count - 2]
        let lower = last.lowercased()
        let launchName = lower.hasSuffix(".bat") || lower.hasSuffix(".command") || lower.hasSuffix(".sh")
            ? (last as NSString).deletingPathExtension : title
        let year = f["ReleaseDate"].map { String($0.prefix(4)) }.flatMap { Int($0) != nil ? $0 : nil }
        return ExoEntry(title: title, launchName: launchName, shortcode: shortcode, year: year,
                        developer: f["Developer"], publisher: f["Publisher"], genre: f["Genre"], series: f["Series"],
                        notes: f["Notes"], rating: f["CommunityStarRating"].flatMap(Double.init),
                        players: f["MaxPlayers"].flatMap { Int($0) }.flatMap { $0 > 0 ? String($0) : nil })
    }
}

// MARK: - Small command-line helper

enum Tool {
    /// Runs a tool and returns its output (or writes it to `output`). nil on failure or timeout.
    @discardableResult
    static func run(_ path: String, _ args: [String], output: URL? = nil, timeout: Double = 120,
                    currentDirectory: URL? = nil, onLine: ((String) -> Void)? = nil) -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        if let currentDirectory { p.currentDirectoryURL = currentDirectory }
        var fileHandle: FileHandle?
        let pipe = Pipe()
        if let output {
            FileManager.default.createFile(atPath: output.path, contents: nil)
            fileHandle = try? FileHandle(forWritingTo: output)
            p.standardOutput = fileHandle
        } else {
            p.standardOutput = pipe
        }
        p.standardError = FileHandle.nullDevice
        let collected = LineCollector(onLine: onLine)
        if output == nil {
            pipe.fileHandleForReading.readabilityHandler = { handle in
                let data = handle.availableData
                if data.isEmpty { handle.readabilityHandler = nil } else { collected.append(data) }
            }
        }
        do { try p.run() } catch { return nil }
        let deadline = Date().addingTimeInterval(timeout)
        while p.isRunning {
            if Date() > deadline { p.terminate(); break }
            Thread.sleep(forTimeInterval: 0.02)
        }
        p.waitUntilExit()
        pipe.fileHandleForReading.readabilityHandler = nil
        if output == nil { collected.append(pipe.fileHandleForReading.readDataToEndOfFile()) }
        try? fileHandle?.close()
        guard p.terminationStatus == 0 || (path.hasSuffix("unzip") && p.terminationStatus == 1) else { return nil }
        return output == nil ? collected.text : ""
    }

    /// Collects output thread-safely and reports complete lines while a tool runs.
    private final class LineCollector: @unchecked Sendable {
        private let lock = NSLock()
        private var data = Data()
        private var pending = Data()
        private let onLine: ((String) -> Void)?
        init(onLine: ((String) -> Void)?) { self.onLine = onLine }

        func append(_ chunk: Data) {
            guard !chunk.isEmpty else { return }
            lock.lock()
            data.append(chunk)
            var lines: [String] = []
            if onLine != nil {
                pending.append(chunk)
                while let newline = pending.firstIndex(of: 0x0A) {
                    let line = pending[pending.startIndex..<newline]
                    lines.append(String(decoding: line, as: UTF8.self))
                    pending.removeSubrange(pending.startIndex...newline)
                }
            }
            lock.unlock()
            for line in lines { onLine?(line) }
        }

        var text: String {
            lock.lock(); defer { lock.unlock() }
            return String(decoding: data, as: UTF8.self)
        }
    }
}
