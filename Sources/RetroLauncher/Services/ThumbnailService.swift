import Foundation

/// Findet Cover-Dateinamen im offiziellen libretro-thumbnails-Archiv auf GitHub.
/// Lädt pro System einmal das Inhaltsverzeichnis (GitHub-API) und sucht tolerant:
/// gleicher Titel trotz anderer Region, Version oder Zusatzangaben.
actor ThumbnailService {
    static let shared = ThumbnailService()

    private var indexes: [String: [String: [String]]] = [:]   // repo → Schlüssel → Dateinamen (ohne .png)
    private var loading: [String: Task<[String: [String]], Never>] = [:]

    /// "Nintendo - Super Nintendo Entertainment System" → "Nintendo_-_Super_Nintendo_Entertainment_System"
    static func repoName(_ libretroName: String) -> String { libretroName.replacingOccurrences(of: " ", with: "_") }

    static func rawURL(repo libretroName: String, kind: ArtKind, name: String) -> URL? {
        URL(string: "https://raw.githubusercontent.com/libretro-thumbnails/\(repoName(libretroName))/master/\(kind.rawValue)/\(CoverService.encode(name)).png")
    }

    static func legacyURL(repo libretroName: String, kind: ArtKind, name: String) -> URL? {
        URL(string: "https://thumbnails.libretro.com/\(CoverService.encode(libretroName))/\(kind.rawValue)/\(CoverService.encode(name)).png")
    }

    /// Vergleichsschlüssel: Titel ohne Klammern, Artikel und Sonderzeichen.
    static func key(_ name: String) -> String {
        var title = LibraryScanner.cleanTitle(name).lowercased()
        for prefix in ["the ", "a "] where title.hasPrefix(prefix) { title = String(title.dropFirst(prefix.count)) }
        title = title.replacingOccurrences(of: "&", with: "and")
        return title.normalizedKey
    }

    private static let regionOrder = ["(USA)", "(USA, Europe)", "(World)", "(Europe)", "(Germany)", "(Japan, USA)", "(Japan)"]

    /// Beste Dateinamen-Kandidaten für ein Spiel (exakter Name zuerst, dann gleicher Titel nach Region sortiert).
    func candidates(for stem: String, libretroName: String) async -> [String] {
        let lookup = await loadedIndex(for: libretroName)
        guard !lookup.isEmpty else { return [] }
        let exact = CoverService.libretroName(stem)
        let matches = lookup[Self.key(stem)] ?? []
        if matches.contains(exact) { return [exact] }
        // Region aus dem ROM-Namen bevorzugen
        let romRegions = Self.regionOrder.filter { stem.contains($0) }
        return matches.sorted { a, b in
            func score(_ name: String) -> Int {
                if let r = romRegions.first, name.contains(r) { return -10 }
                return Self.regionOrder.firstIndex { name.contains($0) } ?? 50
            }
            let (sa, sb) = (score(a), score(b))
            return sa != sb ? sa < sb : a.count < b.count
        }
    }

    private func loadedIndex(for libretroName: String) async -> [String: [String]] {
        let repo = Self.repoName(libretroName)
        if let cached = indexes[repo] { return cached }
        if let running = loading[repo] { return await running.value }
        let task = Task<[String: [String]], Never> { await Self.loadIndex(repo: repo) }
        loading[repo] = task
        let result = await task.value
        loading[repo] = nil
        if !result.isEmpty { indexes[repo] = result }
        return result
    }

    /// Verzeichnisse verwerfen (für „Alles neu laden“).
    func clearIndexes() {
        indexes = [:]
        try? FileManager.default.removeItem(at: AppPaths.caches.appendingPathComponent("thumbnail-index", isDirectory: true))
    }

    private static func indexFile(_ repo: String) -> URL {
        AppPaths.caches.appendingPathComponent("thumbnail-index", isDirectory: true).appendingPathComponent(repo + ".json")
    }

    private static func loadIndex(repo: String) async -> [String: [String]] {
        let file = indexFile(repo)
        var names: [String] = []
        // Einmal geladen, dauerhaft gespeichert – neu nur über „Alles neu laden“
        if let data = try? Data(contentsOf: file), let stored = try? JSONDecoder().decode([String].self, from: data) {
            names = stored
        } else if let fetched = try? await fetchNames(repo: repo), !fetched.isEmpty {
            names = fetched
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? JSONEncoder().encode(fetched).write(to: file, options: .atomic)
        }
        var index: [String: [String]] = [:]
        for name in names { index[key(name), default: []].append(name) }
        return index
    }

    private struct Tree: Decodable {
        let tree: [Entry]
        struct Entry: Decodable { let path: String; let type: String; let sha: String }
    }

    private static func fetchNames(repo: String) async throws -> [String] {
        let headers = ["Accept": "application/vnd.github+json"]
        guard let rootURL = URL(string: "https://api.github.com/repos/libretro-thumbnails/\(repo)/git/trees/master") else { return [] }
        let (rootData, rootCode) = try await CoverService.get(rootURL, headers: headers)
        guard rootCode == 200 else { throw SimpleError("GitHub \(rootCode)") }
        let root = try JSONDecoder().decode(Tree.self, from: rootData)
        guard let boxarts = root.tree.first(where: { $0.path == ArtKind.boxart.rawValue && $0.type == "tree" }),
              let listURL = URL(string: "https://api.github.com/repos/libretro-thumbnails/\(repo)/git/trees/\(boxarts.sha)") else { return [] }
        let (listData, listCode) = try await CoverService.get(listURL, headers: headers)
        guard listCode == 200 else { throw SimpleError("GitHub \(listCode)") }
        let list = try JSONDecoder().decode(Tree.self, from: listData)
        return list.tree.compactMap { entry in
            entry.path.hasSuffix(".png") ? String(entry.path.dropLast(4)) : nil
        }
    }
}

