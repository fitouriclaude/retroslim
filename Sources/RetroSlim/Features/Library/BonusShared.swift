import AppKit
import SwiftUI

// Shared by the Bonus Round and the launch curtain: controller input, easing, choosing the games.

/// Controller buttons go to the show while it's on screen.
@MainActor @Observable
final class RevealInput {
    static let shared = RevealInput()
    private(set) var tick = 0
    private(set) var last: NavEvent = .confirm

    func send(_ event: NavEvent) {
        last = event
        tick += 1
    }
}

/// Small easing helpers – everything is driven by time, not by SwiftUI animations.
enum Ease {
    static func clamp(_ x: Double) -> Double { min(max(x, 0), 1) }
    static func progress(_ t: Double, _ from: Double, _ to: Double) -> Double { clamp((t - from) / (to - from)) }
    static func outCubic(_ x: Double) -> Double { 1 - pow(1 - x, 3) }
    static func inOut(_ x: Double) -> Double { x < 0.5 ? 4 * x * x * x : 1 - pow(-2 * x + 2, 3) / 2 }
    static func backOut(_ x: Double) -> Double {
        let c1 = 1.70158, c3 = c1 + 1
        return 1 + c3 * pow(x - 1, 3) + c1 * pow(x - 1, 2)
    }
    static func bounceOut(_ x: Double) -> Double {
        let n = 7.5625, d = 2.75
        if x < 1 / d { return n * x * x }
        if x < 2 / d { let y = x - 1.5 / d; return n * y * y + 0.75 }
        if x < 2.5 / d { let y = x - 2.25 / d; return n * y * y + 0.9375 }
        let y = x - 2.625 / d
        return n * y * y + 0.984375
    }
}

/// Random, but with taste: from a random handful, games with real info and good ratings win.
enum RandomPick {
    static func best(from all: [Game]) async -> Game? {
        let sample: [Game] = Array(all.shuffled().prefix(60))
        guard !sample.isEmpty else { return nil }
        var scored: [(Game, Double)] = []
        for game in sample {
            let rating: Double? = await RatingService.shared.cached(game)
            scored.append((game, score(game, rating: rating)))
        }
        scored.sort { $0.1 > $1.1 }
        return scored.prefix(6).randomElement()?.0 ?? sample.first
    }

    /// The pick first, then `count - 1` other games for the spots the player didn't choose –
    /// a mix of good and so-so ones, never the pick twice.
    static func lineup(from all: [Game], count: Int) async -> [Game] {
        guard let pick = await best(from: all) else { return [] }
        let rest: [Game] = all.filter { $0.id != pick.id }.shuffled()
        return [pick] + Array(rest.prefix(max(0, count - 1)))
    }

    /// The booby prize: the worst-rated game we know of (E.T. on the Atari 2600 if it's there), never the pick.
    static func booby(from all: [Game], avoiding pick: Game) async -> Game? {
        let candidates: [Game] = all.filter { $0.id != pick.id }
        if let et = candidates.first(where: { $0.systemId.contains("2600") && $0.title.lowercased().hasPrefix("e.t.") }) { return et }
        var worst: (Game, Double)?
        for game in candidates.shuffled().prefix(300) {
            guard let rating = await RatingService.shared.cached(game) else { continue }
            if worst == nil || rating < (worst?.1 ?? 5) { worst = (game, rating) }
        }
        return worst?.0 ?? candidates.randomElement()
    }

    /// Up to 10 points for the rating, up to 9 for how complete the info is.
    private static func score(_ game: Game, rating: Double?) -> Double {
        var points: Double = (rating ?? 2.5) * 2
        guard let info = MetadataService.stored(for: game) else { return points }
        if !(info.summary ?? "").isEmpty { points += 3 }
        if info.year != nil { points += 1 }
        if info.developer != nil { points += 1 }
        if info.genre != nil { points += 1 }
        if !(info.stories ?? []).isEmpty { points += 2 }
        if !(info.facts ?? []).isEmpty { points += 1 }
        return points
    }
}
