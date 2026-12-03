import Foundation
import Observation

/// HD textures with one click: download (with progress), extract automatically (zip, 7z, rar, tar …),
/// find the right content in the archive, put it into the emulator's texture folder and switch on
/// loading custom textures in the emulator.
@MainActor @Observable
final class TextureService {
    enum State: Equatable {
        case idle
        case downloading(Double?, String)
        case installing
        case done(String)
        case failed(String)

        var isBusy: Bool {
            switch self {
            case .downloading, .installing: return true
            default: return false
            }
        }
    }

    private(set) var catalog = TextureCatalog.load()
    /// State per pack (key: pack ID)
    var states: [String: State] = [:]
    /// State of the own packs from the configuration
    var status: [String: State] = [:]
    /// Increased with every install/removal so views check again
    private(set) var revision = 0
    @ObservationIgnored private var tasks: [String: Task<Void, Never>] = [:]

    func reloadCatalog() {
        catalog = TextureCatalog.load()
        revision += 1
    }

    func packs(for game: Game) -> [HDTexturePack] { catalog.packs(for: game) }

    func textureTarget(for pack: HDTexturePack) -> TextureTarget? { catalog.emulators[pack.emulator] }

    /// Is the pack (for this game's ID) installed?
    func installedLocation(_ pack: HDTexturePack, game: Game?, config: AppConfig) -> URL? {
        _ = revision
        guard let target = textureTarget(for: pack) else { return nil }
        let root = Self.rootURL(target, config: config)
        for (_, id) in pack.orderedIDs {
            let folder = Self.targetFolder(pack, id: id, root: root)
            if FileManager.default.fileExists(atPath: Self.markerURL(pack, in: folder).path) { return folder }
        }
        return nil
    }

    /// Installed pack of a game for a given emulator (without observation – for the game launch).
    nonisolated static func installedPack(for game: Game, emulator: String, config: AppConfig) -> (HDTexturePack, URL)? {
        let catalog = TextureCatalog.load()
        guard let target = catalog.emulators[emulator] else { return nil }
        let root = rootURL(target, config: config)
        for pack in catalog.packs(for: game) where pack.emulator == emulator {
            for (_, id) in pack.orderedIDs {
                let folder = targetFolder(pack, id: id, root: root)
                if FileManager.default.fileExists(atPath: markerURL(pack, in: folder).path) { return (pack, folder) }
            }
        }
        return nil
    }

    // MARK: Installieren

    func install(_ pack: HDTexturePack, for game: Game?, config: AppConfig) {
        guard !(states[pack.id]?.isBusy ?? false), let target = textureTarget(for: pack) else { return }
        let detected = game.flatMap { GameIdentifier.serial(for: $0) }
        let resolution: GameIdentifier.Resolution
        if let game {
            resolution = GameIdentifier.resolve(pack: pack, game: game, detected: detected)
        } else {
            let all = pack.orderedIDs.map { $0.id }
            resolution = .init(primary: all.first ?? "", alsoLink: Array(all.dropFirst()), how: "set up for all versions")
        }
        let root = Self.rootURL(target, config: config)
        states[pack.id] = .downloading(nil, "Connecting …")
        tasks[pack.id] = Task {
            do {
                guard let page = URL(string: pack.download) else { throw SimpleError("Invalid download address") }
                let url = try await Self.directDownloadURL(for: page)
                let archive = try await EmulatorInstaller.download(url) { written, total in
                    let fraction = total > 0 ? Double(written) / Double(total) : nil
                    let text = total > 0
                        ? "\(Self.megabytes(written)) of \(Self.megabytes(total))"
                        : "\(Self.megabytes(written)) loaded"
                    Task { @MainActor [weak self] in
                        if case .downloading = self?.states[pack.id] { self?.states[pack.id] = .downloading(fraction, text) }
                    }
                }
                try Task.checkCancellation()
                states[pack.id] = .installing
                let folder = try await Task.detached(priority: .userInitiated) {
                    defer { try? FileManager.default.removeItem(at: archive.deletingLastPathComponent()) }
                    return try Self.installArchive(archive, pack: pack, root: root, resolution: resolution)
                }.value
                let warnings = IniPatcher.apply(target.enable.map(Self.expanded))
                var message = "Installed in \(folder.path.abbreviatingTilde) · \(resolution.how)"
                if !warnings.isEmpty { message += " · " + warnings.joined(separator: " ") }
                if let required = target.core, let game, let system = config.systems.first(where: { $0.id == game.systemId }),
                   system.core != required {
                    message += " · Note: these textures only work with the \(required) core."
                }
                states[pack.id] = .done(message)
            } catch is CancellationError {
                states[pack.id] = .idle
            } catch {
                states[pack.id] = .failed(error.localizedDescription)
            }
            tasks[pack.id] = nil
            revision += 1
        }
    }

