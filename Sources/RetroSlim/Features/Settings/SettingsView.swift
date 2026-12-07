import AppKit
import SwiftUI

struct SettingsView: View {
    @Environment(ConfigStore.self) private var store

    var body: some View {
        TabView {
            GeneralSettings().tabItem { Label("General", systemImage: "gearshape") }
            SkinSettings().tabItem { Label("Themes", systemImage: "paintpalette") }
            PageSectionsSettings().tabItem { Label("Pages", systemImage: "rectangle.3.group") }
            GameSettings().tabItem { Label("Play", systemImage: "play.rectangle") }
            SystemSettings().tabItem { Label("Systems", systemImage: "square.grid.3x3") }
            EmulatorSettings().tabItem { Label("Emulators", systemImage: "cpu") }
            ControllerSettings().tabItem { Label("Controller", systemImage: "gamecontroller") }
            AchievementSettings().tabItem { Label("Achievements", systemImage: "trophy") }
            CoverSettings().tabItem { Label("Covers & info", systemImage: "photo.on.rectangle") }
            TextureSettings().tabItem { Label("Textures", systemImage: "square.stack.3d.up") }
            UpdatesSettings().tabItem { Label("Updates", systemImage: "arrow.triangle.2.circlepath") }
            BackupSettings().tabItem { Label("Backup", systemImage: "clock.arrow.circlepath") }
            AboutSettings().tabItem { Label("About", systemImage: "info.circle") }
        }
        .frame(width: 900, height: 660)
        // Typing in a field changes the config with every key – write it once things calm down (and when the window closes)
        .task(id: store.config) {
            try? await Task.sleep(for: .milliseconds(600))
            if !Task.isCancelled { store.save() }
        }
        .onDisappear { store.save() }
    }
}

