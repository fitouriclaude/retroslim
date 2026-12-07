import AppKit
import Observation
import SwiftUI

/// Spatial controller focus like on a TV (tvOS/Steam Big Picture): every focusable element reports its
/// frame; a direction picks the nearest element that way. Off-screen targets are scrolled into view.
/// Cross = select (a click on the element, or its own action), Triangle/Square = secondary actions.
@MainActor @Observable
final class FocusEngine {
    static let shared = FocusEngine()

    enum Zone { case content, sidebar }

    struct Item {
        var frame: CGRect
        var layer: Int
        var zone: Zone
        var primary: (() -> Void)?
        var secondary: (() -> Void)?
        var favorite: (() -> Void)?
    }

    /// Focused element (game tiles use the game ID)
    var focusedID: String?
    /// Controller/keyboard navigation is in use → focus rings and button hints are shown
    var active = false

    @ObservationIgnored private var items: [String: Item] = [:]
    @ObservationIgnored private var lastContentID: String?
    @ObservationIgnored private var retry: Task<Void, Never>?
    @ObservationIgnored private var monitor: Any?

    private init() {
        // Mouse or trackpad in use again → hide the controller focus
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .scrollWheel]) { event in
            MainActor.assumeIsolated {
                let engine = FocusEngine.shared
                if engine.active { engine.active = false; engine.focusedID = nil }
            }
            return event
        }
    }

    // MARK: Registry

    func register(_ id: String, _ item: Item) { items[id] = item }
    func remove(_ id: String) {
        items[id] = nil
    }

    private var topLayer: Int { items.values.map(\.layer).max() ?? 0 }

    private var candidates: [(String, Item)] {
        let top = topLayer
        return items.filter { $0.value.layer == top && $0.value.frame.width > 4 && $0.value.frame.height > 4 }.map { ($0.key, $0.value) }
    }

    // MARK: Navigation

    func move(_ direction: NavEvent) {
        active = true
        let list = candidates
        guard !list.isEmpty else { PageScroller.scroll(direction == .up ? -260 : (direction == .down ? 260 : 0)); return }
        guard let id = focusedID, let current = items[id], current.layer == topLayer else {
            focusInitial(list)
            return
        }
        if let next = Self.best(from: current.frame, direction: direction, in: list.filter { $0.0 != id }) {
            focus(next.0)
            return
        }
        // Nothing that way on screen: scroll a bit (lazy rows/grids load more) and try once more
        PageScroller.nudge(at: current.frame, direction: direction)
        retry?.cancel()
        retry = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 220_000_000)
            guard !Task.isCancelled, let id = self.focusedID, let current = self.items[id] else { return }
            if let next = Self.best(from: current.frame, direction: direction, in: self.candidates.filter { $0.0 != id }) {
                self.focus(next.0)
            }
        }
    }

    private func focusInitial(_ list: [(String, Item)]) {
        if let last = lastContentID, list.contains(where: { $0.0 == last }) { focus(last); return }
        let content = list.filter { $0.1.zone == .content && $0.1.frame.maxY > 0 }
        let pool = content.isEmpty ? list : content
        let first = pool.min { a, b in
            (a.1.frame.minY * 3 + a.1.frame.minX) < (b.1.frame.minY * 3 + b.1.frame.minX)
        }
        if let first { focus(first.0) }
    }

    func focus(_ id: String) {
        focusedID = id
        guard let item = items[id] else { return }
        if item.zone == .content { lastContentID = id }
        PageScroller.reveal(item.frame)
    }

    /// Focus the sidebar entry of the current page (Circle on a page).
    func focusSidebar(_ id: String) {
        active = true
        if items[id] != nil { focus(id) }
    }

    /// Nearest element in a direction: distance along the direction plus a penalty for being off-axis
    /// (elements in the same row/column win).
    nonisolated static func best(from rect: CGRect, direction: NavEvent, in list: [(String, Item)]) -> (String, Item)? {
        var bestScore = CGFloat.greatestFiniteMagnitude
        var winner: (String, Item)?
        for entry in list {
            let r = entry.1.frame
            let along: CGFloat
            let gap: CGFloat
            let across: CGFloat
            let overlap: Bool
            switch direction {
            case .right:
                along = r.midX - rect.midX; gap = r.minX - rect.maxX
                across = abs(r.midY - rect.midY); overlap = r.minY < rect.maxY && r.maxY > rect.minY
            case .left:
                along = rect.midX - r.midX; gap = rect.minX - r.maxX
                across = abs(r.midY - rect.midY); overlap = r.minY < rect.maxY && r.maxY > rect.minY
            case .down:
                along = r.midY - rect.midY; gap = r.minY - rect.maxY
                across = abs(r.midX - rect.midX); overlap = r.minX < rect.maxX && r.maxX > rect.minX
            case .up:
                along = rect.midY - r.midY; gap = rect.minY - r.maxY
                across = abs(r.midX - rect.midX); overlap = r.minX < rect.maxX && r.maxX > rect.minX
            default: return nil
            }
            guard along > 8 else { continue }
            let score: CGFloat = max(gap, 0) + across * (overlap ? 0.6 : 2.2) + (overlap ? 0 : 120)
            if score < bestScore { bestScore = score; winner = entry }
        }
        return winner
    }

    // MARK: Actions

    func activate() {
        active = true
        guard let id = focusedID, let item = items[id] else { move(.down); return }
        if let primary = item.primary { primary() } else { PageScroller.click(item.frame) }
    }

    /// Returns false if the focused element has no secondary action.
    @discardableResult
    func secondary() -> Bool {
        guard let id = focusedID, let action = items[id]?.secondary else { return false }
        action()
        return true
    }

    @discardableResult
    func favorite() -> Bool {
        guard let id = focusedID, let action = items[id]?.favorite else { return false }
        action()
        return true
    }
}

