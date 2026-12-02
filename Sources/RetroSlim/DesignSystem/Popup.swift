import AppKit
import Observation
import SwiftUI

/// Fenster-interne Popups (statt Sheets): Ein Klick neben das Popup schließt es,
/// oben rechts sitzt ein dezentes X. Angezeigt werden sie von `RootView` über dem ganzen Fenster.
@MainActor @Observable
final class PopupCenter {
    private(set) var content: AnyView?
    /// Wechselt mit jedem neuen Popup (für Übergänge)
    private(set) var token = UUID()
    @ObservationIgnored private var onClose: (() -> Void)?
    @ObservationIgnored private var owner: UUID?

    var isOpen: Bool { content != nil }

    func present(_ view: AnyView, owner: UUID? = nil, onClose: (() -> Void)? = nil) {
        let previous = self.onClose
        self.onClose = nil
        self.owner = nil
        previous?()
        content = view
        self.owner = owner
        self.onClose = onClose
        token = UUID()
    }

    /// Schließt nur, wenn das offene Popup diesem Besitzer gehört.
    func close(owner: UUID) {
        if self.owner == owner { close() }
    }

    func close() {
        guard content != nil else { return }
        content = nil
        owner = nil
        let callback = onClose
        onClose = nil
        callback?()
    }
}

private struct ClosePopupKey: EnvironmentKey {
    static let defaultValue: () -> Void = {}
}

extension EnvironmentValues {
    /// Schließt das Popup, in dem die Ansicht gerade steht.
    var closePopup: () -> Void {
        get { self[ClosePopupKey.self] }
        set { self[ClosePopupKey.self] = newValue }
    }
}

extension View {
    /// Wie `.sheet(item:)`, aber als Popup über dem ganzen Fenster.
    func popup<Item: Identifiable, Popup: View>(item: Binding<Item?>, @ViewBuilder content: @escaping (Item) -> Popup) -> some View {
        modifier(PopupItemModifier(item: item, makeContent: content))
    }
}

private struct PopupItemModifier<Item: Identifiable, Popup: View>: ViewModifier {
    @Environment(PopupCenter.self) private var center
    @Binding var item: Item?
    let makeContent: (Item) -> Popup
    @State private var owner = UUID()

    func body(content: Content) -> some View {
        content
            .onChange(of: item?.id) { update() }
            // Schon gesetzt, bevor die Seite erscheint (z. B. Artikel aus dem Teaser auf der Startseite)
            .onAppear { if item != nil { update() } }
    }

    private func update() {
        if let item {
            let binding = $item
            center.present(AnyView(makeContent(item)), owner: owner, onClose: { binding.wrappedValue = nil })
        } else {
            center.close(owner: owner)
        }
    }
}

/// Abgedunkelter Hintergrund + Popup in der Mitte. Klick daneben oder Esc schließt.
struct PopupContainer<Content: View>: View {
    let close: () -> Void
    @ViewBuilder var content: Content
    @State private var watcher = OutsideClickWatcher()

    var body: some View {
        ZStack {
            // AppKit-Fläche: zuverlässig sichtbar und klickbar über der ganzen Fensterfläche
            PopupBackdrop(onClick: close)
                .ignoresSafeArea()
            content
                .environment(\.closePopup, close)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(alignment: .topTrailing) {
                    PopupCloseButton(action: close).padding(14)
                }
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(0.08), lineWidth: 0.5))
                // Unsichtbare AppKit-Fläche genau unter dem Popup: daran wird „innen/außen“ exakt geprüft
                .background(PopupFrameAnchor(watcher: watcher))
                .shadow(color: .black.opacity(0.35), radius: 40, y: 18)
                .padding(28)
                .transition(.scale(scale: 0.97).combined(with: .opacity))
        }
        .onAppear { watcher.start(close: close) }
        .onDisappear { watcher.stop() }
    }
}

/// Fängt Klicks neben dem Popup ab (die SwiftUI-Fläche über der NavigationSplitView bekommt sie nicht zuverlässig):
/// Klick außerhalb des Popup-Rahmens schließt und wird verschluckt. Titelleiste und andere Fenster bleiben unberührt.
@MainActor
final class OutsideClickWatcher {
    /// AppKit-Ansicht mit genau dem Rahmen des Popups
    weak var anchor: NSView?
    private var monitor: Any?

    func start(close: @escaping () -> Void) {
        stop()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            MainActor.assumeIsolated { () -> NSEvent? in
                guard let self, let anchor = self.anchor, let window = anchor.window,
                      event.window === window else { return event }
                // Titelleiste (Ampel, Werkzeugleiste) nicht anfassen
                if event.locationInWindow.y > window.contentLayoutRect.maxY { return event }
                // Klick im Popup: normal weiterreichen
                let point = anchor.convert(event.locationInWindow, from: nil)
                if anchor.bounds.contains(point) { return event }
                close()
                return nil
            }
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}

/// Merkt sich seine NSView beim Wächter; nimmt selbst keine Klicks an.
private struct PopupFrameAnchor: NSViewRepresentable {
    let watcher: OutsideClickWatcher

    final class AnchorView: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    func makeNSView(context: Context) -> AnchorView {
        let view = AnchorView()
        watcher.anchor = view
        return view
    }

    func updateNSView(_ view: AnchorView, context: Context) { watcher.anchor = view }
}

/// Dezentes Schließen-X: halbtransparenter Kreis, beim Darüberfahren kräftiger.
struct PopupCloseButton: View {
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.white.opacity(hovering ? 1 : 0.85))
                .frame(width: 28, height: 28)
                .background(.black.opacity(hovering ? 0.55 : 0.28), in: Circle())
                .overlay(Circle().strokeBorder(.white.opacity(hovering ? 0.25 : 0.12), lineWidth: 0.5))
                .scaleEffect(hovering ? 1.08 : 1)
                .animation(.easeOut(duration: 0.15), value: hovering)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut(.cancelAction)
        .onHover { hovering = $0 }
        .help("Schließen (Esc)")
    }
}

/// Abgedunkelte Fläche hinter einem Popup – fängt Klicks ab, damit die Seite dahinter nichts auslöst.
private struct PopupBackdrop: NSViewRepresentable {
    let onClick: () -> Void

    final class BackdropView: NSView {
        var onClick: () -> Void = {}
        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            // Seite dahinter weich verschwimmen lassen und deutlich abdunkeln – der Blick geht aufs Popup
            let blur = NSVisualEffectView(frame: bounds)
            blur.autoresizingMask = [.width, .height]
            blur.blendingMode = .withinWindow
            blur.material = .fullScreenUI
            blur.state = .active
            blur.appearance = NSAppearance(named: .darkAqua)
            addSubview(blur)
            let shade = NSView(frame: bounds)
            shade.autoresizingMask = [.width, .height]
            shade.wantsLayer = true
            shade.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.42).cgColor
            addSubview(shade)
        }
        required init?(coder: NSCoder) { fatalError("init(coder:) wird nicht verwendet") }
        // Klicks nur abfangen (nichts dahinter auslösen). Geschlossen wird über OutsideClickWatcher –
        // so schließt ein Klick auf eine Bildfläche im Popup, die selbst keine Klicks annimmt, das Popup nicht.
        override func mouseDown(with event: NSEvent) {}
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { frame.contains(point) ? self : nil }
    }

    func makeNSView(context: Context) -> BackdropView {
        let view = BackdropView()
        view.onClick = onClick
        return view
    }

    func updateNSView(_ view: BackdropView, context: Context) { view.onClick = onClick }
}
