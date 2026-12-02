import AppKit
import SwiftUI

struct SettingsView: View {
    @Environment(ConfigStore.self) private var store

    var body: some View {
        TabView {
            GeneralSettings().tabItem { Label("Allgemein", systemImage: "gearshape") }
            SkinSettings().tabItem { Label("Skins", systemImage: "paintpalette") }
            GameSettings().tabItem { Label("Spielen", systemImage: "play.rectangle") }
            SystemSettings().tabItem { Label("Systeme", systemImage: "square.grid.3x3") }
            EmulatorSettings().tabItem { Label("Emulatoren", systemImage: "cpu") }
            ControllerSettings().tabItem { Label("Controller", systemImage: "gamecontroller") }
            CoverSettings().tabItem { Label("Cover & Infos", systemImage: "photo.on.rectangle") }
            TextureSettings().tabItem { Label("Texturen", systemImage: "square.stack.3d.up") }
        }
        .frame(width: 780, height: 600)
        .onChange(of: store.config) { store.save() }
    }
}

private func choosePath(directory: Bool, startAt: String? = nil, multiple: Bool = false) -> [String] {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = directory
    panel.canChooseFiles = !directory
    panel.treatsFilePackagesAsDirectories = false
    panel.allowsMultipleSelection = multiple
    if let startAt { panel.directoryURL = URL(fileURLWithPath: startAt.expandingTilde) }
    return panel.runModal() == .OK ? panel.urls.map { $0.path.abbreviatingTilde } : []
}

// MARK: - Allgemein

struct GeneralSettings: View {
    @Environment(ConfigStore.self) private var store
    @Environment(LibraryStore.self) private var library
    @AppStorage("systemArtStyle") private var artStyle: SystemArtStyle = .photo

