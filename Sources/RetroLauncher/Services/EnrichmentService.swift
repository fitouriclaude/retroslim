import Foundation
import Observation

/// Lädt einmalig alles für die ganze Bibliothek (Cover, Infos, Wissenswertes, Speedruns) und speichert es dauerhaft.
/// Danach wird nur noch Fehlendes ergänzt – neu geladen wird ausschließlich auf Wunsch (komplett oder pro Spiel).
@MainActor @Observable
final class EnrichmentService {
    var total = 0
    var done = 0
    var isRunning = false
    var currentTitle = ""
    /// Aktueller Abschnitt, z. B. „Cover & Infos“ oder „Speedruns“
    var phase = ""
    /// Wird erhöht, wenn neue Infos vorliegen (Views laden dann neu).
    var revision = 0

    @ObservationIgnored private var task: Task<Void, Never>?

    var progress: Double { total == 0 ? 0 : Double(done) / Double(total) }

    func start(games: [Game], config: AppConfig) {
        task?.cancel()
        let systems = Dictionary(config.systems.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let covers = config.covers
        let metadata = config.metadata
        isRunning = true
        done = 0
        total = 0

        task = Task {
            // Phase 1: Cover und Infos – nur, was noch nie geladen wurde (oder alte Datensätze ohne „Wissenswertes“)
            let pending = await Task.detached(priority: .utility) { () -> [Game] in
                let fm = FileManager.default
                return games.filter { game in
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

            phase = "Cover & Infos"
            total = pending.count
            done = 0
            var index = 0
            while index < pending.count {
                if Task.isCancelled { break }
                let chunk = Array(pending[index..<min(index + 4, pending.count)])
                self.currentTitle = chunk[0].title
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
                index += chunk.count
                self.done = index
                if (index / 4) % 3 == 0 { self.revision += 1 }
            }
            self.revision += 1

            // Phase 2: Speedruns – speedrun.com erlaubt nur gemächliches Tempo, daher nacheinander
            if metadata.enabled && !Task.isCancelled {
                let runsPending = await Task.detached(priority: .utility) {
                    games.filter { !SpeedrunService.isKnown($0) }
                }.value
                phase = "Speedruns"
                total = runsPending.count
                done = 0
                for game in runsPending {
                    if Task.isCancelled { break }
                    self.currentTitle = game.title
                    _ = await SpeedrunService.shared.info(for: game)
                    self.done += 1
                }
            }

            self.isRunning = false
            self.currentTitle = ""
            self.phase = ""
            self.revision += 1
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
        start(games: games, config: config)
    }
}
