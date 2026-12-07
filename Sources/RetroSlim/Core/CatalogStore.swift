import Foundation

/// Curated lists the app ships with – news sources, Top 100, shaders, free-game picks – as versioned
/// data instead of code (Foundation 2026). The base for the later “Updates” area: a newer catalog can
/// be dropped in without a new app build.
///
/// File format (Support/Catalogs/<name>.json, embedded at build time):
/// `{ "catalog": "<name>", "version": 1, "updated": "2026-12-07", "items": … }`
///
/// A copy in Application Support/RetroSlim/Catalogs/<name>.json wins when its `version` is higher than the
/// built-in one and it can be read; a broken or older copy is ignored (the built-in list always works).
enum CatalogStore {
    struct Envelope<Items: Decodable>: Decodable {
        var catalog: String
        var version: Int
        var updated: String?
        var items: Items
    }

    private struct Header: Decodable {
        var catalog: String
        var version: Int
        var updated: String?
    }

    enum Source: String { case builtIn = "built-in", updated }

    struct Info: Identifiable {
        var name: String
        var version: Int
        var updated: String?
        var source: Source
        var id: String { name }
    }

    static var folder: URL { AppPaths.support.appendingPathComponent("Catalogs", isDirectory: true) }

    static var names: [String] { BuiltInCatalogs.json.keys.sorted() }

    /// The catalog's items – the newest readable copy. `nil` only if even the built-in one is broken
    /// (the self-test checks every catalog).
    static func load<Items: Decodable>(_ name: String, as type: Items.Type = Items.self) -> Items? {
        let updated = try? Data(contentsOf: folder.appendingPathComponent(name + ".json"))
        return pick(name, builtIn: BuiltInCatalogs.json[name].map { Data($0.utf8) }, updated: updated, as: type)
    }

    /// The rule: an updated copy only if it is readable, belongs to this catalog and is newer.
    static func pick<Items: Decodable>(_ name: String, builtIn: Data?, updated: Data?, as type: Items.Type) -> Items? {
        let base = builtIn.flatMap { decode($0, name: name, as: type) }
        if let newer = updated.flatMap({ decode($0, name: name, as: type) }), newer.version > (base?.version ?? 0) {
            return newer.items
        }
        return base?.items
    }

    /// Version and origin of every catalog (for an Updates screen).
    static func list() -> [Info] {
        names.compactMap { name in
            guard let text = BuiltInCatalogs.json[name],
                  let header = try? JSONDecoder().decode(Header.self, from: Data(text.utf8)) else { return nil }
            if let data = try? Data(contentsOf: folder.appendingPathComponent(name + ".json")),
               let own = try? JSONDecoder().decode(Header.self, from: data), own.catalog == name, own.version > header.version {
                return Info(name: name, version: own.version, updated: own.updated, source: .updated)
            }
            return Info(name: name, version: header.version, updated: header.updated, source: .builtIn)
        }
    }

    /// Stores a newer catalog after checking it (name, version, readable with the app's types via `validate`).
    static func install(_ data: Data, validate: (Data) -> Bool) throws {
        guard let header = try? JSONDecoder().decode(Header.self, from: data), BuiltInCatalogs.json[header.catalog] != nil else {
            throw SimpleError("Not a RetroSlim catalog.")
        }
        guard validate(data) else { throw SimpleError("The catalog \(header.catalog) can't be read by this version.") }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try data.write(to: folder.appendingPathComponent(header.catalog + ".json"), options: .atomic)
    }

    /// Back to the built-in list (rollback of an update).
    static func removeUpdate(_ name: String) {
        try? FileManager.default.removeItem(at: folder.appendingPathComponent(name + ".json"))
    }

    static func decode<Items: Decodable>(_ data: Data, name: String, as type: Items.Type) -> Envelope<Items>? {
        guard let envelope = try? JSONDecoder().decode(Envelope<Items>.self, from: data), envelope.catalog == name else { return nil }
        return envelope
    }
}

// MARK: - Catalog contents

/// news-feeds: the app's own news sources and the ones retired for quality.
struct NewsFeedsCatalog: Decodable {
    var feeds: [NewsFeed]
    var retired: [String]
}

/// free-curated: hand-picked free releases (Internet Archive uploads, Retrobrews collections).
struct FreeCuratedCatalog: Decodable {
    struct ArchiveItem: Decodable { var id: String; var system: String }
    struct RetrobrewsSet: Decodable { var repo: String; var stems: [String] }
    struct Missing: Decodable { var rom: String; var title: String; var developer: String; var year: String? }

    var archive: [ArchiveItem]
    var retrobrews: [RetrobrewsSet]
    /// Retrobrews games the collection's gamelist.xml doesn't describe: repo → stem → details
    var retrobrewsMissing: [String: [String: Missing]]
}
