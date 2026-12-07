import AppKit
import SwiftUI

/// First launch in the app's own look: RetroSlim sets itself up while you watch – one button at the end.
/// The detailed cards (folders, emulators, BIOS, controller) wait under “The fine print”.
struct OnboardingView: View {
    @Environment(ConfigStore.self) private var store
    @Environment(LibraryStore.self) private var library
    @Environment(EmulatorInstaller.self) private var installer
    @Environment(ControllerManager.self) private var controller
    @Environment(UserDataStore.self) private var userData
    let onFinish: () -> Void

    @State private var autoStage = 0   // 0 = not started, 1 = folders/BIOS done, 2 = after-scan steps done
    @State private var gamesState: SetupState = .working("Looking around your Mac …")
    @State private var biosState: SetupState = .waiting
    @State private var emulatorState: SetupState = .waiting
    @State private var importState: SetupState = .waiting
    @State private var showDetails = false
    @State private var appeared = false

    private var detected: [(system: SystemConfig, count: Int)] {
        store.config.systems.compactMap { system in
            guard let count = library.games[system.id]?.count, count > 0 else { return nil }
            return (system, count)
        }
    }

    private var ready: Bool { !store.config.libraryFolders.isEmpty && library.hasScanned && !library.isScanning }

    var body: some View {
        ScrollView {
            VStack(spacing: 34) {
                welcome
                runCard
                finishRow
                finePrint
            }
            .padding(.horizontal, 40)
            .padding(.vertical, 56)
            .frame(maxWidth: .infinity)
            .opacity(appeared ? 1 : 0)
            .offset(y: appeared ? 0 : 14)
        }
        .themePage()
        .onAppear { withAnimation(.easeOut(duration: 0.45)) { appeared = true } }
        .task { await autoSetUpStart() }
        .onChange(of: library.isScanning) { _, scanning in
            if !scanning { Task { await autoSetUpAfterScan() } }
        }
        .onChange(of: store.config.libraryFolders) {
            if !store.config.libraryFolders.isEmpty { gamesState = .working("Counting your games …") }
        }
        .onChange(of: installer.isBusy) { _, busy in
            if !busy, case .working = emulatorState { emulatorState = .done("All installed. That was the boring part.") }
        }
    }

    // MARK: Parts

