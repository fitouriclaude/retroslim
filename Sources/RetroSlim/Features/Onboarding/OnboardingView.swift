import AppKit
import SwiftUI

/// How the first start was left.
enum OnboardingExit { case library, freeGames }

/// First start, design “A · One Button” (approved 7.12.): welcome → one click → honest live list → shelf.
/// Works with mouse, keyboard (Return) and controller (Cross/A on the focused button).
struct OnboardingView: View {
    @Environment(ConfigStore.self) private var store
    @Environment(LibraryStore.self) private var library
    @Environment(EmulatorInstaller.self) private var installer
    @Environment(ControllerManager.self) private var controller
    @Environment(UserDataStore.self) private var userData
    @Environment(EnrichmentService.self) private var enrichment
    @State private var model: FirstRunSetup
    let onFinish: (OnboardingExit) -> Void

    @MainActor init(model: FirstRunSetup? = nil, onFinish: @escaping (OnboardingExit) -> Void) {
        _model = State(initialValue: model ?? FirstRunSetup())
        self.onFinish = onFinish
    }

    private var services: FirstRunSetup.Services {
        FirstRunSetup.Services(store: store, library: library, installer: installer, userData: userData)
    }

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                ZStack {
                    switch model.phase {
                    case .welcome: welcome.transition(Onboard.screenChange)
                    case .running: running.transition(Onboard.screenChange)
                    case .done:
                        if model.noGames { empty.transition(Onboard.screenChange) } else { done.transition(Onboard.screenChange) }
                    }
                }
                .padding(.horizontal, 40)
                .padding(.vertical, 48)
                .frame(maxWidth: .infinity, minHeight: geo.size.height)
            }
            .scrollIndicators(.never)
        }
        .themePage()
        .animation(.easeOut(duration: 0.5), value: model.phase)
        .onChange(of: model.phase) { focusPrimary() }
        .onAppear { focusPrimary() }
    }

    /// With a controller in hand the main button is focused right away – one press and it goes.
    private func focusPrimary() {
        guard controller.connectedName != nil else { return }
        Task {
            try? await Task.sleep(for: .milliseconds(550))
            FocusEngine.shared.active = true
            FocusEngine.shared.focusedID = Onboard.primaryID
        }
    }

    // MARK: Screens

    private var welcome: some View {
        VStack(spacing: 0) {
            OnboardIcon()
            Text(Theme.title("Hi. Let’s get you playing."))
                .font(Theme.hero(40)).tracking(-1)
                .multilineTextAlignment(.center)
                .padding(.bottom, 12)
            Text("RetroSlim finds your games, sets up the emulators and sorts everything. You do nothing. Well, you click this button.")
                .font(Theme.font(17, .regular))
                .foregroundStyle(Theme.secondaryText)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 480)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 30)
            primaryButton("Set me up") { model.start(services) }
            VStack(spacing: 8) {
                HStack(spacing: 5) {
                    Text("Want control?").foregroundStyle(Theme.secondaryText)
                    linkButton("Choose folders myself") { chooseFolders() }
                }
                if !store.config.libraryFolders.isEmpty && library.totalCount > 0 {
                    linkButton("Back to my games") { onFinish(.library) }
                }
            }
            .font(Theme.font(13, .regular))
            .padding(.top, 18)
            padHint("start")
        }
    }

    private var running: some View {
        VStack(spacing: 0) {
            Text(Theme.title("On it.")).font(Theme.hero(40)).tracking(-1).padding(.bottom, 10)
            Text("Grab a drink. This takes about a minute.")
                .font(Theme.font(17, .regular)).foregroundStyle(Theme.secondaryText)
                .padding(.bottom, 26)
            OnboardProgress(value: model.progress(installerProgress: installer.progress))
                .frame(width: Onboard.listWidth, height: 6)
                .padding(.bottom, 12)
            VStack(spacing: 6) {
                ForEach(FirstRunSetup.StepID.allCases) { id in
                    OnboardStepRow(step: model.step(id), value: value(for: id))
                }
            }
            .frame(width: Onboard.listWidth)
        }
    }

    /// The covers row counts live while the library pass runs.
    private func value(for id: FirstRunSetup.StepID) -> String {
        guard id == .info else { return model.step(id).value }
        if enrichment.isRunning && enrichment.total > 0 { return "\(enrichment.done.formatted()) / \(enrichment.total.formatted())" }
        return model.step(id).state == .waiting ? "" : "in progress"
    }

    private var done: some View {
        VStack(spacing: 0) {
            OnboardShelf(games: model.shelf)
                .padding(.bottom, 26)
            Text(Theme.title(doneTitle)).font(Theme.hero(40)).tracking(-1).multilineTextAlignment(.center).padding(.bottom, 22)
            HStack(spacing: 14) {
                OnboardStat(value: model.gameCount.formatted(), label: model.gameCount == 1 ? "game" : "games")
                OnboardStat(value: "\(model.systemCount)", label: model.systemCount == 1 ? "system" : "systems")
                if model.favoritesKept > 0 {
                    OnboardStat(value: model.favoritesKept.formatted(), label: "favorites kept")
                } else {
                    OnboardStat(value: "\(model.emulatorsReady)", label: model.emulatorsReady == 1 ? "emulator ready" : "emulators ready")
                }
            }
            .padding(.bottom, 28)
            primaryButton("Let’s play") { onFinish(.library) }
            VStack(spacing: 4) {
                ForEach(doneNotes, id: \.self) { line in Text(line) }
            }
            .font(Theme.font(13, .regular))
            .foregroundStyle(Theme.secondaryText)
            .multilineTextAlignment(.center)
            .frame(maxWidth: 520)
            .padding(.top, 16)
            padHint("play")
        }
    }

    private var doneTitle: String {
        switch model.gameCount {
        case ..<20: return "All set. Small but mighty."
        case ..<2000: return "All set. Nice collection."
        default: return "All set. That backlog won’t play itself."
        }
    }

    /// At most two honest lines: what's still loading, what's missing.
    private var doneNotes: [String] {
        var lines: [String] = []
        let pending = model.stillDownloading.filter { name in
            store.config.emulators.values.first { $0.name == name }.map { LaunchPlanner.executable(inApp: $0.path) == nil } ?? false
        }
        if !pending.isEmpty {
            lines.append("\(FirstRunSetup.list(pending)) \(pending.count == 1 ? "is" : "are") still downloading. Those games start the moment it’s in.")
        } else if !model.failedEmulators.isEmpty {
            lines.append("\(FirstRunSetup.list(model.failedEmulators)) didn’t install. Settings → Updates gives it another go.")
        }
        if !model.bios.blocking.isEmpty {
            lines.append("\(FirstRunSetup.list(model.bios.blocking)) need\(model.bios.blocking.count == 1 ? "s" : "") a BIOS from your own console. Everything else runs.")
        } else if model.bios.missing > 0 {
            let n = model.bios.missing
            lines.append("\(n) BIOS file\(n == 1 ? " is" : "s are") missing – those games still run with built-in stand-ins.")
        }
        if lines.isEmpty { lines.append("You can change all of this later in Settings.") }
        return Array(lines.prefix(2))
    }

    private var empty: some View {
        VStack(spacing: 0) {
            OnboardIcon()
            Text(Theme.title("Nothing to play yet.")).font(Theme.hero(40)).tracking(-1).padding(.bottom, 12)
            Text("No games on this Mac – or they’re somewhere clever. Point me to them, or start with free games. 100 % legal, zero guilt.")
                .font(Theme.font(17, .regular))
                .foregroundStyle(Theme.secondaryText)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 500)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 30)
            HStack(spacing: 12) {
                primaryButton("Show me where") { chooseFolders() }
                Button { startFresh() } label: { Text("Get free games").frame(minWidth: 150) }
                    .buttonStyle(PillButtonStyle(prominent: false, large: true))
            }
            Text("Free games go to ~/ROMs. Your own games can join them there any time.")
                .font(Theme.font(13, .regular))
                .foregroundStyle(Theme.secondaryText)
                .padding(.top, 18)
            padHint("pick")
        }
    }

    // MARK: Parts

    private func primaryButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).frame(minWidth: 168) }
            .buttonStyle(PillButtonStyle(large: true))
            .keyboardShortcut(.defaultAction)
            .environment(\.focusIDOverride, Onboard.primaryID)
            .shadow(color: Theme.accent.opacity(0.35), radius: 18, y: 8)
    }

    private func linkButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).foregroundStyle(Theme.accent).underline(false) }
            .buttonStyle(.plain)
            .controllerFocusable(radius: 6, primary: action)
    }

    /// Only with a controller: which button does what.
    @ViewBuilder
    private func padHint(_ verb: String) -> some View {
        if let name = controller.connectedName {
            HStack(spacing: 6) {
                Image(systemName: controller.glyphs.confirm).font(.system(size: 14, weight: .semibold))
                Text("\(name) ready – press \(controller.glyphs.confirmLabel) to \(verb).")
            }
            .font(Theme.font(12.5, .medium))
            .foregroundStyle(Theme.secondaryText)
            .padding(.top, 22)
            .transition(.opacity)
        }
    }

    // MARK: Actions

    private func chooseFolders() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = "Use these"
        panel.message = "Pick the folders with your games – RetroSlim sorts out the rest."
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }
        model.start(chosen: panel.urls.map { $0.path.abbreviatingTilde }, services)
    }

    /// No games yet: a fresh ~/ROMs folder for downloads, then straight to Free games.
    private func startFresh() {
        let path = "~/ROMs"
        try? FileManager.default.createDirectory(at: URL(fileURLWithPath: path.expandingTilde, isDirectory: true),
                                                 withIntermediateDirectories: true)
        if !store.config.libraryFolders.contains(path) { store.config.libraryFolders.append(path) }
        store.save()
        onFinish(.freeGames)
    }
}