// MARK: - Modifier

private struct FocusLayerKey: EnvironmentKey { static let defaultValue = 0 }
private struct FocusEnabledKey: EnvironmentKey { static let defaultValue = false }
private struct FocusIDOverrideKey: EnvironmentKey { static let defaultValue: String? = nil }
private struct HaloLitKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// The element sits in the focus/hover glow – its text should turn white.
    var haloLit: Bool {
        get { self[HaloLitKey.self] }
        set { self[HaloLitKey.self] = newValue }
    }
}

extension EnvironmentValues {
    /// Popups and the game page lie above the page: only the top layer can be focused.
    var focusLayer: Int {
        get { self[FocusLayerKey.self] }
        set { self[FocusLayerKey.self] = newValue }
    }
    /// Fixed focus ID for a styled button (e.g. the Play button of the game page)
    var focusIDOverride: String? {
        get { self[FocusIDOverrideKey.self] }
        set { self[FocusIDOverrideKey.self] = newValue }
    }
    /// Only the main window takes part (not Settings or the game bar).
    var controllerFocusEnabled: Bool {
        get { self[FocusEnabledKey.self] }
        set { self[FocusEnabledKey.self] = newValue }
    }
}

private struct ControllerFocusModifier: ViewModifier {
    @Environment(\.focusLayer) private var layer
    @Environment(\.controllerFocusEnabled) private var enabled
    let id: String?
    let radius: CGFloat
    let ring: Bool
    let zone: FocusEngine.Zone
    let primary: (() -> Void)?
    let secondary: (() -> Void)?
    let favorite: (() -> Void)?
    @State private var autoID = UUID().uuidString
    @State private var hovering = false

