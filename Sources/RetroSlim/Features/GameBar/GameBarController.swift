import AppKit
import SwiftUI

/// Shows the game bar as a floating window above the game – in fullscreen too.
/// Like VLC: it appears when the mouse moves and hides when the mouse rests for a moment.
/// It can be moved freely by the handle on the left; the position is remembered.
@MainActor
final class GameBarController {
    private var panel: NSPanel?
    private var session: GameSession?
    private var monitors: [Any] = []
    private var hideTask: Task<Void, Never>?
    private(set) var isVisible = false
    private var panelSize = NSSize(width: 1100, height: 150)
    /// Seconds without mouse movement until the bar hides
    private let idleDelay = 2.2
    private static let positionKey = "gameBarPosition"
    /// Only show when the mouse comes to the bar (mouse-played games: the bar mustn't pop up over the game)
    private var edgeOnly = false
    /// Screen the game window is on (RetroArch, followed by the launcher) – the bar shows there, wherever the mouse is
    var gameScreen: NSScreen?
    /// Emulators hide the mouse pointer in fullscreen (RetroArch does) – over the bar too. While the bar is up for the
    /// mouse, RetroSlim draws one of its own so the bar isn't used blind.
    private let pointer = BarPointer()

    func attach(_ session: GameSession, edgeOnly: Bool = false) {
        detach()
        self.session = session
        self.edgeOnly = edgeOnly
        session.onBarDrag = { [weak self] ended, translation in self?.dragBar(ended: ended, translation: translation) }
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: panelSize),
                            styleMask: [.nonactivatingPanel, .borderless],
                            backing: .buffered, defer: false)
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.isMovable = true
        panel.isMovableByWindowBackground = false
        panel.alphaValue = 0
        panel.ignoresMouseEvents = true
        let host = GameBarHostingView(rootView: GameBarView(session: session))
        // Window as large as the bar (plus room for hints above) – the rest of the screen stays clickable
        let fitting = host.fittingSize
        // room above the dock for the slot shelf (six cards with preview); clicks only land on what is shown
        let shelfWidth: CGFloat = session.canControl ? CGFloat(GameSession.shelfSlots.count) * 150 + 40 + 60 : 0
        panelSize = NSSize(width: max(420, fitting.width, shelfWidth), height: max(session.canControl ? 340 : 150, fitting.height + 190))
        host.frame = NSRect(origin: .zero, size: panelSize)
        panel.contentView = host
        self.panel = panel
        position()
        panel.orderFrontRegardless()

        let events: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .scrollWheel]
        // Monitors run on the main thread: handle the move right away instead of one Task per mouse event
        if let global = NSEvent.addGlobalMonitorForEvents(matching: events, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.mouseMoved() }
        }) { monitors.append(global) }
        if let local = NSEvent.addLocalMonitorForEvents(matching: events, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.mouseMoved() }
            return event
        }) { monitors.append(local) }
        // Shown briefly by the launcher once the game is visible (not while the launch curtain is up)
        menuObservers = [
            NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil) { [weak self] _ in
                MainActor.assumeIsolated { self?.menuBegan() }
            },
            NotificationCenter.default.addObserver(forName: NSMenu.didEndTrackingNotification, object: nil, queue: nil) { [weak self] _ in
                MainActor.assumeIsolated { self?.menuEnded() }
            },
        ]
    }

    private var menuObservers: [Any] = []
    private var menuBorrowedPolicy = false

    /// The bar's menus (shader, resolution, cheats, more) are AppKit pop-up menus. macOS shows the pop-up of a regular
    /// app on that display's desktop Space – over a fullscreen game on a second display the menu opened out of sight.
    /// An accessory app's pop-up opens on the Space in front, so the app is one just while such a menu is open
    /// (posted synchronously, before the menu window is ordered in). Only over a fullscreen game: there the Dock is
    /// hidden, so the icon's short absence goes unseen.
    private func menuBegan() {
        guard !menuBorrowedPolicy, NSApp.activationPolicy() == .regular, let panel, panel.alphaValue > 0,
              let screen = panel.screen, Self.screenIsFullscreen(screen) else { return }
        menuBorrowedPolicy = true
        NSApp.setActivationPolicy(.accessory)
    }

    private func menuEnded() {
        guard menuBorrowedPolicy else { return }
        menuBorrowedPolicy = false
        NSApp.setActivationPolicy(.regular)
    }

    /// True when another app's window fills the whole screen (a fullscreen game's own Space). Window list bounds count
    /// from the top left of the main display.
    private static func screenIsFullscreen(_ screen: NSScreen) -> Bool {
        guard let primary = NSScreen.screens.first else { return false }
        let f = screen.frame
        // fullscreen windows start just below a notch (measured: inset 32, window at 33) – allow a little slack
        let notch = screen.safeAreaInsets.top > 0 ? screen.safeAreaInsets.top + 4 : 0
        let target = CGRect(x: f.minX, y: primary.frame.maxY - f.maxY + notch, width: f.width, height: f.height - notch)
        let infos = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let me = ProcessInfo.processInfo.processIdentifier
        return infos.contains { info in
            guard (info[kCGWindowLayer as String] as? Int) == 0, (info[kCGWindowOwnerPID as String] as? Int32) != me,
                  let dict = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: dict) else { return false }
            return bounds.contains(target)
        }
    }

    func detach() {
        hideTask?.cancel()
        menuObservers.forEach { NotificationCenter.default.removeObserver($0) }
        menuObservers = []
        menuEnded()
        monitors.forEach { NSEvent.removeMonitor($0) }
        monitors = []
        panel?.orderOut(nil)
        panel = nil
        session = nil
        gameScreen = nil
        pointer.stop()
        isVisible = false
    }

    /// PS button: show/hide the bar (game paused while it's open via controller).
    func toggleFromController() {
        guard let session else { return }
        if isVisible && session.focus != nil {
            session.focus = nil
            if session.paused { session.togglePause() }
            hide()
        } else {
            session.focus = 0
            if session.canControl && !session.paused { session.togglePause() }
            show(autoHideAfter: nil)
        }
    }

    func show(autoHideAfter seconds: Double?) {
        guard let panel else { return }
        if !isVisible {
            // Show on the screen where the game is played (known for RetroArch, otherwise where the mouse is)
            let mouse = NSEvent.mouseLocation
            if let screen = BuiltInScreenPin.preferred(gameScreen ?? NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) })),
               screen != panel.screen {
                position(on: screen)
            }
            isVisible = true
            updateMouseThrough()
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.2
                panel.animator().alphaValue = 1
            }
        }
        scheduleHide(after: seconds)
    }

    func hide() {
        guard let panel, isVisible else { return }
        isVisible = false
        session?.shelf = nil
        session?.hint = nil
        pointer.stop()
        panel.ignoresMouseEvents = true
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.45
            panel.animator().alphaValue = 0
        }
    }

    /// Reset the position (bottom center).
    func resetPosition() {
        UserDefaults.standard.removeObject(forKey: Self.positionKey)
        position()
    }

    private func scheduleHide(after seconds: Double?) {
        hideTask?.cancel()
        guard let seconds else { return }
        hideTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, let self else { return }
            // Don't hide while the mouse is on the bar, a menu is open or the controller is using it
            if self.session?.hovering == true || self.session?.focus != nil || self.session?.shelf != nil {
                self.scheduleHide(after: 1.0)
            } else {
                self.hide()
            }
        }
    }

    private func mouseMoved() {
        guard panel != nil else { return }
        // Opened via controller: stays until the controller closes it
        if session?.focus != nil { return }
        if edgeOnly, !isVisible, let panel, !NSMouseInRect(NSEvent.mouseLocation, panel.frame, false) { return }
        show(autoHideAfter: idleDelay)
        pointer.start()
        updateMouseThrough()
    }

    /// The window is larger than the bar (room for hints and shadow). It only takes clicks
    /// when the mouse is on the bar – otherwise they go to the windows below
    /// (e.g. the “Quit” button in the main window).
    private func updateMouseThrough() {
        guard let panel else { return }
        guard isVisible else { panel.ignoresMouseEvents = true; return }
        guard let content = session?.contentFrame, !content.isEmpty else { panel.ignoresMouseEvents = false; return }
        // SwiftUI coordinates start top left, screen coordinates bottom left
        let rect = NSRect(x: panel.frame.minX + content.minX, y: panel.frame.maxY - content.maxY,
                          width: content.width, height: content.height).insetBy(dx: -2, dy: -2)
        panel.ignoresMouseEvents = !NSMouseInRect(NSEvent.mouseLocation, rect, false)
    }

    private var dragStart: (mouse: NSPoint, origin: NSPoint)?

    /// Moves the bar's window with the mouse (screen coordinates, so the moving window doesn't feed back).
    /// The first event arrives only after the gesture's minimum distance, so its (still feedback-free) translation
    /// gives the real press point; the release applies the last stretch before the position is remembered.
    private func dragBar(ended: Bool, translation: CGSize) {
        guard let panel else { return }
        let mouse = NSEvent.mouseLocation
        if dragStart == nil {
            dragStart = (NSPoint(x: mouse.x - translation.width, y: mouse.y + translation.height), panel.frame.origin)
            hideTask?.cancel()
        }
        if let start = dragStart {
            panel.setFrameOrigin(NSPoint(x: start.origin.x + mouse.x - start.mouse.x, y: start.origin.y + mouse.y - start.mouse.y))
        }
        guard ended else { return }
        dragStart = nil
        rememberPosition()
        // snap back fully onto the screen it was dropped on
        if let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? panel.screen {
            position(on: screen)
        }
        scheduleHide(after: idleDelay)
    }

    private func rememberPosition() {
        let mouse = NSEvent.mouseLocation
        guard let panel, let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? panel.screen ?? NSScreen.main
        else { return }
        let frame = screen.frame
        let relX = (panel.frame.midX - frame.minX) / frame.width
        let relY = (panel.frame.minY - frame.minY) / frame.height
        UserDefaults.standard.set([Double(relX), Double(relY)], forKey: Self.positionKey)
    }

    private func position() {
        let mouse = NSEvent.mouseLocation
        guard let screen = BuiltInScreenPin.preferred(NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main)
        else { return }
        position(on: screen)
    }

    private func position(on screen: NSScreen) {
        guard let panel else { return }
        let frame = screen.frame
        // the bar rests 22 pt above the screen edge; the shadow room below it may reach past the edge
        let shadowOverhang: CGFloat = GameBarView.shadowRoom - 14
        var origin = NSPoint(x: frame.midX - panelSize.width / 2, y: frame.minY + 8 - shadowOverhang)
        if let saved = UserDefaults.standard.array(forKey: Self.positionKey) as? [Double], saved.count == 2 {
            origin = NSPoint(x: frame.minX + CGFloat(saved[0]) * frame.width - panelSize.width / 2,
                             y: frame.minY + CGFloat(saved[1]) * frame.height)
        }
        // always fully visible
        origin.x = min(max(origin.x, frame.minX), frame.maxX - panelSize.width)
        // the window is taller than the bar (room for the slot shelf above it) – only the bar itself must stay on screen
        origin.y = min(max(origin.y, frame.minY - shadowOverhang), frame.maxY - GameBarView.shadowRoom - 80)
        panel.setFrame(NSRect(origin: origin, size: panelSize), display: true)
    }
}

