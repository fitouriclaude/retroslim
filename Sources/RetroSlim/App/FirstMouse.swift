import AppKit
import ObjectiveC

/// Klicks in ein inaktives Fenster (Hauptfenster oder Spielleiste) sofort auslösen,
/// statt das Fenster beim ersten Klick nur zu aktivieren.
/// SwiftUI-Ansichten lehnen den „ersten Klick“ ab; vor der Zustellung des Klicks
/// wird deshalb die getroffene SwiftUI-Klasse einmalig auf acceptsFirstMouse = true gestellt.
@MainActor
enum FirstMouse {
    private static var monitor: Any?
    private static var patched = Set<ObjectIdentifier>()

    static func install() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { event in
            MainActor.assumeIsolated {
                if let window = event.window, !window.isKeyWindow || !NSApp.isActive,
                   let root = window.contentView?.superview ?? window.contentView,
                   let hit = root.hitTest(event.locationInWindow) {
                    patch(type(of: hit))
                }
            }
            return event
        }
    }

    /// Nur SwiftUI-eigene Klassen anpassen (z. B. NSHostingView<…>), keine AppKit-Steuerelemente.
    static func patch(_ cls: AnyClass) {
        let id = ObjectIdentifier(cls)
        guard !patched.contains(id) else { return }
        patched.insert(id)
        let name = NSStringFromClass(cls)
        guard name.contains("SwiftUI") || name.contains("Hosting") else { return }
        let selector = #selector(NSView.acceptsFirstMouse(for:))
        guard let method = class_getInstanceMethod(cls, selector) else { return }
        let block: @convention(block) (NSView, NSEvent?) -> Bool = { _, _ in true }
        class_replaceMethod(cls, selector, imp_implementationWithBlock(block), method_getTypeEncoding(method))
    }
}
