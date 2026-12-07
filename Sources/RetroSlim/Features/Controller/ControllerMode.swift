import SwiftUI

// MARK: - On-screen keyboard (controller mode only)

/// Search keyboard for the couch: QWERTY keys, live results above the keys.
/// ✕ types, ◻ deletes, △ adds a space, ◯/Options close – results open with ✕, play with △.
struct ControllerKeyboard: View {
    @Environment(ControllerManager.self) private var controller
    @Binding var text: String
    let results: [Game]
    let open: (Game) -> Void
    let play: (Game) -> Void
    let close: () -> Void

    static let rows: [[String]] = [
        ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"],
        ["Q", "W", "E", "R", "T", "Y", "U", "I", "O", "P"],
        ["A", "S", "D", "F", "G", "H", "J", "K", "L", "'"],
        ["Z", "X", "C", "V", "B", "N", "M", "-", ":", "&"],
    ]

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black.opacity(0.55)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture { close() }
            panel
                .padding(.bottom, 28)
                .padding(.horizontal, 24)
                .transition(.move(edge: .bottom).combined(with: .opacity))
        }
        .onAppear {
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 250_000_000)
                FocusEngine.shared.active = true
                FocusEngine.shared.focus("kb-Q")
            }
        }
    }

    private var panel: some View {
        VStack(spacing: 20) {
            field
            if !results.isEmpty { resultRow }
            VStack(spacing: 10) {
                ForEach(Self.rows, id: \.self) { row in
                    HStack(spacing: 10) {
                        ForEach(row, id: \.self) { key in
                            KeyboardKey(id: "kb-" + key, label: key) { type(key) }
                        }
                    }
                }
                HStack(spacing: 10) {
                    KeyboardKey(id: "kb-space", label: "Space", symbol: "space", width: 290) { text.append(" ") }
                    KeyboardKey(id: "kb-delete", label: "Delete", symbol: "delete.left", width: 120) { if !text.isEmpty { text.removeLast() } }
                    KeyboardKey(id: "kb-clear", label: "Clear", symbol: "xmark.circle", width: 120) { text = "" }
                    KeyboardKey(id: "kb-done", label: "Done", symbol: "checkmark", width: 130, prominent: true) { close() }
                }
            }
            hints
        }
        .padding(26)
        .frame(maxWidth: 820)
        .background {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).fill(Theme.card.opacity(0.55)))
                .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(Color.white.opacity(0.1), lineWidth: 1))
                .shadow(color: Color.black.opacity(0.5), radius: 40, y: 18)
        }
        .environment(\.colorScheme, .dark)
    }

    private var field: some View {
        HStack(spacing: 14) {
            Image(systemName: "magnifyingglass").font(.system(size: 22, weight: .semibold)).foregroundStyle(Theme.secondaryText)
            HStack(spacing: 2) {
                Text(text.isEmpty ? "Search your games" : text)
                    .foregroundStyle(text.isEmpty ? Theme.secondaryText : Theme.text)
                    .lineLimit(1)
                BlinkingCaret()
            }
            .font(.system(size: 26, weight: .semibold))
            Spacer()
            if !text.isEmpty {
                Text(results.count == 1 ? "1 game" : "\(results.count) games")
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.secondaryText)
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 14)
        .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var resultRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 14) {
                ForEach(results) { game in
                    KeyboardResult(game: game, open: { open(game) }, play: { play(game) })
                }
            }
            .padding(.vertical, 10)
            .padding(.horizontal, 6)
        }
    }

    private var hints: some View {
        HStack(spacing: 22) {
            hint(controller.glyphs.confirm, "Type")
            hint(controller.glyphs.favorite, "Delete")
            hint(controller.glyphs.play, "Space")
            hint(controller.glyphs.back, "Close")
        }
        .font(.system(size: 12, weight: .semibold))
        .foregroundStyle(Theme.secondaryText)
    }

    private func hint(_ symbol: String, _ label: String) -> some View {
        HStack(spacing: 5) { Image(systemName: symbol).font(.system(size: 12, weight: .bold)); Text(label) }
    }

    /// Capital letter at the start of a word, otherwise lower case – titles look like titles.
    private func type(_ key: String) {
        let startOfWord: Bool = text.isEmpty || text.hasSuffix(" ")
        text.append(startOfWord ? key : key.lowercased())
    }
}

