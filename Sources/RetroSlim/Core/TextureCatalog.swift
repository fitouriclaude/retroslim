import Foundation

/// Catalog of verified HD texture packs (Support/textures.json, embedded) plus own entries
/// from ~/Library/Application Support/RetroSlim/textures.json.
struct TextureCatalog: Codable {
    var emulators: [String: TextureTarget]
    var packs: [HDTexturePack]

    static let builtIn: TextureCatalog = {
        (try? JSONDecoder().decode(TextureCatalog.self, from: Data(TextureCatalogData.json.utf8))) ?? TextureCatalog(emulators: [:], packs: [])
    }()

    static var userFile: URL { AppPaths.support.appendingPathComponent("textures.json") }

    /// Built-in catalog, extended (and possibly overridden) by the own file.
    static func load() -> TextureCatalog {
        var catalog = builtIn
        if let data = try? Data(contentsOf: userFile), let own = try? JSONDecoder().decode(TextureCatalog.self, from: data) {
            catalog.emulators.merge(own.emulators) { _, new in new }
            for pack in own.packs {
                catalog.packs.removeAll { $0.id == pack.id }
                catalog.packs.append(pack)
            }
        }
        return catalog
    }

    /// Packs that match a game (system + title).
    func packs(for game: Game) -> [HDTexturePack] {
        let key = game.title.normalizedKey
        return packs.filter { pack in
            pack.system == game.systemId && pack.match.contains { match in
                let m = match.normalizedKey
                return key == m || key.hasPrefix(m) && !key.dropFirst(m.count).first.map(\.isNumber).orFalse
            }
        }
    }
}

struct TextureTarget: Codable, Equatable {
    var name: String
    /// The emulator's texture folder ({bios} = RetroArch's BIOS/system folder)
    var root: String
    var systems: [String]
    /// Emulator (and possibly core) that uses the textures
    var emulator: String
    var core: String?
    /// Settings that switch on loading custom textures
    var enable: [IniPatch]
    /// Reason why packs for this emulator can't be used right now (install disabled)
    var unavailable: String?
}

struct HDTexturePack: Codable, Equatable, Identifiable, Hashable {
    var id: String
    var title: String
    var system: String
    /// Key in `TextureCatalog.emulators`
    var emulator: String
    /// Title without special characters (normalizedKey), e.g. “wipeoutfusion”
    var match: [String]
    /// Game ID per region (“USA”, “Europe”, “Japan”, “Asia”) or “*” for all
    var ids: [String: String]
    var author: String?
    var page: String?
    var download: String
    var sizeMB: Int?
    var contentFolder: String?
    var contentMarker: String?
    var target: String
    var note: String?

    /// IDs in fester Reihenfolge (USA, Europa, Japan, Asien, Rest)
    var orderedIDs: [(region: String, id: String)] {
        let order = ["*", "USA", "Europe", "Japan", "Asia"]
        return ids.sorted { (order.firstIndex(of: $0.key) ?? 99, $0.key) < (order.firstIndex(of: $1.key) ?? 99, $1.key) }
            .map { (region: $0.key, id: $0.value) }
    }
}

private extension Optional where Wrapped == Bool {
    var orFalse: Bool { self ?? false }
}
