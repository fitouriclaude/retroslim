import CryptoKit
import Foundation

/// One image option from a source. `data` is filled in when the source already downloaded it.
struct ArtworkCandidate: Identifiable, Hashable, Sendable {
    let source: String
    let url: URL
    var data: Data?
    var id: String { url.absoluteString }
    static func == (a: ArtworkCandidate, b: ArtworkCandidate) -> Bool { a.url == b.url }
    func hash(into hasher: inout Hasher) { hasher.combine(url) }
}

/// A place to get artwork from. Sources are tried in the order set in Settings.
/// Network problems are thrown as `URLError`; “nothing found” is an empty list.
protocol ArtworkProvider: Sendable {
    var id: String { get }
    var label: String { get }
    func candidates(for game: Game, system: SystemConfig, kind: ArtKind, config: CoverConfig) async throws -> [ArtworkCandidate]
}

enum ArtworkRegistry {
    static let all: [any ArtworkProvider] = [LibretroArtwork(), LaunchBoxArtwork(), HasheousArtwork(), SteamGridDBArtwork()]
    static func provider(_ id: String) -> (any ArtworkProvider)? { all.first { $0.id == id } }
    static func label(_ id: String) -> String { provider(id)?.label ?? id }
}

// MARK: - libretro-thumbnails

struct LibretroArtwork: ArtworkProvider {
    let id = "libretro"
    let label = "libretro thumbnails"

    func candidates(for game: Game, system: SystemConfig, kind: ArtKind, config: CoverConfig) async throws -> [ArtworkCandidate] {
        guard let hit = try await CoverService.libretroFetch(game: game, system: system, kind: kind) else { return [] }
        return [ArtworkCandidate(source: id, url: hit.url, data: hit.data)]
    }
}

// MARK: - LaunchBox Games Database

struct LaunchBoxArtwork: ArtworkProvider {
    let id = "launchbox"
    let label = "LaunchBox Games DB"

    func candidates(for game: Game, system: SystemConfig, kind: ArtKind, config: CoverConfig) async throws -> [ArtworkCandidate] {
        guard let platform = system.launchBoxPlatform else { return [] }
        let urls = try await LaunchBoxIndex.shared.images(game: game, platform: platform, kind: kind)
        return urls.map { ArtworkCandidate(source: id, url: $0) }
    }
}

// MARK: - Hasheous (hash match, no key)

struct HasheousArtwork: ArtworkProvider {
    let id = "hasheous"
    let label = "Hasheous (hash match)"

    private static let maxBytes: Int64 = 64_000_000

    func candidates(for game: Game, system: SystemConfig, kind: ArtKind, config: CoverConfig) async throws -> [ArtworkCandidate] {
        guard kind == .boxart, game.size > 0, game.size <= Self.maxBytes else { return [] }
        let ext = game.url.pathExtension.lowercased()
        guard !["zip", "7z", "rar", "chd", "rvz", "wbfs", "iso", "cue"].contains(ext) else { return [] }
        let hashes = await Task.detached(priority: .utility) { Self.hashes(of: game.url, ext: ext) }.value
        var found: [ArtworkCandidate] = []
        for md5 in hashes {
            guard let url = URL(string: "https://hasheous.org/api/v1/Lookup/ByHash/md5/\(md5)") else { continue }
            let (data, code) = try await CoverService.get(url)
            guard code == 200,
                  let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
            // 1. The match carries the LaunchBox id → box art from the LaunchBox index
            if let platform = system.launchBoxPlatform,
               let metadata = root["metadata"] as? [[String: Any]],
               let entry = metadata.first(where: { ($0["source"] as? String) == "LaunchBox" }),
               let dbid = Int("\(entry["id"] ?? "")") {
                let urls = try await LaunchBoxIndex.shared.images(databaseID: dbid, platform: platform, kind: kind, romName: game.stem)
                found += urls.map { ArtworkCandidate(source: id, url: $0) }
            }
            // 2. Cover images stored at Hasheous itself
            if let attributes = root["attributes"] as? [[String: Any]] {
                for attribute in attributes where (attribute["attributeType"] as? String) == "ImageId" {
                    let name = (attribute["attributeName"] as? String ?? "").lowercased()
                    guard name.contains("cover") || name.contains("box"),
                          let link = attribute["link"] as? String,
                          let imageURL = URL(string: "https://hasheous.org" + link) else { continue }
                    found.append(ArtworkCandidate(source: id, url: imageURL))
                }
            }
            if !found.isEmpty { break }
        }
        return found
    }

