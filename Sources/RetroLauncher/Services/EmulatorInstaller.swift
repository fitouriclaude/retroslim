import Foundation
import Observation

struct GitHubRelease: Decodable {
    let assets: [Asset]
    struct Asset: Decodable {
        let name: String
        let browser_download_url: String
    }
}

/// Findet installierte Emulatoren und installiert fehlende mit einem Klick (offizielle Quellen, Ziel: ~/Applications).
@MainActor @Observable
final class EmulatorInstaller {
    enum State: Equatable {
        case idle
        case working(String)
        case done(String)
        case failed(String)
    }

    var states: [String: State] = [:]
    /// 0…1 für den laufenden Download, nil = unbestimmt.
    var progress: Double?
    var isBusy: Bool { _ = busyToken; return current != nil }

    @ObservationIgnored private var current: Task<Void, Never>? {
        didSet { busyToken += 1 }
    }
    /// Nur damit SwiftUI Änderungen an `current` bemerkt.
    var busyToken = 0

    func state(_ key: String) -> State { states[key] ?? .idle }

    /// Kurzer Text zum aktuellen Arbeitsschritt.
    var statusLine: String {
        _ = busyToken
        for key in states.keys.sorted() { if case .working(let text) = states[key] { return text } }
        return isBusy ? "Wird vorbereitet …" : ""
    }

    // MARK: Steuerung

    /// Startet die komplette Einrichtung im Hintergrund (Emulatoren, Cores, Zusatzdateien).
    func startSetUp(systems: [SystemConfig], store: ConfigStore) {
        perform { await self.setUp(systems: systems, store: store) }
    }

    func startInstall(key: String, store: ConfigStore) {
        perform { await self.install(key: key, store: store) }
    }

    func startCores(_ cores: [String], store: ConfigStore) {
        perform { await self.installCores(cores, store: store, force: true) }
    }

    func startAssets(store: ConfigStore) {
        perform { await self.installAssets(key: "retroarch", store: store, force: true) }
    }

    func cancel() {
        current?.cancel()
        current = nil
        progress = nil
        for (key, state) in states { if case .working = state { states[key] = .failed("Abgebrochen") } }
    }

    private func perform(_ work: @escaping @Sendable @MainActor () async -> Void) {
        guard current == nil else { return }
        current = Task { @MainActor in
            await work()
            self.current = nil
            self.progress = nil
        }
    }

    // MARK: Suche

    /// Sucht alle Emulatoren und trägt gefundene Pfade in die Konfiguration ein.
    func detectAll(store: ConfigStore) {
        let emulators = store.config.emulators
        Task {
            let found = await Task.detached(priority: .utility) { () -> [String: String] in
                var result: [String: String] = [:]
                for (key, emu) in emulators {
                    if let path = LaunchPlanner.locate(emu), path != emu.path { result[key] = path }
                }
                return result
            }.value
            guard !found.isEmpty else { return }
            for (key, path) in found { store.config.emulators[key]?.path = path }
            store.save()
        }
    }

    // MARK: Installation

    private func setUp(systems: [SystemConfig], store: ConfigStore) async {
        let emulatorKeys = Array(Set(systems.map(\.emulator))).sorted()
        for key in emulatorKeys {
            if Task.isCancelled { return }
            guard let emu = store.config.emulators[key] else { continue }
            if LaunchPlanner.executable(inApp: emu.path) == nil {
                states[key] = .working("Suche \(emu.name) auf diesem Mac …")
                let path = await Task.detached { LaunchPlanner.locate(emu) }.value
                if let path {
                    store.config.emulators[key]?.path = path
                    states[key] = .done("Gefunden: \(path)")
                } else if emu.install != nil {
                    await install(key: key, store: store)
                } else {
                    states[key] = .failed("Keine Download-Quelle")
                }
            }
        }
        if Task.isCancelled { return }
        if let ra = store.config.emulators["retroarch"], LaunchPlanner.executable(inApp: ra.path) != nil,
           systems.contains(where: { $0.emulator == "retroarch" }) {
            let cores = systems.filter { $0.emulator == "retroarch" }.compactMap(\.core)
            await installCores(Array(Set(cores)).sorted(), store: store)
            if Task.isCancelled { return }
            await installAssets(key: "retroarch", store: store, force: false)
        }
        store.save()
    }

