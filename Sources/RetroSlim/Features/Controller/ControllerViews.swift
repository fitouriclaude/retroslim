import SwiftUI

// MARK: - Controller management (Settings window and controller settings page)

/// Connected controllers with type, battery and player number, identify and button test, plus layout options.
struct ControllerManagementView: View {
    @Environment(ControllerManager.self) private var controller
    var large = false
    @State private var nintendoA = ControllerManager.nintendoConfirmA
    @State private var speed = ControllerManager.stickSpeed
    @State private var haptics = ControllerManager.navHaptics

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if controller.pads.isEmpty {
                HStack(spacing: 14) {
                    Image(systemName: "gamecontroller").font(.system(size: 26, weight: .light)).foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("No controller connected").font(.system(size: 15, weight: .semibold))
                        Text("Supported: PlayStation 4/5, Xbox One/Series, Switch Pro and Joy-Con, MFi, 8BitDo and most USB/Bluetooth gamepads. Pair in System Settings → Bluetooth or plug in via USB – everything else is automatic.")
                            .font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            ForEach(controller.pads) { pad in
                PadCard(pad: pad, glyphs: glyphs(for: pad), large: large)
            }
            options
        }
    }

    private func glyphs(for pad: PadInfo) -> PadGlyphs {
        pad.family == controller.family ? controller.glyphs : .fallback(pad.family)
    }

    private var options: some View {
        VStack(alignment: .leading, spacing: 12) {
            OptionRow(title: "Nintendo layout", detail: "On Nintendo controllers the button labeled A confirms and B goes back – like on the Switch.",
                      isOn: nintendoA, large: large) {
                nintendoA.toggle()
                ControllerManager.nintendoConfirmA = nintendoA
                controller.reattachAll()
            }
            OptionRow(title: "Vibrate when moving", detail: "A light tick on controllers with rumble while you move through the menus.",
                      isOn: haptics, large: large) {
                haptics.toggle()
                ControllerManager.navHaptics = haptics
            }
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Stick speed").font(.system(size: large ? 15 : 13, weight: .semibold))
                    Text("How far you tilt the stick and how quickly holding repeats.").font(.system(size: 12)).foregroundStyle(.secondary)
                }
                Spacer()
                ForEach(0..<3, id: \.self) { i in
                    Button { speed = i; ControllerManager.stickSpeed = i } label: {
                        Text(["Precise", "Normal", "Fast"][i])
                            .font(.system(size: 12.5, weight: .semibold))
                            .padding(.horizontal, 12).padding(.vertical, 7)
                            .foregroundStyle(speed == i ? Theme.onAccent : Color.primary)
                            .background(speed == i ? Theme.accent : Color.primary.opacity(0.07), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .controllerFocusable(radius: 999)
                }
            }
            .padding(large ? 16 : 12)
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }
}

private struct OptionRow: View {
    let title: String
    let detail: String
    let isOn: Bool
    let large: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: large ? 15 : 13, weight: .semibold))
                    Text(detail).font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                ZStack(alignment: isOn ? .trailing : .leading) {
                    Capsule().fill(isOn ? Theme.accent : Color.primary.opacity(0.15)).frame(width: 46, height: 28)
                    Circle().fill(Color.white).frame(width: 22, height: 22).padding(3)
                }
                .animation(.spring(response: 0.25, dampingFraction: 0.8), value: isOn)
            }
            .padding(large ? 16 : 12)
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .controllerFocusable(radius: 14)
    }
}

private struct PadCard: View {
    @Environment(ControllerManager.self) private var controller
    let pad: PadInfo
    let glyphs: PadGlyphs
    let large: Bool