private struct BlinkingCaret: View {
    @State private var on = true
    var body: some View {
        RoundedRectangle(cornerRadius: 1.5)
            .fill(Theme.accent)
            .frame(width: 3, height: 28)
            .opacity(on ? 1 : 0)
            .onAppear {
                withAnimation(.easeInOut(duration: 0.55).repeatForever(autoreverses: true)) { on = false }
            }
    }
}

private struct KeyboardKey: View {
    let id: String
    let label: String
    var symbol: String? = nil
    var width: CGFloat = 62
    var prominent = false
    let action: () -> Void

    var body: some View {
        let focused: Bool = FocusEngine.shared.active && FocusEngine.shared.focusedID == id
        Button(action: action) {
            Group {
                if let symbol {
                    Label(label, systemImage: symbol)
                } else {
                    Text(label)
                }
            }
            .font(.system(size: symbol == nil ? 21 : 15, weight: .semibold))
            .foregroundStyle(focused || prominent ? Theme.onAccent : Theme.text)
            .frame(width: width, height: 54)
            .background(fill(focused), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
            .shadow(color: focused ? Theme.accent.opacity(0.55) : Color.clear, radius: 12, y: 4)
            .scaleEffect(focused ? 1.1 : 1)
            .animation(.spring(response: 0.22, dampingFraction: 0.7), value: focused)
        }
        .buttonStyle(.plain)
        .controllerFocusable(id: id, ring: false)
    }

    private func fill(_ focused: Bool) -> Color {
        if focused { return Theme.accent }
        return prominent ? Theme.accent.opacity(0.75) : Color.white.opacity(0.09)
    }
}

private struct KeyboardResult: View {
    let game: Game
    let open: () -> Void
    let play: () -> Void

    var body: some View {
        let focused: Bool = FocusEngine.shared.active && FocusEngine.shared.focusedID == "kbr-" + game.id
        VStack(alignment: .leading, spacing: 6) {
            CoverArt(game: game)
                .frame(width: 92, height: 122)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(focused ? Theme.accent : Color.clear, lineWidth: 3))
            Text(game.title).font(.system(size: 11.5, weight: .semibold)).lineLimit(1).frame(width: 92, alignment: .leading)
        }
        .scaleEffect(focused ? 1.08 : 1)
        .animation(.spring(response: 0.25, dampingFraction: 0.75), value: focused)
        .contentShape(Rectangle())
        .onTapGesture { open() }
        .controllerFocusable(id: "kbr-" + game.id, ring: false, primary: open, secondary: play)
    }
}

// MARK: - Settings page (controller mode)

/// The most important settings as large tiles that the controller can reach – the full settings stay in ⌘,.
struct ControllerSettingsPage: View {
    @Environment(ControllerManager.self) private var controller
    @Environment(ConfigStore.self) private var store
    @Environment(SkinManager.self) private var skins
    @Environment(LibraryStore.self) private var library
    @AppStorage(HomeSectionOrder.key) private var sectionOrder = ""
    @AppStorage("raHardcore") private var hardcore = false

