import Observation
import SwiftUI

/// Tabs of the game page.
enum DetailTab: String, CaseIterable, Identifiable {
    case overview = "Overview"
    case achievements = "Achievements"
    case cheats = "Cheats"
    case saves = "Save States"
    case gallery = "Images"
    case facts = "Trivia"
    case speedruns = "Speedruns"
    var id: String { rawValue }
}

/// Controller/keyboard state of the game page: tab, focused row in lists, actions.
@MainActor @Observable
final class DetailNav {
    var tab: DetailTab = .overview
    var tabs: [DetailTab] = [.overview]
    /// Focused row of the current tab (-1 = none, page at the top)
    var row = -1
    var rowCount = 0
    /// Bumps when Cross is pressed on a focused row (e.g. toggle cheat)
    var activateToken = 0
    /// Left/right in the cheats tab: switch category (accumulating)
    var categoryStep = 0

    func reset() {
        tab = .overview
        row = -1
        rowCount = 0
    }

    func stepTab(_ delta: Int) {
        guard !tabs.isEmpty else { return }
        let i = tabs.firstIndex(of: tab) ?? 0
        tab = tabs[(i + delta + tabs.count) % tabs.count]
        row = -1
    }

    func moveRow(_ delta: Int) {
        row = min(max(row + delta, -1), rowCount - 1)
    }
}

/// Game whose artwork tints the background (theme “Nostalgi”: living background).
@MainActor @Observable
final class AmbientArt {
    static let shared = AmbientArt()
    var game: Game?
    @ObservationIgnored private var pending: Task<Void, Never>?

    /// Short delay so sweeping the mouse over many tiles doesn't flicker.
    func show(_ game: Game) {
        guard Theme.effect == .nostalgi, self.game?.id != game.id else { return }
        pending?.cancel()
        pending = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            self.game = game
        }
    }
}
