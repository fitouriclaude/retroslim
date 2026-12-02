import AppKit
import SwiftUI

/// Zeigt die Spielleiste als schwebendes Fenster über dem Spiel – auch im Vollbild.
/// Sie erscheint beim Start kurz, danach wenn die Maus an den unteren Bildschirmrand geht oder die PS-Taste gedrückt wird.
@MainActor
final class GameBarController {
    private var panel: NSPanel?
    private var session: GameSession?
    private var mouseMonitor: Any?
    private var hideTask: Task<Void, Never>?
    private(set) var isVisible = false
    private let panelSize = NSSize(width: 1100, height: 150)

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
        panel.isMovableByWindowBackground = false
        panel.alphaValue = 0
        panel.ignoresMouseEvents = true
        let host = NSHostingView(rootView: GameBarView(session: session))
        host.frame = NSRect(origin: .zero, size: panelSize)
        panel.contentView = host
        self.panel = panel
        position()
        panel.orderFrontRegardless()

        mouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] _ in
            Task { @MainActor in self?.mouseMoved() }
        }
        // Beim Start kurz zeigen, damit man weiß, dass es sie gibt
        show(autoHideAfter: 4)
    }

    func detach() {
        hideTask?.cancel()
        if let mouseMonitor { NSEvent.removeMonitor(mouseMonitor) }
        mouseMonitor = nil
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
        position()
        if !isVisible {
            isVisible = true
            panel.ignoresMouseEvents = false
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.25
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
            context.duration = 0.35
            panel.animator().alphaValue = 0
        }
    }

    private func scheduleHide(after seconds: Double?) {
        hideTask?.cancel()
        guard let seconds else { return }
        hideTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, let self else { return }
            // Nicht ausblenden, solange die Maus auf der Leiste ist oder der Controller sie bedient
            if self.session?.hovering == true || self.session?.focus != nil {
                self.scheduleHide(after: 1.5)
            } else {
                self.hide()
            }
        }
    }

    private func mouseMoved() {
        guard panel != nil else { return }
        let location = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(location) }) ?? NSScreen.main else { return }
        if location.y - screen.frame.minY < 90 {
            show(autoHideAfter: 2.5)
        }
    }

    private func position() {
        guard let panel, let screen = NSScreen.main else { return }
        let frame = screen.frame
        let origin = NSPoint(x: frame.midX - panelSize.width / 2, y: frame.minY + 8)
        panel.setFrame(NSRect(origin: origin, size: panelSize), display: true)
    }
}