func choosePath(directory: Bool, startAt: String? = nil, multiple: Bool = false) -> [String] {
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
    @Environment(UserDataStore.self) private var userData
    @State private var importMessage: String?
    @AppStorage(SaveSync.enabledKey) private var iCloudSync = false
    @AppStorage("box3D") private var box3D = true
    @State private var importing = false

    var body: some View {
        @Bindable var store = store
        Form {
            Section {
                ForEach(store.config.libraryFolders, id: \.self) { folder in
                    HStack {
                        Image(systemName: "folder")
                        Text(folder).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Button("Remove") { store.config.libraryFolders.removeAll { $0 == folder } }
                    }
                }
                HStack {
                    Button("Add folder …") {
                        for path in choosePath(directory: true, multiple: true) where !store.config.libraryFolders.contains(path) {
                            store.config.libraryFolders.append(path)
                        }
                    }
                    Spacer()
                    Text("\(library.totalCount) games detected").foregroundStyle(.secondary)
                }
            } header: {
                Text("ROM folders")
            } footer: {
                Text("Any structure works: systems are detected by folder names (e.g. “PS2”, “Nintendo - Super Nintendo Entertainment System”) and unique file extensions.\(library.unassigned > 0 ? " \(library.unassigned) unassigned files." : "")")
                    .font(.caption).foregroundStyle(.secondary)
            }

            ExoCollectionsSection()

            Section("BIOS") {
                LabeledContent("BIOS folder") {
                    HStack {
                        Text(LaunchPlanner.biosRoot(config: store.config).abbreviatingTilde).lineLimit(1).truncationMode(.middle)
                        Button("Choose …") { if let p = choosePath(directory: true, startAt: store.config.biosDir).first { store.config.biosDir = p } }
                        Button("Open") {
                            let url = URL(fileURLWithPath: LaunchPlanner.biosRoot(config: store.config), isDirectory: true)
                            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
                            NSWorkspace.shared.open(url)
                        }
                    }
                }
                Text("Your own BIOS files, ideally sorted by system (e.g. BIOS/ps2, BIOS/psx). A “BIOS” folder inside or next to the ROM folder is detected automatically. RetroArch and PCSX2 are pointed to it.")
                    .font(.caption).foregroundStyle(.secondary)
                BiosStatusList(config: store.config)
            }

            Section("Play") {
                Toggle("Resume: save state on quit and load it on launch", isOn: $store.config.resume)
                Toggle("Sync saves via iCloud Drive (RetroArch systems)", isOn: $iCloudSync)
                    .disabled(!SaveSync.available)
                    .help(SaveSync.available ? "Saves and save states are kept in iCloud Drive → RetroSlim → Saves" : "iCloud Drive is not set up on this Mac")
                Toggle("HD-Upscaling", isOn: $store.config.upscaling.enabled)
                Picker("Internal resolution", selection: $store.config.upscaling.factor) {
                    ForEach(1...6, id: \.self) { factor in
                        Text(factor == 1 ? "Original" : "\(factor)× (≈ \(480 * factor)p)").tag(factor)
                    }
                }
                .disabled(!store.config.upscaling.enabled)
            }

            Section("Display") {
                Picker("Appearance", selection: $store.config.appearance) {
                    Text("Light").tag("light")
                    Text("Dark").tag("dark")
                    Text("System").tag("system")
                }
                .pickerStyle(.segmented)
                Toggle("Animated 3D box on the game page (drag or right stick to turn)", isOn: $box3D)
            }

            Section("Import from other apps") {
                Text("Takes over favorites, play counts and last-played dates for games that are also in your RetroSlim library.")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button("Import from ES-DE") { runImport(openEmu: false) }
                        .disabled(importing || !ImportService.esdeAvailable)
                    Button("Import from OpenEmu") { runImport(openEmu: true) }
                        .disabled(importing || !ImportService.openEmuAvailable)
                    Spacer()
                    if importing { ProgressView().controlSize(.small) }
                }
                if let importMessage { Text(importMessage).font(.callout).foregroundStyle(.secondary) }
            }

            Section("Configuration file") {
                Text(store.configURL.path.abbreviatingTilde).font(.callout.monospaced()).textSelection(.enabled)
                HStack {
                    Button("Show in Finder") { store.revealInFinder() }
                    Button("Open in editor") { store.openInEditor() }
                    Button("Reload") { store.load() }
                    Spacer()
                    Button("Reset this file", role: .destructive) { store.resetToDefaults() }
                }
                if let error = store.loadError {
                    Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red).font(.callout)
                }
            }
        }
        .formStyle(.grouped)
    }
}

extension GeneralSettings {
    /// File name (lower case) → library entry, including all language versions of a game.
    private var fileIndex: [String: String] {
        var files: [String: String] = [:]
        for game in library.allGames { files[game.fileName.lowercased()] = game.id }
        for (fileId, primary) in library.primaryOf { files[(fileId as NSString).lastPathComponent.lowercased()] = primary }
        return files
    }