    var body: some View {
        @Bindable var store = store
        Form {
            Section {
                ForEach(store.config.libraryFolders, id: \.self) { folder in
                    HStack {
                        Image(systemName: "folder")
                        Text(folder).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Button("Entfernen") { store.config.libraryFolders.removeAll { $0 == folder } }
                    }
                }
                HStack {
                    Button("Ordner hinzufügen …") {
                        for path in choosePath(directory: true, multiple: true) where !store.config.libraryFolders.contains(path) {
                            store.config.libraryFolders.append(path)
                        }
                    }
                    Spacer()
                    Text("\(library.totalCount) Spiele erkannt").foregroundStyle(.secondary)
                }
            } header: {
                Text("ROM-Ordner")
            } footer: {
                Text("Struktur egal: Systeme werden an Ordnernamen (z. B. „PS2“, „Nintendo - Super Nintendo Entertainment System“) und eindeutigen Dateiendungen erkannt.\(library.unassigned > 0 ? " \(library.unassigned) Dateien ohne Zuordnung." : "")")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("BIOS") {
                LabeledContent("BIOS-Ordner") {
                    HStack {
                        Text(LaunchPlanner.biosRoot(config: store.config).abbreviatingTilde).lineLimit(1).truncationMode(.middle)
                        Button("Wählen …") { if let p = choosePath(directory: true, startAt: store.config.biosDir).first { store.config.biosDir = p } }
                        Button("Öffnen") {
                            let url = URL(fileURLWithPath: LaunchPlanner.biosRoot(config: store.config), isDirectory: true)
                            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
                            NSWorkspace.shared.open(url)
                        }
                    }
                }
                Text("Eigene BIOS-Dateien, gern nach System sortiert (z. B. BIOS/ps2, BIOS/psx). Ein Ordner „BIOS“ in oder neben dem ROM-Ordner wird automatisch erkannt. RetroArch und PCSX2 werden darauf eingestellt.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Spielen") {
                Toggle("Weiterspielen: Spielstand beim Beenden sichern und beim Start laden", isOn: $store.config.resume)
                Toggle("HD-Upscaling", isOn: $store.config.upscaling.enabled)
                Picker("Interne Auflösung", selection: $store.config.upscaling.factor) {
                    ForEach(1...6, id: \.self) { factor in
                        Text(factor == 1 ? "Original" : "\(factor)× (≈ \(480 * factor)p)").tag(factor)
                    }
                }
                .disabled(!store.config.upscaling.enabled)
            }

            Section("Darstellung") {
                Picker("Erscheinungsbild", selection: $store.config.appearance) {
                    Text("Hell").tag("light")
                    Text("Dunkel").tag("dark")
                    Text("System").tag("system")
                }
                .pickerStyle(.segmented)
                Picker("Systeme zeigen als", selection: $artStyle) {
                    ForEach(SystemArtStyle.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
            }

            Section("Konfigurationsdatei") {
                Text(store.configURL.path.abbreviatingTilde).font(.callout.monospaced()).textSelection(.enabled)
                HStack {
                    Button("Im Finder zeigen") { store.revealInFinder() }
                    Button("Im Editor öffnen") { store.openInEditor() }
                    Button("Neu laden") { store.load() }
                    Spacer()
                    Button("Standardwerte", role: .destructive) { store.resetToDefaults() }
                }
                if let error = store.loadError {
                    Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red).font(.callout)
                }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Systeme

struct SystemSettings: View {
    @Environment(ConfigStore.self) private var store
    @Environment(LibraryStore.self) private var library

    var body: some View {
        @Bindable var store = store
        Form {
            Section {
                ForEach($store.config.systems) { $system in
                    HStack(spacing: 12) {
                        Toggle("", isOn: $system.enabled).labelsHidden()
                        Image(systemName: system.symbol).frame(width: 22)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text(system.name)
                                if let count = library.games[system.id]?.count, count > 0 {
                                    Text("\(count)").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            Text("Ordner z. B. „\(system.folder)“ · \(system.extensions.map { "." + $0 }.joined(separator: " "))")
                                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        if let options = system.options, options.count > 1 {
                            Picker("", selection: optionBinding($system)) {
                                ForEach(options.indices, id: \.self) { i in Text(options[i].label).tag(i) }
                            }
                            .labelsHidden()
                            .frame(width: 270)
                        } else {
                            Text(store.config.emulators[system.emulator]?.name ?? system.emulator)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } footer: {
                Text("Weitere Systeme in config.json unter „systems“ ergänzen – ohne Code-Änderung.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private func optionBinding(_ system: Binding<SystemConfig>) -> Binding<Int> {
        Binding(
            get: {
                let s = system.wrappedValue
                return s.options?.firstIndex { $0.emulator == s.emulator && $0.core == s.core } ?? 0
            },
            set: { index in
                guard let option = system.wrappedValue.options?[index] else { return }
                system.wrappedValue.emulator = option.emulator
                system.wrappedValue.core = option.core
            }
        )
    }
}

// MARK: - Emulatoren

struct EmulatorSettings: View {
    @Environment(ConfigStore.self) private var store
    @Environment(EmulatorInstaller.self) private var installer
    @Environment(LibraryStore.self) private var library

    var body: some View {
        Form {
            Section {
                HStack {
                    Button("Alles für meine Spiele einrichten") {
                        let systems = store.config.systems.filter { $0.enabled && !(library.games[$0.id]?.isEmpty ?? true) }
                        installer.startSetUp(systems: systems, store: store)
                    }
                    .disabled(installer.isBusy)
                    Button("Installierte suchen") { installer.detectAll(store: store) }
                    Spacer()
                }
                if installer.isBusy { InstallerProgress(compact: true) }
                stateRow("cores", label: "RetroArch-Cores")
                stateRow("assets", label: "Zusatzdateien")
            } footer: {
                Text("Downloads kommen direkt von den offiziellen Seiten (libretro-Buildbot, GitHub-Releases, dolphin-emu.org, ppsspp.org) und landen in ~/Applications.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            ForEach(store.config.emulators.keys.sorted(), id: \.self) { key in
                if let emulator = store.config.emulators[key] {
                    emulatorSection(key: key, emulator: emulator)
                }
            }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder
    private func stateRow(_ key: String, label: String) -> some View {
        switch installer.state(key) {
        case .done(let text): LabeledContent(label) { Text(text).foregroundStyle(.green) }
        case .failed(let text): LabeledContent(label) { Text(text).foregroundStyle(.red) }
        default: EmptyView()
        }
    }

    private func emulatorSection(key: String, emulator: EmulatorConfig) -> some View {
        let found = LaunchPlanner.executable(inApp: emulator.path) != nil
        return Section {
            HStack {
                Image(systemName: found ? "checkmark.circle.fill" : "xmark.circle.fill")
                    .foregroundStyle(found ? .green : .orange)
                TextField("Pfad", text: pathBinding(key)).textFieldStyle(.roundedBorder).labelsHidden()
                Button("Wählen …") {
                    if let path = choosePath(directory: false, startAt: "/Applications").first { store.config.emulators[key]?.path = path }
                }
            }
            HStack {
                switch installer.state(key) {
                case .working(let text):
                    ProgressView().controlSize(.small)
                    Text(text).font(.caption)
                case .done(let text):
                    Text(text).font(.caption).foregroundStyle(.green)
                case .failed(let text):
                    Text(text).font(.caption).foregroundStyle(.red)
                case .idle:
                    Text(emulator.args.joined(separator: " ")).font(.caption.monospaced()).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                if emulator.install != nil {
                    Button(found ? "Aktualisieren" : "Installieren") {
                        installer.startInstall(key: key, store: store)
                    }
                    .disabled(installer.isBusy)
                }
                if key == "retroarch" && found {
                    Button("Cores laden") {
                        let cores = Array(Set(store.config.systems.filter { $0.enabled && $0.emulator == "retroarch" }.compactMap(\.core))).sorted()
                        installer.startCores(cores, store: store)
                    }
                    .disabled(installer.isBusy)
                    Button("Zusatzdateien laden") {
                        installer.startAssets(store: store)
                    }
                    .disabled(installer.isBusy)
                }
            }
            if emulator.experimental == true, let warning = emulator.warning {
                Label(warning, systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(.orange)
            }
        } header: {
            Text(emulator.name)
        }
    }

    private func pathBinding(_ key: String) -> Binding<String> {
        Binding(get: { store.config.emulators[key]?.path ?? "" }, set: { store.config.emulators[key]?.path = $0 })
    }
}

// MARK: - Controller

struct ControllerSettings: View {
    @Environment(ConfigStore.self) private var store
    @Environment(ControllerManager.self) private var controller

    var body: some View {
        @Bindable var store = store
        Form {
            Section("Verbunden") {
                HStack {
                    Image(systemName: controller.connectedName == nil ? "gamecontroller" : "gamecontroller.fill")
                        .foregroundStyle(controller.connectedName == nil ? Color.secondary : Color.green)
                    Text(controller.connectedName ?? "Kein Controller verbunden")
                }
                if controller.connectedName == nil {
                    Text("PS4-Controller koppeln: PS + Share gedrückt halten, bis die Lichtleiste blinkt, dann in Systemeinstellungen → Bluetooth verbinden.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Section {
                Picker("Profil für alle Systeme", selection: $store.config.controller.profile) {
                    Text("PlayStation 4 (DualShock 4)").tag("ps4")
                    Text("Nicht anpassen").tag("none")
                }
                Toggle("PS-Taste beendet sofort (sonst öffnet sie die Spielleiste)", isOn: $store.config.controller.quitWithHomeButton)
                Toggle("Share + Options beendet das Spiel", isOn: $store.config.controller.quitWithShareOptions)
            } header: {
                Text("Voreinstellung")
            } footer: {
                Text("RetroArch: automatische Controller-Profile, L3 + R3 öffnet das Menü. PCSX2 und Dolphin: Belegung wird beim Start gesetzt. Die Zuordnungen stehen in config.json unter „controllerPatches“ und sind dort frei änderbar.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Bedienung in RetroLauncher") {
                mapping("Kreuz / Options", "Spiel starten")
                mapping("Dreieck", "Details")
                mapping("Quadrat", "Favorit")
                mapping("Kreis", "Zurück")
                mapping("L1 / R1", "Vorheriges / nächstes System")
                mapping("Steuerkreuz / linker Stick", "Auswahl bewegen")
            }
        }
        .formStyle(.grouped)
    }

    private func mapping(_ button: String, _ action: String) -> some View {
        LabeledContent(button) { Text(action).foregroundStyle(.secondary) }
    }
}

// MARK: - Cover & Infos

struct CoverSettings: View {
    @Environment(ConfigStore.self) private var store
    @Environment(LibraryStore.self) private var library
    @Environment(EnrichmentService.self) private var enrichment
    @State private var cacheSize: Int64 = CoverService.cacheSize()

    private let sources: [(id: String, name: String)] = [
        ("local", "Lokal (Bild neben der ROM)"), ("libretro", "libretro-Thumbnails (ohne Anmeldung)"),
        ("steamgriddb", "SteamGridDB (API-Key)"), ("screenscraper", "ScreenScraper (Dev-Zugang)"),
    ]

    var body: some View {
        @Bindable var store = store
        Form {
            Section("Spielinfos") {
                Toggle("Beschreibung, Jahr, Entwickler und Genre automatisch laden (Wikipedia/Wikidata)", isOn: $store.config.metadata.enabled)
                Picker("Sprache", selection: $store.config.metadata.language) {
                    Text("Deutsch").tag("de")
                    Text("Englisch").tag("en")
                }
            }
            Section("Cover-Quellen (in dieser Reihenfolge)") {
                ForEach(sources.indices, id: \.self) { i in
                    Toggle(sources[i].name, isOn: sourceBinding(sources[i].id))
                }
            }
            Section("SteamGridDB") {
                SecureField("API-Key", text: $store.config.covers.steamGridDBKey)
                Link("API-Key erstellen", destination: URL(string: "https://www.steamgriddb.com/profile/preferences/api")!).font(.caption)
            }
            Section("ScreenScraper") {
                TextField("Dev-ID", text: $store.config.covers.screenScraper.devId)
                SecureField("Dev-Passwort", text: $store.config.covers.screenScraper.devPassword)
                TextField("Benutzer", text: $store.config.covers.screenScraper.user)
                SecureField("Passwort", text: $store.config.covers.screenScraper.password)
            }
            Section {
                Text("Cover, Infos, Wissenswertes und Speedruns werden einmal für alle Spiele geladen und dauerhaft gespeichert. Neu geladen wird nur auf Wunsch: hier für alles oder in den Details eines Spiels mit „Aktualisieren“.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Speicher") {
                LabeledContent("Cache", value: ByteCountFormatter.string(fromByteCount: cacheSize, countStyle: .file))
                if enrichment.isRunning {
                    LabeledContent(enrichment.phase.isEmpty ? "Lädt" : enrichment.phase) { Text("\(enrichment.done) / \(enrichment.total)").monospacedDigit() }
                }
                HStack {
                    Button("Fehlendes ergänzen") { enrichment.start(games: library.allGames, config: store.config) }
                    Button("Alles neu laden", role: .destructive) {
                        Task {
                            await enrichment.reloadEverything(games: library.allGames, config: store.config)
                            cacheSize = CoverService.cacheSize()
                            library.coverReloadToken += 1
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func sourceBinding(_ id: String) -> Binding<Bool> {
        Binding(get: { store.config.covers.sources.contains(id) },
                set: { on in
                    store.config.covers.sources.removeAll { $0 == id }
                    if on {
                        let order = sources.map { $0.id }
                        store.config.covers.sources.append(id)
                        store.config.covers.sources.sort { (order.firstIndex(of: $0) ?? 99) < (order.firstIndex(of: $1) ?? 99) }
                    }
                })
    }
}

// MARK: - Texturen

struct TextureSettings: View {
    @Environment(ConfigStore.self) private var store
    @Environment(TextureService.self) private var textures
    @State private var newName = ""
    @State private var newURL = ""
    @State private var newTarget = "~/Library/Application Support/PCSX2/textures"

    var body: some View {
        @Bindable var store = store
        Form {
            Section {
                Toggle("Texturen-Modul aktivieren", isOn: $store.config.textures.enabled)
            } footer: {
                Text("Lädt Texturpakete von einer selbst eingetragenen Quelle und legt sie im Zielordner ab (PCSX2: textures/<Serial>, Dolphin: Load/Textures/<Spiel-ID>). Zip-Dateien werden entpackt.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if store.config.textures.enabled {
                Section("Pakete") {
                    if store.config.textures.packs.isEmpty {
                        Text("Noch keine Pakete eingetragen.").foregroundStyle(.secondary)
                    }
                    ForEach(store.config.textures.packs) { pack in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(pack.name)
                                Text(pack.url).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                                Text("→ \(pack.targetDir)").font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                                statusText(textures.status[pack.id] ?? .idle)
                            }
                            Spacer()
                            if textures.status[pack.id] == .running {
                                ProgressView().controlSize(.small)
                            } else {
                                Button("Laden") { textures.download(pack) }
                            }
                            Button { store.config.textures.packs.removeAll { $0.id == pack.id } } label: { Image(systemName: "trash") }
                                .buttonStyle(.borderless)
                        }
                    }
                }
                Section("Paket hinzufügen") {
                    TextField("Name", text: $newName)
                    TextField("Download-URL", text: $newURL)
                    HStack {
                        TextField("Zielordner", text: $newTarget)
                        Button("Wählen …") { if let p = choosePath(directory: true).first { newTarget = p } }
                    }
                    Button("Hinzufügen") {
                        store.config.textures.packs.append(TexturePack(id: UUID().uuidString, name: newName.isEmpty ? "Texturpaket" : newName,
                                                                       url: newURL, targetDir: newTarget, unzip: true))
                        newName = ""; newURL = ""
                    }
                    .disabled(newURL.isEmpty || newTarget.isEmpty)
                }
            }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder
    private func statusText(_ status: TextureService.Status) -> some View {
        switch status {
        case .idle, .running: EmptyView()
        case .done(let message): Text(message).font(.caption).foregroundStyle(.green)
        case .failed(let message): Text(message).font(.caption).foregroundStyle(.red)
        }
    }
}

// MARK: - Skins

struct SkinSettings: View {
    @Environment(SkinManager.self) private var skins

    var body: some View {
        Form {
            Section {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 16)], spacing: 16) {
                    ForEach(skins.skins) { skin in
                        SkinPreview(skin: skin, selected: skin.id == skins.current.id)
                            .onTapGesture { withAnimation(.easeInOut(duration: 0.3)) { skins.select(skin) } }
                    }
                }
                .padding(.vertical, 6)
            } header: {
                Text("Skin wählen")
            } footer: {
                Text("Eigene Skins sind JSON-Dateien. Sie werden aus dem Skin-Ordner und aus einem Ordner „Skins“ neben deinem ROM-Ordner automatisch geladen.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Eigene Skins") {
                HStack {
                    Button("Skin-Datei importieren …") { skins.importSkin() }
                    Button("Skin-Ordner öffnen") { skins.openFolder() }
                    Button("Neu laden") { skins.reload(libraryFolders: []) }
                }
                if let error = skins.lastError {
                    Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).font(.callout)
                }
            }
        }
        .formStyle(.grouped)
    }
}

/// Kleine Vorschau eines Skins: Seitenfarbe, Karte, Akzent, Schrift.
struct SkinPreview: View {
    let skin: Skin
    let selected: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let colors = skin.colors
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topLeading) {
                colors.page.color
                HStack(spacing: 0) {
                    (colors.sidebar?.color ?? colors.card.color).frame(width: 46)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Aa")
                            .font(.system(size: 20, weight: .bold, design: skin.fontDesign))
                            .foregroundStyle(colors.text?.color ?? .primary)
                        RoundedRectangle(cornerRadius: CGFloat(min(skin.cornerRadius ?? 18, 14)) / 2, style: .continuous)
                            .fill(colors.card.color)
                            .frame(height: 30)
                            .overlay(alignment: .leading) {
                                Capsule().fill(colors.accent.color).frame(width: 42, height: 12).padding(.leading, 8)
                            }
                        Capsule().fill(colors.secondaryText.color.opacity(0.5)).frame(width: 70, height: 5)
                    }
                    .padding(10)
                }
            }
            .frame(height: 104)
            .environment(\.colorScheme, skin.colorScheme ?? scheme)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.1), lineWidth: selected ? 3 : 1)
            )
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(skin.name).font(.system(size: 13, weight: .semibold))
                    if let description = skin.description {
                        Text(description).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                }
                Spacer()
                if selected { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentColor) }
            }
        }
        .contentShape(Rectangle())
    }
}

// MARK: - Spielen

struct GameSettings: View {
    @Environment(ConfigStore.self) private var store

    private var gameBinding: Binding<GameWindowConfig> {
        Binding(get: { store.config.gameWindow }, set: { store.config.game = $0 })
    }

    var body: some View {
        let game = gameBinding
        Form {
            Section {
                Picker("Spiele starten", selection: game.mode) {
                    Text("Im randlosen Fenster").tag("window")
                    Text("Im Vollbild").tag("fullscreen")
                }
                .pickerStyle(.segmented)
                Toggle("Spielleiste anzeigen (Pause, Speichern, Shader, Auflösung, Lautstärke …)", isOn: game.showGameBar)
                Toggle("Bildfrequenz (FPS) anzeigen", isOn: game.showFPS)
            } header: {
                Text("Spielfenster")
            } footer: {
                Text("Die Spielleiste erscheint, wenn die Maus an den unteren Bildschirmrand geht oder die PS-Taste gedrückt wird. „Vollbild“ in der Leiste schaltet um. Volle Steuerung gibt es bei RetroArch-Systemen; PCSX2 und Dolphin bieten dort „Beenden“.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                Picker("Standard-Shader", selection: game.defaultShader) {
                    ForEach(ShaderPreset.all) { preset in
                        Text(preset.isInstalled ? preset.name : "\(preset.name) (nicht installiert)").tag(preset.id)
                    }
                }
                Text("Handhelds bekommen automatisch ein passendes Display-Raster, 3D-Systeme nutzen statt Shader die höhere interne Auflösung.")
                    .font(.caption).foregroundStyle(.secondary)
            } header: {
                Text("Bildqualität")
            }

            Section("Pro System") {
                ForEach(store.config.systems.filter { $0.enabled && store.config.emulators[$0.emulator]?.shaderArgs != nil }) { system in
                    HStack {
                        SystemBadge(system: system)
                        Text(system.name)
                        Spacer()
                        Picker("", selection: shaderBinding(system.id)) {
                            ForEach(ShaderPreset.all) { preset in
                                Text(preset.name).tag(preset.id)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 220)
                        Picker("", selection: factorBinding(system.id)) {
                            ForEach(1...6, id: \.self) { Text($0 == 1 ? "Original" : "\($0)×").tag($0) }
                        }
                        .labelsHidden()
                        .frame(width: 100)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func shaderBinding(_ id: String) -> Binding<String> {
        Binding(
            get: { store.system(id).map { store.config.shaderID(for: $0) } ?? "none" },
            set: { value in
                if let index = store.config.systems.firstIndex(where: { $0.id == id }) { store.config.systems[index].shader = value }
            }
        )
    }

    private func factorBinding(_ id: String) -> Binding<Int> {
        Binding(
            get: { store.system(id).map { store.config.factor(for: $0) } ?? 1 },
            set: { value in
                if let index = store.config.systems.firstIndex(where: { $0.id == id }) { store.config.systems[index].factor = value }
            }
        )
    }
}
