import AppKit
import SwiftUI

/// Floating, semi-transparent game bar (like the QuickTime controls).
struct GameBarView: View {
    @Bindable var session: GameSession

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
            bar
        }
        .background(GeometryReader { proxy in
            Color.clear
                .onAppear { session.contentFrame = proxy.frame(in: .global) }
                .onChange(of: proxy.frame(in: .global)) { _, frame in session.contentFrame = frame }
        })
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: session.toast)
        .environment(\.colorScheme, .dark)
    }

    private var bar: some View {
        HStack(spacing: 6) {
            // Handle for moving
            Image(systemName: "grip.vertical")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white.opacity(0.45))
                .frame(width: 18, height: 38)
                .overlay(WindowDragHandle())
                .help("Move bar")
            // Game
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(session.game.title)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                    Text(session.canControl ? "\(session.emulatorName) · Slot \(session.slot)" : session.emulatorName)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: 170, alignment: .leading)
            }
            .padding(.trailing, 6)

            separator

            if session.canControl {
                // Game: pause and speed
                BarGroup {
                    BarButton(symbol: session.paused ? "play.fill" : "pause.fill", label: session.paused ? "Resume" : "Pause",
                              focused: isFocused("Pause"), action: { session.togglePause() })
                    if session.canRewind {
                        BarLabel(symbol: "backward.fill", label: "Hold \(RetroArchHold.rewindLabel)", tint: Color.white.opacity(0.7))
                            .help("Rewind: hold \(RetroArchHold.rewindLabel) on the controller or R on the keyboard. Hold \(RetroArchHold.fastForwardLabel) / L to fast-forward.")
                    }
                    BarButton(symbol: "forward.fill", label: "Fast forward", active: session.fastForward,
                              focused: isFocused("Fast forward"), action: { session.toggleFastForward() })
                }
                // Save state: save, slot, load
                BarGroup {
                    BarButton(symbol: "square.and.arrow.down", label: "Save", focused: isFocused("Save"), action: { session.saveState() })
                    slotStepper
                    BarButton(symbol: "clock.arrow.circlepath", label: "Load", focused: isFocused("Load"), action: { session.loadState() })
                }
                // Cheats (only if there are any)
                if !session.cheats.isEmpty {
                    BarGroup { cheatMenu }
                }
                // Picture: shader, resolution, fullscreen
                BarGroup {
                    shaderMenu
                    factorMenu
                    BarButton(symbol: "arrow.up.left.and.arrow.down.right", label: "Fullscreen",
                              focused: isFocused("Fullscreen"), action: { session.toggleFullscreen() })
                }
                // Ton
                BarGroup { volume }
                // Rarely used things in the menu
                moreMenu
            } else {
                Text("Controls go straight to the emulator · Share + Options quits")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
            }

            separator

            BarButton(symbol: "xmark", label: "Quit", focused: isFocused("Quit"), action: { session.quit() })
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(VisualEffect().clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous)))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.white.opacity(0.12), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.35), radius: 24, y: 10)
        .onHover { session.hovering = $0 }
        .fixedSize()
    }

    private var separator: some View {
        Rectangle().fill(.white.opacity(0.14)).frame(width: 1, height: 28).padding(.horizontal, 4)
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
        .help("Disk space")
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
            BarLabel(symbol: "wand.and.stars", label: session.enabledCheats.isEmpty ? "Cheats" : "Cheats · \(session.enabledCheats.count)",
                     active: !session.enabledCheats.isEmpty)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Toggle cheats in game")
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
            Button { session.screenshot() } label: { Label("Screenshot", systemImage: "camera") }
            Button { session.toggleFPS() } label: {
                Label(session.fpsVisible ? "Hide FPS" : "Show FPS", systemImage: "speedometer")
            }
            Divider()
            Button { session.reset() } label: { Label("Restart game (reset)", systemImage: "arrow.counterclockwise") }
            Button { session.openMenu() } label: { Label("Open RetroArch menu", systemImage: "slider.horizontal.3") }
        } label: {
            BarLabel(symbol: "ellipsis.circle", label: "More")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Screenshot, FPS, reset, RetroArch menu")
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
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Shader: \(ShaderPreset.find(session.shaderID)?.name ?? "Off")")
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
            BarLabel(symbol: "square.resize", label: "\(session.factor)×")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Resolution")
    }

    private var volume: some View {
        HStack(spacing: 6) {
            Button { session.toggleMute() } label: {
                Image(systemName: session.muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .font(.system(size: 13))
                    .frame(width: 20, height: 30)
            }
            .buttonStyle(.plain)
            Slider(value: Binding(get: { session.volume }, set: { session.setVolume($0) }), in: -30...0)
                .controlSize(.mini)
                .frame(width: 80)
                .disabled(session.muted)
        }
        .padding(.horizontal, 4)
        .help("Volume")
    }
}

/// Related game bar buttons on a calm, slightly raised surface.
struct BarGroup<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        HStack(spacing: 2) { content }
            .padding(.horizontal, 3)
            .padding(.vertical, 2)
            .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
    }
}

/// Symbol with a short label below.
struct BarLabel: View {
    let symbol: String
    let label: String
    var active = false
    var tint: Color = .white

    var body: some View {
        VStack(spacing: 3) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .frame(height: 18)
            Text(label)
                .font(.system(size: 9.5, weight: .medium))
                .lineLimit(1)
        }
        .foregroundStyle(active ? Color.accentColor : tint)
        .frame(minWidth: 46, minHeight: 40)
    }
}

struct BarButton: View {
    let symbol: String
    let label: String
    var active = false
    var tint: Color = .white
    var focused = false
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            BarLabel(symbol: symbol, label: label, active: active, tint: tint)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(.white.opacity(hovering || focused ? 0.14 : 0))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.accentColor.opacity(focused ? 0.9 : 0), lineWidth: 2)
                )
                .scaleEffect(hovering ? 1.06 : 1)
                .animation(.spring(response: 0.25, dampingFraction: 0.7), value: hovering)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(label)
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
