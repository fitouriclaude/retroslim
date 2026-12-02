import AppKit
import SwiftUI

/// Schwebende, halbtransparente Spielleiste (wie die Steuerung in QuickTime).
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
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: session.toast)
        .environment(\.colorScheme, .dark)
    }

    private var bar: some View {
        HStack(spacing: 6) {
            // Griff zum Verschieben 
            Image(systemName: "grip.vertical")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white.opacity(0.45))
                .frame(width: 18, height: 38)
                .overlay(WindowDragHandle())
                .help("Leiste verschieben")
            // Spiel
            HStack(spacing: 10) {
                SystemLogoPanel(system: session.system, radius: 7, padding: 4)
                    .frame(width: 58, height: 34)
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
                BarButton(symbol: session.paused ? "play.fill" : "pause.fill", label: session.paused ? "Weiter" : "Pause",
                          focused: isFocused("Pause"), action: { session.togglePause() })
                BarButton(symbol: "square.and.arrow.down", label: "Speichern", focused: isFocused("Speichern"), action: { session.saveState() })
                BarButton(symbol: "clock.arrow.circlepath", label: "Laden", focused: isFocused("Laden"), action: { session.loadState() })
                slotStepper
                BarButton(symbol: "forward.fill", label: "Vorspulen", active: session.fastForward,
                          focused: isFocused("Vorspulen"), action: { session.toggleFastForward() })

                separator

                shaderMenu
                factorMenu
                volume
                BarButton(symbol: "speedometer", label: "FPS", active: session.fpsVisible, action: { session.toggleFPS() })
                BarButton(symbol: "camera", label: "Foto", action: { session.screenshot() })

                separator

                BarButton(symbol: "arrow.up.left.and.arrow.down.right", label: "Vollbild",
                          focused: isFocused("Vollbild"), action: { session.toggleFullscreen() })
                Menu {
                    Button("Spiel neu starten (Reset)") { session.reset() }
                    Button("RetroArch-Menü öffnen") { session.openMenu() }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 15, weight: .semibold))
                        .frame(width: 34, height: 34)
                        .contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Mehr")
            } else {
                Text("Steuerung direkt im Emulator · Share + Options beendet")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
            }

            BarButton(symbol: "xmark", label: "Beenden", tint: .red, focused: isFocused("Beenden"), action: { session.quit() })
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
        .help("Speicherplatz")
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
        .help("Shader: \(ShaderPreset.find(session.shaderID)?.name ?? "Aus")")
    }

    private var factorMenu: some View {
        Menu {
            Section("Interne Auflösung (startet das Spiel kurz neu)") {
                ForEach(1...6, id: \.self) { value in
                    Button {
                        session.setFactor(value)
                    } label: {
                        if value == session.factor {
                            Label(value == 1 ? "Original" : "\(value)× · ca. \(480 * value)p", systemImage: "checkmark")
                        } else {
                            Text(value == 1 ? "Original" : "\(value)× · ca. \(480 * value)p")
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
        .help("Auflösung")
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
        .help("Lautstärke")
    }
}

/// Symbol mit kurzer Beschriftung darunter.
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

/// Echte macOS-Unschärfe (wie das Kontrollzentrum).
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