    /// MD5 of the whole file, for NES also without the 16-byte header (No-Intro style).
    private static func hashes(of url: URL, ext: String) -> [String] {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return [] }
        defer { try? handle.close() }
        var full = Insecure.MD5()
        var headerless = Insecure.MD5()
        var first = true
        var hasNESHeader = false
        while let chunk = try? handle.read(upToCount: 1 << 20), !chunk.isEmpty {
            full.update(data: chunk)
            if first {
                first = false
                hasNESHeader = ext == "nes" && chunk.count > 16 && chunk.prefix(4) == Data([0x4E, 0x45, 0x53, 0x1A])
                headerless.update(data: hasNESHeader ? chunk.dropFirst(16) : chunk)
            } else if hasNESHeader {
                headerless.update(data: chunk)
            }
        }
        func hex(_ digest: Insecure.MD5.Digest) -> String { digest.map { String(format: "%02x", $0) }.joined() }
        var result = [hex(full.finalize())]
        if hasNESHeader { result.insert(hex(headerless.finalize()), at: 0) }
        return result
    }
}

// MARK: - SteamGridDB (needs a key)

struct SteamGridDBArtwork: ArtworkProvider {
    let id = "steamgriddb"
    let label = "SteamGridDB"

    private struct Search: Decodable { let data: [Item]; struct Item: Decodable { let id: Int } }
    private struct Grids: Decodable { let data: [Item]; struct Item: Decodable { let url: String } }

    func candidates(for game: Game, system: SystemConfig, kind: ArtKind, config: CoverConfig) async throws -> [ArtworkCandidate] {
        let key = config.steamGridDBKey
        guard kind == .boxart, !key.isEmpty else { return [] }
        let auth = ["Authorization": "Bearer \(key)"]
        guard let searchURL = URL(string: "https://www.steamgriddb.com/api/v2/search/autocomplete/\(CoverService.encode(game.title))") else { return [] }
        let (searchData, code) = try await CoverService.get(searchURL, headers: auth)
        guard code == 200, let gameID = try? JSONDecoder().decode(Search.self, from: searchData).data.first?.id,
              let gridURL = URL(string: "https://www.steamgriddb.com/api/v2/grids/game/\(gameID)?dimensions=600x900,342x482,660x930&types=static")
        else { return [] }
        let (gridData, gridCode) = try await CoverService.get(gridURL, headers: auth)
        guard gridCode == 200, let grids = try? JSONDecoder().decode(Grids.self, from: gridData) else { return [] }
        return grids.data.prefix(6).compactMap { item in
            URL(string: item.url).map { ArtworkCandidate(source: id, url: $0) }
        }
    }
}

// MARK: - Manual cover (always wins, survives “Reload everything”)

enum ManualCover {
    static var folder: URL { AppPaths.support.appendingPathComponent("manual-covers", isDirectory: true) }

    static func file(for game: Game) -> URL {
        let digest = SHA256.hash(data: Data("\(game.systemId)|\(game.stem)".utf8))
        let name = digest.prefix(12).map { String(format: "%02x", $0) }.joined()
        return folder.appendingPathComponent(name + ".img")
    }

    static func url(for game: Game) -> URL? {
        let file = file(for: game)
        return FileManager.default.fileExists(atPath: file.path) ? file : nil
    }

    static func set(_ data: Data, for game: Game) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try data.write(to: file(for: game), options: .atomic)
    }

    static func remove(for game: Game) {
        try? FileManager.default.removeItem(at: file(for: game))
    }
}
