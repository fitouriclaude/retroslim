import CryptoKit
import Foundation

/// Checks BIOS files against known MD5 checksums (values from the libretro documentation).
enum BiosCheck {
    struct Option: Sendable {
        let file: String
        let md5: String
    }

    struct Group: Sendable, Identifiable {
        let system: String
        let label: String
        /// false = the emulator also runs without it (e.g. built-in replacement BIOS)
        let required: Bool
        let options: [Option]
        var id: String { system + "#" + label }
    }

    enum Status: Equatable, Sendable {
        case verified(String)
        case unknownVersion(String)
        case missing

        var isOK: Bool { if case .verified = self { return true }; return false }
    }

    struct Result: Identifiable, Sendable {
        let group: Group
        let status: Status
        var id: String { group.id }
    }

    static let groups: [Group] = [
        Group(system: "psx", label: "PlayStation BIOS", required: true, options: [
            Option(file: "scph5501.bin", md5: "490f666e1afb15b7362b406ed1cea246"),
            Option(file: "scph5500.bin", md5: "8dd7d5296a650fac7319bce665a6a53c"),
            Option(file: "scph5502.bin", md5: "32736f17079d0b2b7024407c39bd3050"),
            Option(file: "scph1001.bin", md5: "924e392ed05558ffdb115408c263dccf"),
            Option(file: "scph7001.bin", md5: "1e68c231d0896b7eadcad1d7d8e76129"),
        ]),
        Group(system: "saturn", label: "Saturn BIOS", required: true, options: [
            Option(file: "sega_101.bin", md5: "85ec9ca47d8f6807718151cbcca8b964"),
            Option(file: "mpr-17933.bin", md5: "3240872c70984b6cbfda1586cab68dbe"),
        ]),
        Group(system: "dreamcast", label: "Dreamcast boot ROM", required: true, options: [
            Option(file: "dc_boot.bin", md5: "e10c53c2f8b90bab96ead2d368858623"),
        ]),
        Group(system: "gba", label: "Game Boy Advance BIOS", required: false, options: [
            Option(file: "gba_bios.bin", md5: "a860e8c0b6d573d191e4ec7db1b1e4f6"),
        ]),
        Group(system: "nds", label: "Nintendo DS ARM7 BIOS", required: false, options: [
            Option(file: "bios7.bin", md5: "df692a80a5b1bc90728bc3dfc76cd948"),
        ]),
        Group(system: "nds", label: "Nintendo DS ARM9 BIOS", required: false, options: [
            Option(file: "bios9.bin", md5: "a392174eb3e572fed6447e956bde4b25"),
        ]),
        Group(system: "pcengine", label: "PC Engine CD System Card 3", required: false, options: [
            Option(file: "syscard3.pce", md5: "38179df8f4ac870017db21ebcbf53114"),
        ]),
    ]

    /// Systems whose BIOS can't be verified by checksum (many regional versions): a non-empty folder counts.
    static let folderSystems: [String: String] = ["ps2": "PlayStation 2 BIOS"]

    static func md5(of url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var hasher = Insecure.MD5()
        while let chunk = try? handle.read(upToCount: 1 << 20), !chunk.isEmpty { hasher.update(data: chunk) }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// All files below `dir` (two levels deep), keyed by lower-case file name.
    static func index(_ dirs: [String]) -> [String: URL] {
        let fm = FileManager.default
        var result: [String: URL] = [:]
        func walk(_ url: URL, depth: Int) {
            guard let items = try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) else { return }
            for item in items {
                let isDir = (try? item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                if isDir {
                    if depth < 2 { walk(item, depth: depth + 1) }
                } else if result[item.lastPathComponent.lowercased()] == nil {
                    result[item.lastPathComponent.lowercased()] = item
                }
            }
        }
        for dir in dirs { walk(URL(fileURLWithPath: dir.expandingTilde), depth: 0) }
        return result
    }

    static func status(of group: Group, files: [String: URL]) -> Status {
        var unknown: String?
        for option in group.options {
            guard let url = files[option.file.lowercased()] else { continue }
            if md5(of: url) == option.md5 { return .verified(url.lastPathComponent) }
            unknown = unknown ?? url.lastPathComponent
        }
        return unknown.map { .unknownVersion($0) } ?? .missing
    }

    /// Checks all known BIOS groups of the enabled systems (runs off the main thread).
    static func run(config: AppConfig) -> [Result] {
        let root = LaunchPlanner.biosRoot(config: config)
        var results: [Result] = []
        for system in config.systems where system.enabled {
            let dirs = [LaunchPlanner.biosDir(for: system, config: config), root]
            let groups = Self.groups.filter { $0.system == system.id }
            if !groups.isEmpty {
                let files = index(Array(Set(dirs)))
                for group in groups { results.append(Result(group: group, status: status(of: group, files: files))) }
            }
            if let label = folderSystems[system.id] {
                let dir = LaunchPlanner.biosDir(for: system, config: config)
                let files = index([dir]).values.filter { url in
                    let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                    return size >= 4_000_000 && ["bin", "rom0", "rom", ""].contains(url.pathExtension.lowercased())
                }
                let group = Group(system: system.id, label: label, required: true, options: [])
                let first = files.map(\.lastPathComponent).sorted().first
                results.append(Result(group: group, status: first.map { .verified($0) } ?? .missing))
            }
        }
        return results
    }
}
