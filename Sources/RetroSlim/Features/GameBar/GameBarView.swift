import AppKit
import SwiftUI

/// Floating Dock: a slim glass bar of icon buttons (names as tooltips), the slot shelf with preview images
/// folds out above it for saving and loading.
struct GameBarView: View {
    @Bindable var session: GameSession
    /// Space below the bar for its shadow; the window reaches this far below the bar's resting spot.
    static let shadowRoom: CGFloat = 40

    var body: some View {
        VStack(spacing: 10) {
            if let toast = session.toast {
                Text(toast)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(.ultraThinMaterial, in: Capsule())
                    .environment(\.colorScheme, .dark)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            if let mode = session.shelf {
                SlotShelf(session: session, mode: mode)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            bar
        }
        .background(GeometryReader { proxy in
            Color.clear
                .onAppear { session.contentFrame = proxy.frame(in: .global) }
                .onChange(of: proxy.frame(in: .global)) { _, frame in session.contentFrame = frame }
        })
        // Room for the drop shadow (radius 20, 16 down) – with less, the window cut it off, visible on bright games
        .padding(.horizontal, 30)
        .padding(.top, 14)
        .padding(.bottom, Self.shadowRoom)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: session.toast)
        .animation(.spring(response: 0.3, dampingFraction: 0.86), value: session.shelf)
        .environment(\.colorScheme, .dark)
        .environment(session)
    }

    private var bar: some View {
        HStack(spacing: 4) {
            // Handle for moving
            Image(systemName: "grip.vertical")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white.opacity(0.35))
                .frame(width: 14, height: 46)
                .contentShape(Rectangle())
                .barHint("Drag to move the bar", alignment: .topLeading)
            VStack(alignment: .leading, spacing: 1) {
                Text(session.game.title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(session.canControl ? "\(session.system.name) · Slot \(session.slot)" : session.emulatorName)
                    .font(.system(size: 12))
                    .foregroundStyle(Color(red: 0.73, green: 0.71, blue: 0.79))
                    .lineLimit(1)
            }
            .frame(maxWidth: 170, alignment: .leading)
            .padding(.leading, 4)
            .padding(.trailing, 8)

            if session.canControl {
                separator
                // Like any player: rewind left, pause/play in the middle, fast forward right
                if session.canRewind {
                    SpoolButton(kind: .rewind, symbol: "backward.fill", label: "Rewind",
                                hint: "Rewind – click: 1 frame, hold: spool")
                }
                BarButton(symbol: session.paused ? "play.fill" : "pause.fill", label: session.paused ? "Resume" : "Pause",
                          focused: isFocused("Pause"), action: { session.togglePause() })
                SpoolButton(kind: .forward, symbol: "forward.fill", label: "Fast forward",
                            hint: "Forward – click: 1 frame, hold: spool", focused: isFocused("Fast forward"))
                separator
                BarButton(symbol: "square.and.arrow.down", label: "Save …", hint: "Save – pick a slot", active: session.shelf == .save,
                          focused: isFocused("Save"), action: { session.toggleShelf(.save) })
                BarButton(symbol: "clock.arrow.circlepath", label: "Load …", hint: "Load – pick a slot", active: session.shelf == .load,
                          focused: isFocused("Load"), action: { session.toggleShelf(.load) })
                BarButton(symbol: "camera", label: "Screenshot", action: { session.screenshot() })
                if !session.cheats.isEmpty { cheatMenu }
                separator
                shaderMenu
                factorMenu
                BarButton(symbol: "arrow.up.left.and.arrow.down.right", label: "Fullscreen",
                          focused: isFocused("Fullscreen"), action: { session.toggleFullscreen() })
                volume
                moreMenu
            } else {
                separator
                Text(session.barHint ?? "Controls go straight to the emulator · Share + Options quits")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
            }

            separator

            BarButton(symbol: "xmark", label: "Quit", hint: "Quit game", danger: true, focused: isFocused("Quit"), action: { session.quit() })
        }
        .padding(7)
        .background(VisualEffect().clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous)))
        .background(Color(red: 0.07, green: 0.07, blue: 0.094).opacity(0.45), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.08), lineWidth: 1))
        .shadow(color: .black.opacity(0.5), radius: 20, y: 16)
        // Like VLC: drag the bar anywhere by any spot (the position is remembered). The window follows the mouse
        // itself – window drags from a background panel over another app's fullscreen didn't move it.
        .gesture(DragGesture(minimumDistance: 3)
            .onChanged { session.onBarDrag(false, $0.translation) }
            .onEnded { session.onBarDrag(true, $0.translation) })
        .onHover { session.hovering = $0 }
        .fixedSize()
    }

    private var separator: some View {
        Rectangle().fill(.white.opacity(0.12)).frame(width: 1, height: 26).padding(.horizontal, 4)
    }

    private func isFocused(_ name: String) -> Bool {
        guard let focus = session.focus else { return false }
        let actions = session.controllerActions
        return actions.indices.contains(focus) && actions[focus].0 == name
    }

    private var slotStepper: some View {
        HStack(spacing: 0) {
            Button { session.changeSlot(-1) } label: { Image(systemName: "chevron.left").frame(width: 16, height: 30) }
            Text("\(session.slot)").font(.system(size: 13, weight: .semibold).monospacedDigit()).frame(width: 14)
            Button { session.changeSlot(1) } label: { Image(systemName: "chevron.right").frame(width: 16, height: 30) }
        }
        .buttonStyle(.plain)
        .font(.system(size: 10, weight: .bold))
        .foregroundStyle(.secondary)
        .barHint("Disk")
    }

    private var cheatMenu: some View {
        Menu {
            // Active ones first, then by category in submenus (keeps long lists manageable)
            let active = session.cheats.filter { session.enabledCheats.contains($0.index) }
            if !active.isEmpty {
                Section("Active") {
                    ForEach(active) { cheat in cheatButton(cheat) }
                }
            }
            if session.cheats.count <= 15 {
                Section("Cheats – checked = active") {
                    ForEach(session.cheats) { cheat in cheatButton(cheat) }
                }
            } else {
                let grouped = Dictionary(grouping: session.cheats, by: \.category)
                Section("By category") {
                    ForEach(CheatCategory.allCases.filter { grouped[$0] != nil }) { category in
                        let items = grouped[category] ?? []
                        Menu {
                            ForEach(items) { cheat in cheatButton(cheat) }
                        } label: {
                            Label(cheatGroupTitle(category, items), systemImage: category.icon)
                        }
                    }
                }
            }
            if !session.enabledCheats.isEmpty {
                Divider()
                Button("Turn off all cheats") { session.disableAllCheats() }
            }
        } label: {
            BarLabel(symbol: "wand.and.stars", label: "Cheats", active: !session.enabledCheats.isEmpty,
                     badge: session.enabledCheats.isEmpty ? nil : "\(session.enabledCheats.count)")
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .barHint("Cheats – on and off in game", highlight: true)
    }

    private func cheatGroupTitle(_ category: CheatCategory, _ items: [CheatEntry]) -> String {
        let on: Int = items.filter { session.enabledCheats.contains($0.index) }.count
        let base: String = category.label + " (" + String(items.count)
        return on > 0 ? base + ", " + String(on) + " active)" : base + ")"
    }

    private func cheatButton(_ cheat: CheatEntry) -> some View {
        Button {
            session.toggleCheat(cheat)
        } label: {
            if session.enabledCheats.contains(cheat.index) {
                Label(cheat.title, systemImage: "checkmark")
            } else {
                Text(cheat.title)
            }
        }
    }

    private var moreMenu: some View {
        Menu {
            Button { session.toggleFPS() } label: {
                Label(session.fpsVisible ? "Hide FPS" : "Show FPS", systemImage: "speedometer")
            }
            Divider()
            Button { session.reset() } label: { Label("Restart game (reset)", systemImage: "arrow.counterclockwise") }
            Button { session.openMenu() } label: { Label("Open RetroArch menu", systemImage: "slider.horizontal.3") }
        } label: {
            BarLabel(symbol: "ellipsis.circle", label: "More")
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .barHint("More – FPS, reset, RetroArch menu", highlight: true)
    }

    private var shaderMenu: some View {
        Menu {
            ForEach(ShaderPreset.Kind.allCases, id: \.self) { kind in
                let presets = ShaderPreset.all.filter { $0.group == kind && $0.isInstalled }
                if !presets.isEmpty {
                    Section(kind.rawValue) {
                        ForEach(presets) { preset in
                            Button {
                                session.setShader(preset)
                            } label: {
                                if preset.id == session.shaderID {
                                    Label(preset.name, systemImage: "checkmark")
                                } else {
                                    Text(preset.name)
                                }
                            }
                        }
                    }
                }
            }
        } label: {
            BarLabel(symbol: "tv", label: "Shader")
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .barHint("Shader – \(ShaderPreset.find(session.shaderID)?.name ?? "Off")", highlight: true)
    }

    private var factorMenu: some View {
        Menu {
            Section("Internal resolution (briefly restarts the game)") {
                ForEach(1...6, id: \.self) { value in
                    Button {
                        session.setFactor(value)
                    } label: {
                        if value == session.factor {
                            Label(value == 1 ? "Original" : "\(value)× · approx. \(480 * value)p", systemImage: "checkmark")
                        } else {
                            Text(value == 1 ? "Original" : "\(value)× · approx. \(480 * value)p")
                        }
                    }
                }
            }
        } label: {
            BarLabel(symbol: "square.resize", label: "Resolution", badge: "\(session.factor)×")
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .barHint("Resolution – sharper picture, briefly restarts", highlight: true)
    }

    private var volume: some View {
        HStack(spacing: 6) {
            Button { session.toggleMute() } label: {
                Image(systemName: session.muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .font(.system(size: 13))
                    .frame(width: 24, height: 46)
            }
            .buttonStyle(.plain)
            .barHint(session.muted ? "Sound on" : "Mute")
            // Same scale as RetroArch's volume bar (linear gain); moving it while muted brings the sound back
            Slider(value: $session.volumeGain, in: GameSession.quietestGain...1)
                .controlSize(.mini)
                .frame(width: 72)
                .opacity(session.muted ? 0.45 : 1)
                .barHint(session.muted ? "Volume – muted" : "Volume – \(Int(session.volumeGain * 100 + 0.001)) %")
        }
        .padding(.horizontal, 4)
    }
}

/// Icon of a dock button; the name goes to the tooltip. A small badge carries a value (2×, active cheats).
struct BarLabel: View {
    let symbol: String
    let label: String
    var active = false
    var tint: Color = .white
    var badge: String? = nil

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 16, weight: .medium))
            .foregroundStyle(active ? Theme.accent2 : tint)
            .frame(width: 46, height: 46)
            .overlay(alignment: .topTrailing) {
                if let badge {
                    Text(badge)
                        .font(.system(size: 9, weight: .bold).monospacedDigit())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 4)
                        .frame(minWidth: 15, minHeight: 15)
                        .background(active ? Theme.accent : Color.white.opacity(0.22), in: Capsule())
                        .offset(x: -2, y: 7)
                }
            }
            .contentShape(Rectangle())
            .accessibilityLabel(label)
    }
}

