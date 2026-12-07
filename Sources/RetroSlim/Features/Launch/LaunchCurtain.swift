import AppKit
import SwiftUI

// Seamless game start: a full-screen curtain in the app's look covers the screen from “Play” until the
// emulator's window stands still and the game runs. No window popping up, moving or resizing, no emulator
// logo – then the curtain fades and the game is simply there. Works the same for every emulator: readiness is
// read from the window server (the emulator's window has to exist and keep its size for a moment).

@MainActor @Observable
final class LaunchCurtainModel {
    var title = ""
    var system = ""
    var year = ""
    var emulator = ""
    var cover: NSImage?
    var backdrop: NSImage?
    /// 0 → 1 while the curtain opens, back to 0 when it lifts
    var shown = false
    /// The game is there – the curtain lifts (slightly different exit than a cancel)
    var lifting = false
    /// Game mode "window": a card over the app window and the game's spot instead of the whole screen
    var compact = false
    var line = LaunchCurtainModel.lines.randomElement() ?? ""

    static let lines: [String] = [
        "Blowing on the cartridge …",
        "Warming up the tubes …",
        "Inserting coin …",
        "Adjusting the rabbit ears …",
        "Rewinding the tape …",
        "Untangling the controller cable …"
    ]
}

@MainActor
final class LaunchCurtain {
    static let shared = LaunchCurtain()

    private var window: NSWindow?
    /// Dark veil over the main display while the game starts on another screen: emulators open their first,
    /// small window there (RetroArch does, before the core sets size and place) – it must not flash up.
    private var veil: NSWindow?
    private let model = LaunchCurtainModel()
    private var watch: Task<Void, Never>?
    private var shownAt = Date()
    private var onCancel: (() -> Void)?
    private var keyMonitor: Any?
    private var activationObserver: NSObjectProtocol?
    private var emulatorPid: pid_t?

    /// Curtain up before anything else happens (the cover appears as soon as it's loaded).
    /// `compactFrame`: game mode "window" – only this area (app window + the game window's spot) is covered, with a quick fade.
    func show(game: Game, system: SystemConfig?, emulator: String, on target: NSScreen? = nil, compactFrame: NSRect? = nil,
              onCancel: @escaping () -> Void) {
        watch?.cancel()
        self.onCancel = onCancel
        model.title = game.title
        model.system = system?.name ?? ""
        model.year = MetadataService.stored(for: game)?.year ?? ""
        model.emulator = emulator
        model.cover = nil
        model.backdrop = nil
        model.lifting = false
        model.line = LaunchCurtainModel.lines.randomElement() ?? ""
        shownAt = Date()

        let screen: NSScreen? = target ?? BuiltInScreenPin.appScreen ?? NSScreen.main
        let frame: NSRect = compactFrame ?? screen?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let window: NSWindow = self.window ?? makeWindow()
        model.compact = compactFrame != nil
        window.setFrame(frame, display: false)
        window.alphaValue = compactFrame == nil ? 1 : 0
        // lay the curtain out at its real size first – otherwise the fade-in animates the text in from a zero-size frame
        window.contentView?.layoutSubtreeIfNeeded()
        window.orderFrontRegardless()
        window.makeKey()
        if compactFrame != nil {
            veil?.orderOut(nil)
            NSAnimationContext.runAnimationGroup { $0.duration = 0.18; window.animator().alphaValue = 1 }
        } else {
            showVeil(besides: screen)
        }
        emulatorPid = nil
        self.window = window
        model.shown = false
        DispatchQueue.main.async { withAnimation(.easeOut(duration: 0.28)) { self.model.shown = true } }
        listenForEscape()

        if let system {
            Task { [model] in
                async let cover = CoverService.shared.artURL(for: game, system: system, kind: .boxart)
                async let snap = CoverService.shared.artURL(for: game, system: system, kind: .snap)
                if let url = await cover, let image = await ImageLoader.shared.image(url, maxPixel: 1200) {
                    withAnimation(.easeOut(duration: 0.35)) { model.cover = image }
                }
                let backdropURL: URL? = await snap
                if let url = backdropURL, let image = await ImageLoader.shared.image(url, maxPixel: 400) {
                    withAnimation(.easeOut(duration: 0.6)) { model.backdrop = image }
                } else if let cover = model.cover {
                    withAnimation(.easeOut(duration: 0.6)) { model.backdrop = cover }
                }
            }
        }
    }