/// Kurznamen von Arcade-ROMs (z. B. „sf2“) in echte Titel übersetzen – aus der offiziellen FBNeo-Datenbank.
enum ArcadeNames {
    static var file: URL { AppPaths.caches.appendingPathComponent("fbneo-names.json") }
    static let source = "https://raw.githubusercontent.com/libretro/FBNeo/master/dats/FinalBurn%20Neo%20(ClrMame%20Pro%20XML%2C%20Arcade%20only).dat"

    static func load() -> [String: String] {
        guard let data = try? Data(contentsOf: file) else { return [:] }
        return (try? JSONDecoder().decode([String: String].self, from: data)) ?? [:]
    }

    static var isAvailable: Bool { FileManager.default.fileExists(atPath: file.path) }

    /// Lädt die Datenbank einmalig (ca. 3 MB) und speichert nur Kurzname → Titel.
    static func download() async -> Bool {
        guard let url = URL(string: source) else { return false }
        let data: Data
        do {
            let response = try await CoverService.get(url)
            guard response.1 == 200 else { return false }
            data = response.0
        } catch {
            return false
        }
        let text = String(decoding: data, as: UTF8.self)
        let map = parse(text)
        guard !map.isEmpty, let json = try? JSONEncoder().encode(map) else { return false }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        return (try? json.write(to: file, options: .atomic)) != nil
    }

    static func parse(_ text: String) -> [String: String] {
        guard let regex = try? NSRegularExpression(pattern: #"<game name="([^"]+)"[^>]*>\s*<description>([^<]+)</description>"#) else { return [:] }
        var map: [String: String] = [:]
        let range = NSRange(text.startIndex..., in: text)
        regex.enumerateMatches(in: text, range: range) { match, _, _ in
            guard let match, let n = Range(match.range(at: 1), in: text), let d = Range(match.range(at: 2), in: text) else { return }
            map[String(text[n])] = decodeEntities(String(text[d]))
        }
        return map
    }

    static func decodeEntities(_ s: String) -> String {
        s.replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
    }
}
