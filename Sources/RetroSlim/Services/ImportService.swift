import Foundation
import SQLite3

/// Takes over favorites, play counts and last-played dates from other frontends (ES-DE, OpenEmu).
enum ImportService {
    struct Entry: Sendable {
        let fileName: String
        var favorite = false
        var playCount = 0
        var lastPlayed: Date?
        var playSeconds: Double = 0
    }

    // MARK: ES-DE (~/ES-DE/gamelists/<system>/gamelist.xml)

    static var esdeGamelists: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("ES-DE/gamelists", isDirectory: true)
    }

    static var esdeAvailable: Bool { FileManager.default.fileExists(atPath: esdeGamelists.path) }

    static func esdeEntries() -> [Entry] {
        let fm = FileManager.default
        guard let systems = try? fm.contentsOfDirectory(at: esdeGamelists, includingPropertiesForKeys: nil) else { return [] }
        var result: [Entry] = []
        for dir in systems {
            let file = dir.appendingPathComponent("gamelist.xml")
            guard let data = try? Data(contentsOf: file) else { continue }
            result += GamelistParser.parse(data)
        }
        return result
    }

    static let esdeDate: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = "yyyyMMdd'T'HHmmss"
        return f
    }()

    final class GamelistParser: NSObject, XMLParserDelegate {
        private var entries: [Entry] = []
        private var current: [String: String]?
        private var text = ""

        static func parse(_ data: Data) -> [Entry] {
            let delegate = GamelistParser()
            let parser = XMLParser(data: data)
            parser.delegate = delegate
            parser.parse()
            return delegate.entries
        }

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
            if name == "game" { current = [:] }
            text = ""
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            if name == "game", let fields = current {
                if let path = fields["path"], !path.isEmpty {
                    var entry = Entry(fileName: (path as NSString).lastPathComponent)
                    entry.favorite = fields["favorite"] == "true"
                    entry.playCount = Int(fields["playcount"] ?? "") ?? 0
                    entry.lastPlayed = fields["lastplayed"].flatMap { ImportService.esdeDate.date(from: $0) }
                    if entry.favorite || entry.playCount > 0 || entry.lastPlayed != nil { entries.append(entry) }
                }
                current = nil
            } else if current != nil {
                current?[name] = text.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
    }

    // MARK: OpenEmu (Core Data store, SQLite)

    static var openEmuLibrary: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/OpenEmu/Game Library/Library.storedata")
    }

    static var openEmuAvailable: Bool { FileManager.default.fileExists(atPath: openEmuLibrary.path) }

    static func openEmuEntries() -> [Entry] {
        var db: OpaquePointer?
        guard sqlite3_open_v2(openEmuLibrary.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_close(db) }
        let columns = Set(query(db, "PRAGMA table_info(ZROM)").compactMap { $0[1] })
        guard columns.contains("ZLOCATION") else { return [] }
        let wanted = ["ZLOCATION", "ZFAVORITE", "ZPLAYCOUNT", "ZLASTPLAYED", "ZPLAYTIME"]
        let select = wanted.map { columns.contains($0) ? $0 : "NULL" }.joined(separator: ", ")
        var result: [Entry] = []
        for row in query(db, "SELECT \(select) FROM ZROM") {
            guard let location = row[0] else { continue }
            let decoded = location.removingPercentEncoding ?? location
            var entry = Entry(fileName: (decoded as NSString).lastPathComponent)
            entry.favorite = (Int(row[1] ?? "") ?? 0) != 0
            entry.playCount = Int(row[2] ?? "") ?? 0
            // Core Data stores dates as seconds since 1 Jan 2001
            entry.lastPlayed = Double(row[3] ?? "").map { Date(timeIntervalSinceReferenceDate: $0) }
            entry.playSeconds = Double(row[4] ?? "") ?? 0
            if entry.favorite || entry.playCount > 0 || entry.lastPlayed != nil { result.append(entry) }
        }
        return result
    }

    private static func query(_ db: OpaquePointer?, _ sql: String) -> [[String?]] {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(statement) }
        var rows: [[String?]] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            let count = sqlite3_column_count(statement)
            rows.append((0..<count).map { i in sqlite3_column_text(statement, i).map { String(cString: $0) } })
        }
        return rows
    }
}

extension UserDataStore {
    /// Merges imported entries into the stats; repeated imports don't add up (maximum wins).
    /// Returns how many games were matched.
    func importEntries(_ entries: [ImportService.Entry], files: [String: String]) -> Int {
        var matched = Set<String>()
        for entry in entries {
            guard let id = files[entry.fileName.lowercased()] else { continue }
            var s = stats(id)
            s.favorite = s.favorite || entry.favorite
            s.playCount = max(s.playCount, entry.playCount)
            s.playSeconds = max(s.playSeconds, entry.playSeconds)
            if let last = entry.lastPlayed, last > (s.lastPlayed ?? .distantPast) { s.lastPlayed = last }
            stats[id] = s
            matched.insert(id)
        }
        if !matched.isEmpty { persist() }
        return matched.count
    }
}