    func body(content: Content) -> some View {
        let key: String = id ?? autoID
        let engine = FocusEngine.shared
        let focused: Bool = engine.active && engine.focusedID == key
        let showHover: Bool = hovering && !Theme.calm   // LayLow v3: no pink glow on hover
        let lit: Bool = ring && (focused || showHover)
        content
            // Text turns white inside the glow (for contrast): sidebar rows directly, other views read `haloLit`
            .modifier(SidebarTint(enabled: zone == .sidebar, lit: lit))
            .environment(\.haloLit, lit)
            .background {
                if ring && (focused || showHover) { FocusHalo(radius: radius, strong: focused) }
            }
            .onHover { hovering = $0 }
            .scaleEffect(focused && ring ? 1.03 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.8), value: focused)
            .background {
                if enabled {
                    GeometryReader { geo in
                        let frame: CGRect = geo.frame(in: .global)
                        Color.clear
                            .onAppear { report(key, frame) }
                            .onChange(of: frame) { _, new in report(key, new) }
                            .onChange(of: layer) { report(key, frame) }
                            .onDisappear { FocusEngine.shared.remove(key) }
                    }
                }
            }
    }

    private func report(_ key: String, _ frame: CGRect) {
        FocusEngine.shared.register(key, FocusEngine.Item(frame: frame, layer: layer, zone: zone,
                                                          primary: primary, secondary: secondary, favorite: favorite))
    }
}

/// Sidebar rows have no colour of their own: white inside the glow, otherwise the normal primary colour.
/// `enabled` never changes for a view, so the view keeps its identity.
private struct SidebarTint: ViewModifier {
    let enabled: Bool
    let lit: Bool

    func body(content: Content) -> some View {
        if enabled {
            content.foregroundStyle(lit ? AnyShapeStyle(Color.white) : AnyShapeStyle(HierarchicalShapeStyle.primary))
        } else {
            content
        }
    }
}

/// Focus/hover marker: a soft pink glow behind the element that follows its shape
/// (concentric corners, capsule for pills) – stronger for the controller focus, light on mouse hover.
private struct FocusHalo: View {
    let radius: CGFloat
    let strong: Bool
    private let gap: CGFloat = 5
    static var pink: Color { Theme.calm ? Theme.accent : Color(red: 1.0, green: 0.45, blue: 0.82) }

    var body: some View {
        Group {
            if radius >= 100 {
                halo(Capsule(style: .continuous))
            } else {
                halo(RoundedRectangle(cornerRadius: radius + gap, style: .continuous))
            }
        }
        .padding(-gap)
        .allowsHitTesting(false)
        .transition(.opacity)
    }

    private func halo<S: InsettableShape>(_ shape: S) -> some View {
        shape.fill(Self.pink.opacity(strong ? 0.2 : 0.11))
            .overlay(shape.strokeBorder(Self.pink.opacity(strong ? 0.35 : 0), lineWidth: 1))
            .shadow(color: Self.pink.opacity(strong ? 0.55 : 0.3), radius: strong ? 16 : 10)
    }
}

extension View {
    /// Makes the view reachable with the controller (spatial focus). Without `primary`, Cross clicks it.
    func controllerFocusable(id: String? = nil, radius: CGFloat = 12, ring: Bool = true, zone: FocusEngine.Zone = .content,
                             primary: (() -> Void)? = nil, secondary: (() -> Void)? = nil, favorite: (() -> Void)? = nil) -> some View {
        modifier(ControllerFocusModifier(id: id, radius: radius, ring: ring, zone: zone,
                                         primary: primary, secondary: secondary, favorite: favorite))
    }
}

// MARK: - Button hints

/// Bottom bar with the controller buttons – only while the controller is in use.
struct ControllerHintBar: View {
    let onPage: Bool
    let glyphs: PadGlyphs

    var body: some View {
        HStack(spacing: 22) {
            hint(glyphs.confirm, "Select")
            hint(glyphs.back, onPage ? "Back" : "Menu")
            hint(glyphs.play, "Play")
            hint(glyphs.favorite, "Favorite")
            hint(glyphs.menu, "Search")
            hint(glyphs.previous, onPage ? "Tabs" : "Pages")
        }
        .font(.system(size: 12.5, weight: .semibold))
        .foregroundStyle(.white)
        .padding(.horizontal, 20).padding(.vertical, 10)
        .background(Color.black.opacity(0.72), in: Capsule())
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
        .shadow(color: Color.black.opacity(0.3), radius: 12, y: 4)
        .allowsHitTesting(false)
    }

    private func hint(_ symbol: String, _ text: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 13, weight: .bold))
            Text(text)
        }
    }
}
