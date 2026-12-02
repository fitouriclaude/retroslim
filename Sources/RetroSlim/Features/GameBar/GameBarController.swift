import AppKit
import SwiftUI

/// Zeigt die Spielleiste als schwebendes Fenster über dem Spiel – auch im Vollbild.
/// Wie bei VLC: Sie erscheint, sobald sich die Maus bewegt, und verschwindet, wenn die Maus kurz ruht.
/// Am Griff links lässt sie sich frei verschieben; die Position wird gemerkt.
@MainActor
final class GameBarController {
    private var panel: NSPanel?
    private var session: GameSession?
    private var monitors: [Any] = []
    private var moveObserver: NSObjectProtocol?
    private var hideTask: Task<Void, Never>?
    private(set) var isVisible = false
    private var panelSize = NSSize(width: 1100, height: 150)
    /// Sekunden ohne Mausbewegung, bis die Leiste verschwindet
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
        // Fenster so groß wie die Leiste (plus Platz für Hinweise darüber) – der Rest des Bildschirms bleibt klickbar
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
        // Beim Start kurz zeigen, damit man weiß, dass es sie gibt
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

    /// PS-Taste: Leiste ein-/ausblenden (Spiel pausiert, solange sie per Controller offen ist).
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
            // Auf dem Bildschirm zeigen, auf dem gerade gespielt wird (dort ist die Maus)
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

    /// Position zurücksetzen (unten mittig).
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
            // Nicht ausblenden, solange die Maus auf der Leiste ist, ein Menü offen ist oder der Controller sie bedient
            if self.session?.hovering == true || self.session?.focus != nil {
                self.scheduleHide(after: 1.0)
            } else {
                self.hide()
            }
        }
    }

    private func mouseMoved() {
        guard panel != nil else { return }
        // Per Controller geöffnet: bleibt, bis der Controller sie schließt
        if session?.focus != nil { return }
        show(autoHideAfter: idleDelay)
        updateMouseThrough()
    }

    /// Das Fenster ist größer als die Leiste (Platz für Hinweise und Schatten). Klicks nimmt es nur an,
    /// wenn die Maus auf der Leiste ist – sonst gehen sie an die Fenster darunter
    /// (z. B. an den „Beenden“-Knopf im Hauptfenster).
    private func updateMouseThrough() {
        guard let panel else { return }
        guard isVisible else { panel.ignoresMouseEvents = true; return }
        guard let content = session?.contentFrame, !content.isEmpty else { panel.ignoresMouseEvents = false; return }
        // SwiftUI-Koordinaten haben den Ursprung oben links, Bildschirmkoordinaten unten links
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
        // immer vollständig sichtbar
        origin.x = min(max(origin.x, frame.minX), frame.maxX - panelSize.width)
        origin.y = min(max(origin.y, frame.minY), frame.maxY - panelSize.height)
        panel.setFrame(NSRect(origin: origin, size: panelSize), display: true)
    }
}

/// Gastgeber der Spielleiste: Klicks wirken sofort, auch wenn RetroSlim gerade nicht aktiv ist.
final class GameBarHostingView: NSHostingView<GameBarView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Fläche, an der man ein Fenster ziehen kann (Griff der Spielleiste).
struct WindowDragHandle: NSViewRepresentable {
    final class HandleView: NSView {
        override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    }
    func makeNSView(context: Context) -> HandleView { HandleView() }
    func updateNSView(_ nsView: HandleView, context: Context) {}
}