    /// A line of what's happening before the emulator starts (“Unpacking · 12 MB / 40 MB”); nil = back to the joke line.
    func status(_ text: String?) {
        model.line = text ?? LaunchCurtainModel.lines.randomElement() ?? ""
    }

    /// Watches the emulator: as soon as its window has settled (and a minimum time has passed, so the
    /// curtain never just flickers), the curtain lifts. `settle` is longer for emulators that show a splash
    /// in their own window (ScummVM). Gives up after `timeout` seconds and lifts anyway.
    /// `firstFrameSettle`: emulators like RetroArch open a small placeholder window and resize it once the
    /// core is loaded. Until the window has changed once, it must stay still this long before it counts.
    func follow(pid: pid_t, settle: Double, firstFrameSettle: Double? = nil, timeout: Double = 14, onReady: @escaping () -> Void) {
        watch?.cancel()
        emulatorPid = pid
        let started = Date()
        watch = Task { [weak self] in
            var lastFrame: CGRect = .zero
            var stableSince: Date?
            var changes = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(90))
                guard let self else { return }
                let frame: CGRect? = Self.mainWindowFrame(of: pid)
                let now = Date()
                if let frame {
                    if frame == lastFrame {
                        if stableSince == nil { stableSince = now }
                    } else {
                        if lastFrame != .zero { changes += 1 }
                        lastFrame = frame
                        stableSince = nil
                    }
                }
                let needed: Double = changes == 0 ? (firstFrameSettle ?? settle) : settle
                let settled: Bool = stableSince.map { now.timeIntervalSince($0) >= needed } ?? false
                let longEnough: Bool = now.timeIntervalSince(self.shownAt) >= 1.1
                if (settled && longEnough) || now.timeIntervalSince(started) > timeout {
                    self.lift(activating: pid)
                    onReady()
                    return
                }
            }
        }
    }

    /// RetroArch: the window alone says nothing (its loading window keeps its size) – lift once the emulator answers
    /// on its command port. `then` runs at that moment (e.g. the switch to fullscreen); the curtain waits for it.
    /// Without an answer the curtain lifts after `timeout` anyway.
    func follow(pid: pid_t, timeout: Double = 40, isReady: @escaping @Sendable () async -> Bool,
                then: @escaping () async -> Void, onReady: @escaping () -> Void) {
        watch?.cancel()
        emulatorPid = pid
        let started = Date()
        watch = Task { [weak self] in
            var ready = false
            while !Task.isCancelled, Date().timeIntervalSince(started) < timeout {
                if await isReady() { ready = true; break }
                try? await Task.sleep(for: .milliseconds(120))
            }
            guard !Task.isCancelled, let self else { return }
            if ready { await then() }
            guard !Task.isCancelled else { return }
            self.lift(activating: pid)
            onReady()
        }
    }

    /// The game is there: bring it to the front, then fade the curtain.
    func lift(activating pid: pid_t?) {
        watch?.cancel()
        watch = nil
        stopListening()
        if let pid, let app = NSRunningApplication(processIdentifier: pid) {
            // Cooperative activation (macOS 14+): hand the focus over explicitly, otherwise the
            // system may refuse it and the launcher window stays above the game.
            NSApp.yieldActivation(to: app)
            app.activate()
        }
        model.lifting = true
        fade(duration: 0.5)
    }

    /// Start failed or the emulator quit right away: curtain down quickly, back to the app.
    func cancel() {
        guard window?.isVisible == true else { return }
        watch?.cancel()
        watch = nil
        stopListening()
        fade(duration: 0.25)
    }

    private func showVeil(besides screen: NSScreen?) {
        guard let primary = NSScreen.screens.first, let screen, primary != screen else {
            veil?.orderOut(nil)
            return
        }
        let veil: NSWindow = self.veil ?? {
            let w = NSWindow(contentRect: primary.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            w.level = .screenSaver
            w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            w.backgroundColor = .black
            w.hasShadow = false
            w.ignoresMouseEvents = true
            w.isReleasedWhenClosed = false
            return w
        }()
        veil.setFrame(primary.frame, display: false)
        veil.alphaValue = 0
        veil.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.12; veil.animator().alphaValue = 0.94 }
        self.veil = veil
    }

    private func fade(duration: Double) {
        if let veil, veil.isVisible {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = duration
                veil.animator().alphaValue = 0
            } completionHandler: {
                MainActor.assumeIsolated { if veil.alphaValue < 0.05 { veil.orderOut(nil) } }
            }
        }
        guard let window else { return }
        withAnimation(.easeIn(duration: duration)) { model.shown = false }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            window.animator().alphaValue = 0
        } completionHandler: {
            MainActor.assumeIsolated {
                if window.alphaValue < 0.05 { window.orderOut(nil) }
            }
        }
    }

    private func makeWindow() -> NSWindow {
        let size: NSRect = (BuiltInScreenPin.appScreen ?? NSScreen.main)?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let window = CurtainWindow(contentRect: size, styleMask: [.borderless], backing: .buffered, defer: false)
        // Above everything, including menu bar and Dock (only on the game's screen)
        window.level = .screenSaver
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.hidesOnDeactivate = false
        window.isReleasedWhenClosed = false
        window.ignoresMouseEvents = false
        window.contentView = NSHostingView(rootView: LaunchCurtainView(model: model))
        return window
    }

    /// Esc while loading: changed your mind – quit the start.
    private func listenForEscape() {
        stopListening()
        // Emulators grab focus when they start. While the curtain is up, the app keeps it,
        // so Esc still cancels; the emulator gets the focus when the curtain lifts.
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let pid: pid_t? = app?.processIdentifier
            MainActor.assumeIsolated {
                guard let pid, pid == self.emulatorPid, self.window?.isVisible == true, !self.model.lifting else { return }
                NSApp.activate()
                self.window?.makeKey()
            }
        }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == 53, let self, self.window?.isVisible == true, !self.model.lifting else { return event }
            self.onCancel?()
            self.cancel()
            return nil
        }
    }

    private func stopListening() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        if let activationObserver { NSWorkspace.shared.notificationCenter.removeObserver(activationObserver) }
        activationObserver = nil
        emulatorPid = nil
    }

    /// Largest normal window of the process that is on screen (nil while there's none worth waiting for).
    nonisolated static func mainWindowFrame(of pid: pid_t) -> CGRect? {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }
        var best: CGRect?
        for info in list {
            guard (info[kCGWindowOwnerPID as String] as? Int32) == pid,
                  (info[kCGWindowLayer as String] as? Int) == 0,
                  let bounds = info[kCGWindowBounds as String] as? [String: CGFloat] else { continue }
            let rect = CGRect(x: bounds["X"] ?? 0, y: bounds["Y"] ?? 0, width: bounds["Width"] ?? 0, height: bounds["Height"] ?? 0)
            guard rect.width >= 320, rect.height >= 200 else { continue }
            if best == nil || rect.width * rect.height > (best?.width ?? 0) * (best?.height ?? 0) { best = rect }
        }
        return best
    }
}

