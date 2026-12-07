import Foundation
import Observation

/// Settings → Updates: what is installed, what is newer, and the one-click ways to get there – for emulators,
/// RetroArch cores and the app's own lists. The app itself is `AppUpdater` (Sparkle).
///
/// Rules: nothing is replaced while a game runs (“Never update while a game is running”); an emulator update keeps
/// the old app for “Previous version”; lists update without a new app build (`CatalogStore`).
@MainActor @Observable
final class UpdateCenter {
    static let shared = UpdateCenter()

    struct EmulatorStatus: Equatable {
        var installed: String?
        var latest: EmulatorRelease?
        var error: String?
        /// true newer · false current · nil can't tell (rolling build, different numbering)
        var newer: Bool? {
            guard let latest = latest?.version, let installed else { return nil }
            return EmulatorVersion.isNewer(latest, than: installed)
        }
    }

    private(set) var emulators: [String: EmulatorStatus] = [:]
    private(set) var outdatedCores: [String] = []
    private(set) var coreCount = 0
    private(set) var coreError: String?
    /// Newer list versions waiting online (name → version)
    private(set) var newerCatalogs: [String: Int] = [:]
    /// Lists installed in this session – they take over at the next start
    private(set) var catalogsWaiting: Set<String> = []
    private(set) var catalogError: String?
    private(set) var checking = false
    private(set) var refreshingData = false

    static let autoKey = "updates.auto"
    static let notWhilePlayingKey = "updates.notWhilePlaying"
    static let lastCheckKey = "updates.lastCheck"

    var lastCheck: Date? {
        get { access(keyPath: \.lastCheck); return UserDefaults.standard.object(forKey: Self.lastCheckKey) as? Date }
        set { withMutation(keyPath: \.lastCheck) { UserDefaults.standard.set(newValue, forKey: Self.lastCheckKey) } }
    }

    init() {
        UserDefaults.standard.register(defaults: [Self.autoKey: true, Self.notWhilePlayingKey: true])
    }

    // MARK: Looking

    /// Emulators RetroSlim can update: installed and with a download source.
    func updatableEmulators(_ config: AppConfig) -> [String] {
        config.emulators.keys.sorted().filter { key in
            guard let emu = config.emulators[key] else { return false }
            return emu.install != nil && LaunchPlanner.executable(inApp: emu.path) != nil
        }
    }

    var emulatorsWithUpdates: [String] { emulators.keys.sorted().filter { emulators[$0]?.newer == true } }

    var updateCount: Int { emulatorsWithUpdates.count + outdatedCores.count + newerCatalogs.count }

    /// Looks everything up (emulators in parallel, the core index, the online lists). Changes nothing.
    func check(config: AppConfig) async {
        guard !checking else { return }
        checking = true
        defer { checking = false }

        let keys = updatableEmulators(config)
        var found: [String: EmulatorStatus] = [:]
        await withTaskGroup(of: (String, EmulatorStatus).self) { group in
            for key in keys {
                guard let emu = config.emulators[key], let spec = emu.install else { continue }
                let path = emu.path
                group.addTask {
                    var status = EmulatorStatus(installed: EmulatorHistory.version(ofApp: path))
                    do { status.latest = try await EmulatorInstaller.resolveRelease(spec) } catch {
                        status.error = EmulatorInstaller.describe(error)
                    }
                    return (key, status)
                }
            }
            for await (key, status) in group { found[key] = status }
        }
        emulators = found

        await checkCores(config: config)
        await checkCatalogs(config: config)
        lastCheck = Date()
    }

    private func checkCores(config: AppConfig) async {
        guard let ra = config.emulators["retroarch"], let template = ra.coreUrlTemplate,
              LaunchPlanner.executable(inApp: ra.path) != nil else {
            coreCount = 0; outdatedCores = []; return
        }
        let dir = URL(fileURLWithPath: (ra.coresDir ?? "~/Library/Application Support/RetroArch/cores").expandingTilde, isDirectory: true)
        let installed = CoreUpdates.installedCores(in: dir)
        coreCount = installed.count
        do {
            let index = try await CoreUpdates.fetchIndex(template: template)
            outdatedCores = CoreUpdates.outdated(installed: installed, known: CoreUpdates.file.load() ?? [:], index: index)
            coreError = nil
        } catch {
            coreError = "Couldn’t reach the core server."
        }
    }

    private func checkCatalogs(config: AppConfig) async {
        guard let template = config.updates?.catalogUrl else { return }
        let current = Dictionary(uniqueKeysWithValues: CatalogStore.list().map { ($0.name, $0.version) })
        var newer: [String: Int] = [:]
        var failed = false
        for name in CatalogStore.names {
            guard let url = URL(string: template.replacingOccurrences(of: "{name}", with: name)) else { continue }
            let data: Data
            do {
                guard let fetched = try await Self.fetch(url) else { continue }   // not published yet: nothing new
                data = fetched
            } catch { failed = true; continue }
            if let version = Self.catalogVersion(data, name: name), version > (current[name] ?? 0),
               Self.validCatalog(data, name: name) {
                newer[name] = version
            }
        }
        newerCatalogs = newer
        catalogError = failed && newer.isEmpty ? "Couldn’t reach the list server." : nil
    }

    // MARK: Doing

