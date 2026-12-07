import Foundation
import Observation

struct GitHubRelease: Decodable {
    let tag_name: String?
    let assets: [Asset]
    struct Asset: Decodable {
        let name: String
        let browser_download_url: String
    }
}

/// Finds installed emulators and installs missing ones with one click (official sources, target: ~/Applications).
@MainActor @Observable
final class EmulatorInstaller {
    enum State: Equatable {
        case idle
        case working(String)
        case done(String)
        case failed(String)
    }

    var states: [String: State] = [:]
    /// 0…1 for the running download, nil = indeterminate.
    var progress: Double?
    var isBusy: Bool { _ = busyToken; return current != nil }

    @ObservationIgnored private var current: Task<Void, Never>? {
        didSet { busyToken += 1 }
    }
    /// Only so SwiftUI notices changes to `current`.
    var busyToken = 0

    func state(_ key: String) -> State { states[key] ?? .idle }

    /// Short text for the current step.
    var statusLine: String {
        _ = busyToken
        for key in states.keys.sorted() { if case .working(let text) = states[key] { return text } }
        return isBusy ? "Preparing …" : ""
    }

    // MARK: Steuerung

    /// Starts the complete setup in the background (emulators, cores, assets).
    func startSetUp(systems: [SystemConfig], store: ConfigStore) {
        perform { await self.setUp(systems: systems, store: store) }
    }

    func startInstall(key: String, store: ConfigStore) {
        perform { await self.install(key: key, store: store) }
    }

    func startCores(_ cores: [String], store: ConfigStore, then: (@MainActor () async -> Void)? = nil) {
        perform {
            await self.installCores(cores, store: store, force: true)
            await then?()
        }
    }

    func startAssets(store: ConfigStore) {
        perform { await self.installAssets(key: "retroarch", store: store, force: true) }
    }