/// ⏪ / ⏩: spools while pressed, stops on release.
struct SpoolButton: View {
    let kind: GameSession.Spool
    let symbol: String
    let label: String
    let hint: String
    var focused = false
    @Environment(GameSession.self) private var session: GameSession?

    var body: some View {
        let lit = session?.hint == hint || focused
        let held = session?.spooling == kind || (kind == .forward && session?.fastForward == true)
        BarLabel(symbol: symbol, label: label, active: held)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(held ? 0.16 : (lit ? 0.1 : 0))))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.accent.opacity(focused ? 1 : 0), lineWidth: 2))
            .contentShape(Rectangle())
            // a press, not a drag: the bar's own drag needs 3 pt, this one takes the mouse from the first point
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { _ in session?.startSpool(kind) }
                .onEnded { _ in session?.stopSpool() })
            .animation(.easeOut(duration: 0.12), value: lit)
            .barHint(hint)
    }
}

struct BarButton: View {
    let symbol: String
    let label: String
    /// Short description above the button on hover (default: the label)
    var hint: String? = nil
    var active = false
    var tint: Color = .white
    var danger = false
    var focused = false
    let action: () -> Void
    @Environment(GameSession.self) private var session: GameSession?

    var body: some View {
        let lit: Bool = session?.hint == (hint ?? label) || focused
        Button(action: action) {
            BarLabel(symbol: symbol, label: label, active: active, tint: danger && lit ? Color(red: 1, green: 0.7, blue: 0.75) : tint)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(danger && lit ? Color(red: 0.94, green: 0.34, blue: 0.42).opacity(0.18)
                              : .white.opacity(lit ? 0.1 : (active ? 0.06 : 0)))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Theme.accent.opacity(focused ? 1 : 0), lineWidth: 2)
                )
        }
        .buttonStyle(.plain)
        .animation(.easeOut(duration: 0.12), value: lit)
        .barHint(hint ?? label)
    }
}

