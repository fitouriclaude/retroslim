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
    private var moveObserver: NSObjectProtocol?
    private var hideTask: Task<Void, Never>?
    private(set) var isVisible = false
    private var panelSize = NSSize(width: 1100, height: 150)
    /// Seconds without mouse movement until the bar hides
    private let idleDelay = 2.2
    private static let positionKey = "gameBarPosition"

    func attach(_ session: GameSession) {
        detach()
        self.session = session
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
        panelSize = NSSize(width: max(420, fitting.width), height: max(150, fitting.height))
        host.frame = NSRect(origin: .zero, size: panelSize)
        panel.contentView = host
        self.panel = panel
        position()
        panel.orderFrontRegardless()

        moveObserver = NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification, object: panel, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.rememberPosition() }
        }
        let events: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .scrollWheel]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: events, handler: { [weak self] _ in
            Task { @MainActor in self?.mouseMoved() }
        }) { monitors.append(global) }
        if let local = NSEvent.addLocalMonitorForEvents(matching: events, handler: { [weak self] event in
            Task { @MainActor in self?.mouseMoved() }
            return event
        }) { monitors.append(local) }
        // Show briefly at launch so you know it exists
        show(autoHideAfter: 4)
    }

    func detach() {
        hideTask?.cancel()
        monitors.forEach { NSEvent.removeMonitor($0) }
        monitors = []
        if let moveObserver { NotificationCenter.default.removeObserver(moveObserver) }
        moveObserver = nil
        panel?.orderOut(nil)
        panel = nil
        session = nil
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
            // Show on the screen where the game is played (that's where the mouse is)
            let mouse = NSEvent.mouseLocation
            if let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }), screen != panel.screen {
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
            if self.session?.hovering == true || self.session?.focus != nil {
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
        show(autoHideAfter: idleDelay)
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

    private func rememberPosition() {
        guard let panel, let screen = panel.screen ?? NSScreen.main else { return }
        let frame = screen.frame
        let relX = (panel.frame.midX - frame.minX) / frame.width
        let relY = (panel.frame.minY - frame.minY) / frame.height
        UserDefaults.standard.set([Double(relX), Double(relY)], forKey: Self.positionKey)
    }

    private func position() {
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main else { return }
        position(on: screen)
    }

    private func position(on screen: NSScreen) {
        guard let panel else { return }
        let frame = screen.frame
        var origin = NSPoint(x: frame.midX - panelSize.width / 2, y: frame.minY + 8)
        if let saved = UserDefaults.standard.array(forKey: Self.positionKey) as? [Double], saved.count == 2 {
            origin = NSPoint(x: frame.minX + CGFloat(saved[0]) * frame.width - panelSize.width / 2,
                             y: frame.minY + CGFloat(saved[1]) * frame.height)
        }
        // always fully visible
        origin.x = min(max(origin.x, frame.minX), frame.maxX - panelSize.width)
        origin.y = min(max(origin.y, frame.minY), frame.maxY - panelSize.height)
        panel.setFrame(NSRect(origin: origin, size: panelSize), display: true)
    }
}

/// Host of the game bar: clicks act immediately, even when RetroSlim isn't active.
final class GameBarHostingView: NSHostingView<GameBarView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Area by which a window can be dragged (handle of the game bar).
struct WindowDragHandle: NSViewRepresentable {
    final class HandleView: NSView {
        override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    }
    func makeNSView(context: Context) -> HandleView { HandleView() }
    func updateNSView(_ nsView: HandleView, context: Context) {}
}