    func cancel() {
        current?.cancel()
        current = nil
        progress = nil
        for (key, state) in states { if case .working = state { states[key] = .failed("Cancelled") } }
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

    /// Searches all emulators and writes found paths into the configuration.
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
                states[key] = .working("Looking for \(emu.name) on this Mac …")
                let path = await Task.detached { LaunchPlanner.locate(emu) }.value
                if let path {
                    store.config.emulators[key]?.path = path
                    states[key] = .done("Found: \(path)")
                } else if emu.install != nil {
                    await install(key: key, store: store)
                } else {
                    states[key] = .failed("No download source")
                }
            }
        }
        if Task.isCancelled { return }
        if let ra = store.config.emulators["retroarch"], LaunchPlanner.executable(inApp: ra.path) != nil,
           systems.contains(where: { $0.emulator == "retroarch" }) {
            let cores = systems.filter { $0.emulator == "retroarch" }.compactMap(\.core) + BiosFallback.extraCores(for: systems)
            await installCores(Array(Set(cores)).sorted(), store: store)
            if Task.isCancelled { return }
            await installAssets(key: "retroarch", store: store, force: false)
        }
        store.save()
    }

    /// How an install treats the app that is there: a fresh install replaces it, an update keeps it for
    /// “Previous version”, a repair puts a clean copy of the same version in its place.
    enum InstallMode { case fresh, update, repair }

    private func install(key: String, store: ConfigStore, mode: InstallMode = .fresh, from fixed: URL? = nil) async {
        guard let emu = store.config.emulators[key], let spec = emu.install else {
            states[key] = .failed("No download source configured.")
            return
        }
        if let busy = EmulatorUpdates.blocker(for: key, path: emu.path) {
            states[key] = .failed(busy)
            return
        }
        states[key] = .working(mode == .repair ? "\(emu.name): fetching a clean copy …" : "\(emu.name): looking for the latest version …")
        do {
            let url: URL
            if let fixed { url = fixed } else { url = try await Self.resolveRelease(spec).url }
            let file = try await download(url, label: emu.name, key: key)
            states[key] = .working("\(emu.name): installing …")
            progress = nil
            let current = emu.path
            let keep = mode == .update && LaunchPlanner.executable(inApp: current) != nil
            let appPath = try await Task.detached { () throws -> String in
                if keep { try EmulatorRollback.keep(key, currentApp: current) }
                return try Self.installApp(from: file)
            }.value
            store.config.emulators[key]?.path = appPath.abbreviatingTilde
            store.save()
            EmulatorHistory.record(emulator: key, appPath: appPath, source: url)
            let version = EmulatorHistory.version(ofApp: appPath).map(EmulatorVersion.display)
            switch mode {
            case .fresh: states[key] = .done("Installed")
            case .update: states[key] = .done(version.map { "Updated to \($0)" } ?? "Updated")
            case .repair: states[key] = .done("Repaired – a fresh copy is in place")
            }
        } catch is CancellationError {
            states[key] = .failed("Cancelled")
        } catch {
            states[key] = .failed(Self.describe(error))
        }
    }

    func startUpdate(keys: [String], store: ConfigStore, then: (@MainActor () async -> Void)? = nil) {
        perform {
            for key in keys {
                if Task.isCancelled { return }
                await self.install(key: key, store: store, mode: .update)
            }
            await then?()
        }
    }

    /// Fresh copy of the installed version (same download address as back then), else of the newest.
    func startRepair(key: String, store: ConfigStore) {
        guard let emu = store.config.emulators[key] else { return }
        let installed = EmulatorHistory.version(ofApp: emu.path)
        let same = EmulatorHistory.records(for: key).first { $0.version != nil && $0.version == installed }
        perform {
            await self.install(key: key, store: store, mode: .repair, from: same.flatMap { URL(string: $0.source) })
            if let path = store.config.emulators[key]?.path { UpdateCenter.shared.noteInstalled(key, path: path) }
        }
    }

    /// “Previous version”: swaps the app with the kept one (a second time goes forward again).
    func startRollback(key: String, store: ConfigStore) {
        guard let emu = store.config.emulators[key] else { return }
        if let busy = EmulatorUpdates.blocker(for: key, path: emu.path) {
            states[key] = .failed(busy)
            return
        }
        perform {
            self.states[key] = .working("\(emu.name): switching versions …")
            let current = emu.path
            do {
                let restored = try await Task.detached { try EmulatorRollback.swap(key, currentApp: current) }.value
                store.config.emulators[key]?.path = restored.abbreviatingTilde
                store.save()
                let version = EmulatorHistory.version(ofApp: restored).map(EmulatorVersion.display)
                self.states[key] = .done(version.map { "Back on \($0)" } ?? "Switched")
                UpdateCenter.shared.noteInstalled(key, path: restored)
            } catch {
                self.states[key] = .failed(Self.describe(error))
            }
        }
    }

    /// Is the RetroArch core present?
    nonisolated static func coreInstalled(_ core: String, config: AppConfig) -> Bool {
        let dir = (config.emulators["retroarch"]?.coresDir ?? "~/Library/Application Support/RetroArch/cores").expandingTilde
        return FileManager.default.fileExists(atPath: (dir as NSString).appendingPathComponent("\(core)_libretro.dylib"))
    }

    /// Download a missing core automatically at game launch.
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
        // Which build each core is (buildbot index) – Settings → Updates compares it later
        let builds = try? await CoreUpdates.fetchIndex(template: template)
        for (index, core) in missing.enumerated() {
            if Task.isCancelled { states["cores"] = .failed("Cancelled"); return }
            do {
                guard let url = URL(string: template.replacingOccurrences(of: "{core}", with: core)) else { continue }
                let file = try await download(url, label: "Core \(index + 1)/\(missing.count) \(core)", key: "cores")
                try await Task.detached { try Self.unzip(file, into: coresDir, flattenSingleFolder: false) }.value
                CoreUpdates.installed(core, build: builds?[core])
            } catch {
                failed.append(core)
            }
        }
        progress = nil
        states["cores"] = failed.isEmpty ? .done(missing.count == 1 ? "1 core installed" : "\(missing.count) cores installed")
            : .failed("Not loaded: \(failed.joined(separator: ", "))")
    }

    private func installAssets(key: String, store: ConfigStore, force: Bool) async {
        guard let assets = store.config.emulators[key]?.assets, !assets.isEmpty else { return }
        var failed: [String] = []
        for asset in assets {
            if Task.isCancelled { states["assets"] = .failed("Cancelled"); return }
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
        states["assets"] = failed.isEmpty ? .done("Assets up to date") : .failed("Not loaded: \(failed.joined(separator: ", "))")
    }

    // MARK: Sizes before downloading

    /// Size of the emulator's current release (looked up once, then remembered).
    func size(emulator key: String, store: ConfigStore) -> Int64? {
        let meterKey = "emulator:" + key
        if let known = DownloadMeter.shared.size(forKey: meterKey) { return known }
        guard let spec = store.config.emulators[key]?.install else { return nil }
        DownloadMeter.shared.estimate(meterKey) {
            guard let url = try? await Self.resolveDownloadURL(spec) else { return nil }
            return await DownloadMeter.head(url)
        }
        return nil
    }

    /// Size of all given RetroArch cores together.
    func size(cores: [String], store: ConfigStore) -> Int64? {
        guard let template = store.config.emulators["retroarch"]?.coreUrlTemplate, !cores.isEmpty else { return nil }
        let urls: [URL] = cores.compactMap { URL(string: template.replacingOccurrences(of: "{core}", with: $0)) }
        return total("cores:" + cores.joined(separator: ","), urls)
    }

    /// Size of RetroArch's assets (menu fonts, icons …).
    func sizeOfAssets(store: ConfigStore) -> Int64? {
        let urls: [URL] = (store.config.emulators["retroarch"]?.assets ?? []).compactMap { URL(string: $0.url) }
        return total("assets:retroarch", urls)
    }

    private func total(_ key: String, _ urls: [URL]) -> Int64? {
        guard !urls.isEmpty else { return nil }
        if let known = DownloadMeter.shared.size(forKey: key) { return known }
        DownloadMeter.shared.estimate(key) {
            var sum: Int64 = 0
            for url in urls {
                guard let bytes = await DownloadMeter.head(url) else { return nil }
                sum += bytes
            }
            return sum
        }
        return nil
    }

    /// Downloads with progress display (“Loading RetroArch · 120 MB / 480 MB”).
    private func download(_ url: URL, label: String, key: String) async throws -> URL {
        states[key] = .working("Loading \(label) …")
        progress = 0
        let last = LastValue()
        return try await Self.download(url, meterKey: "installer:" + key) { [weak self] done, total in
            let mb = Int(done / 1_000_000)
            guard last.swap(mb) != mb else { return }
            Task { @MainActor in
                guard let self else { return }
                self.progress = total > 0 ? Double(done) / Double(total) : nil
                self.states[key] = .working("Loading \(label) · \(Bytes.progress(done, total))")
            }
        }
    }

    nonisolated static func describe(_ error: Error) -> String {
        if let urlError = error as? URLError {
            switch urlError.code {
            case .notConnectedToInternet: return "No internet connection"
            case .timedOut: return "Timeout – server not responding"
            case .cannotFindHost, .cannotConnectToHost: return "Server unreachable"
            default: return "Network error (\(urlError.code.rawValue))"
            }
        }
        return error.localizedDescription
    }

    // MARK: Download logic (without UI state)

    nonisolated static func fetchText(_ url: URL) async throws -> String {
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.setValue("RetroSlim/2.0 (macOS)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw SimpleError("\(url.host ?? "Server") responded with HTTP \(http.statusCode)")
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
        try await resolveRelease(spec).url
    }

    /// Newest release: download address and version (Settings → Updates compares it with the installed app).
    nonisolated static func resolveRelease(_ spec: InstallSpec) async throws -> EmulatorRelease {
        switch spec.type {
        case "github":
            guard let repo = spec.repo, let api = URL(string: "https://api.github.com/repos/\(repo)/releases/latest") else { break }
            let json = try await fetchText(api)
            let release = try JSONDecoder().decode(GitHubRelease.self, from: Data(json.utf8))
            let pattern = spec.assetPattern ?? "mac"
            if let asset = release.assets.first(where: { !matches(pattern, in: $0.name).isEmpty }),
               let url = URL(string: asset.browser_download_url) {
                return EmulatorRelease(url: url, version: release.tag_name.map(EmulatorVersion.display))
            }
            throw SimpleError("No macOS file found in the latest release of \(repo).")
        case "page":
            guard let page = spec.url.flatMap({ URL(string: $0) }), let pattern = spec.linkPattern else { break }
            let html = try await fetchText(page)
            if let link = matches(pattern, in: html).first, let url = URL(string: link, relativeTo: page)?.absoluteURL {
                return EmulatorRelease(url: url, version: EmulatorVersion.fromLink(url, pattern: spec.versionPattern))
            }
            if let fallback = spec.fallbackUrl.flatMap({ URL(string: $0) }) {
                return EmulatorRelease(url: fallback, version: EmulatorVersion.fromLink(fallback, pattern: spec.versionPattern))
            }
            throw SimpleError("Download link not found on \(page.host ?? "the page").")
        case "versioned":
            if let listURL = spec.versionsUrl.flatMap({ URL(string: $0) }), let pattern = spec.versionPattern, let template = spec.urlTemplate {
                let html = (try? await fetchText(listURL)) ?? ""
                let versions = Set(matches(pattern, in: html, group: 1)).sorted { $0.compare($1, options: .numeric) == .orderedDescending }
                if let newest = versions.first, let url = URL(string: template.replacingOccurrences(of: "{version}", with: newest)) {
                    return EmulatorRelease(url: url, version: newest)
                }
            }
            if let fallback = spec.fallbackUrl.flatMap({ URL(string: $0) }) { return EmulatorRelease(url: fallback, version: nil) }
        case "url":
            if let url = spec.url.flatMap({ URL(string: $0) }) { return EmulatorRelease(url: url, version: nil) }
        default:
            break
        }
        throw SimpleError("Download source is incompletely configured.")
    }

    /// Download with progress; cancellable; the file keeps its extension.
    /// `meterKey`: the download shows up in `DownloadMeter` under that key (“203 MB / 1.6 GB”).
    nonisolated static func download(_ url: URL, meterKey: String? = nil,
                                     progress: @escaping @Sendable (Int64, Int64) -> Void = { _, _ in }) async throws -> URL {
        guard let meterKey else { return try await plainDownload(url, progress: progress) }
        await MainActor.run { DownloadMeter.shared.begin(meterKey) }
        do {
            let file = try await plainDownload(url, progress: DownloadMeter.reporter(meterKey, url: url, also: progress))
            await MainActor.run { DownloadMeter.shared.finish(meterKey) }
            return file
        } catch {
            await MainActor.run { DownloadMeter.shared.finish(meterKey) }
            throw error
        }
    }

    private nonisolated static func plainDownload(_ url: URL, progress: @escaping @Sendable (Int64, Int64) -> Void) async throws -> URL {
        var request = URLRequest(url: url, timeoutInterval: 60)
        request.setValue("RetroSlim/2.0 (macOS)", forHTTPHeaderField: "User-Agent")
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

    /// Runs a helper program; aborts after `timeout` seconds.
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
                throw SimpleError("\((tool as NSString).lastPathComponent) is not responding (timeout).")
            }
            Thread.sleep(forTimeInterval: 0.2)
        }
        try? handle.close()
        let text = (try? String(contentsOf: outFile, encoding: .utf8)) ?? ""
        guard p.terminationStatus == 0 else {
            throw SimpleError("\((tool as NSString).lastPathComponent) failed: \(text.suffix(300))")
        }
        return text
    }

    /// Finds the .app in a .dmg/.zip/.tar.*/.7z and copies it to ~/Applications.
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
            // tar.xz, tar.gz, 7z – macOS tar (libarchive) handles them all
            try run("/usr/bin/tar", ["-xf", file.path, "-C", extractDir.path])
            searchRoot = extractDir
        }

        guard let app = findApp(in: searchRoot, depth: 4) else {
            throw SimpleError("No app found in the download.")
        }
        let destDir = AppPaths.userApplications
        try FileManager.default.createDirectory(at: destDir, withIntermediateDirectories: true)
        var name = app.lastPathComponent
        // “PCSX2-v2.8.2.app” → “PCSX2.app” for stable paths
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

    /// Extracts a zip into a folder. If it contains only one folder of the same name, its content is taken.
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

/// Remembers the last value (thread-safe) to throttle progress updates.
final class LastValue: @unchecked Sendable {
    private var value = -1
    private let lock = NSLock()
    /// Sets the new value and returns the old one.
    func swap(_ new: Int) -> Int {
        lock.lock(); defer { lock.unlock() }
        let old = value
        value = new
        return old
    }
}

/// Receives download progress and moves the finished file into its own working folder.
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
            finish(.failure(SimpleError("Download failed (HTTP \(http.statusCode))")))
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
