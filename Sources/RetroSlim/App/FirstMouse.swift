import AppKit
import ObjectiveC

/// Clicks into an inactive window (main window or game bar) act immediately
/// instead of only activating the window on the first click.
/// SwiftUI views refuse the “first mouse”; so before the click is delivered,
/// the hit SwiftUI class is switched to acceptsFirstMouse = true once.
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

    /// Only adjust SwiftUI's own classes (e.g. NSHostingView<…>), no AppKit controls.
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
