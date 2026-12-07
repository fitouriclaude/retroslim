import Foundation
import Observation

/// Loads covers and info for the whole library once and stores them permanently.
/// Every game is tried automatically at most once (network errors included) – after that only on request
/// (“Fill in missing”, “Reload everything”, “Refresh” in the details).
/// Speedruns aren't preloaded but only fetched when you open a game's details.
@MainActor @Observable
final class EnrichmentService {
    var total = 0
    var done = 0
    var isRunning = false
    var currentTitle = ""
    /// Current phase, e.g. “Covers & info”
    var phase = ""
    /// Increased when new info is available (views reload then).
    var revision = 0

    @ObservationIgnored private var task: Task<Void, Never>?
    /// Games already tried automatically (stored permanently)
    @ObservationIgnored private var attempted: Set<String> = EnrichmentService.loadAttempted()

    var progress: Double { total == 0 ? 0 : Double(done) / Double(total) }

    nonisolated static var attemptedFile: JSONFileStore<[String]> { .support("enrichment-attempted.json") }

    private static func loadAttempted() -> Set<String> { Set(attemptedFile.load() ?? []) }

    private func saveAttempted() { Self.attemptedFile.save(Array(attempted).sorted()) }

    /// After every scan: only load games that were never tried. A running pass is not restarted.
    /// `force` (Settings → “Fill in missing”): retry everything missing.
    func start(games: [Game], config: AppConfig, force: Bool = false) {
        if isRunning && !force { return }
        task?.cancel()
        isRunning = false
        if force || CoverService.migrateSourcesIfNeeded() { attempted.removeAll() }
        let systems = Dictionary(config.systems.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let covers = config.covers
        let metadata = config.metadata
        let skip = attempted
        let candidates = games.filter { !skip.contains($0.id) }
        guard !candidates.isEmpty else { return }

        task = Task {
            let pending = await Task.detached(priority: .utility) { () -> [Game] in
                let fm = FileManager.default
                return candidates.filter { game in
                    let cover = CoverService.cacheFile(for: game)
                    let coverMissing = !fm.fileExists(atPath: cover.path)
                        && !fm.fileExists(atPath: cover.appendingPathExtension("miss").path)
                        && CoverService.localCover(for: game) == nil
                        && ManualCover.url(for: game) == nil
                    guard metadata.enabled else { return coverMissing }
                    let info = MetadataService.file(for: game)
                    let missMarked = fm.fileExists(atPath: info.appendingPathExtension("miss").path)
                    let outdated = !missMarked && (MetadataService.stored(for: game)?.schema ?? 0) < 3
                    return coverMissing || outdated
                }
            }.value
            if Task.isCancelled { return }
            // Everything that's already complete counts as done
            let pendingIDs = Set(pending.map(\.id))
            for game in candidates where !pendingIDs.contains(game.id) { attempted.insert(game.id) }
            guard !pending.isEmpty else { saveAttempted(); return }

            isRunning = true
            var needsLaunchBox = false
            if covers.sources.contains("launchbox") {
                let ready = await LaunchBoxIndex.shared.isReady
                needsLaunchBox = !ready
            }
            phase = needsLaunchBox ? "Covers & info (first run: loading the LaunchBox database, a few minutes)" : "Covers & info"
            total = pending.count
            done = 0
            var index = 0
            while index < pending.count {
                if Task.isCancelled { break }
                let chunk = Array(pending[index..<min(index + 6, pending.count)])
                currentTitle = chunk[0].title
                await withTaskGroup(of: Void.self) { group in
                    for game in chunk {
                        guard let system = systems[game.systemId] else { continue }
                        group.addTask {
                            _ = await CoverService.shared.coverURL(for: game, system: system, covers: covers)
                            if metadata.enabled {
                                _ = await MetadataService.shared.info(for: game, system: system, language: metadata.language)
                            }
                        }
                    }
                }
                if Task.isCancelled { break }
                for game in chunk { attempted.insert(game.id) }
                index += chunk.count
                done = index
                // Refresh views rarely so scrolling stays smooth
                if index % 60 == 0 { revision += 1; saveAttempted() }
            }
            saveAttempted()
            // Cancelled (e.g. “Reload everything”): the display already belongs to the new pass
            if Task.isCancelled { return }
            isRunning = false
            currentTitle = ""
            phase = ""
            revision += 1
        }
    }

    func cancel() {
        task?.cancel()
        isRunning = false
        phase = ""
    }

    /// Discard everything and reload completely.
    func reloadEverything(games: [Game], config: AppConfig) async {
        cancel()
        await CoverService.shared.clearAll()
        await MetadataService.shared.clearAll()
        await SpeedrunService.shared.clearAll()
        await ThumbnailService.shared.clearIndexes()
        ImageLoader.shared.removeAll()
        start(games: games, config: config, force: true)
    }
}