    /// Is updating allowed right now?
    func blocked(gameRunning: Bool) -> String? {
        gameRunning && UserDefaults.standard.bool(forKey: Self.notWhilePlayingKey) ? "Finish your game first – updates wait." : nil
    }

    func updateEmulators(_ keys: [String], store: ConfigStore, installer: EmulatorInstaller) {
        guard !keys.isEmpty else { return }
        installer.startUpdate(keys: keys, store: store) { [weak self] in
            guard let self else { return }
            for key in keys {
                guard let path = store.config.emulators[key]?.path else { continue }
                self.noteInstalled(key, path: path)
            }
        }
    }

    /// After an update, repair or rollback: the version shown follows the app on disk.
    func noteInstalled(_ key: String, path: String) {
        emulators[key]?.installed = EmulatorHistory.version(ofApp: path)
    }

    func updateCores(store: ConfigStore, installer: EmulatorInstaller) {
        let cores = outdatedCores
        guard !cores.isEmpty else { return }
        installer.startCores(cores, store: store) { [weak self] in
            guard let self else { return }
            await self.checkCores(config: store.config)
        }
    }

    /// News, free games and lists – fetched again now.
    func refreshData(store: ConfigStore, news: NewsService, homebrew: HomebrewService) async {
        guard !refreshingData else { return }
        refreshingData = true
        defer { refreshingData = false }
        news.refresh(config: store.config.news)
        homebrew.refresh(config: store.config.homebrew)
        await installCatalogs(config: store.config)
    }

    /// Stores every newer, valid list; the app uses them from the next start.
    func installCatalogs(config: AppConfig) async {
        if newerCatalogs.isEmpty { await checkCatalogs(config: config) }
        guard let template = config.updates?.catalogUrl else { return }
        for name in newerCatalogs.keys.sorted() {
            guard let url = URL(string: template.replacingOccurrences(of: "{name}", with: name)),
                  let data = try? await Self.fetch(url) else { continue }
            do {
                try CatalogStore.install(data) { Self.validCatalog($0, name: name) }
                newerCatalogs[name] = nil
                catalogsWaiting.insert(name)
            } catch {
                catalogError = EmulatorInstaller.describe(error)
            }
        }
    }

    /// Back to the list the app came with.
    func resetCatalogs() {
        for info in CatalogStore.list() where info.source == .updated { CatalogStore.removeUpdate(info.name) }
        catalogsWaiting = []
    }

    /// At launch: once a day look for updates; with “Update automatically” on, install them quietly – emulators only
    /// when the versions can be compared (a rolling build is never replaced unasked), never while a game runs.
    func launchRoutine(store: ConfigStore, installer: EmulatorInstaller, launcher: EmulatorLauncher) {
        Task {
            try? await Task.sleep(for: .seconds(25))
            guard UserDefaults.standard.bool(forKey: AppUpdater.checkDailyKey) else { return }
            let previous = lastCheck
            if let previous, Date().timeIntervalSince(previous) < 20 * 3600 { return }
            await check(config: store.config)
            // The very first check only lists: nothing gets replaced before the Updates page has been seen once.
            guard previous != nil, UserDefaults.standard.bool(forKey: Self.autoKey) else { return }
            await installCatalogs(config: store.config)
            // Emulators and cores: only while nothing plays and the installer is free
            guard launcher.running == nil, !installer.isBusy else { return }
            let keys = emulatorsWithUpdates.filter { key in
                store.config.emulators[key].map { EmulatorUpdates.blocker(for: key, path: $0.path) == nil } ?? false
            }
            if !keys.isEmpty {
                updateEmulators(keys, store: store, installer: installer)
            } else if !outdatedCores.isEmpty, EmulatorUpdates.blocker(for: "retroarch", path: store.config.emulators["retroarch"]?.path ?? "") == nil {
                updateCores(store: store, installer: installer)
            }
        }
    }

    // MARK: Lists

    /// The list as published · nil when the server says it doesn't exist (yet) · throws when the server can't be reached.
    nonisolated static func fetch(_ url: URL) async throws -> Data? {
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("RetroSlim (macOS)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        switch (response as? HTTPURLResponse)?.statusCode {
        case 200: return data
        case 404, 410: return nil
        default: throw SimpleError("The list server didn’t answer properly.")
        }
    }

    private struct Header: Decodable { var catalog: String; var version: Int }

    nonisolated static func catalogVersion(_ data: Data, name: String) -> Int? {
        guard let header = try? JSONDecoder().decode(Header.self, from: data), header.catalog == name else { return nil }
        return header.version
    }

    /// A list is taken only if this app version can read it with its own types.
    nonisolated static func validCatalog(_ data: Data, name: String) -> Bool {
        switch name {
        case "news-feeds": return CatalogStore.decode(data, name: name, as: NewsFeedsCatalog.self) != nil
        case "top-games": return (CatalogStore.decode(data, name: name, as: [TopGame].self)?.items.count ?? 0) > 0
        case "shaders": return (CatalogStore.decode(data, name: name, as: [ShaderPreset].self)?.items.count ?? 0) > 0
        case "free-curated": return CatalogStore.decode(data, name: name, as: FreeCuratedCatalog.self) != nil
        case "whats-new": return CatalogStore.decode(data, name: name, as: [WhatsNew].self) != nil
        case "setup-places": return (CatalogStore.decode(data, name: name, as: SetupPlaces.self)?.items.homeFolders.count ?? 0) > 0
        default: return false
        }
    }
}