    private func install(key: String, store: ConfigStore) async {
        guard let emu = store.config.emulators[key], let spec = emu.install else {
            states[key] = .failed("Keine Download-Quelle konfiguriert.")
            return
        }
        states[key] = .working("\(emu.name): suche aktuelle Version …")
        do {
            let url = try await Self.resolveDownloadURL(spec)
            let file = try await download(url, label: emu.name, key: key)
            states[key] = .working("\(emu.name): wird installiert …")
            progress = nil
            let appPath = try await Task.detached { try Self.installApp(from: file) }.value
            store.config.emulators[key]?.path = appPath.abbreviatingTilde
            store.save()
            states[key] = .done("Installiert")
        } catch is CancellationError {
            states[key] = .failed("Abgebrochen")
        } catch {
            states[key] = .failed(Self.describe(error))
        }
    }

    /// Ist der RetroArch-Core vorhanden?
    nonisolated static func coreInstalled(_ core: String, config: AppConfig) -> Bool {
        let dir = (config.emulators["retroarch"]?.coresDir ?? "~/Library/Application Support/RetroArch/cores").expandingTilde
        return FileManager.default.fileExists(atPath: (dir as NSString).appendingPathComponent("\(core)_libretro.dylib"))
    }

    /// Fehlenden Core beim Spielstart automatisch laden.
    func ensureCore(_ core: String, store: ConfigStore) async -> Bool {
        if Self.coreInstalled(core, config: store.config) { return true }
        await installCores([core], store: store)
        return Self.coreInstalled(core, config: store.config)
    }

    private func installCores(_ cores: [String], store: ConfigStore, force: Bool = false) async {
        guard let ra = store.config.emulators["retroarch"], let template = ra.coreUrlTemplate else { return }
        let coresDir = URL(fileURLWithPath: (ra.coresDir ?? "~/Library/Application Support/RetroArch/cores").expandingTilde, isDirectory: true)
        let missing = cores.filter { force || !FileManager.default.fileExists(atPath: coresDir.appendingPathComponent("\($0)_libretro.dylib").path) }
        guard !missing.isEmpty else { return }
        var failed: [String] = []
        for (index, core) in missing.enumerated() {
            if Task.isCancelled { states["cores"] = .failed("Abgebrochen"); return }
            do {
                guard let url = URL(string: template.replacingOccurrences(of: "{core}", with: core)) else { continue }
                let file = try await download(url, label: "Core \(index + 1)/\(missing.count) \(core)", key: "cores")
                try await Task.detached { try Self.unzip(file, into: coresDir, flattenSingleFolder: false) }.value
            } catch {
                failed.append(core)
            }
        }
        progress = nil
        states["cores"] = failed.isEmpty ? .done("\(missing.count) Cores installiert") : .failed("Nicht geladen: \(failed.joined(separator: ", "))")
    }

    private func installAssets(key: String, store: ConfigStore, force: Bool) async {
        guard let assets = store.config.emulators[key]?.assets, !assets.isEmpty else { return }
        var failed: [String] = []
        for asset in assets {
            if Task.isCancelled { states["assets"] = .failed("Abgebrochen"); return }
            let target = URL(fileURLWithPath: asset.targetDir.expandingTilde, isDirectory: true)
            let contents = (try? FileManager.default.contentsOfDirectory(atPath: target.path))?.filter { !$0.hasPrefix(".") } ?? []
            if !force && !contents.isEmpty { continue }
            do {
                guard let url = URL(string: asset.url) else { continue }
                let file = try await download(url, label: asset.name, key: "assets")
                try await Task.detached { try Self.unzip(file, into: target, flattenSingleFolder: true) }.value
            } catch {
                failed.append(asset.name)
            }
        }
        progress = nil
        states["assets"] = failed.isEmpty ? .done("Zusatzdateien aktuell") : .failed("Nicht geladen: \(failed.joined(separator: ", "))")
    }