/// Borderless, but may take the keyboard (Esc cancels the start).
private final class CurtainWindow: NSWindow {
    override var canBecomeKey: Bool { true }
}

/// The curtain itself, “Cover Spotlight”: the cover floats on the left in its own light, title, system and a calm
/// progress line beside it; the game's screenshot (or the cover) drifts behind as a soft glow.
struct LaunchCurtainView: View {
    let model: LaunchCurtainModel
    private let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    /// The cover's slot is as wide as the widest cover: the text beside it never shifts when the cover arrives.
    private static let coverSlot: CGFloat = 400

    var body: some View {
        ZStack {
            backdrop
            HStack(alignment: .center, spacing: 56) {
                // Float and drift run on a clock, not as repeating state animations: those leaked into the
                // layout (the window gets its size in the same moment) and made the text sway and slide.
                motion(period: 6) { f in
                    cover
                        .offset(y: -8 * f)
                        .rotationEffect(.degrees(-1 * f))
                }
                .frame(width: Self.coverSlot, height: 400, alignment: .trailing)
                info
                    .transaction { $0.animation = nil }
            }
            .padding(.horizontal, 80)
            .scaleEffect((model.shown ? 1 : (model.lifting ? 1.04 : 0.97)) * (model.compact ? 0.74 : 1))
            .opacity(model.shown ? 1 : 0)
            VStack {
                Spacer()
                Text("Esc to cancel")
                    .font(Theme.font(11, .medium))
                    .foregroundStyle(.white.opacity(0.3))
                    .padding(.bottom, 34)
            }
            .opacity(model.shown ? 1 : 0)
        }
        .clipShape(RoundedRectangle(cornerRadius: model.compact ? 16 : 0, style: .continuous))
        .ignoresSafeArea()
    }

