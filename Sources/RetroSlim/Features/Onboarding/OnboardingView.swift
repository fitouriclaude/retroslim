import AppKit
import SwiftUI

/// First launch: choose ROM folders – systems are detected, emulators set up, controller preconfigured.
struct OnboardingView: View {
    @Environment(ConfigStore.self) private var store
    @Environment(LibraryStore.self) private var library
    @Environment(EmulatorInstaller.self) private var installer
    @Environment(ControllerManager.self) private var controller
    let onFinish: () -> Void

    private var detected: [(system: SystemConfig, count: Int)] {
        store.config.systems.compactMap { system in
            guard let count = library.games[system.id]?.count, count > 0 else { return nil }
            return (system, count)
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 40) {
                VStack(spacing: 16) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable()
                        .frame(width: 110, height: 110)
                    Text("Welcome to RetroSlim.")
                        .font(Theme.hero(52))
                        .tracking(-1)
                        .multilineTextAlignment(.center)
                    Text("Choose your ROM folders. The app does the rest: detect systems, load covers and info, set up emulators and preconfigure the PS4 controller.")
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(Theme.secondaryText)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 680)
                }
                .padding(.top, 30)

                HStack(alignment: .top, spacing: 22) {
                    step(1, title: "ROM folders", symbol: "folder.fill") { foldersStep }
                    step(2, title: "Emulators", symbol: "arrow.down.app.fill") { emulatorStep }
                    step(3, title: "BIOS", symbol: "cpu.fill") { biosStep }
                    step(4, title: "Controller", symbol: "gamecontroller.fill") { controllerStep }
                }
                .frame(maxWidth: 1280)

                Button {
                    onFinish()
                } label: {
                    Text(store.config.libraryFolders.isEmpty ? "Choose a folder first" : "Let’s go")
                        .frame(minWidth: 180)
                }
                .buttonStyle(PillButtonStyle(large: true))
                .disabled(store.config.libraryFolders.isEmpty)
                .keyboardShortcut(.defaultAction)
                .padding(.bottom, 30)
            }
            .padding(40)
            .frame(maxWidth: .infinity)
        }
        .themePage()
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
        .frame(maxWidth: .infinity, minHeight: 330, alignment: .topLeading)
        .card(radius: 24)
    }

    // MARK: Schritte

    @ViewBuilder
    private var foldersStep: some View {
        Text("One or more folders with your own games. Any structure works – systems are detected by folder names and file extensions.")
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
        Text("Some systems need a BIOS dump from your own console. RetroSlim checks the files against known checksums.")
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
