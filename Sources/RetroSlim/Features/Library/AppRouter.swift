import Observation
import SwiftUI

/// Pages of the main window.
enum Route: Hashable {
    case home, top100, favorites, recent, all, news, homebrew, settings
    case system(String)
}

/// Where the app is: page, open game page, search, on-screen keyboard, popups (Foundation 2026).
///
/// The one place for moving around. Mouse, keyboard and controller all go through it, and every window
/// layout (Classic, LayLow, a later TV/couch mode) only draws what the router says – a new layout
/// doesn't need its own navigation logic.
@MainActor @Observable
final class AppRouter {
    var route: Route? = .home
    /// Game page shown above the current page
    var detailGame: Game?
    /// Selected tile on the current page
    var selection: String?
    /// The one search of the app (sidebar field and on-screen keyboard)
    var search = ""
    /// Controller on-screen keyboard
    var showKeyboard = false
    var openArticle: NewsItem?
    var newsCategory: NewsCategory = .all
    /// In-window popups (game details …) and the game page's tab/row state
    let popup = PopupCenter()
    let detailNav = DetailNav()

    @ObservationIgnored private var focusBeforeDetail: String?

    var current: Route { route ?? .home }
    var query: String { search.trimmingCharacters(in: .whitespaces) }

    /// Focus ID of a sidebar entry (controller focus)
    static func key(_ r: Route) -> String { "route-" + String(describing: r) }

    // MARK: Pages

    /// Choosing the page that is already active closes the game page and returns to the top.
    func go(_ r: Route) {
        if r == current { reselected(r) } else { route = r }
    }

    func reselected(_ r: Route) {
        guard r == current else { return }
        if detailGame != nil { closeDetail() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { PageScroller.scrollToTop() }
    }

    func openSystem(_ id: String) { route = .system(id) }
    func openTop() { route = .top100 }
    func openHomebrew() { route = .homebrew }

    func openNews(_ item: NewsItem?) {
        newsCategory = .all
        route = .news
        openArticle = item
    }

    func openNewsCategory(_ category: NewsCategory) {
        newsCategory = category
        route = .news
    }

    /// Pages in sidebar order (for L1/R1 and the sidebar focus).
    static func order(config: AppConfig, systems: [SystemConfig], controllerConnected: Bool) -> [Route] {
        var routes: [Route] = [.home, .top100]
        if config.homebrew?.enabled ?? false { routes.append(.homebrew) }
        routes += [.favorites, .recent]
        routes += systems.map { Route.system($0.id) }
        routes.append(.all)
        if config.news?.enabled ?? false { routes.append(.news) }
        if controllerConnected { routes.append(.settings) }
        return routes
    }

    func step(_ delta: Int, in routes: [Route]) {
        guard !routes.isEmpty else { return }
        let index = routes.firstIndex(of: current) ?? 0
        route = routes[min(max(index + delta, 0), routes.count - 1)]
    }

    // MARK: Game page

    func openDetail(_ game: Game) {
        detailNav.reset()
        focusBeforeDetail = FocusEngine.shared.focusedID
        detailGame = game
        // With the controller: start on “Play”
        if FocusEngine.shared.active {
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 350_000_000)
                FocusEngine.shared.focus("detail-play")
            }
        }
    }

    func closeDetail() {
        detailGame = nil
        if let id = focusBeforeDetail { FocusEngine.shared.focusedID = id }
    }

    // MARK: Actions for the pages

    /// What tiles and buttons on the pages can do.
    func actions(play: @escaping (Game) -> Void) -> GameActions {
        GameActions(play: play, details: { [unowned self] in self.openDetail($0) }, openSystem: { [unowned self] in self.openSystem($0) },
                    openTop: { [unowned self] in self.openTop() },
                    openNews: { [unowned self] in self.openNews($0) },
                    openHomebrew: { [unowned self] in self.openHomebrew() },
                    openNewsCategory: { [unowned self] in self.openNewsCategory($0) })
    }

    /// The game page's own set (no news/homebrew links there).
    func detailActions(play: @escaping (Game) -> Void) -> GameActions {
        GameActions(play: play, details: { [unowned self] in self.openDetail($0) }, openSystem: { [unowned self] in self.openSystem($0) },
                    openTop: { [unowned self] in self.openTop() })
    }

    // MARK: Controller and arrow keys

    /// Spatial focus over everything visible (sidebar, tiles, buttons, tabs, lists).
    /// `bonusRoundRunning` / `play` / `toggleFavorite` come from the launch side; the router only decides.
    func handle(_ event: NavEvent, launcher: EmulatorLauncher, bonusRoundRunning: Bool, routes: () -> [Route],
                play: (Game) -> Void, toggleFavorite: (String) -> Void) {
        guard launcher.running == nil else { return }
        if bonusRoundRunning {
            RevealInput.shared.send(event)
            return
        }
        if launcher.error != nil {
            if event == .confirm || event == .back { launcher.error = nil }
            return
        }
        let focus = FocusEngine.shared
        if showKeyboard {
            switch event {
            case .back, .search: showKeyboard = false
            case .favorite: if !search.isEmpty { search.removeLast() }
            case .details: search.append(" ")
            case .up, .down, .left, .right: focus.move(event)
            case .confirm: focus.activate()
            case .nextSystem, .previousSystem, .nextLetter, .previousLetter: break
            }
            return
        }
        switch event {
        case .search:
            if popup.isOpen { popup.close() }
            showKeyboard = true
        case .up, .down, .left, .right:
            focus.move(event)
        case .confirm:
            focus.activate()
        case .details:
            if !focus.secondary(), let game = detailGame { play(game) }
        case .favorite:
            if !focus.favorite(), let game = detailGame { toggleFavorite(game.id) }
        case .back:
            if popup.isOpen {
                popup.close()
            } else if detailGame != nil {
                closeDetail()
            } else if !search.isEmpty {
                search = ""
            } else {
                focus.focusSidebar(Self.key(current))
            }
        case .nextSystem, .previousSystem:
            let delta: Int = event == .nextSystem ? 1 : -1
            if detailGame != nil { detailNav.stepTab(delta) } else { step(delta, in: routes()) }
        case .nextLetter, .previousLetter:
            if detailGame == nil, !popup.isOpen {
                NotificationCenter.default.post(name: .alphabetStep, object: event == .nextLetter ? 1 : -1)
            }
        }
    }

    /// On-screen keyboard open: the Mac keyboard types into the search as well.
    func typeIntoSearch(_ press: KeyPress) -> KeyPress.Result {
        guard showKeyboard, press.modifiers.isDisjoint(with: [.command, .control]) else { return .ignored }
        if press.key == .delete {
            if !search.isEmpty { search.removeLast() }
            return .handled
        }
        guard press.characters.count == 1, let character = press.characters.first,
              character.isLetter || character.isNumber || " '-:&".contains(character) else { return .ignored }
        let startOfWord: Bool = search.isEmpty || search.hasSuffix(" ")
        search.append(startOfWord ? press.characters.uppercased() : press.characters.lowercased())
        return .handled
    }
}
