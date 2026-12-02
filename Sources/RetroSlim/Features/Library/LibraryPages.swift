import AppKit
import SwiftUI

enum SortMode: String, CaseIterable, Identifiable {
    case title = "Titel"
    case recent = "Zuletzt gespielt"
    case year = "Erscheinungsjahr"
    var id: String { rawValue }
}

/// Seite eines Systems: große Überschrift, Konsolenfoto, Einrichtungs-Hinweise, Raster.
struct SystemPage: View {
    @Environment(ConfigStore.self) private var store
    @Environment(LibraryStore.self) private var library
    @Environment(UserDataStore.self) private var userData
    let system: SystemConfig
    let games: [Game]
    let searching: Bool
    @Binding var selection: String?
    @Binding var columns: Int
    @Binding var sort: SortMode
    @AppStorage(SectionPage.system.key) private var sectionOrder = ""

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 30) {
                    header
                    ForEach(PageSectionOrder.visible(.system, sectionOrder), id: \.self) { id in
                        if id == "setup" {
                            SystemSetupBanner(system: system)
                        } else if id == "games" {
                            if games.isEmpty {
                                emptyState
                            } else {
                                GameGrid(games: games, selection: $selection, columns: $columns)
                            }
                        }
                    }
                }
                .padding(.horizontal, 44)
                .padding(.vertical, 36)
                .frame(maxWidth: 1400, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .themePage()
            .onChange(of: selection) {
                guard let selection else { return }
                withAnimation(.easeInOut(duration: 0.25)) { proxy.scrollTo(selection, anchor: .center) }
            }
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 30) {
            VStack(alignment: .leading, spacing: 8) {
                Text(Theme.title(system.name))
                    .font(Theme.hero(54))
                    .tracking(-1)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text(subtitle)
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(Theme.secondaryText)
                Picker("Sortieren", selection: $sort) {
                    ForEach(SortMode.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 380)
                .padding(.top, 10)
            }
            Spacer()
            SystemLogoPanel(system: system, radius: Theme.cornerRadius, padding: 26)
                .frame(width: 320, height: 180)
                .shadow(color: Theme.shadow, radius: 14, y: 5)
        }
    }

    private var subtitle: String {
        let count = library.games[system.id]?.count ?? 0
        let emu = store.config.emulators[system.emulator]?.name ?? system.emulator
        let core = system.core.map { " · Core \($0)" } ?? ""
        return "\(count == 1 ? "1 Spiel" : "\(count.formatted()) Spiele") · \(emu)\(core)"
    }

    @ViewBuilder
    private var emptyState: some View {
        if searching {
            ContentUnavailableView.search
        } else {
            VStack(spacing: 14) {
                Image(systemName: system.symbol).font(.system(size: 40, weight: .light)).foregroundStyle(Theme.secondaryText)
                Text("Noch keine \(system.name)-Spiele").font(.system(size: 22, weight: .bold))
                Text("Lege eigene Spiele in einen Ordner namens „\(system.folder)“ in deinem ROM-Ordner. Unterstützt: \(system.extensions.map { "." + $0 }.joined(separator: ", "))")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Theme.secondaryText)
                    .frame(maxWidth: 520)
                if let folder = LibraryScanner.defaultFolderURL(for: system, libraryFolders: store.config.libraryFolders) {
                    Button("Ordner anlegen und öffnen") {
                        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                        NSWorkspace.shared.open(folder)
                    }
                    .buttonStyle(PillButtonStyle())
                }
            }
            .frame(maxWidth: .infinity)
            .padding(50)
            .card()
        }
    }
}

/// Favoriten, Zuletzt gespielt, Suchergebnisse.
struct CollectionPage: View {
    let title: String
    let subtitle: String
    let games: [Game]
    let emptyText: String
    let emptySymbol: String
    @Binding var selection: String?
    @Binding var columns: Int

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 30) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(Theme.title(title)).font(Theme.hero(54)).tracking(-1)
                        Text(subtitle).font(.system(size: 19, weight: .medium)).foregroundStyle(Theme.secondaryText)
                    }
                    if games.isEmpty {
                        VStack(spacing: 12) {
                            Image(systemName: emptySymbol).font(.system(size: 40, weight: .light)).foregroundStyle(Theme.secondaryText)
                            Text(emptyText).foregroundStyle(Theme.secondaryText).multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(50)
                        .card()
                    } else {
                        GameGrid(games: games, selection: $selection, columns: $columns, showSystem: true)
                    }
                }
                .padding(.horizontal, 44)
                .padding(.vertical, 36)
                .frame(maxWidth: 1400, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .themePage()
            .onChange(of: selection) {
                guard let selection else { return }
                withAnimation(.easeInOut(duration: 0.25)) { proxy.scrollTo(selection, anchor: .center) }
            }
        }
    }
}