/// Dock-style name above a bar control on hover. Native tooltips don't help here: macOS only shows them for the
/// active app, and while a game runs that's the emulator. `highlight`: the hover background of the menu buttons.
struct BarHint: ViewModifier {
    let text: String
    var highlight = false
    /// .topLeading at the bar's left end – centered, the label would reach past the window
    var alignment: Alignment = .top
    @Environment(GameSession.self) private var session: GameSession?

    func body(content: Content) -> some View {
        let hovering: Bool = session?.hint == text
        return content
            .background {
                if highlight {
                    RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(hovering ? 0.1 : 0))
                }
            }
            .overlay(alignment: alignment) {
                if hovering {
                    Text(text)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Color(red: 0.07, green: 0.07, blue: 0.094).opacity(0.92), in: Capsule())
                        .overlay(Capsule().strokeBorder(.white.opacity(0.12), lineWidth: 1))
                        .offset(y: -38)
                        .transition(.opacity)
                        .allowsHitTesting(false)
                }
            }
            .onHover { inside in
                withAnimation(.easeOut(duration: 0.12)) {
                    if inside { session?.hint = text } else if session?.hint == text { session?.hint = nil }
                }
            }
    }
}

extension View {
    func barHint(_ text: String, highlight: Bool = false, alignment: Alignment = .top) -> some View {
        modifier(BarHint(text: text, highlight: highlight, alignment: alignment))
    }
}