    private let grid: [GridItem] = [GridItem(.adaptive(minimum: 300), spacing: 16)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 40) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(Theme.title("Settings")).font(Theme.hero(48)).tracking(-1)
                    Text("Made for the controller. Everything else is in the full settings (⌘,).")
                        .font(.system(size: 18, weight: .medium)).foregroundStyle(Theme.secondaryText)
                }
                section("Controllers") {
                    ControllerManagementView(large: true)
                }
                section("Theme") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 16)], spacing: 16) {
                        ForEach(skins.skins) { skin in
                            Button { withAnimation(.easeInOut(duration: 0.3)) { skins.select(skin) } } label: {
                                SkinPreview(skin: skin, selected: skin.id == skins.current.id)
                            }
                            .buttonStyle(.plain)
                            .controllerFocusable(id: "set-theme-" + skin.id, radius: 14)
                        }
                    }
                }
                section("Playing") {
                    LazyVGrid(columns: grid, spacing: 16) {
                        ToggleTile(title: "Start in fullscreen", detail: "Games open fullscreen right away", icon: "arrow.up.left.and.arrow.down.right",
                                   isOn: store.config.gameWindow.mode == "fullscreen") {
                            setGame { $0.mode = $0.mode == "fullscreen" ? "window" : "fullscreen" }
                        }
                        ToggleTile(title: "Game bar", detail: "Pause, save states, cheats and shaders while playing", icon: "rectangle.bottomthird.inset.filled",
                                   isOn: store.config.gameWindow.showGameBar) { setGame { $0.showGameBar.toggle() } }
                        ToggleTile(title: "Show frame rate", detail: "FPS counter in the game", icon: "speedometer",
                                   isOn: store.config.gameWindow.showFPS) { setGame { $0.showFPS.toggle() } }
                        if AchievementService.enabled {
                            ToggleTile(title: "Hardcore achievements", detail: "Count double – no save states, rewind or cheats", icon: "flame.fill",
                                       isOn: hardcore) { hardcore.toggle() }
                        }
                    }
                }
                section("Controller") {
                    LazyVGrid(columns: grid, spacing: 16) {
                        ToggleTile(title: "\(controller.glyphs.homeLabel) button quits the game", detail: "Otherwise it opens the game bar", icon: controller.glyphs.home,
                                   isOn: store.config.controller.quitWithHomeButton) {
                            store.config.controller.quitWithHomeButton.toggle(); store.save()
                        }
                        ToggleTile(title: "Menu buttons quit", detail: "Press both small buttons (Share + Options, View + Menu, − and +) together to leave a game", icon: "gamecontroller.fill",
                                   isOn: store.config.controller.quitWithShareOptions) {
                            store.config.controller.quitWithShareOptions.toggle(); store.save()
                        }
                    }
                }
                section("Home page") {
                    LazyVGrid(columns: grid, spacing: 16) {
                        ForEach(Array(HomeSectionOrder.entries(sectionOrder).enumerated()), id: \.element.id) { index, entry in
                            ToggleTile(title: entry.section.title, detail: entry.section.detail, icon: entry.section.icon, isOn: entry.visible) {
                                var list = HomeSectionOrder.entries(sectionOrder)
                                list[index].visible.toggle()
                                sectionOrder = HomeSectionOrder.encode(list)
                            }
                        }
                    }
                }
                section("Library") {
                    HStack(spacing: 14) {
                        Button { library.scan(config: store.config) } label: { Label("Rescan library", systemImage: "arrow.clockwise") }
                            .buttonStyle(PillButtonStyle(large: true))
                        SettingsLink { Label("Open all settings", systemImage: "gearshape") }
                            .buttonStyle(PillButtonStyle(prominent: false, large: true))
                    }
                }
            }
            .padding(.horizontal, 44)
            .padding(.vertical, 34)
            .frame(maxWidth: 1100, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .themePage(shared: true)
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(Theme.title(title)).font(Theme.sectionTitle)
            content()
        }
    }

    private func setGame(_ change: (inout GameWindowConfig) -> Void) {
        var game = store.config.gameWindow
        change(&game)
        store.config.game = game
        store.save()
    }
}

private struct ToggleTile: View {
    let title: String
    let detail: String
    let icon: String
    let isOn: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(isOn ? Theme.accent : Theme.secondaryText)
                    .frame(width: 34)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(Theme.font(15, .semibold))
                    Text(detail).font(Theme.font(12)).foregroundStyle(Theme.secondaryText).lineLimit(2)
                }
                Spacer(minLength: 8)
                ZStack(alignment: isOn ? .trailing : .leading) {
                    Capsule().fill(isOn ? Theme.accent : Theme.text.opacity(0.15)).frame(width: 50, height: 30)
                    Circle().fill(Color.white).frame(width: 24, height: 24).padding(3).shadow(color: Color.black.opacity(0.2), radius: 2, y: 1)
                }
                .animation(.spring(response: 0.25, dampingFraction: 0.8), value: isOn)
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 78, alignment: .leading)
            .card(radius: 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .controllerFocusable(radius: 14)
    }
}