    fileprivate func runImport(openEmu: Bool) {
        importing = true
        importMessage = nil
        let files = fileIndex
        Task {
            let entries: [ImportService.Entry] = await Task.detached(priority: .userInitiated) {
                openEmu ? ImportService.openEmuEntries() : ImportService.esdeEntries()
            }.value
            let matched = userData.importEntries(entries, files: files)
            let source = openEmu ? "OpenEmu" : "ES-DE"
            importMessage = entries.isEmpty
                ? "Nothing to import from \(source)."
                : "\(source): \(matched) of \(entries.count) entries matched games in your library."
            importing = false
        }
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
                            Text("Folder e.g. “\(system.folder)” · \(system.extensions.map { "." + $0 }.joined(separator: " "))")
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
                Text("Add more systems in config.json under “systems” – no code change needed.")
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
                    Button("Set up everything for my games") {
                        let systems = store.config.systems.filter { $0.enabled && !(library.games[$0.id]?.isEmpty ?? true) }
                        installer.startSetUp(systems: systems, store: store)
                    }
                    .disabled(installer.isBusy)
                    Button("Find installed") { installer.detectAll(store: store) }
                    Spacer()
                }
                if installer.isBusy { InstallerProgress(compact: true) }
                stateRow("cores", label: "RetroArch-Cores")
                stateRow("assets", label: "Assets")
            } footer: {
                Text("Downloads come straight from the official sites (libretro buildbot, GitHub releases, dolphin-emu.org, ppsspp.org) and go to ~/Applications.")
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
                TextField("Path", text: pathBinding(key)).textFieldStyle(.roundedBorder).labelsHidden()
                Button("Choose …") {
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
                    Button(sized(found ? "Refresh" : "Install", installer.size(emulator: key, store: store))) {
                        installer.startInstall(key: key, store: store)
                    }
                    .disabled(installer.isBusy)
                }
                if found { EmulatorMoreMenu(key: key) }
                if key == "retroarch" && found {
                    let cores = Array(Set(store.config.systems.filter { $0.enabled && $0.emulator == "retroarch" }.compactMap(\.core))).sorted()
                    Button(sized("Download cores", installer.size(cores: cores, store: store))) {
                        installer.startCores(cores, store: store)
                    }
                    .disabled(installer.isBusy)
                    Button(sized("Download assets", installer.sizeOfAssets(store: store))) {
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

    /// “Install · 142 MB” once the size is known.
    private func sized(_ title: String, _ bytes: Int64?) -> String {
        bytes.map { "\(title) · \(Bytes.text($0))" } ?? title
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
            Section("Controllers") {
                ControllerManagementView()
            }
            Section {
                Picker("Profile for all systems", selection: $store.config.controller.profile) {
                    Text("Automatic – the controller in use").tag("ps4")
                    Text("Don’t adjust").tag("none")
                }
                Toggle("PS/Xbox/Home button quits immediately (otherwise it opens the game bar)", isOn: $store.config.controller.quitWithHomeButton)
                Toggle("Both small menu buttons together quit the game", isOn: $store.config.controller.quitWithShareOptions)
            } header: {
                Text("Preset")
            } footer: {
                Text("RetroArch: automatic controller profiles, L3 + R3 opens the menu. PCSX2, Dolphin and PPSSPP: the controller in use is bound at launch (SDL), whatever its make. The mappings live in config.json under “controllerPatches” and can be edited freely.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Controls in RetroSlim") {
                mapping("Cross / Options", "Play game")
                mapping("Triangle", "Details")
                mapping("Square", "Favorite")
                mapping("Circle", "Back")
                mapping("L1 / R1", "Previous / next system")
                mapping("D-pad / left stick", "Move selection")
            }
        }
        .overlay {
            if controller.testing { ControllerTester() }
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
        ("local", "Local (image next to the ROM)"), ("libretro", "libretro thumbnails (no sign-in)"),
        ("launchbox", "LaunchBox Games DB (no sign-in, one-time download)"),
        ("hasheous", "Hasheous (matches by file hash, no sign-in)"),
        ("steamgriddb", "SteamGridDB (API key)"),
    ]

    var body: some View {
        @Bindable var store = store
        Form {
            Section("Game info") {
                Toggle("Load description, year, developer and genre automatically (Wikipedia/Wikidata)", isOn: $store.config.metadata.enabled)
            }
            Section("Cover sources (in this order)") {
                ForEach(sources.indices, id: \.self) { i in
                    Toggle(sources[i].name, isOn: sourceBinding(sources[i].id))
                }
            }
            Section("SteamGridDB") {
                SecureField("API-Key", text: $store.config.covers.steamGridDBKey)
                Link("Create API key", destination: URL(string: "https://www.steamgriddb.com/profile/preferences/api")!).font(.caption)
            }
            Section {
                Text("Covers, info and trivia are loaded once for all games and kept permanently; speedruns load when you open the details. Reloading only happens on request: here for everything, or in a game’s details with “Refresh”. A cover you pick yourself in a game’s details always wins. Images belong to their rights holders; they are only cached on this Mac and never shipped with the app.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Storage") {
                LabeledContent("Cache", value: ByteCountFormatter.string(fromByteCount: cacheSize, countStyle: .file))
                if enrichment.isRunning {
                    LabeledContent(enrichment.phase.isEmpty ? "Loading" : enrichment.phase) { Text("\(enrichment.done) / \(enrichment.total)").monospacedDigit() }
                }
                HStack {
                    Button("Fill in missing") { enrichment.start(games: library.allGames, config: store.config, force: true) }
                    Button("Reload everything", role: .destructive) {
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
    @Environment(LibraryStore.self) private var library
    @State private var newName = ""
    @State private var newURL = ""
    @State private var newTarget = "~/Library/Application Support/PCSX2/textures"
    @State private var onlyOwned = false

    private var emulatorKeys: [String] {
        let order = ["pcsx2", "dolphin", "ppsspp", "mupen64plus"]
        return textures.catalog.emulators.keys.sorted { (order.firstIndex(of: $0) ?? 99, $0) < (order.firstIndex(of: $1) ?? 99, $1) }
    }

    var body: some View {
        @Bindable var store = store
        Form {
            Section {
                Toggle("Offer HD textures", isOn: $store.config.textures.enabled)
                Toggle("Only show packs for games in my collection", isOn: $onlyOwned)
                    .disabled(!store.config.textures.enabled)
            } footer: {
                Text("Verified packs download with one click, are extracted automatically (zip, 7z, rar, tar) and placed in the emulator’s correct folder. Custom texture loading is switched on in the emulator. You can also do this per game in the game details.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if store.config.textures.enabled {
                ForEach(emulatorKeys, id: \.self) { key in
                    if let target = textures.catalog.emulators[key] {
                        emulatorSection(key: key, target: target)
                    }
                }
                customSection
            }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder
    private func emulatorSection(key: String, target: TextureTarget) -> some View {
        let packs = textures.catalog.packs.filter { $0.emulator == key }
            .filter { !onlyOwned || ownedGame(for: $0) != nil }
        Section {
            HStack {
                if textures.isLoadingEnabled(for: key) {
                    Label("Custom textures are loaded", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                } else {
                    Label("Custom texture loading is off", systemImage: "circle.dashed").foregroundStyle(.secondary)
                    Button("Turn on") { _ = textures.enableLoading(for: key) }
                }
                Spacer()
                Button("Open folder") {
                    let root = TextureService.rootURL(target, config: store.config)
                    try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
                    NSWorkspace.shared.open(root)
                }
            }
            .font(.callout)
            if packs.isEmpty {
                Text(onlyOwned ? "No matching game in your collection." : "No packs in the catalog.").foregroundStyle(.secondary)
            }
            ForEach(packs) { pack in
                TexturePackRow(pack: pack, game: ownedGame(for: pack), showGame: true)
            }
        } header: {
            Text(target.name)
        } footer: {
            Text(TextureService.rootURL(target, config: store.config).path.abbreviatingTilde)
                .font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
        }
    }

    private func ownedGame(for pack: HDTexturePack) -> Game? {
        (library.games[pack.system] ?? []).first { textures.catalog.packs(for: $0).contains(pack) }
    }

    private var customSection: some View {
        @Bindable var store = store
        return Section {
            ForEach(store.config.textures.packs) { pack in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(pack.name)
                        Text(pack.url).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                        Text("→ \(pack.targetDir)").font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                        TextureStateText(state: textures.status[pack.id] ?? .idle)
                    }
                    Spacer()
                    if textures.status[pack.id]?.isBusy == true {
                        let meter = DownloadMeter.shared.progress("texture:" + pack.id)
                        DownloadStatus(progress: meter, label: meter == nil ? "Extracting" : nil, barWidth: 90)
                    } else {
                        let size = DownloadMeter.shared.size(of: URL(string: pack.url))
                        Button(size.map { "Load · \(Bytes.text($0))" } ?? "Load") { textures.download(pack) }
                    }
                    Button { store.config.textures.packs.removeAll { $0.id == pack.id } } label: { Image(systemName: "trash") }
                        .buttonStyle(.borderless)
                }
            }
            TextField("Name", text: $newName)
            TextField("Download-URL", text: $newURL)
            HStack {
                TextField("Target folder", text: $newTarget)
                Button("Choose …") { if let p = choosePath(directory: true).first { newTarget = p } }
            }
            HStack {
                Button("Add") {
                    store.config.textures.packs.append(TexturePack(id: UUID().uuidString, name: newName.isEmpty ? "Texture pack" : newName,
                                                                   url: newURL, targetDir: newTarget, unzip: true))
                    newName = ""; newURL = ""
                }
                .disabled(newURL.isEmpty || newTarget.isEmpty)
                Spacer()
                Button("Open catalog file") {
                    let file = TextureCatalog.userFile
                    if !FileManager.default.fileExists(atPath: file.path) {
                        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                        try? Data(#"{ "emulators": {}, "packs": [] }"#.utf8).write(to: file)
                    }
                    NSWorkspace.shared.open(file)
                }
                Button("Reload catalog") { textures.reloadCatalog() }
            }
        } header: {
            Text("Custom sources")
        } footer: {
            Text("Custom packs: enter the download URL and target folder – archives are extracted automatically. Permanent catalog entries belong in textures.json (same format as the built-in catalog).")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

// MARK: - Themes

struct SkinSettings: View {
    @Environment(SkinManager.self) private var skins

    var body: some View {
        Form {
            Section {
                let rows: [[Skin]] = stride(from: 0, to: skins.skins.count, by: 2).map { Array(skins.skins[$0..<min($0 + 2, skins.skins.count)]) }
                VStack(spacing: 18) {
                    ForEach(rows, id: \.first?.id) { row in
                        HStack(alignment: .top, spacing: 16) {
                            ForEach(row) { skin in
                                SkinPreview(skin: skin, selected: skin.id == skins.current.id)
                                    .frame(maxWidth: .infinity)
                                    .onTapGesture { withAnimation(.easeInOut(duration: 0.3)) { skins.select(skin) } }
                            }
                            if row.count == 1 { Color.clear.frame(maxWidth: .infinity) }
                        }
                    }
                }
                .padding(.vertical, 6)
            } header: {
                Text("Choose theme")
            } footer: {
                Text("A theme defines layout (Classic, Showcase, TV), colors, font and background. Custom themes are JSON files with the fields layout, effect and colors – they are loaded from the theme folder and from a “Skins” folder next to your ROM folder.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Custom themes") {
                HStack {
                    Button("Import theme file …") { skins.importSkin() }
                    Button("Open theme folder") { skins.openFolder() }
                    Button("Reload") { skins.reload(libraryFolders: []) }
                }
                if let error = skins.lastError {
                    Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).font(.callout)
                }
            }
        }
        .formStyle(.grouped)
    }
}

/// Theme preview: shows layout, colors, font and effect in miniature.
struct SkinPreview: View {
    let skin: Skin
    let selected: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let colors = skin.colors
        let radius = CGFloat(min(skin.cornerRadius ?? 18, 14)) / 3
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topLeading) {
                colors.page.color
                effect
                HStack(spacing: 0) {
                    (colors.sidebar?.color ?? colors.card.color).opacity(0.92).frame(width: 34)
                    layoutSketch(radius: radius)
                        .padding(8)
                }
            }
            .frame(height: 118)
            .environment(\.colorScheme, skin.colorScheme ?? scheme)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.1), lineWidth: selected ? 3 : 1)
            )
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text(skin.name).font(.system(size: 13, weight: .semibold, design: skin.fontDesign))
                        Text(skin.themeLayout.label)
                            .font(.system(size: 9, weight: .bold))
                            .padding(.horizontal, 5).padding(.vertical, 1.5)
                            .background(Color.primary.opacity(0.08), in: Capsule())
                    }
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

    @ViewBuilder
    private var effect: some View {
        switch skin.themeEffect {
        case .vaporwave:
            ZStack(alignment: .bottomTrailing) {
                LinearGradient(colors: [Color(red: 0.3, green: 0.07, blue: 0.4), Color(red: 0.8, green: 0.2, blue: 0.55)], startPoint: .top, endPoint: .bottom)
                Circle().fill(LinearGradient(colors: [.yellow, .pink], startPoint: .top, endPoint: .bottom))
                    .frame(width: 44, height: 44).offset(x: -18, y: 6)
            }
            .opacity(0.8)
        case .aurora:
            Ellipse().fill((skin.colors.accent2 ?? skin.colors.accent).color.opacity(0.45)).blur(radius: 26).frame(width: 140, height: 60).offset(x: 60, y: -10)
        case .meta:
            EmptyView()
        case .frost:
            ZStack {
                RadialGradient(colors: [Color.white.opacity(0.9), Color.clear], center: .topLeading, startRadius: 0, endRadius: 150)
                RadialGradient(colors: [skin.colors.accent.color.opacity(0.18), Color.clear], center: .bottomTrailing, startRadius: 0, endRadius: 140)
            }
        case .steam:
            LinearGradient(colors: [ThemeStyles.steamGlow, ThemeStyles.steamBottom], startPoint: .topLeading, endPoint: .bottomTrailing)
        case .laylow:
            ZStack {
                RadialGradient(colors: [skin.colors.accent.color.opacity(0.55), Color.clear], center: .topLeading, startRadius: 0, endRadius: 150)
                RadialGradient(colors: [(skin.colors.accent2 ?? skin.colors.accent).color.opacity(0.45), Color.clear], center: .bottomTrailing, startRadius: 0, endRadius: 140)
            }
        case .none:
            EmptyView()
        }
    }

    @ViewBuilder
    private func layoutSketch(radius: CGFloat) -> some View {
        let card = skin.colors.card.color
        let accent = skin.colors.accent.color
        let text = skin.colors.text?.color ?? .primary
        switch skin.themeLayout {
        case .classic:
            VStack(alignment: .leading, spacing: 5) {
                Text("Aa").font(.system(size: 15, weight: .bold, design: skin.fontDesign)).foregroundStyle(text)
                RoundedRectangle(cornerRadius: radius).fill(accent.opacity(0.85)).frame(height: 30)
                HStack(spacing: 4) { ForEach(0..<5, id: \.self) { _ in RoundedRectangle(cornerRadius: radius / 2).fill(card).frame(height: 30) } }
            }
        case .showcase:
            HStack(alignment: .center, spacing: 5) {
                RoundedRectangle(cornerRadius: radius / 2).fill(card.opacity(0.6)).frame(width: 22, height: 40)
                RoundedRectangle(cornerRadius: radius / 2).fill(card.opacity(0.8)).frame(width: 30, height: 52)
                RoundedRectangle(cornerRadius: radius / 2).fill(accent).frame(width: 44, height: 70).shadow(color: accent.opacity(0.6), radius: 6)
                RoundedRectangle(cornerRadius: radius / 2).fill(card.opacity(0.8)).frame(width: 30, height: 52)
                RoundedRectangle(cornerRadius: radius / 2).fill(card.opacity(0.6)).frame(width: 22, height: 40)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .tv:
            VStack(alignment: .leading, spacing: 5) {
                ZStack(alignment: .bottomLeading) {
                    RoundedRectangle(cornerRadius: radius).fill(LinearGradient(colors: [accent.opacity(0.5), card], startPoint: .topTrailing, endPoint: .bottomLeading))
                    Text("Aa").font(.system(size: 16, weight: .heavy, design: skin.fontDesign)).foregroundStyle(text).padding(5)
                }
                .frame(height: 52)
                HStack(spacing: 4) { ForEach(0..<4, id: \.self) { i in RoundedRectangle(cornerRadius: radius / 2).fill(i == 0 ? accent : card).frame(height: 30) } }
            }
        }
    }
}

// MARK: - Play

struct GameSettings: View {
    @Environment(ConfigStore.self) private var store

    private var gameBinding: Binding<GameWindowConfig> {
        Binding(get: { store.config.gameWindow }, set: { store.config.game = $0 })
    }

    var body: some View {
        let game = gameBinding
        Form {
            Section {
                Picker("Launch games", selection: game.mode) {
                    Text("Windowed").tag("window")
                    Text("Fullscreen").tag("fullscreen")
                }
                .pickerStyle(.segmented)
                Toggle("Show game bar (pause, save, shader, resolution, volume …)", isOn: game.showGameBar)
                Toggle("Show frame rate (FPS)", isOn: game.showFPS)
            } header: {
                Text("Game window")
            } footer: {
                Text("The game bar appears when you move the mouse and hides when it rests – like VLC. Drag the handle on the left to move it. The PS button opens it too. “Fullscreen” in the bar toggles the mode. Full control is available for RetroArch systems; PCSX2 and Dolphin offer “Quit” there.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                Picker("Default shader", selection: game.defaultShader) {
                    ForEach(ShaderPreset.all) { preset in
                        Text(preset.isInstalled ? preset.name : "\(preset.name) (not installed)").tag(preset.id)
                    }
                }
                Text("Handhelds automatically get a matching display grid; 3D systems use higher internal resolution instead of shaders.")
                    .font(.caption).foregroundStyle(.secondary)
            } header: {
                Text("Image quality")
            }

            Section("Per system") {
                ForEach(store.config.systems.filter { $0.enabled && store.config.emulators[$0.emulator]?.shaderArgs != nil }) { system in
                    HStack {
                        SystemLogoPanel(system: system, radius: 6, padding: 4)
                            .frame(width: 54, height: 30)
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

// MARK: - About

/// Version and where the data comes from (the pages themselves stay free of source labels).
struct AboutSettings: View {
    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "–"
        return "Version " + short
    }

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text("RetroSlim").font(.title2.weight(.bold))
                    Text(version).foregroundStyle(.secondary)
                    Text("A slim home for your retro games. Made with love for pixels.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            }
            Section("Ratings") {
                Text("The stars on a game page come from the first of these sources that knows the game, rounded to half stars.")
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(RatingService.sources, id: \.name) { source in
                    LabeledContent(source.name) { Text(source.note).foregroundStyle(.secondary) }
                }
            }
            Section("Where everything comes from") {
                Text("Credit where credit’s due – these folks keep the retro world going. The rest of the app stays quiet about it so you can look at the games.")
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(AboutCredits.rows, id: \.0) { row in
                    LabeledContent(row.0) { Text(row.1).foregroundStyle(.secondary).multilineTextAlignment(.trailing) }
                }
            }
            Section("Retronews") {
                Text(NewsService.builtInFeeds.map(\.name).joined(separator: " · "))
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Section("Free games") {
                ForEach(AboutCredits.freeGames, id: \.0) { row in
                    LabeledContent(row.0) { Text(row.1).foregroundStyle(.secondary).multilineTextAlignment(.trailing) }
                }
                Text("Only games their makers give away on purpose. Ports and clones of other people’s games stay out – we checked.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

/// Sources the app uses – listed once here instead of all over the UI.
enum AboutCredits {
    static let rows: [(String, String)] = [
        ("Game info & backstory", "Wikipedia · Wikidata"),
        ("Covers", "libretro thumbnails · LaunchBox Games DB · Hasheous · SteamGridDB"),
        ("Achievements", "RetroAchievements"),
        ("Speedruns", "speedrun.com (updated weekly)"),
        ("Cheats", "libretro cheat database"),
        ("Emulation", "RetroArch & libretro cores"),
        ("DOS & Windows 3.x", "DOSBox Staging (GPL-2.0+), installed separately – eXo collections stay yours, we only read them"),
        ("Updates", "Sparkle (MIT) · emulators from their official releases · cores from the libretro buildbot"),
    ]
    static let freeGames: [(String, String)] = [
        ("Homebrew Hub", "Game Boy, GBC, GBA and NES homebrew from gbdev.io and nesdev.org"),
        ("SMS Power!", "Master System and Game Gear homebrew"),
        ("Retrobrews", "SNES, Mega Drive and Atari 2600 – shared with the makers' approval"),
        ("ScummVM", "Adventures their makers released as freeware"),
        ("Internet Archive", "Hand-picked uploads by the makers, each with a licence"),
    ]
}