    func cancel(_ pack: HDTexturePack) {
        tasks[pack.id]?.cancel()
        tasks[pack.id] = nil
        states[pack.id] = .idle
    }

    /// Remove the pack again (the pack's folder incl. links).
    func remove(_ pack: HDTexturePack, config: AppConfig) {
        guard let target = textureTarget(for: pack) else { return }
        let root = Self.rootURL(target, config: config)
        let fm = FileManager.default
        for (_, id) in pack.orderedIDs {
            let folder = Self.targetFolder(pack, id: id, root: root)
            guard fm.fileExists(atPath: Self.markerURL(pack, in: folder).path) else { continue }
            let top = Self.topFolder(pack, id: id, root: root)
            try? fm.removeItem(at: top)
            // Links of other regions that point here
            for (_, other) in pack.orderedIDs where other != id {
                let link = Self.topFolder(pack, id: other, root: root)
                if (try? fm.destinationOfSymbolicLink(atPath: link.path)) != nil { try? fm.removeItem(at: link) }
            }
        }
        states[pack.id] = .idle
        revision += 1
    }

    /// Switch on loading custom textures in the emulator (without installing a pack).
    func enableLoading(for emulatorKey: String) -> [String] {
        guard let target = catalog.emulators[emulatorKey] else { return [] }
        revision += 1
        return IniPatcher.apply(target.enable.map(Self.expanded))
    }

    func isLoadingEnabled(for emulatorKey: String) -> Bool {
        _ = revision
        guard let target = catalog.emulators[emulatorKey], !target.enable.isEmpty else { return false }
        return target.enable.allSatisfy { patch in
            let file = patch.file.expandingTilde
            guard let text = try? String(contentsOfFile: file, encoding: .utf8) else { return false }
            return Self.iniValue(text, section: patch.section, key: patch.key)?.lowercased() == patch.value.lowercased()
        }
    }

    // MARK: Download pages