    private var welcome: some View {
        VStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 96, height: 96)
                .shadow(color: Color.black.opacity(0.25), radius: 18, y: 8)
            Text("WELCOME TO RETROSLIM").font(Theme.eyebrow).tracking(1.4).foregroundStyle(Theme.accent)
            Text(Theme.title("Let’s get you playing."))
                .font(Theme.hero(50))
                .tracking(-1)
                .multilineTextAlignment(.center)
            Text("Sit back. RetroSlim finds your games, sets up the emulators and does all the boring bits. You just watch – or grab a snack.")
                .font(Theme.font(18, .medium))
                .foregroundStyle(Theme.secondaryText)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 620)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// The live checklist – every line runs by itself
    private var runCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            SetupLine(icon: "folder.fill", title: "Your games", state: gamesState) {
                if store.config.libraryFolders.isEmpty || library.hasScanned {
                    Button(store.config.libraryFolders.isEmpty ? "Show me where" : "Add a folder") { addFolders() }
                        .buttonStyle(PillButtonStyle(prominent: store.config.libraryFolders.isEmpty))
                }
            }
            if !detected.isEmpty { systemPills.padding(.leading, 50).padding(.bottom, 14) }
            Divider().opacity(0.5)
            SetupLine(icon: "cpu.fill", title: "BIOS files", state: biosState) { EmptyView() }
            Divider().opacity(0.5)
            SetupLine(icon: "arrow.down.app.fill", title: "Emulators", state: emulatorState) { EmptyView() }
            if installer.isBusy { InstallerProgress(compact: true).padding(.leading, 50).padding(.bottom, 14) }
            Divider().opacity(0.5)
            SetupLine(icon: "heart.fill", title: "Favorites & play time", state: importState) { EmptyView() }
            Divider().opacity(0.5)
            SetupLine(icon: "gamecontroller.fill", title: "Controller", state: controllerState) { EmptyView() }
        }
        .padding(.horizontal, 26)
        .padding(.vertical, 10)
        .frame(maxWidth: 760)
        .card(radius: 22)
        .animation(.easeOut(duration: 0.25), value: detected.count)
    }

    private var systemPills: some View {
        FlowLayout(spacing: 6) {
            let entries = detected
            ForEach(entries.indices, id: \.self) { i in
                let entry = entries[i]
                HStack(spacing: 6) {
                    Circle().fill(Color(hex: entry.system.accent, fallback: .gray)).frame(width: 7, height: 7)
                    Text(entry.system.name).font(Theme.font(12, .semibold))
                    Text("\(entry.count)").font(Theme.font(12, .regular)).foregroundStyle(Theme.secondaryText).monospacedDigit()
                }
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(Theme.text.opacity(0.06), in: Capsule())
            }
        }
    }

    private var controllerState: SetupState {
        if let name = controller.connectedName { return .done("\(name) is ready. Cross plays, Circle goes back.") }
        return .note("No controller yet – keyboard and mouse work fine. Plug one in whenever.")
    }

    private var finishRow: some View {
        VStack(spacing: 10) {
            Button { onFinish() } label: {
                Text(ready ? "Let’s play" : store.config.libraryFolders.isEmpty ? "Show me your games first" : "Almost there …")
                    .frame(minWidth: 200)
            }
            .buttonStyle(PillButtonStyle(large: true))
            .disabled(!ready)
            .keyboardShortcut(.defaultAction)
            Text(installer.isBusy ? "Downloads keep running in the background – no need to wait." : "You can change all of this later in Settings.")
                .font(Theme.font(12.5, .regular))
                .foregroundStyle(Theme.secondaryText)
        }
    }

    private var finePrint: some View {
        VStack(spacing: 18) {
            Button {
                withAnimation(.easeOut(duration: 0.25)) { showDetails.toggle() }
            } label: {
                Label(showDetails ? "Hide the fine print" : "The fine print", systemImage: showDetails ? "chevron.up" : "chevron.down")
                    .font(Theme.font(13, .semibold))
                    .foregroundStyle(Theme.secondaryText)
            }
            .buttonStyle(.plain)
            if showDetails {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 18), GridItem(.flexible(), spacing: 18)], spacing: 18) {
                    step(1, title: "Game folders", symbol: "folder.fill") { foldersStep }
                    step(2, title: "Emulators", symbol: "arrow.down.app.fill") { emulatorStep }
                    step(3, title: "BIOS", symbol: "cpu.fill") { biosStep }
                    step(4, title: "Controller", symbol: "gamecontroller.fill") { controllerStep }
                }
                .frame(maxWidth: 980)
                .transition(.opacity)
            }
        }
    }

    // MARK: Automatic setup

    /// Step 1 (on appear): find game folders and BIOS files.
    private func autoSetUpStart() async {
        guard autoStage == 0 else { return }
        autoStage = 1
        let systems = store.config.systems
        let ignore = store.config.ignoreFolders
        if store.config.libraryFolders.isEmpty {
            gamesState = .working("Looking around your Mac …")
            let found = await Task.detached(priority: .userInitiated) {
                AutoSetup.suggestFolders(systems: systems, ignoreFolders: ignore)
            }.value
            if found.isEmpty {
                gamesState = .needsYou("Couldn’t find any games. Either you hid them well, or you’re starting fresh.")
            } else {
                store.config.libraryFolders = found
                store.save()
            }
        }
        biosState = .working("Checking …")
        let folders = store.config.libraryFolders
        let config = store.config
        let result = await Task.detached(priority: .utility) { () -> (existing: Bool, found: String?) in
            if LaunchPlanner.containsBIOS(LaunchPlanner.biosRoot(config: config)) { return (true, nil) }
            return (false, AutoSetup.suggestBiosDir(libraryFolders: folders))
        }.value
        if let bios = result.found {
            store.config.biosDir = bios
            store.save()
            biosState = .done("Found them in \(bios).")
        } else if result.existing {
            biosState = .done("Already in place.")
        } else {
            biosState = .note("None found – no problem. Most systems use built-in replacements. Only PS2 and PC Engine CD insist on the real thing.")
        }
        if !store.config.libraryFolders.isEmpty {
            gamesState = .working("Counting your games …")
            if !library.isScanning { library.scan(config: store.config) }
        }
    }

    /// Step 2 (after the first scan): switch on detected systems, install emulators, import from other apps.
    private func autoSetUpAfterScan() async {
        guard !store.config.libraryFolders.isEmpty, library.hasScanned else { return }
        guard autoStage == 1 else {
            // Folder added later by hand: just refresh the count
            if autoStage == 2 { gamesState = gamesSummary }
            return
        }
        autoStage = 2
        let folders = store.config.libraryFolders
        let systems = store.config.systems
        let ignore = store.config.ignoreFolders
        let extra = await Task.detached(priority: .userInitiated) {
            AutoSetup.disabledSystemsWithGames(folders: folders, systems: systems, ignoreFolders: ignore)
        }.value
        if !extra.isEmpty {
            for id in extra {
                if let index = store.config.systems.firstIndex(where: { $0.id == id }) { store.config.systems[index].enabled = true }
            }
            store.save()
            library.scan(config: store.config)
            while library.isScanning { try? await Task.sleep(for: .milliseconds(200)) }
        }
        gamesState = gamesSummary
        let withGames = store.config.systems.filter { $0.enabled && !(library.games[$0.id]?.isEmpty ?? true) }
        let missing = neededEmulators.filter { !$0.installed }
        if withGames.isEmpty {
            emulatorState = .note("Nothing to install until there are games.")
        } else if missing.isEmpty && !installer.isBusy {
            installer.startSetUp(systems: withGames, store: store)   // still fetches missing cores
            emulatorState = installer.isBusy ? .working("Fetching a few cores …") : .done("Everything’s already here. Show-off.")
        } else {
            if !installer.isBusy { installer.startSetUp(systems: withGames, store: store) }
            emulatorState = .working("Installing \(missing.map(\.name).joined(separator: ", ")) from the official sites …")
        }
        importState = .working("Checking OpenEmu and ES-DE …")
        // Favorites, play counts and last played from other launchers
        var files: [String: String] = [:]
        for game in library.allGames { files[game.fileName.lowercased()] = game.id }
        for (fileId, primary) in library.primaryOf { files[(fileId as NSString).lastPathComponent.lowercased()] = primary }
        // Only once per Mac – running the assistant again must not add play counts twice
        let importKey = "autoImportDone"
        let importAllowed = !UserDefaults.standard.bool(forKey: importKey)
        if importAllowed { UserDefaults.standard.set(true, forKey: importKey) }
        var imported: [String] = []
        for openEmu in [false, true] where importAllowed && (openEmu ? ImportService.openEmuAvailable : ImportService.esdeAvailable) {
            let entries = await Task.detached(priority: .utility) {
                openEmu ? ImportService.openEmuEntries() : ImportService.esdeEntries()
            }.value
            let matched = userData.importEntries(entries, files: files)
            if matched > 0 { imported.append("\(matched) from \(openEmu ? "OpenEmu" : "ES-DE")") }
        }
        if !imported.isEmpty {
            importState = .done("Brought over " + imported.joined(separator: " and ") + ". Your old launcher won’t miss them.")
        } else if !importAllowed {
            importState = .done("Already imported earlier.")
        } else {
            importState = .note("Nothing to bring over – fresh start it is.")
        }
    }

    private var gamesSummary: SetupState {
        let count = library.totalCount
        guard count > 0 else {
            return .needsYou("That folder looks empty to me. Got another one?")
        }
        let where_ = store.config.libraryFolders.count == 1 ? " in " + (store.config.libraryFolders.first ?? "") : ""
        return .done("\(count.formatted()) games on \(detected.count) systems\(where_). Nice collection.")
    }

    private func step<Content: View>(_ number: Int, title: String, symbol: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: symbol).font(.system(size: 22)).foregroundStyle(Theme.blue)
                Text("\(number). \(title)").font(.system(size: 20, weight: .bold))
            }
            content()
            Spacer(minLength: 0)
        }
        .padding(26)
        .frame(maxWidth: .infinity, minHeight: 250, alignment: .topLeading)
        .card(radius: 24)
    }

    // MARK: Schritte

    @ViewBuilder
    private var foldersStep: some View {
        Text("One or more folders with your games. Any structure works – RetroSlim recognises systems by folder names and file extensions.")
            .font(.system(size: 13)).foregroundStyle(Theme.secondaryText).fixedSize(horizontal: false, vertical: true)
        ForEach(store.config.libraryFolders, id: \.self) { folder in
            HStack {
                Image(systemName: "folder").foregroundStyle(Theme.secondaryText)
                Text(folder).font(.system(size: 13, weight: .medium)).lineLimit(1).truncationMode(.middle)
                Spacer()
                Button { removeFolder(folder) } label: { Image(systemName: "minus.circle.fill").foregroundStyle(Theme.secondaryText) }
                    .buttonStyle(.plain)
            }
        }
        Button("Choose folder …") { addFolders() }.buttonStyle(PillButtonStyle(prominent: store.config.libraryFolders.isEmpty))
        if library.isScanning {
            HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Searching games …").font(.callout) }
        } else if !detected.isEmpty {
            VStack(alignment: .leading, spacing: 5) {
                let entries = detected
                ForEach(entries.indices, id: \.self) { i in
                    let entry = entries[i]
                    HStack {
                        Circle().fill(Color(hex: entry.system.accent, fallback: .gray)).frame(width: 7, height: 7)
                        Text(entry.system.name).font(.system(size: 13))
                        Spacer()
                        Text("\(entry.count)").font(.system(size: 13, weight: .semibold)).monospacedDigit()
                    }
                }
            }
            .padding(.top, 4)
        }
    }

    @ViewBuilder
    private var emulatorStep: some View {
        let needed = neededEmulators
        Text("Missing emulators and RetroArch cores are downloaded from the official sites and installed to ~/Applications.")
            .font(.system(size: 13)).foregroundStyle(Theme.secondaryText).fixedSize(horizontal: false, vertical: true)
        if needed.isEmpty {
            Text(store.config.libraryFolders.isEmpty ? "Choose a folder first." : "No games detected.")
                .font(.callout).foregroundStyle(Theme.secondaryText)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(needed.indices, id: \.self) { i in
                    let item = needed[i]
                    HStack {
                        Image(systemName: item.installed ? "checkmark.circle.fill" : "circle.dashed")
                            .foregroundStyle(item.installed ? .green : Theme.secondaryText)
                        Text(item.name).font(.system(size: 13))
                        Spacer()
                        stateText(installer.state(item.key))
                    }
                }
            }
            if installer.isBusy {
                InstallerProgress(compact: true)
            } else {
                Button("Set up everything") {
                    let systems = store.config.systems.filter { $0.enabled && !(library.games[$0.id]?.isEmpty ?? true) }
                    installer.startSetUp(systems: systems, store: store)
                }
                .buttonStyle(PillButtonStyle(prominent: needed.contains { !$0.installed }))
            }
        }
    }

    @ViewBuilder
    private var biosStep: some View {
        Text("Most systems start without a BIOS – RetroSlim uses built-in replacements automatically. Only PS2 and PC Engine CD need a dump from your own console.")
            .font(.system(size: 13)).foregroundStyle(Theme.secondaryText).fixedSize(horizontal: false, vertical: true)
        let systems: Set<String> = Set(detected.map(\.system.id))
        if systems.isEmpty {
            Text("Choose a folder first.").font(.callout).foregroundStyle(Theme.secondaryText)
        } else {
            BiosStatusList(config: store.config, onlySystems: systems)
                .font(.system(size: 13))
        }
        Button("Open BIOS folder") {
            let url = URL(fileURLWithPath: LaunchPlanner.biosRoot(config: store.config), isDirectory: true)
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            NSWorkspace.shared.open(url)
        }
        .buttonStyle(PillButtonStyle(prominent: false))
    }

    @ViewBuilder
    private var controllerStep: some View {
        Text("The PS4 profile is preset for all systems. Cross = start, Triangle = details, L1/R1 = switch system.")
            .font(.system(size: 13)).foregroundStyle(Theme.secondaryText).fixedSize(horizontal: false, vertical: true)
        HStack(spacing: 10) {
            Image(systemName: controller.connectedName == nil ? "gamecontroller" : "checkmark.circle.fill")
                .foregroundStyle(controller.connectedName == nil ? Theme.secondaryText : .green)
            Text(controller.connectedName ?? "No controller connected yet").font(.system(size: 13, weight: .medium))
        }
        Text("In game: the PS button or Share + Options quits the game and brings you back. L3 + R3 opens the RetroArch menu.")
            .font(.system(size: 12)).foregroundStyle(Theme.secondaryText).fixedSize(horizontal: false, vertical: true)
        if controller.connectedName == nil {
            Text("Pairing: hold PS + Share until the light bar flashes, then connect in System Settings → Bluetooth.")
                .font(.system(size: 12)).foregroundStyle(Theme.secondaryText).fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Hilfen

    private var neededEmulators: [(key: String, name: String, installed: Bool)] {
        let keys = Set(store.config.systems.filter { $0.enabled && !(library.games[$0.id]?.isEmpty ?? true) }.map(\.emulator))
        return keys.sorted().compactMap { key in
            guard let emu = store.config.emulators[key] else { return nil }
            return (key, emu.name, LaunchPlanner.executable(inApp: emu.path) != nil)
        }
    }

    @ViewBuilder
    private func stateText(_ state: EmulatorInstaller.State) -> some View {
        switch state {
        case .working: ProgressView().controlSize(.mini)
        case .done: Image(systemName: "checkmark").foregroundStyle(.green)
        case .failed(let message): Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).help(message)
        case .idle: EmptyView()
        }
    }

    private func addFolders() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = "Add"
        panel.message = "Choose the folder with your games"
        guard panel.runModal() == .OK else { return }
        var folders = store.config.libraryFolders
        for url in panel.urls {
            let path = url.path.abbreviatingTilde
            if !folders.contains(path) { folders.append(path) }
        }
        store.config.libraryFolders = folders
        store.save()
    }

    private func removeFolder(_ folder: String) {
        store.config.libraryFolders.removeAll { $0 == folder }
        store.save()
    }
}

