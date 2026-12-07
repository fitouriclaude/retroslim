import AppKit
import SwiftUI

/// Sidebar entry of LayLow v2: own look instead of the system selection (no blue while pressed, no grey when active).
/// Hover: soft light; pressed: a bit stronger and slightly smaller; active: accent glow with a fine accent border.
struct SideRow: View {
    let title: String
    var icon: String? = nil
    var badge: Int? = nil
    var active = false
    var strong = false
    /// Small arcade-style tag on the right (e.g. “PLAY”); also tints the icon in the accent colour
    var tag: String? = nil
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if let icon {
                    SidebarIcon(name: icon)
                        .font(.system(size: 13.5, weight: .medium))
                        .frame(width: 20, alignment: .center)
                        .foregroundStyle(active || tag != nil ? Theme.accent : Theme.text.opacity(0.82))
                        .rotationEffect(.degrees(tag != nil && hovering ? 180 : 0))
                        .animation(.spring(response: 0.35, dampingFraction: 0.6), value: hovering)
                }
                Text(title)
                    .font(.system(size: strong ? 14 : 13.5, weight: (strong || active) ? .semibold : .regular, design: Theme.fontDesign))
                    .foregroundStyle(Theme.text.opacity(enabled ? 1 : 0.4))
                    .lineLimit(1)
                Spacer(minLength: 6)
                if let tag {
                    Text(tag)
                        .font(.system(size: 9.5, weight: .black, design: .monospaced))
                        .foregroundStyle(Theme.onAccent)
                        .padding(.horizontal, 6).padding(.vertical, 2.5)
                        .background(LinearGradient(colors: [Theme.accent, Theme.accent2], startPoint: .leading, endPoint: .trailing),
                                    in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                        .opacity(enabled ? 1 : 0.4)
                }
                if let badge, badge > 0 {
                    Text(badge.formatted())
                        .font(.system(size: 11, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(active ? Theme.text.opacity(0.8) : Theme.secondaryText)
                }
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: 31, maxHeight: 31, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(SideRowStyle(active: active, hovering: hovering && enabled))
        .onHover { hovering = $0 }
    }
}

struct SideRowStyle: ButtonStyle {
    let active: Bool
    let hovering: Bool

    func makeBody(configuration: Configuration) -> some View {
        let pressed: Bool = configuration.isPressed
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        return configuration.label
            .background {
                shape
                    .fill(fill(pressed: pressed))
                    .overlay {
                        if active { shape.strokeBorder(Theme.accent.opacity(0.38), lineWidth: 1) }
                    }
                    .shadow(color: active && !Theme.calm ? Theme.accent.opacity(0.25) : .clear, radius: 10, y: 2)
            }
            .scaleEffect(pressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.14), value: pressed)
            .animation(.easeOut(duration: 0.18), value: hovering)
            .animation(.easeOut(duration: 0.2), value: active)
    }

    private func fill(pressed: Bool) -> AnyShapeStyle {
        if active {
            let a: Double = Theme.calm ? (pressed ? 0.24 : (hovering ? 0.2 : 0.16)) : (pressed ? 0.36 : (hovering ? 0.3 : 0.26))
            return AnyShapeStyle(LinearGradient(colors: [Theme.accent.opacity(a), Theme.accent2.opacity(a * 0.45)],
                                                startPoint: .leading, endPoint: .trailing))
        }
        if pressed { return AnyShapeStyle(Color.white.opacity(0.12)) }
        if hovering { return AnyShapeStyle(Color.white.opacity(0.065)) }
        return AnyShapeStyle(Color.clear)
    }
}

/// Header pager: arrows, thin bars that fill up while a game is shown (pauses on hover), counter.
struct HeroPager: View {
    @Binding var index: Int
    var paused: Bool
    let count: Int
    var interval: Double = 10
    /// Called this many seconds before the automatic switch (the header box says goodbye with a spin).
    var farewellLead: Double = 1.2
    var onFarewell: (() -> Void)? = nil
    @State private var progress: Double = 0
    @State private var farewellFired = false

    var body: some View {
        HStack(spacing: 14) {
            arrow("chevron.left") { go(index - 1) }
            HStack(spacing: 6) {
                ForEach(0..<count, id: \.self) { i in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Theme.text.opacity(0.18))
                        Capsule().fill(Theme.accent).frame(width: 26 * share(i))
                    }
                    .frame(width: 26, height: 3)
                    .contentShape(Rectangle().inset(by: -8))
                    .onTapGesture { go(i) }
                }
            }
            arrow("chevron.right") { go(index + 1) }
            Text("\(index + 1) / \(count)")
                .font(Theme.font(12, .semibold))
                .monospacedDigit()
                .foregroundStyle(Theme.secondaryText)
        }
        .onChange(of: index) { withAnimation(nil) { progress = 0 }; farewellFired = false }
        .task(id: count) {
            while !Task.isCancelled {
                // Two steps per second; the bar glides between them (20 view updates per second cost real CPU)
                try? await Task.sleep(for: .milliseconds(400))
                if Task.isCancelled { break }
                // once the goodbye spin has started, the switch follows – no pause in between
                if (paused && !farewellFired) || count < 2 { continue }
                withAnimation(.linear(duration: 0.4)) { progress += 0.4 / interval }
                if !farewellFired, progress >= 1 - farewellLead / interval {
                    farewellFired = true
                    onFarewell?()
                }
                if progress >= 1 { go(index + 1) }
            }
        }
    }

    private func share(_ i: Int) -> CGFloat {
        if i < index { return 1 }
        if i == index { return CGFloat(min(progress, 1)) }
        return 0
    }

    private func go(_ i: Int) {
        guard count > 0 else { return }
        progress = 0
        withAnimation(.easeInOut(duration: 0.5)) { index = (i + count) % count }
    }

    private func arrow(_ symbol: String, action: @escaping () -> Void) -> some View {
        PagerArrow(symbol: symbol, action: action)
    }
}

private struct PagerArrow: View {
    let symbol: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(Theme.text.opacity(0.9))
                .frame(width: 30, height: 30)
                .background(Color.white.opacity(hovering ? 0.16 : 0.08), in: Circle())
                .overlay(Circle().strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
                .contentShape(Circle())
        }
        .buttonStyle(PagerArrowStyle())
        .scaleEffect(hovering ? 1.06 : 1)
        .animation(.easeOut(duration: 0.15), value: hovering)
        .onHover { hovering = $0 }
    }
}

private struct PagerArrowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// SF Symbol, or the peace hand (“peace”) for Free games: the system symbol if this macOS has one, else the ✌ glyph.
struct SidebarIcon: View {
    let name: String
    private static let peaceSymbol: String? = ["hand.peace", "hand.peace.fill"].first { NSImage(systemSymbolName: $0, accessibilityDescription: nil) != nil }

    var body: some View {
        if name == "peace" {
            if let symbol = Self.peaceSymbol {
                Image(systemName: symbol)
            } else {
                Text("\u{270C}\u{FE0E}").font(.system(size: 17, weight: .regular)).offset(y: -0.5)
            }
        } else {
            Image(systemName: name)
        }
    }
}