    /// 0 → 1 → 0 over `period` seconds (eased), only while the curtain is up.
    private func motion<Content: View>(period: Double, @ViewBuilder _ content: @escaping (Double) -> Content) -> some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion || !model.shown)) { context in
            let t: Double = context.date.timeIntervalSinceReferenceDate
            content(reduceMotion ? 0 : (1 - cos(t * 2 * .pi / period)) / 2)
        }
    }

    private var meta: String {
        [model.system, model.year].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private var info: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(Theme.title(model.title))
                .font(Theme.hero(46))
                .tracking(-1.1)
                .foregroundStyle(.white)
                .lineLimit(3)
                .minimumScaleFactor(0.6)
                .fixedSize(horizontal: false, vertical: true)
                .shadow(color: .black.opacity(0.5), radius: 18, y: 6)
            if !meta.isEmpty {
                Text(meta)
                    .font(Theme.font(16, .medium))
                    .foregroundStyle(Color(red: 0.72, green: 0.71, blue: 0.83))
                    .padding(.top, 10)
            }
            LaunchProgress(running: model.shown && !model.lifting)
                .frame(width: 300, height: 3)
                .padding(.top, 26)
            Text(model.line)
                .font(Theme.font(14, .medium))
                .foregroundStyle(.white.opacity(0.55))
                .padding(.top, 14)
        }
        .frame(maxWidth: 560, alignment: .leading)
    }

    private var backdrop: some View {
        ZStack {
            Theme.page.opacity(0.98)
            Color.black.opacity(0.55)
            if let image = model.backdrop {
                // Filled image inside a flexible frame: never decides the window size
                Color.clear.overlay {
                    motion(period: 16) { d in
                        Image(nsImage: image)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .blur(radius: 70)
                            .saturation(1.3)
                            .opacity(0.6)
                            .scaleEffect(1.1 + 0.15 * d)
                            .offset(x: 30 * d, y: 24 * d)
                    }
                }
                .clipped()
                .transition(.opacity)
            }
            // Light behind the cover, dark edges – the stage
            RadialGradient(colors: [Theme.accent.opacity(0.24), .clear], center: UnitPoint(x: 0.36, y: 0.48),
                           startRadius: 20, endRadius: 520)
            RadialGradient(colors: [.clear, .black.opacity(0.75)], center: .center, startRadius: 280, endRadius: 1100)
        }
    }

    @ViewBuilder
    private var cover: some View {
        let height: CGFloat = 400
        if let image = model.cover {
            let ratio: CGFloat = image.size.height > 0 ? image.size.width / image.size.height : 0.72
            let width: CGFloat = min(height * ratio, 480)
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: width, height: min(height, width / max(ratio, 0.01)))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    // Thin light edge like on a printed box
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(LinearGradient(colors: [.white.opacity(0.35), .white.opacity(0.05)],
                                                     startPoint: .top, endPoint: .bottom), lineWidth: 1)
                )
                .shadow(color: Theme.accent.opacity(0.4), radius: 50, y: 0)
                .shadow(color: .black.opacity(0.65), radius: 30, y: 26)
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
        } else {
            // Keeps the layout steady until the cover is loaded
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(.white.opacity(0.04))
                .frame(width: height * 0.72, height: height)
        }
    }
}

/// Thin line with a light running through it – indeterminate, calm, stops when the curtain lifts.
private struct LaunchProgress: View {
    let running: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: !running)) { context in
            let t: Double = context.date.timeIntervalSinceReferenceDate
            let phase: Double = (t.truncatingRemainder(dividingBy: 1.6)) / 1.6
            GeometryReader { geo in
                let width: CGFloat = geo.size.width
                let segment: CGFloat = width * 0.38
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.12))
                    Capsule()
                        .fill(LinearGradient(colors: [Theme.accent.opacity(0), Theme.accent, Theme.accent2.opacity(0)],
                                             startPoint: .leading, endPoint: .trailing))
                        .frame(width: segment)
                        .offset(x: -segment + (width + segment) * CGFloat(Ease.inOut(phase)))
                }
                .clipShape(Capsule())
            }
        }
    }
}
