import AppKit
import SwiftUI

/// Scrolling and clicking for the controller focus, done on the AppKit views below SwiftUI
/// (SwiftUI scroll views are NSScrollViews on macOS). Rects come in SwiftUI's global space (top-left origin).
@MainActor
enum PageScroller {
    /// The launcher window (set by `MainWindowReader`)
    static weak var mainWindow: NSWindow?
    private static var window: NSWindow? { mainWindow ?? NSApp.mainWindow }

    /// SwiftUI global rect → window coordinates (bottom-left origin).
    private static func windowRect(_ rect: CGRect, in content: NSView) -> NSRect {
        NSRect(x: rect.minX, y: content.bounds.height - rect.maxY, width: rect.width, height: rect.height)
    }

    /// Scroll views from the innermost outwards at a point of the window.
    private static func scrollViews(at point: NSPoint, in window: NSWindow) -> [NSScrollView] {
        guard let content = window.contentView else { return [] }
        let inSuper: NSPoint = content.superview?.convert(point, from: nil) ?? point
        guard let hit = content.hitTest(inSuper) else { return [] }
        var list: [NSScrollView] = []
        var view: NSView? = hit
        while let v = view {
            if let s = v as? NSScrollView, s.documentView != nil { list.append(s) }
            view = v.superview
        }
        return list
    }

    private static func clampedCenter(_ r: NSRect, _ content: NSView) -> NSPoint {
        let b = content.bounds.insetBy(dx: 12, dy: 12)
        return NSPoint(x: min(max(r.midX, b.minX), b.maxX), y: min(max(r.midY, b.minY), b.maxY))
    }

    /// Scrolls every scroll view around the element so it is fully visible (rows sideways, page up/down).
    static func reveal(_ rect: CGRect) {
        guard let window, let content = window.contentView else { return }
        let r = windowRect(rect, in: content)
        for sv in scrollViews(at: clampedCenter(r, content), in: window) {
            guard let doc = sv.documentView else { continue }
            let target: NSRect = doc.convert(r, from: nil).insetBy(dx: -36, dy: -80)
            let clip = sv.contentView
            let b = clip.bounds
            var o = b.origin
            let docSize = doc.frame.size
            if docSize.width > b.width + 1 {
                if target.minX < b.minX { o.x = target.minX } else if target.maxX > b.maxX { o.x = target.maxX - b.width }
                o.x = min(max(o.x, 0), docSize.width - b.width)
            }
            if docSize.height > b.height + 1 {
                if target.minY < b.minY { o.y = target.minY } else if target.maxY > b.maxY { o.y = target.maxY - b.height }
                o.y = min(max(o.y, 0), docSize.height - b.height)
            }
            guard o != b.origin else { continue }
            animate(sv, to: o)
        }
    }

    /// No element in that direction on screen: scroll the innermost matching scroll view a good step.
    static func nudge(at rect: CGRect, direction: NavEvent) {
        guard let window, let content = window.contentView else { return }
        let r = windowRect(rect, in: content)
        let horizontal: Bool = direction == .left || direction == .right
        for sv in scrollViews(at: clampedCenter(r, content), in: window) {
            guard let doc = sv.documentView else { continue }
            let clip = sv.contentView
            let b = clip.bounds
            let canScroll: Bool = horizontal ? doc.frame.width > b.width + 1 : doc.frame.height > b.height + 1
            guard canScroll else { continue }
            var o = b.origin
            if horizontal {
                o.x += (direction == .right ? 1 : -1) * b.width * 0.6
                o.x = min(max(o.x, 0), doc.frame.width - b.width)
            } else {
                let down: Bool = direction == .down
                let step: CGFloat = b.height * 0.6 * (doc.isFlipped == down ? 1 : -1)
                o.y = min(max(o.y + step, 0), doc.frame.height - b.height)
            }
            guard o != b.origin else { continue }
            animate(sv, to: o)
            return
        }
        // The element sits outside any scroll area (e.g. a button bar under an article): scroll the page in the middle
        if !horizontal { scroll(direction == .down ? 300 : -300) }
    }

    /// Scrolls the page under the window centre (pages without focusable elements).
    static func scroll(_ dy: CGFloat) {
        guard dy != 0, let window, let content = window.contentView else { return }
        let point = NSPoint(x: content.bounds.midX + 120, y: content.bounds.midY)
        for sv in scrollViews(at: point, in: window) {
            guard let doc = sv.documentView, doc.frame.height > sv.contentView.bounds.height + 1 else { continue }
            let clip = sv.contentView
            var o = clip.bounds.origin
            o.y = min(max(doc.isFlipped ? o.y + dy : o.y - dy, 0), doc.frame.height - clip.bounds.height)
            animate(sv, to: o)
            return
        }
    }