    /// Lädt mit Fortschrittsanzeige („Lade RetroArch … 120 / 480 MB“).
    private func download(_ url: URL, label: String, key: String) async throws -> URL {
        states[key] = .working("Lade \(label) …")
        progress = 0
        let last = LastValue()
        return try await Self.download(url) { [weak self] done, total in
            let mb = Int(done / 1_000_000)
            guard last.swap(mb) != mb else { return }
            Task { @MainActor in
                guard let self else { return }
                if total > 0 {
                    self.progress = Double(done) / Double(total)
                    self.states[key] = .working("Lade \(label) … \(mb) / \(Int(total / 1_000_000)) MB")
                } else {
                    self.progress = nil
                    self.states[key] = .working("Lade \(label) … \(mb) MB")
                }
            }
        }
    }

    static func describe(_ error: Error) -> String {
        if let urlError = error as? URLError {
            switch urlError.code {
            case .notConnectedToInternet: return "Keine Internetverbindung"
            case .timedOut: return "Zeitüberschreitung – Server antwortet nicht"
            case .cannotFindHost, .cannotConnectToHost: return "Server nicht erreichbar"
            default: return "Netzwerkfehler (\(urlError.code.rawValue))"
            }
        }
        return error.localizedDescription
    }

    // MARK: Download-Logik (ohne UI-Zustand)

    nonisolated static func fetchText(_ url: URL) async throws -> String {
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.setValue("RetroLauncher/2.0 (macOS)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw SimpleError("\(url.host ?? "Server") antwortete mit HTTP \(http.statusCode)")
        }
        return String(decoding: data, as: UTF8.self)
    }

