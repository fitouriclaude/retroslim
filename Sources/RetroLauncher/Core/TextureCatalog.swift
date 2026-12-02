import Foundation

/// Katalog geprüfter HD-Texturpakete (Support/textures.json, eingebettet) plus eigene Einträge
/// aus ~/Library/Application Support/RetroLauncher/textures.json.
struct TextureCatalog: Codable {
    var emulators: [String: TextureTarget]
    var packs: [HDTexturePack]

    static let builtIn: TextureCatalog = {
        (try? JSONDecoder().decode(TextureCatalog.self, from: Data(TextureCatalogData.json.utf8))) ?? TextureCatalog(emulators: [:], packs: [])
    }()

    static var userFile: URL { AppPaths.support.appendingPathComponent("textures.json") }

    /// Eingebauter Katalog, ergänzt (und ggf. überschrieben) durch die eigene Datei.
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

    /// Pakete, die zu einem Spiel passen (System + Titel).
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
    /// Texturordner des Emulators ({bios} = BIOS-/System-Ordner von RetroArch)
    var root: String
    var systems: [String]
    /// Emulator (und ggf. Core), mit dem die Texturen genutzt werden
    var emulator: String
    var core: String?
    /// Einstellungen, die das Laden eigener Texturen einschalten
    var enable: [IniPatch]
    /// Grund, warum Pakete für diesen Emulator derzeit nicht nutzbar sind (Installieren gesperrt)
    var unavailable: String?
}

struct HDTexturePack: Codable, Equatable, Identifiable, Hashable {
    var id: String
    var title: String
    var system: String
    /// Schlüssel in `TextureCatalog.emulators`
    var emulator: String
    /// Titel ohne Sonderzeichen (normalizedKey), z. B. „wipeoutfusion“
    var match: [String]
    /// Spiel-ID je Region („USA“, „Europe“, „Japan“, „Asia“) oder „*“ für alle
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
