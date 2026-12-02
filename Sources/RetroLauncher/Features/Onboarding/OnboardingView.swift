import AppKit
import SwiftUI

/// Erster Start: ROM-Ordner wählen – Systeme werden erkannt, Emulatoren eingerichtet, Controller vorkonfiguriert.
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
                    Text("Willkommen bei RetroLauncher.")
                        .font(Theme.hero(52))
                        .tracking(-1)
                        .multilineTextAlignment(.center)
                    Text("Wähle deine ROM-Ordner. Den Rest erledigt die App: Systeme erkennen, Cover und Infos laden, Emulatoren einrichten und den PS4-Controller vorkonfigurieren.")
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(Theme.secondaryText)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 680)
                }
                .padding(.top, 30)

                HStack(alignment: .top, spacing: 22) {
                    step(1, title: "ROM-Ordner", symbol: "folder.fill") { foldersStep }
                    step(2, title: "Emulatoren", symbol: "arrow.down.app.fill") { emulatorStep }
                    step(3, title: "Controller", symbol: "gamecontroller.fill") { controllerStep }
                }
                .frame(maxWidth: 1080)

                Button {
                    onFinish()
                } label: {
                    Text(store.config.libraryFolders.isEmpty ? "Erst Ordner wählen" : "Los geht’s")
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
        .background(Theme.page)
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
        Text("Ein oder mehrere Ordner mit deinen eigenen Spielen. Die Struktur ist egal – Systeme werden an Ordnernamen und Dateiendungen erkannt.")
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
        Button("Ordner wählen …") { addFolders() }.buttonStyle(PillButtonStyle(prominent: store.config.libraryFolders.isEmpty))
        if library.isScanning {
            HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Suche Spiele …").font(.callout) }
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
        Text("Fehlende Emulatoren und RetroArch-Cores werden von den offiziellen Seiten geladen und nach ~/Applications installiert.")
            .font(.system(size: 13)).foregroundStyle(Theme.secondaryText).fixedSize(horizontal: false, vertical: true)
        if needed.isEmpty {
            Text(store.config.libraryFolders.isEmpty ? "Zuerst Ordner wählen." : "Keine Spiele erkannt.")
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
                Button("Alles einrichten") {
                    let systems = store.config.systems.filter { $0.enabled && !(library.games[$0.id]?.isEmpty ?? true) }
                    installer.startSetUp(systems: systems, store: store)
                }
                .buttonStyle(PillButtonStyle(prominent: needed.contains { !$0.installed }))
            }
        }
    }

    @ViewBuilder
    private var controllerStep: some View {
        Text("Das PS4-Profil ist für alle Systeme voreingestellt. Kreuz = Starten, Dreieck = Details, L1/R1 = System wechseln.")
            .font(.system(size: 13)).foregroundStyle(Theme.secondaryText).fixedSize(horizontal: false, vertical: true)
        HStack(spacing: 10) {
            Image(systemName: controller.connectedName == nil ? "gamecontroller" : "checkmark.circle.fill")
                .foregroundStyle(controller.connectedName == nil ? Theme.secondaryText : .green)
            Text(controller.connectedName ?? "Noch kein Controller verbunden").font(.system(size: 13, weight: .medium))
        }
        Text("Im Spiel: PS-Taste oder Share + Options beendet das Spiel und bringt dich zurück. L3 + R3 öffnet das RetroArch-Menü.")
            .font(.system(size: 12)).foregroundStyle(Theme.secondaryText).fixedSize(horizontal: false, vertical: true)
        if controller.connectedName == nil {
            Text("Koppeln: PS + Share gedrückt halten, bis die Lichtleiste blinkt, dann in Systemeinstellungen → Bluetooth verbinden.")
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
        panel.prompt = "Hinzufügen"
        panel.message = "Ordner mit deinen Spielen wählen"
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
