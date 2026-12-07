import AppKit
import Observation
import SwiftUI

/// Whether anyone can see the launcher right now: app in front and main window not hidden / minimised.
/// Endless decoration (moving backgrounds, pagers, auto-advance) pauses when this is false –
/// no CPU while a game runs or the window sits in the background.
@MainActor @Observable
final class AppActivity {
    static let shared = AppActivity()
    private(set) var live = true
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    private init() {
        let center = NotificationCenter.default
        let names: [Notification.Name] = [NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification,
                                          NSWindow.didChangeOcclusionStateNotification, NSWindow.didMiniaturizeNotification,
                                          NSWindow.didDeminiaturizeNotification]
        observers = names.map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { AppActivity.shared.update() }
            }
        }
    }

    func update() {
        let window: NSWindow? = PageScroller.mainWindow
        let visible: Bool = window.map { $0.occlusionState.contains(.visible) && !$0.isMiniaturized } ?? true
        let now: Bool = NSApp.isActive && visible
        if now != live { live = now }
    }
}

private struct PageCoveredKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// The page lies under the game page or the Bonus Round – nothing on it needs to move.
    var pageCovered: Bool {
        get { self[PageCoveredKey.self] }
        set { self[PageCoveredKey.self] = newValue }
    }
}
