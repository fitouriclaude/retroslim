import AppKit
import Observation
import SwiftUI

/// In-window popups (instead of sheets): a click next to the popup closes it,
/// a subtle X sits top right. `RootView` shows them above the whole window.
@MainActor @Observable
final class PopupCenter {
    private(set) var content: AnyView?
    /// Changes with every new popup (for transitions)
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

    /// Closes only if the open popup belongs to this owner.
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
    /// Closes the popup the view is currently in.
    var closePopup: () -> Void {
        get { self[ClosePopupKey.self] }
        set { self[ClosePopupKey.self] = newValue }
    }
}

extension View {
    /// Like `.sheet(item:)`, but as a popup above the whole window.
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
            // Already set before the page appears (e.g. article from the teaser on the home page)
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

/// Dimmed background + popup in the middle. Click next to it or Esc closes.
struct PopupContainer<Content: View>: View {
    let close: () -> Void
    @ViewBuilder var content: Content
    @State private var watcher = OutsideClickWatcher()

    var body: some View {
        ZStack {
            // AppKit surface: reliably visible and clickable above the whole window
            PopupBackdrop(onClick: close)
                .ignoresSafeArea()
            content
                .environment(\.closePopup, close)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(alignment: .topTrailing) {
                    PopupCloseButton(action: close).padding(14)
                }
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(0.08), lineWidth: 0.5))
                // Invisible AppKit surface exactly below the popup: “inside/outside” is checked against it
                .background(PopupFrameAnchor(watcher: watcher))
                .shadow(color: .black.opacity(0.35), radius: 40, y: 18)
                .padding(28)
                .transition(.scale(scale: 0.97).combined(with: .opacity))
        }
        .onAppear { watcher.start(close: close) }
        .onDisappear { watcher.stop() }
    }
}

/// Catches clicks next to the popup (the SwiftUI surface above the NavigationSplitView doesn't get them reliably):
/// a click outside the popup frame closes it and is swallowed. Title bar and other windows stay untouched.
@MainActor
final class OutsideClickWatcher {
    /// AppKit view with exactly the popup's frame
    weak var anchor: NSView?
    private var monitor: Any?

    func start(close: @escaping () -> Void) {
        stop()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            MainActor.assumeIsolated { () -> NSEvent? in
                guard let self, let anchor = self.anchor, let window = anchor.window,
                      event.window === window else { return event }
                // Don't touch the title bar (traffic lights, toolbar)
                if event.locationInWindow.y > window.contentLayoutRect.maxY { return event }
                // Click inside the popup: pass it on normally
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

/// Registers its NSView with the watcher; takes no clicks itself.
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

/// Subtle close X: semi-transparent circle, stronger on hover.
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
        .help("Close (Esc)")
    }
}

/// Dimmed surface behind a popup – catches clicks so the page behind triggers nothing.
private struct PopupBackdrop: NSViewRepresentable {
    let onClick: () -> Void

    final class BackdropView: NSView {
        var onClick: () -> Void = {}
        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            // Blur the page behind softly and darken it clearly – the focus is on the popup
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
        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
        // Only catch clicks (trigger nothing behind). Closing goes through OutsideClickWatcher –
        // so a click on an image area in the popup that takes no clicks itself doesn't close the popup.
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