    nonisolated static func matches(_ pattern: String, in text: String, group: Int = 0) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, range: range).compactMap { match in
            guard group < match.numberOfRanges, let r = Range(match.range(at: group), in: text) else { return nil }
            return String(text[r])
        }
    }

    nonisolated static func resolveDownloadURL(_ spec: InstallSpec) async throws -> URL {
        switch spec.type {
        case "github":
            guard let repo = spec.repo, let api = URL(string: "https://api.github.com/repos/\(repo)/releases/latest") else { break }
            let json = try await fetchText(api)
            let release = try JSONDecoder().decode(GitHubRelease.self, from: Data(json.utf8))
            let pattern = spec.assetPattern ?? "mac"
            if let asset = release.assets.first(where: { !matches(pattern, in: $0.name).isEmpty }),
               let url = URL(string: asset.browser_download_url) {
                return url
            }
            throw SimpleError("Keine macOS-Datei im aktuellen Release von \(repo) gefunden.")
        case "page":
            guard let page = spec.url.flatMap({ URL(string: $0) }), let pattern = spec.linkPattern else { break }
            let html = try await fetchText(page)
            if let link = matches(pattern, in: html).first, let url = URL(string: link, relativeTo: page)?.absoluteURL {
                return url
            }
            throw SimpleError("Download-Link auf \(page.host ?? "der Seite") nicht gefunden.")
        case "versioned":
            if let listURL = spec.versionsUrl.flatMap({ URL(string: $0) }), let pattern = spec.versionPattern, let template = spec.urlTemplate {
                let html = (try? await fetchText(listURL)) ?? ""
                let versions = Set(matches(pattern, in: html, group: 1)).sorted { $0.compare($1, options: .numeric) == .orderedDescending }
                if let newest = versions.first, let url = URL(string: template.replacingOccurrences(of: "{version}", with: newest)) {
                    return url
                }
            }
            if let fallback = spec.fallbackUrl.flatMap({ URL(string: $0) }) { return fallback }
        case "url":
            if let url = spec.url.flatMap({ URL(string: $0) }) { return url }
        default:
            break
        }
        throw SimpleError("Download-Quelle unvollständig konfiguriert.")
    }

    /// Download mit Fortschritt; abbrechbar; Datei behält ihre Endung.
    nonisolated static func download(_ url: URL, progress: @escaping @Sendable (Int64, Int64) -> Void = { _, _ in }) async throws -> URL {
        var request = URLRequest(url: url, timeoutInterval: 60)
        request.setValue("RetroLauncher/2.0 (macOS)", forHTTPHeaderField: "User-Agent")
        let delegate = DownloadDelegate(progress: progress)
        let session = URLSession(configuration: .default, delegate: delegate, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<URL, Error>) in
                delegate.continuation = continuation
                session.downloadTask(with: request).resume()
            }
        } onCancel: {
            session.invalidateAndCancel()
        }
    }

    /// Führt ein Hilfsprogramm aus; bricht nach `timeout` Sekunden ab.
    @discardableResult
    nonisolated static func run(_ tool: String, _ args: [String], input: String? = nil, timeout: TimeInterval = 300) throws -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        var env = ProcessInfo.processInfo.environment
        env["PAGER"] = "cat"
        p.environment = env
        let outFile = FileManager.default.temporaryDirectory.appendingPathComponent("rl-\(UUID().uuidString).log")
        FileManager.default.createFile(atPath: outFile.path, contents: nil)
        defer { try? FileManager.default.removeItem(at: outFile) }
        let handle = try FileHandle(forWritingTo: outFile)
        p.standardOutput = handle
        p.standardError = handle
        let inPipe = Pipe()
        p.standardInput = inPipe
        try p.run()
        if let input { inPipe.fileHandleForWriting.write(Data(input.utf8)) }
        try? inPipe.fileHandleForWriting.close()
        let deadline = Date().addingTimeInterval(timeout)
        while p.isRunning {
            if Date() > deadline {
                p.terminate()
                throw SimpleError("\((tool as NSString).lastPathComponent) reagiert nicht (Zeitüberschreitung).")
            }
            Thread.sleep(forTimeInterval: 0.2)
        }
        try? handle.close()
        let text = (try? String(contentsOf: outFile, encoding: .utf8)) ?? ""
        guard p.terminationStatus == 0 else {
            throw SimpleError("\((tool as NSString).lastPathComponent) fehlgeschlagen: \(text.suffix(300))")
        }
        return text
    }

    /// Sucht die .app in einer .dmg/.zip/.tar.*/.7z und kopiert sie nach ~/Applications.
    nonisolated static func installApp(from file: URL) throws -> String {
        let work = file.deletingLastPathComponent()
        defer { try? FileManager.default.removeItem(at: work) }
        let lower = file.lastPathComponent.lowercased()
        let extractDir = work.appendingPathComponent("x", isDirectory: true)
        try FileManager.default.createDirectory(at: extractDir, withIntermediateDirectories: true)

        var mountPoint: URL?
        defer { if let mountPoint { _ = try? run("/usr/bin/hdiutil", ["detach", mountPoint.path, "-force"], timeout: 60) } }

        let searchRoot: URL
        if lower.hasSuffix(".dmg") {
            let mount = work.appendingPathComponent("mnt", isDirectory: true)
            try FileManager.default.createDirectory(at: mount, withIntermediateDirectories: true)
            try run("/usr/bin/hdiutil", ["attach", file.path, "-nobrowse", "-readonly", "-noautoopen", "-noverify", "-mountpoint", mount.path],
                    input: "Y\n", timeout: 180)
            mountPoint = mount
            searchRoot = mount
        } else if lower.hasSuffix(".zip") {
            try run("/usr/bin/ditto", ["-x", "-k", file.path, extractDir.path])
            searchRoot = extractDir
        } else {
            // tar.xz, tar.gz, 7z – das macOS-tar (libarchive) kann alle
            try run("/usr/bin/tar", ["-xf", file.path, "-C", extractDir.path])
            searchRoot = extractDir
        }

        guard let app = findApp(in: searchRoot, depth: 4) else {
            throw SimpleError("Im Download wurde keine App gefunden.")
        }
        let destDir = AppPaths.userApplications
        try FileManager.default.createDirectory(at: destDir, withIntermediateDirectories: true)
        var name = app.lastPathComponent
        // „PCSX2-v2.8.2.app“ → „PCSX2.app“ für stabile Pfade
        if let dash = name.range(of: "-v"), name.hasSuffix(".app") { name = String(name[..<dash.lowerBound]) + ".app" }
        let dest = destDir.appendingPathComponent(name)
        if FileManager.default.fileExists(atPath: dest.path) { try FileManager.default.removeItem(at: dest) }
        try run("/usr/bin/ditto", [app.path, dest.path])
        _ = try? run("/usr/bin/xattr", ["-dr", "com.apple.quarantine", dest.path], timeout: 60)
        return dest.path
    }

    nonisolated static func findApp(in dir: URL, depth: Int) -> URL? {
        guard depth > 0, let items = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey]) else { return nil }
        if let app = items.first(where: { $0.pathExtension == "app" && !$0.lastPathComponent.hasPrefix(".") }) { return app }
        for item in items where (try? item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true && !item.lastPathComponent.hasPrefix(".") {
            if let found = findApp(in: item, depth: depth - 1) { return found }
        }
        return nil
    }

    /// Entpackt eine Zip in einen Ordner. Enthält sie nur einen gleichnamigen Ordner, wird dessen Inhalt übernommen.
    nonisolated static func unzip(_ file: URL, into target: URL, flattenSingleFolder: Bool) throws {
        let work = file.deletingLastPathComponent()
        defer { try? FileManager.default.removeItem(at: work) }
        let extractDir = work.appendingPathComponent("x", isDirectory: true)
        try FileManager.default.createDirectory(at: extractDir, withIntermediateDirectories: true)
        try run("/usr/bin/ditto", ["-x", "-k", file.path, extractDir.path])

        var source = extractDir
        if flattenSingleFolder {
            let items = (try? FileManager.default.contentsOfDirectory(at: extractDir, includingPropertiesForKeys: nil))?
                .filter { !$0.lastPathComponent.hasPrefix(".") && $0.lastPathComponent != "__MACOSX" } ?? []
            if items.count == 1, (try? items[0].resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true,
               items[0].lastPathComponent == target.lastPathComponent {
                source = items[0]
            }
        }
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        try run("/usr/bin/ditto", [source.path, target.path])
    }
}

