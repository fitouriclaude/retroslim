import Foundation

/// Pictures, manuals, videos and music an eXo collection brings along (LaunchBox layout:
/// Images/<platform>/<type>/[region/]<Title>-01.jpg, Manuals/<platform>/<Title>.pdf, Videos/…, Music/…),
/// plus the per-game extras eXo keeps next to the config (“!dos/<game>/Extras”). All local, no network.
enum ExoMedia {
    static let coverTypes = ["Box - Front", "Box - Front - Reconstructed", "Fanart - Box - Front", "Box - 3D"]
    static let shotTypes = ["Screenshot - Gameplay", "Screenshot - Game Title"]
    static let titleTypes = ["Screenshot - Game Title", "Screenshot - Gameplay"]

    /// Preferred regions first (files right in the type folder count as preferred too).
    private static let regions = ["", "north america", "united states", "world", "europe", "united kingdom", "canada"]

    private static let lock = NSLock()
    /// folder path → normalized title → files (sorted: preferred region, then -01, -02 …)
    nonisolated(unsafe) private static var indexes: [String: [String: [URL]]] = [:]

    // MARK: Lookups

    static func images(for game: Game, types: [String]) -> [URL] {
        guard let match = ExoLibrary.shared.match(for: game) else { return [] }
        let key = match.entry.title.normalizedKey
        var found: [URL] = []
        for type in types {
            let folder = match.root.appendingPathComponent("Images").appendingPathComponent(match.kind.platform)
                .appendingPathComponent(type)
            found += index(folder)[key] ?? []
        }
        return found
    }

    static func image(for game: Game, types: [String]) -> URL? { images(for: game, types: types).first }

    struct Extra: Identifiable, Hashable, Sendable {
        enum Kind: String, Sendable { case manual, video, music, document }
        let kind: Kind
        let url: URL
        var id: String { url.path }
        var name: String { url.deletingPathExtension().lastPathComponent }
    }

    /// Manual, video, soundtrack and other documents of a game – manuals first.
    static func extras(for game: Game) -> [Extra] {
        guard let match = ExoLibrary.shared.match(for: game) else { return [] }
        let key = match.entry.title.normalizedKey
        let platform = match.kind.platform
        var list: [Extra] = []
        func add(_ folder: String, _ kind: Extra.Kind) {
            let dir = match.root.appendingPathComponent(folder).appendingPathComponent(platform)
            list += (index(dir)[key] ?? []).map { Extra(kind: kind, url: $0) }
        }
        add("Manuals", .manual)
        // eXo v6 keeps manuals, maps and the like per game next to its config
        let extrasDir = ExoCollection.configDir(root: match.root, kind: match.kind, entry: match.entry)
            .appendingPathComponent("Extras", isDirectory: true)
        let files = (try? FileManager.default.contentsOfDirectory(at: extrasDir, includingPropertiesForKeys: nil,
                                                                  options: [.skipsHiddenFiles])) ?? []
        for file in files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            let ext = file.pathExtension.lowercased()
            let isManual = file.lastPathComponent.lowercased().contains("manual")
            if ["pdf", "txt", "htm", "html", "jpg", "png", "cbz", "doc", "rtf"].contains(ext) {
                list.append(Extra(kind: isManual ? .manual : .document, url: file))
            } else if ["mp3", "ogg", "flac", "m4a"].contains(ext) {
                list.append(Extra(kind: .music, url: file))
            } else if ["mp4", "mkv", "mov", "avi"].contains(ext) {
                list.append(Extra(kind: .video, url: file))
            }
        }
        add("Videos", .video)
        add("Music", .music)
        var seen = Set<String>()
        let order: [Extra.Kind] = [.manual, .document, .video, .music]
        return list.filter { seen.insert($0.url.path).inserted }
            .sorted { (order.firstIndex(of: $0.kind) ?? 9) < (order.firstIndex(of: $1.kind) ?? 9) }
    }

    // MARK: Index of one folder

    /// All files below `folder` by normalized title (“Doom-01.jpg” → “doom”), built once per folder.
    private static func index(_ folder: URL) -> [String: [URL]] {
        lock.lock()
        if let known = indexes[folder.path] { lock.unlock(); return known }
        lock.unlock()
        var table: [String: [(URL, Int)]] = [:]
        if let enumerator = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isDirectoryKey],
                                                          options: [.skipsHiddenFiles]) {
            for case let url as URL in enumerator {
                guard !url.hasDirectoryPath, !url.pathExtension.isEmpty else { continue }
                let region = url.deletingLastPathComponent().path == folder.path
                    ? "" : url.deletingLastPathComponent().lastPathComponent.lowercased()
                let rank = regions.firstIndex(of: region) ?? regions.count
                table[titleKey(url.deletingPathExtension().lastPathComponent), default: []].append((url, rank))
            }
        }
        let sorted = table.mapValues { list in
            list.sorted { $0.1 != $1.1 ? $0.1 < $1.1 : $0.0.lastPathComponent < $1.0.lastPathComponent }.map(\.0)
        }
        lock.lock()
        indexes[folder.path] = sorted
        lock.unlock()
        return sorted
    }

    /// “Monkey Island 2_ LeChuck's Revenge-01” → normalized title. LaunchBox swaps : ' / ? * for “_” in file names;
    /// the normalized key drops them on both sides anyway.
    static func titleKey(_ stem: String) -> String {
        var name = stem
        if let range = name.range(of: #"-\d{2}$"#, options: .regularExpression) { name.removeSubrange(range) }
        return name.normalizedKey
    }

    /// After a rescan (new images): forget the folder indexes.
    static func reset() {
        lock.lock()
        indexes.removeAll()
        lock.unlock()
    }
}