    var body: some View {
        HStack(spacing: 16) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.accent.opacity(0.15))
                Image(systemName: pad.family.icon).font(.system(size: 24, weight: .semibold)).foregroundStyle(Theme.accent)
            }
            .frame(width: 56, height: 56)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(pad.name).font(.system(size: large ? 17 : 14, weight: .bold))
                    Text("Player \(pad.player)").font(.system(size: 10.5, weight: .bold))
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(Theme.accent.opacity(0.18), in: Capsule())
                        .foregroundStyle(Theme.accent)
                }
                Text("\(pad.family.label) · \(pad.kind) · configured automatically")
                    .font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                HStack(spacing: 10) {
                    glyph(glyphs.confirm, "Select")
                    glyph(glyphs.back, "Back")
                    glyph(glyphs.play, "Play")
                    glyph(glyphs.favorite, "Favorite")
                    glyph(glyphs.menu, "Search")
                }
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if let level = pad.battery, level > 0 {
                Label("\(Int((level * 100).rounded())) %", systemImage: batterySymbol(level))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(level < 0.2 && !pad.charging ? Color.red : Color.secondary)
            }
            if !pad.viaHID {
                Button { controller.rumble(pad.id) } label: { Label("Identify", systemImage: "dot.radiowaves.left.and.right") }
                    .buttonStyle(PillButtonStyle(prominent: false))
                    .help("Rumbles and flashes the light of this controller")
            }
            Button { controller.startTest() } label: { Label("Test buttons", systemImage: "hand.tap") }
                .buttonStyle(PillButtonStyle(prominent: false))
        }
        .padding(large ? 18 : 14)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func glyph(_ symbol: String, _ text: String) -> some View {
        HStack(spacing: 4) { Image(systemName: symbol).font(.system(size: 13, weight: .semibold)); Text(text) }
    }

    private func batterySymbol(_ level: Float) -> String {
        if pad.charging { return "battery.100percent.bolt" }
        switch level {
        case ..<0.15: return "battery.0percent"
        case ..<0.4: return "battery.25percent"
        case ..<0.65: return "battery.50percent"
        case ..<0.9: return "battery.75percent"
        default: return "battery.100percent"
        }
    }
}

// MARK: - Button test

/// Live view of every button, trigger and stick – ends with the home button or Circle/B twice.
struct ControllerTester: View {
    @Environment(ControllerManager.self) private var controller

    var body: some View {
        ZStack {
            Color.black.opacity(0.6).ignoresSafeArea()
            VStack(spacing: 22) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Button test").font(.system(size: 26, weight: .bold))
                        Text("Press any button. End with \(controller.glyphs.homeLabel) or press \(controller.glyphs.backLabel) twice.")
                            .font(.system(size: 13)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Done") { controller.testing = false }
                        .buttonStyle(PillButtonStyle())
                }
                HStack(spacing: 28) {
                    ForEach(controller.testSticks.keys.sorted(), id: \.self) { name in
                        stick(name, controller.testSticks[name] ?? .zero)
                    }
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 112), spacing: 12)], spacing: 12) {
                    ForEach(controller.testOrder, id: \.self) { key in
                        button(key, controller.testState[key] ?? 0)
                    }
                }
            }
            .padding(30)
            .frame(maxWidth: 820)
            .background(RoundedRectangle(cornerRadius: 28, style: .continuous).fill(.ultraThickMaterial))
            .environment(\.colorScheme, .dark)
        }
    }

    private func button(_ key: String, _ value: Float) -> some View {
        let on: Bool = value > 0.1
        let isSymbol: Bool = NSImage(systemSymbolName: key, accessibilityDescription: nil) != nil
        return VStack(spacing: 6) {
            if isSymbol {
                Image(systemName: key).font(.system(size: 26, weight: .semibold))
            } else {
                Text(key.replacingOccurrences(of: "Button ", with: "")).font(.system(size: 13, weight: .bold)).lineLimit(1).minimumScaleFactor(0.6)
            }
            ProgressView(value: Double(max(0, min(value, 1)))).tint(Theme.accent).frame(width: 70)
        }
        .frame(maxWidth: .infinity, minHeight: 78)
        .foregroundStyle(on ? Theme.onAccent : Color.white)
        .background(on ? Theme.accent : Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .animation(.easeOut(duration: 0.08), value: on)
    }

    private func stick(_ name: String, _ p: CGPoint) -> some View {
        VStack(spacing: 8) {
            ZStack {
                Circle().strokeBorder(Color.white.opacity(0.25), lineWidth: 2)
                Circle().fill(Theme.accent).frame(width: 18, height: 18)
                    .offset(x: p.x * 44, y: -p.y * 44)
            }
            .frame(width: 110, height: 110)
            Text(name).font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
        }
    }
}