// MARK: Setup checklist

enum SetupState: Equatable {
    case waiting
    case working(String)
    case done(String)
    /// Fine as it is, just worth knowing
    case note(String)
    /// Only here the user has to do something
    case needsYou(String)

    var text: String {
        switch self {
        case .waiting: return "Waiting for its turn …"
        case .working(let t), .done(let t), .note(let t), .needsYou(let t): return t
        }
    }
}

/// One line of the live setup list: icon, title, what's happening, optional action on the right.
struct SetupLine<Action: View>: View {
    let icon: String
    let title: String
    let state: SetupState
    @ViewBuilder var action: () -> Action

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            badge
                .frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(Theme.font(15, .bold))
                Text(state.text)
                    .font(Theme.font(13, .regular))
                    .foregroundStyle(state == .waiting ? Theme.secondaryText.opacity(0.6) : Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .contentTransition(.opacity)
            }
            Spacer(minLength: 12)
            action()
        }
        .padding(.vertical, 16)
        .animation(.easeOut(duration: 0.25), value: state)
    }

    @ViewBuilder
    private var badge: some View {
        switch state {
        case .waiting:
            Image(systemName: icon).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.secondaryText.opacity(0.5))
                .frame(width: 34, height: 34)
                .background(Theme.text.opacity(0.05), in: Circle())
        case .working:
            ProgressView().controlSize(.small)
                .frame(width: 34, height: 34)
                .background(Theme.accent.opacity(0.12), in: Circle())
        case .done:
            Image(systemName: "checkmark").font(.system(size: 14, weight: .heavy)).foregroundStyle(Color.white)
                .frame(width: 34, height: 34)
                .background(Color.green, in: Circle())
                .transition(.scale.combined(with: .opacity))
        case .note:
            Image(systemName: icon).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.accent)
                .frame(width: 34, height: 34)
                .background(Theme.accent.opacity(0.14), in: Circle())
        case .needsYou:
            Image(systemName: "hand.point.right.fill").font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.white)
                .frame(width: 34, height: 34)
                .background(Color.orange, in: Circle())
        }
    }
}