/// Warnungen und Ein-Klick-Einrichtung für ein System (fehlender Emulator/Core, experimentell).
struct SystemSetupBanner: View {
    @Environment(ConfigStore.self) private var store
    @Environment(EmulatorInstaller.self) private var installer
    let system: SystemConfig

    var body: some View {
        let emulator = store.config.emulators[system.emulator]
        let installed = emulator.map { LaunchPlanner.executable(inApp: $0.path) != nil } ?? false
        let coreMissing: Bool = {
            guard installed, let core = system.core, let emu = emulator else { return false }
            let dir = (emu.coresDir ?? "").expandingTilde
            return !FileManager.default.fileExists(atPath: "\(dir)/\(core)_libretro.dylib")
        }()
        let biosHints = LaunchPlanner.biosWarnings(for: system, vars: LaunchPlanner.variables(for: system, config: store.config))

        VStack(spacing: 12) {
            if let emulator, !installed || coreMissing {
                banner(icon: "arrow.down.circle.fill", color: Theme.blue,
                       title: installed ? "Core „\(system.core ?? "")“ fehlt" : "\(emulator.name) ist noch nicht installiert",
                       text: "Ein Klick lädt alles Nötige von der offiziellen Quelle und richtet den PS4-Controller ein.") {
                    if installer.isBusy {
                        InstallerProgress().frame(width: 300)
                    } else {
                        Button("Jetzt einrichten") {
                            installer.startSetUp(systems: [system], store: store)
                        }
                        .buttonStyle(PillButtonStyle())
                    }
                }
                if case .failed(let message) = installer.state(system.emulator) {
                    Text(message).font(.callout).foregroundStyle(.red).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            if let emulator, emulator.experimental == true, let warning = emulator.warning {
                banner(icon: "exclamationmark.triangle.fill", color: .orange, title: "Experimentell", text: warning) { EmptyView() }
            }
            if !biosHints.isEmpty {
                banner(icon: "cpu", color: .purple, title: "BIOS benötigt", text: biosHints.joined(separator: "\n")) {
                    Button("BIOS-Ordner öffnen") {
                        let url = URL(fileURLWithPath: LaunchPlanner.biosDir(for: system, config: store.config), isDirectory: true)
                        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
                        NSWorkspace.shared.open(url)
                    }
                    .buttonStyle(PillButtonStyle(prominent: false))
                }
            }
        }
    }

    private func banner<Accessory: View>(icon: String, color: Color, title: String, text: String,
                                          @ViewBuilder accessory: () -> Accessory) -> some View {
        HStack(alignment: .center, spacing: 16) {
            Image(systemName: icon).font(.system(size: 24)).foregroundStyle(color)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 16, weight: .semibold))
                Text(text).font(.system(size: 13)).foregroundStyle(Theme.secondaryText).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            accessory()
        }
        .padding(20)
        .card(radius: 16)
    }
}

/// Alle Spiele aller Systeme, filterbar nach System und sortierbar.
struct AllGamesPage: View {
    @Environment(ConfigStore.self) private var store
    @Environment(LibraryStore.self) private var library
    let games: [Game]
    @Binding var filter: String
    @Binding var selection: String?
    @Binding var columns: Int
    @Binding var sort: SortMode

    private var systems: [SystemConfig] {
        store.config.systems.filter { $0.enabled && !(library.games[$0.id]?.isEmpty ?? true) }
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Alle Spiele.").font(Theme.hero(54)).tracking(-1)
                        Text("\(games.count.formatted()) von \(library.totalCount.formatted()) Titeln")
                            .font(Theme.font(19, .medium))
                            .foregroundStyle(Theme.secondaryText)
                    }
                    FlowLayout(spacing: 8, lineSpacing: 8) {
                        chip("Alle", count: library.totalCount, selected: filter == "all") { filter = "all" }
                        ForEach(systems) { system in
                            chip(system.name, count: library.games[system.id]?.count ?? 0, selected: filter == system.id) { filter = system.id }
                        }
                    }
                    Picker("Sortieren", selection: $sort) {
                        ForEach(SortMode.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 380)
                    GameGrid(games: games, selection: $selection, columns: $columns, showSystem: true)
                }
                .padding(.horizontal, 44)
                .padding(.vertical, 36)
                .frame(maxWidth: 1400, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .themePage()
            .onChange(of: selection) {
                guard let selection else { return }
                withAnimation(.easeInOut(duration: 0.25)) { proxy.scrollTo(selection, anchor: .center) }
            }
        }
    }

    private func chip(_ title: String, count: Int, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(title)
                Text(count.formatted()).foregroundStyle(selected ? .white.opacity(0.75) : Theme.secondaryText)
            }
            .font(Theme.font(13, .medium))
            .fixedSize()
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .foregroundStyle(selected ? Color.white : Theme.text)
            .background(selected ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Theme.card), in: Capsule())
            .overlay(Capsule().strokeBorder(Color.black.opacity(selected ? 0 : 0.08), lineWidth: 0.5))
        }
        .buttonStyle(.plain)
    }
}