// MARK: - Look

enum Onboard {
    static let listWidth: CGFloat = 560
    static let primaryID = "onboarding.primary"
    /// Done green – only for finished steps (with a check mark, never colour alone)
    static let mint = Color(red: 0.435, green: 0.878, blue: 0.627)
    /// The old screen leaves quickly, the new one rises in after it – no long cross-fade of two layouts
    static let screenChange: AnyTransition = .asymmetric(
        insertion: AnyTransition.opacity.combined(with: .offset(y: 12)).animation(.easeOut(duration: 0.45).delay(0.15)),
        removal: AnyTransition.opacity.animation(.easeIn(duration: 0.15)))
    static let row: Color = Color.white.opacity(0.045)
}

/// The app icon with a soft accent glow.
private struct OnboardIcon: View {
    var body: some View {
        Image(nsImage: NSApp.applicationIconImage)
            .resizable()
            .interpolation(.high)
            .frame(width: 110, height: 110)
            .shadow(color: Theme.accent.opacity(0.45), radius: 24, y: 14)
            .padding(.bottom, 24)
    }
}

/// Thin bar above the list.
private struct OnboardProgress: View {
    let value: Double
    private static let fill = LinearGradient(colors: [Color.white.opacity(0), Color.white.opacity(0.35)], startPoint: .leading, endPoint: .trailing)

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.text.opacity(0.09))
                Capsule().fill(Theme.accent)
                    .overlay(Capsule().fill(Self.fill))
                    .frame(width: max(6, geo.size.width * value))
            }
        }
        .animation(.easeInOut(duration: 0.6), value: value)
    }
}