    /// Scrolls the page (outermost vertical scroll view right of the sidebar) back to the top.
    static func scrollToTop() {
        guard let window, let content = window.contentView else { return }
        let point = NSPoint(x: content.bounds.midX + 150, y: content.bounds.midY)
        let vertical = scrollViews(at: point, in: window).filter { sv in
            guard let doc = sv.documentView else { return false }
            return doc.frame.height > sv.contentView.bounds.height + 1
        }
        guard let sv = vertical.last, let doc = sv.documentView else { return }
        let inset: CGFloat = sv.contentView.contentInsets.top
        let top: CGFloat = doc.isFlipped ? -inset : doc.frame.height - sv.contentView.bounds.height + inset
        animate(sv, to: NSPoint(x: sv.contentView.bounds.origin.x, y: top))
    }

    private static func animate(_ sv: NSScrollView, to origin: NSPoint) {
        let clip = sv.contentView
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.22
            context.allowsImplicitAnimation = true
            clip.animator().setBoundsOrigin(origin)
        } completionHandler: {
            sv.reflectScrolledClipView(clip)
        }
    }

    /// Clicks the centre of an element (Cross on a button, a card, a chip …) without moving the mouse.
    static func click(_ rect: CGRect) {
        guard let window, let content = window.contentView else { return }
        let r = windowRect(rect, in: content)
        let p = NSPoint(x: r.midX, y: r.midY)
        let time: TimeInterval = ProcessInfo.processInfo.systemUptime
        for type in [NSEvent.EventType.leftMouseDown, NSEvent.EventType.leftMouseUp] {
            if let event = NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: time,
                                              windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                              clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0) {
                window.sendEvent(event)
            }
        }
    }
}

/// Remembers the launcher window for the controller focus and lets the page colour run under the
/// title bar (otherwise full screen shows a black strip above the content).
struct MainWindowReader: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { Self.adopt(view.window) }
        return view
    }
    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async { Self.adopt(nsView.window) }
    }

    @MainActor private static func adopt(_ window: NSWindow?) {
        guard let window else { return }
        if PageScroller.mainWindow == nil {
            PageScroller.mainWindow = window
            moveToBuiltInScreenIfAsked(window)
        }
        window.titlebarAppearsTransparent = true
        window.styleMask.insert(.fullSizeContentView)
        window.titlebarSeparatorStyle = .none
        window.backgroundColor = NSColor(Theme.page)
    }

    @MainActor private static func moveToBuiltInScreenIfAsked(_ window: NSWindow) { BuiltInScreenPin.move(window) }
}

/// Test launches (environment `RETROSLIM_SCREEN=builtin`) keep every app window (main window, Settings,
/// game bar, panels) on the Mac's built-in display, so an external monitor stays free. Normal launches keep
/// the remembered positions.
@MainActor enum BuiltInScreenPin {
    static let isActive: Bool = ProcessInfo.processInfo.environment["RETROSLIM_SCREEN"] == "builtin"
    private static var observers: [NSObjectProtocol] = []

    static func install() {
        guard isActive, observers.isEmpty else { return }
        let names: [Notification.Name] = [NSWindow.didBecomeKeyNotification, NSWindow.didBecomeMainNotification,
                                          NSWindow.didChangeScreenNotification]
        observers = names.map { name in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { note in
                guard let window = note.object as? NSWindow else { return }
                MainActor.assumeIsolated { move(window) }
            }
        }
        for window in NSApp.windows where window.isVisible { move(window) }
    }

    static var builtInScreen: NSScreen? {
        NSScreen.screens.first { screen in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return false }
            return CGDisplayIsBuiltin(CGDirectDisplayID(number.uint32Value)) != 0
        }
    }

    /// The built-in screen during test launches, otherwise the given screen.
    static func preferred(_ screen: NSScreen?) -> NSScreen? { isActive ? (builtInScreen ?? screen) : screen }

    /// Screen of RetroSlim's own frontmost window – where a game starts. `NSScreen.main` follows the key window,
    /// which may be a panel, the curtain or nothing at all (then macOS reports the other display).
    static var appScreen: NSScreen? { preferred(appWindow?.screen ?? NSScreen.main) }

    /// RetroSlim's own frontmost normal window (not the curtain, a panel or the game bar).
    static var appWindow: NSWindow? {
        NSApp.orderedWindows.first { $0.isVisible && $0.level == .normal && $0.styleMask.contains(.titled) && !($0 is NSPanel) }
    }

    static func move(_ window: NSWindow) {
        guard isActive, let screen = builtInScreen, window.screen != screen,
              !window.styleMask.contains(.fullScreen) else { return }
        let area = screen.visibleFrame
        var frame = window.frame
        frame.size.width = min(frame.width, area.width - 40)
        frame.size.height = min(frame.height, area.height - 40)
        frame.origin = NSPoint(x: area.midX - frame.width / 2, y: area.midY - frame.height / 2)
        window.setFrame(frame, display: true)
    }
}