/// Save slots with RetroArch's preview images, folded out above the dock.
struct SlotShelf: View {
    @Bindable var session: GameSession
    let mode: GameSession.Shelf

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(mode == .save ? "Save to which slot?" : "Load which slot?")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white.opacity(0.7))
                .padding(.leading, 2)
            HStack(spacing: 10) {
                ForEach(GameSession.shelfSlots, id: \.self) { number in
                    SlotCard(number: number, state: session.states[number], current: number == session.slot, mode: mode) {
                        session.useSlot(number)
                    }
                }
            }
        }
        .padding(12)
        .background(VisualEffect().clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous)))
        .background(Color(red: 0.07, green: 0.07, blue: 0.094).opacity(0.45), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(0.08), lineWidth: 1))
        .shadow(color: .black.opacity(0.5), radius: 20, y: 16)
        .onExitCommand { session.shelf = nil }
        .fixedSize()
    }
}

private struct SlotCard: View {
    let number: Int
    let state: StateThumb?
    let current: Bool
    let mode: GameSession.Shelf
    let action: () -> Void
    @State private var hovering = false

    private var subtitle: String {
        guard let state else { return mode == .save ? "Save here" : "Empty" }
        return state.date.formatted(.relative(presentation: .named))
    }

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                ZStack {
                    Color(red: 0.098, green: 0.098, blue: 0.133)
                    if let image = state?.image {
                        Image(nsImage: image).resizable().interpolation(.none).aspectRatio(contentMode: .fill)
                    } else {
                        Image(systemName: state == nil ? "plus" : "photo")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(.white.opacity(0.25))
                    }
                }
                .frame(width: 140, height: 79)
                .clipped()
                .opacity(state == nil && mode == .load ? 0.4 : 1)
                VStack(alignment: .leading, spacing: 1) {
                    Text(number == 0 ? "Quick slot" : "Slot \(number)")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.white)
                    Text(subtitle)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color(red: 0.73, green: 0.71, blue: 0.79))
                        .lineLimit(1)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
            }
            .frame(width: 140, alignment: .leading)
            .background(Color(red: 0.05, green: 0.05, blue: 0.07))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(hovering ? Theme.accent : (current ? Theme.accent.opacity(0.45) : Color(red: 0.165, green: 0.165, blue: 0.21)),
                                  lineWidth: hovering ? 2 : 1)
            )
        }
        .buttonStyle(.plain)
        .disabled(mode == .load && state == nil)
        .onHover { hovering = $0 }
        .help(mode == .save ? (state == nil ? "Save here" : "Overwrite this slot") : "Load this slot")
    }
}

/// Real macOS blur (like Control Center).
struct VisualEffect: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}