    /// Some packs live on pages with a download button (MediaFire). The real address is read when loading.
    nonisolated static func directDownloadURL(for url: URL) async throws -> URL {
        guard let host = url.host?.lowercased(), host.hasSuffix("mediafire.com"), !host.hasPrefix("download") else { return url }
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 14_0) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15",
                         forHTTPHeaderField: "User-Agent")
        let (data, _) = try await URLSession.shared.data(for: request)
        guard let direct = mediafireLink(in: String(decoding: data, as: UTF8.self)), let result = URL(string: direct) else {
            throw SimpleError("Download link not found on the MediaFire page – the file may have been removed.")
        }
        return result
    }

    nonisolated static func mediafireLink(in html: String) -> String? {
        guard let range = html.range(of: "https://download[0-9]*\\.mediafire\\.com/[^\"'\\s<>]+", options: .regularExpression) else { return nil }
        return HTMLText.decodeEntities(String(html[range]))
    }

    // MARK: Pfade

    /// The emulator's texture folder. {bios} = system folder RetroArch uses for this system
    /// (BIOS folder or its subfolder for the system) – that's exactly where the core looks for textures.
    nonisolated static func rootURL(_ target: TextureTarget, config: AppConfig) -> URL {
        var bios = LaunchPlanner.biosRoot(config: config)
        if let systemId = target.systems.first, let system = config.systems.first(where: { $0.id == systemId }) {
            bios = LaunchPlanner.biosDir(for: system, config: config)
        }
        let path = target.root.replacingOccurrences(of: "{bios}", with: bios).expandingTilde
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    nonisolated static func targetFolder(_ pack: HDTexturePack, id: String, root: URL) -> URL {
        root.appendingPathComponent(pack.target.replacingOccurrences(of: "{id}", with: id), isDirectory: true)
    }

    /// Top folder the pack creates (e.g. textures/SLUS-20462)
    nonisolated static func topFolder(_ pack: HDTexturePack, id: String, root: URL) -> URL {
        let first = pack.target.replacingOccurrences(of: "{id}", with: id).split(separator: "/").first.map(String.init) ?? id
        return root.appendingPathComponent(first, isDirectory: true)
    }

    nonisolated static func markerURL(_ pack: HDTexturePack, in folder: URL) -> URL {
        folder.appendingPathComponent(".retrolauncher-\(pack.id)")
    }

    nonisolated static func expanded(_ patch: IniPatch) -> IniPatch {
        var copy = patch
        copy.file = patch.file.expandingTilde
        return copy
    }

    nonisolated static func megabytes(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    nonisolated static func iniValue(_ text: String, section: String, key: String) -> String? {
        var current = ""
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("[") && line.hasSuffix("]") { current = String(line.dropFirst().dropLast()); continue }
            guard current == section, let eq = line.firstIndex(of: "=") else { continue }
            if line[..<eq].trimmingCharacters(in: .whitespaces) == key {
                return line[line.index(after: eq)...].trimmingCharacters(in: .whitespaces)
            }
        }
        return nil
    }

    // MARK: Extract and place (testable, without network)

    /// Extracts `archive`, finds the content and puts it into the target folder. Returns the target folder.
    nonisolated static func installArchive(_ archive: URL, pack: HDTexturePack, root: URL,
                                           resolution: GameIdentifier.Resolution) throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        // Remove leftovers of cancelled installs (write-protected ones too)
        for stale in (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        where stale.lastPathComponent.hasPrefix(".retrolauncher-work-") {
            makeWritable(stale)
            try? fm.removeItem(at: stale)
        }
        // Working folder on the same drive as the target → move instead of copy
        let work = root.appendingPathComponent(".retrolauncher-work-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        defer { makeWritable(work); try? fm.removeItem(at: work) }

        try extract(archive, to: work)
        let content = try contentRoot(in: work, pack: pack)
        let destination = targetFolder(pack, id: resolution.primary, root: root)
        try merge(content, into: destination)
        try Data("\(pack.id)\n\(Date())\n".utf8).write(to: markerURL(pack, in: destination))

        // Link other regions (only if the version wasn't detected reliably)
        if pack.target.hasPrefix("{id}") {
            let primaryTop = topFolder(pack, id: resolution.primary, root: root)
            for other in resolution.alsoLink {
                let link = topFolder(pack, id: other, root: root)
                if !fm.fileExists(atPath: link.path) {
                    try? fm.createSymbolicLink(at: link, withDestinationURL: primaryTop)
                }
            }
        }
        return destination
    }

    /// Gives the owner read and write permission on everything below the folder.
    nonisolated static func makeWritable(_ folder: URL) {
        let chmod = Process()
        chmod.executableURL = URL(fileURLWithPath: "/bin/chmod")
        chmod.arguments = ["-R", "u+rwX", folder.path]
        chmod.standardError = FileHandle.nullDevice
        try? chmod.run()
        chmod.waitUntilExit()
    }

    /// Extracts zip with ditto, everything else (7z, rar, tar.gz, tar.xz …) with bsdtar (libarchive).
    nonisolated static func extract(_ archive: URL, to folder: URL) throws {
        let head = (try? FileHandle(forReadingFrom: archive)).flatMap { handle -> Data? in
            defer { try? handle.close() }
            return try? handle.read(upToCount: 8)
        } ?? Data()
        let isZip = head.starts(with: [0x50, 0x4B])
        var attempts: [(String, [String])] = []
        if isZip { attempts.append(("/usr/bin/ditto", ["-x", "-k", archive.path, folder.path])) }
        attempts.append(("/usr/bin/tar", ["-xf", archive.path, "-C", folder.path]))
        var lastError = ""
        for (tool, args) in attempts {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: tool)
            process.arguments = args
            let errors = Pipe()
            process.standardError = errors
            process.standardOutput = FileHandle.nullDevice
            try process.run()
            let errorData = errors.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            if process.terminationStatus == 0 {
                // Archives from Windows (7z, rar) often set no permissions – otherwise the files can't be moved
                makeWritable(folder)
                return
            }
            lastError = String(decoding: errorData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        throw SimpleError("Extraction failed: \(lastError.isEmpty ? archive.lastPathComponent : lastError)")
    }

    private nonisolated static let ignoredNames: Set<String> = ["__MACOSX", ".git", ".github", ".idea", ".DS_Store", ".gitignore", ".gitattributes"]

    private nonisolated static func visibleChildren(_ folder: URL) -> [URL] {
        let items = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
        return items.filter { !ignoredNames.contains($0.lastPathComponent) && !$0.lastPathComponent.hasPrefix("._") }
    }

    private nonisolated static func isDirectory(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
    }

    /// Finds the folder in the archive that belongs in the texture folder.
    nonisolated static func contentRoot(in folder: URL, pack: HDTexturePack) throws -> URL {
        // Breadth-first search – the topmost hit wins
        func search(_ matches: (URL) -> URL?) -> URL? {
            var queue = [folder]
            var visited = 0
            while !queue.isEmpty, visited < 20_000 {
                let current = queue.removeFirst()
                visited += 1
                let children = visibleChildren(current)
                for child in children { if let hit = matches(child) { return hit } }
                queue += children.filter(isDirectory)
            }
            return nil
        }
        if let name = pack.contentFolder {
            guard let hit = search({ isDirectory($0) && $0.lastPathComponent.caseInsensitiveCompare(name) == .orderedSame ? $0 : nil }) else {
                throw SimpleError("The archive lacks the folder “\(name)” – the pack has probably changed.")
            }
            return hit
        }
        if let marker = pack.contentMarker {
            guard let hit = search({ !isDirectory($0) && $0.lastPathComponent.caseInsensitiveCompare(marker) == .orderedSame ? $0.deletingLastPathComponent() : nil }) else {
                throw SimpleError("The archive lacks “\(marker)” – the pack has probably changed.")
            }
            return hit
        }
        // Skip wrapper folders (e.g. “pack-main/”)
        var current = folder
        while true {
            let children = visibleChildren(current)
            if children.count == 1, let only = children.first, isDirectory(only) { current = only } else { break }
        }
        guard !visibleChildren(current).isEmpty else { throw SimpleError("The archive is empty.") }
        return current
    }

    /// Moves the content of `source` to `destination` and merges folders (existing files are replaced).
    nonisolated static func merge(_ source: URL, into destination: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)
        for item in visibleChildren(source) {
            let name = item.lastPathComponent
            let lower = name.lowercased()
            // Don't copy the repo's accompanying files
            if lower.hasSuffix(".md") || lower == "license" || lower.hasSuffix(".py") { continue }
            let target = destination.appendingPathComponent(name)
            if isDirectory(item), isDirectory(target) {
                try merge(item, into: target)
            } else {
                if fm.fileExists(atPath: target.path) || (try? fm.destinationOfSymbolicLink(atPath: target.path)) != nil {
                    try fm.removeItem(at: target)
                }
                try fm.moveItem(at: item, to: target)
            }
        }
    }

    // MARK: Own packs from the configuration (free source)

    func download(_ pack: TexturePack) {
        guard !(status[pack.id]?.isBusy ?? false) else { return }
        status[pack.id] = .installing
        Task {
            do {
                guard let url = URL(string: pack.url), ["https", "http"].contains(url.scheme?.lowercased() ?? "") else {
                    throw SimpleError("Invalid URL: \(pack.url)")
                }
                let archive = try await EmulatorInstaller.download(url)
                let target = URL(fileURLWithPath: pack.targetDir.expandingTilde, isDirectory: true)
                let message: String = try await Task.detached {
                    defer { try? FileManager.default.removeItem(at: archive.deletingLastPathComponent()) }
                    try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
                    if pack.unzip {
                        let work = target.appendingPathComponent(".retrolauncher-work-\(UUID().uuidString)", isDirectory: true)
                        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
                        defer { try? FileManager.default.removeItem(at: work) }
                        try Self.extract(archive, to: work)
                        let fake = HDTexturePack(id: pack.id, title: pack.name, system: "", emulator: "", match: [], ids: [:],
                                                 download: pack.url, target: "")
                        try Self.merge(try Self.contentRoot(in: work, pack: fake), into: target)
                        return "Extracted to \(target.path.abbreviatingTilde)"
                    }
                    let destination = target.appendingPathComponent(archive.lastPathComponent)
                    if FileManager.default.fileExists(atPath: destination.path) { try FileManager.default.removeItem(at: destination) }
                    try FileManager.default.moveItem(at: archive, to: destination)
                    return "Saved: \(destination.path.abbreviatingTilde)"
                }.value
                status[pack.id] = .done(message)
            } catch {
                status[pack.id] = .failed(error.localizedDescription)
            }
        }
    }
}