/// One line of the live list: state dot, what happens, a number on the right.
private struct OnboardStepRow: View {
    let step: FirstRunSetup.Step
    let value: String

    var body: some View {
        HStack(spacing: 12) {
            OnboardDot(state: step.state).frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(step.title).font(Theme.font(15, .semibold))
                if !step.state.text.isEmpty {
                    Text(step.state.text)
                        .font(Theme.font(13, .regular))
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(2)
                        .contentTransition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(value)
                .font(Theme.font(13, .semibold))
                .foregroundStyle(Theme.accent)
                .monospacedDigit()
                .contentTransition(.numericText())
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .frame(minHeight: 58)
        .background(Onboard.row, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .opacity(step.state == .waiting ? 0.35 : 1)
        .animation(.easeOut(duration: 0.4), value: step)
    }
}

private struct OnboardDot: View {
    let state: SetupState

    var body: some View {
        ZStack {
            switch state {
            case .waiting:
                Circle().strokeBorder(Theme.text.opacity(0.2), lineWidth: 2)
            case .working:
                TimelineView(.animation) { context in
                    let turn = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 0.8) / 0.8
                    Circle().trim(from: 0, to: 0.72)
                        .stroke(Theme.accent, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                        .rotationEffect(.degrees(turn * 360))
                        .padding(1)
                }
            case .done, .note:
                Circle().fill(Onboard.mint)
                    .overlay(Image(systemName: "checkmark").font(.system(size: 11, weight: .black)).foregroundStyle(Color.black.opacity(0.8)))
                    .transition(.scale.combined(with: .opacity))
            case .needsYou:
                Circle().fill(Color.orange)
                    .overlay(Image(systemName: "exclamationmark").font(.system(size: 11, weight: .black)).foregroundStyle(Color.black.opacity(0.8)))
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .frame(width: 22, height: 22)
    }
}

/// A number on the last screen.
private struct OnboardStat: View {
    let value: String
    let label: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(Theme.font(30, .heavy)).tracking(-0.6).monospacedDigit()
            Text(label).font(Theme.font(13, .regular)).foregroundStyle(Theme.secondaryText)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .frame(minWidth: 130, alignment: .leading)
        .background(Onboard.row, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// The finale: boxes drop onto the shelf one after another.
private struct OnboardShelf: View {
    let games: [Game]
    @State private var landed = 0

    private static let plank = LinearGradient(colors: [Color.white.opacity(0), Color.white.opacity(0.3), Color.white.opacity(0)],
                                              startPoint: .leading, endPoint: .trailing)

    var body: some View {
        VStack(spacing: 0) {
            covers
            Rectangle().fill(Self.plank)
                .frame(height: 1)
                .padding(.horizontal, -36)
                .shadow(color: Theme.accent.opacity(0.35), radius: 10, y: 4)
        }
        .fixedSize()
    }

    private var covers: some View {
        HStack(alignment: .bottom, spacing: 10) {
            ForEach(Array(games.enumerated()), id: \.element.id) { index, game in
                let isIn = index < landed
                CoverArt(game: game, style: .card, compact: true, cardRadius: 6)
                    .frame(width: 66, height: 88)
                    .opacity(isIn ? 1 : 0)
                    .rotationEffect(.degrees(isIn ? 0 : -10))
                    .offset(y: isIn ? 0 : -140)
                    .animation(.spring(response: 0.55, dampingFraction: 0.62), value: isIn)
            }
        }
        .frame(height: 120, alignment: .bottom)
        .task {
            try? await Task.sleep(for: .milliseconds(150))
            for index in games.indices {
                landed = index + 1
                try? await Task.sleep(for: .milliseconds(110))
            }
        }
    }
}