/// Host of the game bar: clicks act immediately, even when RetroSlim isn't active.
final class GameBarHostingView: NSHostingView<GameBarView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// A stand-in mouse pointer above everything. macOS shows or hides the real one as the app in front wants, and
/// RetroArch hides it in fullscreen – then this one is drawn in its place (only then, never twice).
@MainActor
final class BarPointer {
    private var panel: NSPanel?
    private var timer: Timer?
    private var drawnAt: NSPoint?
    /// Where the arrow's tip sits in its image, counted from the image's bottom left
    private var tip: NSPoint = .zero

    func start() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.update() }
        }
        // common modes: keeps following while a menu of the bar is open
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        update()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        drawnAt = nil
        panel?.orderOut(nil)
    }

    private func update() {
        guard !Self.systemPointerVisible else {
            if drawnAt != nil { panel?.orderOut(nil); drawnAt = nil }
            return
        }
        let mouse = NSEvent.mouseLocation
        guard mouse != drawnAt, let panel = self.panel ?? makePanel() else { return }
        panel.setFrameOrigin(NSPoint(x: mouse.x - tip.x, y: mouse.y - tip.y))
        if drawnAt == nil { panel.orderFrontRegardless() }
        drawnAt = mouse
    }

    private func makePanel() -> NSPanel? {
        // fetched now, not at launch: a cursor taken before the app is up has no image
        guard let cursor = [NSCursor.arrow, NSCursor.current].first(where: { $0.image.size.width > 0 && $0.image.size.height > 0 })
        else { return nil }
        let size = cursor.image.size
        // the hot spot counts from the image's top left
        tip = NSPoint(x: cursor.hotSpot.x, y: size.height - cursor.hotSpot.y)
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.nonactivatingPanel, .borderless],
                            backing: .buffered, defer: false)
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.cursorWindow)))
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        let image = NSImageView(frame: NSRect(origin: .zero, size: size))
        image.image = cursor.image
        image.imageScaling = .scaleNone
        panel.contentView = image
        self.panel = panel
        return panel
    }

    /// CGCursorIsVisible – does macOS show the pointer right now? Marked unavailable for Swift but still answers, so
    /// it's looked up at run time; should it ever be gone, no stand-in is drawn.
    private static let isVisible: (@convention(c) () -> Int32)? = {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGCursorIsVisible") else { return nil }
        return unsafeBitCast(symbol, to: (@convention(c) () -> Int32).self)
    }()
    private static var systemPointerVisible: Bool { isVisible.map { $0() != 0 } ?? true }
}
