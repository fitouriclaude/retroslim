import Foundation
import Observation

/// HD-Texturen per Klick: laden (mit Fortschritt), automatisch entpacken (zip, 7z, rar, tar …),
/// den richtigen Inhalt im Archiv finden, in den Texturordner des Emulators legen und das Laden
/// eigener Texturen im Emulator einschalten.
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
    /// Zustand je Paket (Schlüssel: Paket-ID)
    var states: [String: State] = [:]
    /// Zustand der eigenen Pakete aus der Konfiguration
    var status: [String: State] = [:]
    /// Wird bei jeder Installation/Entfernung erhöht, damit Ansichten neu prüfen
    private(set) var revision = 0
    @ObservationIgnored private var tasks: [String: Task<Void, Never>] = [:]

    func reloadCatalog() {
        catalog = TextureCatalog.load()
        revision += 1
    }

    func packs(for game: Game) -> [HDTexturePack] { catalog.packs(for: game) }

    func textureTarget(for pack: HDTexturePack) -> TextureTarget? { catalog.emulators[pack.emulator] }

    /// Ist das Paket (für die ID dieses Spiels) installiert?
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

    /// Installiertes Paket eines Spiels für einen bestimmten Emulator (ohne Beobachtung – für den Spielstart).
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
            resolution = .init(primary: all.first ?? "", alsoLink: Array(all.dropFirst()), how: "für alle Fassungen eingerichtet")
        }
        let root = Self.rootURL(target, config: config)
        states[pack.id] = .downloading(nil, "Verbinde …")
        tasks[pack.id] = Task {
            do {
                guard let page = URL(string: pack.download) else { throw SimpleError("Ungültige Download-Adresse") }
                let url = try await Self.directDownloadURL(for: page)
                let archive = try await EmulatorInstaller.download(url) { written, total in
                    let fraction = total > 0 ? Double(written) / Double(total) : nil
                    let text = total > 0
                        ? "\(Self.megabytes(written)) von \(Self.megabytes(total))"
                        : "\(Self.megabytes(written)) geladen"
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
                var message = "Installiert in \(folder.path.abbreviatingTilde) · \(resolution.how)"
                if !warnings.isEmpty { message += " · " + warnings.joined(separator: " ") }
                if let required = target.core, let game, let system = config.systems.first(where: { $0.id == game.systemId }),
                   system.core != required {
                    message += " · Hinweis: Diese Texturen gelten nur mit dem Core \(required)."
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

    /// Paket wieder entfernen (Ordner des Pakets inkl. Verknüpfungen).
    func remove(_ pack: HDTexturePack, config: AppConfig) {
        guard let target = textureTarget(for: pack) else { return }
        let root = Self.rootURL(target, config: config)
        let fm = FileManager.default
        for (_, id) in pack.orderedIDs {
            let folder = Self.targetFolder(pack, id: id, root: root)
            guard fm.fileExists(atPath: Self.markerURL(pack, in: folder).path) else { continue }
            let top = Self.topFolder(pack, id: id, root: root)
            try? fm.removeItem(at: top)
            // Verknüpfungen anderer Regionen, die hierhin zeigen
            for (_, other) in pack.orderedIDs where other != id {
                let link = Self.topFolder(pack, id: other, root: root)
                if (try? fm.destinationOfSymbolicLink(atPath: link.path)) != nil { try? fm.removeItem(at: link) }
            }
        }
        states[pack.id] = .idle
        revision += 1
    }

    /// Laden eigener Texturen im Emulator einschalten (ohne ein Paket zu installieren).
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

    // MARK: Download-Seiten

    /// Manche Pakete liegen auf Seiten mit Download-Knopf (MediaFire). Die eigentliche Adresse wird beim Laden gelesen.
    nonisolated static func directDownloadURL(for url: URL) async throws -> URL {
        guard let host = url.host?.lowercased(), host.hasSuffix("mediafire.com"), !host.hasPrefix("download") else { return url }
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 14_0) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15",
                         forHTTPHeaderField: "User-Agent")
        let (data, _) = try await URLSession.shared.data(for: request)
        guard let direct = mediafireLink(in: String(decoding: data, as: UTF8.self)), let result = URL(string: direct) else {
            throw SimpleError("Download-Link auf der MediaFire-Seite nicht gefunden – Datei evtl. entfernt.")
        }
        return result
    }

    nonisolated static func mediafireLink(in html: String) -> String? {
        guard let range = html.range(of: "https://download[0-9]*\\.mediafire\\.com/[^\"'\\s<>]+", options: .regularExpression) else { return nil }
        return HTMLText.decodeEntities(String(html[range]))
    }

    // MARK: Pfade

    /// Texturordner des Emulators. {bios} = Systemordner, den RetroArch für dieses System nutzt
    /// (BIOS-Ordner bzw. dessen Unterordner für das System) – genau dort sucht der Core die Texturen.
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

    /// Oberster Ordner, den das Paket anlegt (z. B. textures/SLUS-20462)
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

    // MARK: Entpacken und Ablegen (testbar, ohne Netz)

    /// Entpackt `archive`, sucht den Inhalt und legt ihn im Zielordner ab. Gibt den Zielordner zurück.
    nonisolated static func installArchive(_ archive: URL, pack: HDTexturePack, root: URL,
                                           resolution: GameIdentifier.Resolution) throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        // Reste abgebrochener Installationen entfernen (auch schreibgeschützte)
        for stale in (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        where stale.lastPathComponent.hasPrefix(".retrolauncher-work-") {
            makeWritable(stale)
            try? fm.removeItem(at: stale)
        }
        // Arbeitsordner auf demselben Laufwerk wie das Ziel → Verschieben statt Kopieren
        let work = root.appendingPathComponent(".retrolauncher-work-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        defer { makeWritable(work); try? fm.removeItem(at: work) }

        try extract(archive, to: work)
        let content = try contentRoot(in: work, pack: pack)
        let destination = targetFolder(pack, id: resolution.primary, root: root)
        try merge(content, into: destination)
        try Data("\(pack.id)\n\(Date())\n".utf8).write(to: markerURL(pack, in: destination))

        // Andere Regionen verlinken (nur wenn die Fassung nicht sicher erkannt wurde)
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

    /// Gibt dem Besitzer Schreib- und Leserechte auf alles unterhalb des Ordners.
    nonisolated static func makeWritable(_ folder: URL) {
        let chmod = Process()
        chmod.executableURL = URL(fileURLWithPath: "/bin/chmod")
        chmod.arguments = ["-R", "u+rwX", folder.path]
        chmod.standardError = FileHandle.nullDevice
        try? chmod.run()
        chmod.waitUntilExit()
    }

    /// Entpackt zip mit ditto, alles andere (7z, rar, tar.gz, tar.xz …) mit bsdtar (libarchive).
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
                // Archive aus Windows (7z, rar) setzen oft keine Rechte – sonst lassen sich die Dateien nicht verschieben
                makeWritable(folder)
                return
            }
            lastError = String(decoding: errorData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        throw SimpleError("Entpacken fehlgeschlagen: \(lastError.isEmpty ? archive.lastPathComponent : lastError)")
    }

    private nonisolated static let ignoredNames: Set<String> = ["__MACOSX", ".git", ".github", ".idea", ".DS_Store", ".gitignore", ".gitattributes"]

    private nonisolated static func visibleChildren(_ folder: URL) -> [URL] {
        let items = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
        return items.filter { !ignoredNames.contains($0.lastPathComponent) && !$0.lastPathComponent.hasPrefix("._") }
    }

    private nonisolated static func isDirectory(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
    }

    /// Findet den Ordner im Archiv, der in den Texturordner gehört.
    nonisolated static func contentRoot(in folder: URL, pack: HDTexturePack) throws -> URL {
        // Breitensuche – der oberste Treffer gewinnt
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
                throw SimpleError("Im Archiv fehlt der Ordner „\(name)“ – das Paket hat sich vermutlich geändert.")
            }
            return hit
        }
        if let marker = pack.contentMarker {
            guard let hit = search({ !isDirectory($0) && $0.lastPathComponent.caseInsensitiveCompare(marker) == .orderedSame ? $0.deletingLastPathComponent() : nil }) else {
                throw SimpleError("Im Archiv fehlt „\(marker)“ – das Paket hat sich vermutlich geändert.")
            }
            return hit
        }
        // Hüllordner (z. B. „Paket-main/“) überspringen
        var current = folder
        while true {
            let children = visibleChildren(current)
            if children.count == 1, let only = children.first, isDirectory(only) { current = only } else { break }
        }
        guard !visibleChildren(current).isEmpty else { throw SimpleError("Das Archiv ist leer.") }
        return current
    }

    /// Verschiebt den Inhalt von `source` nach `destination` und führt Ordner zusammen (vorhandene Dateien werden ersetzt).
    nonisolated static func merge(_ source: URL, into destination: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)
        for item in visibleChildren(source) {
            let name = item.lastPathComponent
            let lower = name.lowercased()
            // Begleitdateien des Repos nicht mitkopieren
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

    // MARK: Eigene Pakete aus der Konfiguration (freie Quelle)

    func download(_ pack: TexturePack) {
        guard !(status[pack.id]?.isBusy ?? false) else { return }
        status[pack.id] = .installing
        Task {
            do {
                guard let url = URL(string: pack.url), ["https", "http"].contains(url.scheme?.lowercased() ?? "") else {
                    throw SimpleError("Ungültige URL: \(pack.url)")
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
                        return "Entpackt nach \(target.path.abbreviatingTilde)"
                    }
                    let destination = target.appendingPathComponent(archive.lastPathComponent)
                    if FileManager.default.fileExists(atPath: destination.path) { try FileManager.default.removeItem(at: destination) }
                    try FileManager.default.moveItem(at: archive, to: destination)
                    return "Gespeichert: \(destination.path.abbreviatingTilde)"
                }.value
                status[pack.id] = .done(message)
            } catch {
                status[pack.id] = .failed(error.localizedDescription)
            }
        }
    }
}