/// Merkt sich den letzten Wert (thread-sicher), um Fortschritts-Updates zu drosseln.
final class LastValue: @unchecked Sendable {
    private var value = -1
    private let lock = NSLock()
    /// Setzt den neuen Wert und gibt den alten zurück.
    func swap(_ new: Int) -> Int {
        lock.lock(); defer { lock.unlock() }
        let old = value
        value = new
        return old
    }
}

/// Empfängt Download-Fortschritt und verschiebt die fertige Datei in einen eigenen Arbeitsordner.
final class DownloadDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    let progress: @Sendable (Int64, Int64) -> Void
    var continuation: CheckedContinuation<URL, Error>?
    private let lock = NSLock()

    init(progress: @escaping @Sendable (Int64, Int64) -> Void) {
        self.progress = progress
    }

    private func finish(_ result: Result<URL, Error>) {
        lock.lock()
        let c = continuation
        continuation = nil
        lock.unlock()
        c?.resume(with: result)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        progress(totalBytesWritten, totalBytesExpectedToWrite)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        if let http = downloadTask.response as? HTTPURLResponse, http.statusCode != 200 {
            finish(.failure(SimpleError("Download fehlgeschlagen (HTTP \(http.statusCode))")))
            return
        }
        do {
            let name = downloadTask.response?.suggestedFilename ?? downloadTask.originalRequest?.url?.lastPathComponent ?? "download"
            let work = FileManager.default.temporaryDirectory.appendingPathComponent("retrolauncher-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
            let target = work.appendingPathComponent(name)
            try FileManager.default.moveItem(at: location, to: target)
            finish(.success(target))
        } catch {
            finish(.failure(error))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error { finish(.failure(error)) }
    }
}
