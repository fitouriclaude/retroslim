import Foundation
import Observation

/// Lädt einmalig Cover und Infos für die ganze Bibliothek und speichert sie dauerhaft.
/// Jedes Spiel wird höchstens einmal automatisch versucht (auch bei Netzfehlern) – danach nur noch auf Wunsch
/// („Fehlendes ergänzen“, „Alles neu laden“, „Aktualisieren“ in den Details).
/// Speedruns werden nicht vorab geladen, sondern erst, wenn man die Details eines Spiels öffnet.
@MainActor @Observable
final class EnrichmentService {
    var total = 0
    var done = 0
    var isRunning = false
    var currentTitle = ""
    /// Aktueller Abschnitt, z. B. „Cover & Infos“
    var phase = ""
    /// Wird erhöht, wenn neue Infos vorliegen (Views laden dann neu).
    var revision = 0

    @ObservationIgnored private var task: Task<Void, Never>?
    /// Spiele, die schon einmal automatisch versucht wurden (dauerhaft gespeichert)
    @ObservationIgnored private var attempted: Set<String> = EnrichmentService.loadAttempted()

    var progress: Double { total == 0 ? 0 : Double(done) / Double(total) }

    static var attemptedFile: URL { AppPaths.support.appendingPathComponent("enrichment-attempted.json") }

    private static func loadAttempted() -> Set<String> {
        guard let data = try? Data(contentsOf: attemptedFile),
              let list = try? JSONDecoder().decode([String].self, from: data) else { return [] }
        return Set(list)
    }

    private func saveAttempted() {
        guard let data = try? JSONEncoder().encode(Array(attempted).sorted()) else { return }
        try? FileManager.default.createDirectory(at: Self.attemptedFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: Self.attemptedFile, options: .atomic)
    }

    /// Nach jedem Scan: nur Spiele laden, die noch nie versucht wurden. Ein laufender Durchgang wird nicht neu gestartet.
    /// `force` (Einstellungen → „Fehlendes ergänzen“): alles Fehlende erneut versuchen.
    func start(games: [Game], config: AppConfig, force: Bool = false) {
        if isRunning && !force { return }
        task?.cancel()
        isRunning = false
        if force { attempted.removeAll() }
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
                    guard metadata.enabled else { return coverMissing }
                    let info = MetadataService.file(for: game)
                    let missMarked = fm.fileExists(atPath: info.appendingPathExtension("miss").path)
                    let outdated = !missMarked && (MetadataService.stored(for: game)?.schema ?? 0) < 2
                    return coverMissing || outdated
                }
            }.value
            if Task.isCancelled { return }
            // Alles, was schon vollständig ist, gilt als erledigt
            let pendingIDs = Set(pending.map(\.id))
            for game in candidates where !pendingIDs.contains(game.id) { attempted.insert(game.id) }
            guard !pending.isEmpty else { saveAttempted(); return }

            isRunning = true
            phase = "Cover & Infos"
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
                // Ansichten selten auffrischen, damit das Scrollen ruhig bleibt
                if index % 60 == 0 { revision += 1; saveAttempted() }
            }
            saveAttempted()
            // Abgebrochen (z. B. „Alles neu laden“): Anzeige gehört schon dem neuen Durchgang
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

    /// Alles verwerfen und komplett neu laden.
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
