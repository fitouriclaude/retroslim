import AppKit
import SwiftUI

/// Saves of a game: show, export, import and search online.
struct SaveStateSection: View {
    @Environment(ConfigStore.self) private var store
    @Environment(EmulatorLauncher.self) private var launcher
    let game: Game
    @State private var found: [SaveStateService.Found] = []
    @State private var message: String?

    private var system: SystemConfig? { store.system(game.systemId) }
    private var emulator: EmulatorConfig? { system.flatMap { store.config.emulators[$0.emulator] } }
    private var supported: Bool { emulator?.control == "retroarch" && system?.core != nil }
    private var isRunning: Bool { launcher.running?.game.id == game.id }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Saves").font(Theme.font(20, .bold))
                Spacer()
            }
            if supported {
                Text(summary).font(Theme.font(14)).foregroundStyle(Theme.secondaryText)
                if !previews.isEmpty { previewStrip }
                HStack(spacing: 10) {
                    Button { runExport() } label: { Label("Export", systemImage: "square.and.arrow.up") }
                        .buttonStyle(PillButtonStyle(prominent: false))
                        .disabled(found.isEmpty)
                        .help("Back up save data and save states as ZIP")
                    Button { runImport() } label: { Label("Import", systemImage: "square.and.arrow.down") }
                        .buttonStyle(PillButtonStyle(prominent: false))
                        .disabled(isRunning)
                        .help(isRunning ? "Quit the game first" : "Import ZIP or .srm/.sav/.state files")
                    if let url = SaveStateService.onlineSearchURL(for: game) {
                        Button { NSWorkspace.shared.open(url) } label: { Label("Search online", systemImage: "globe") }
                            .buttonStyle(PillButtonStyle(prominent: false))
                            .help("Find saves on GameFAQs – import downloaded files here")
                    }
                }
                if let message {
                    Text(message).font(Theme.font(12, .medium)).foregroundStyle(Theme.accent)
                }
                Text("Online: GameFAQs collects saves for many games (“Saves” section). Matching files (.srm, .sav, .state or ZIP) can be imported directly.")
                    .font(Theme.font(12)).foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(unsupportedNote).font(Theme.font(14)).foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .task(id: game.id) { reload() }
        .onChange(of: launcher.running == nil) { reload() }
    }

    /// Save states with a screenshot (RetroArch writes “<ROM>.state1.png”), newest first.
    private var previews: [SaveStateService.Found] {
        let pngs: [SaveStateService.Found] = found.filter { $0.isState && $0.suffix.hasSuffix("png") }
        func date(_ f: SaveStateService.Found) -> Date {
            (try? f.url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
        }
        return Array(pngs.sorted { date($0) > date($1) }.prefix(6))
    }

    private var previewStrip: some View {
        // Wraps into rows that fill the column – nothing runs out of the window
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12, alignment: .top)], alignment: .leading, spacing: 14) {
            ForEach(previews, id: \.self) { state in
                SaveStatePreview(state: state)
            }
        }
        .padding(.vertical, 4)
    }

    private var summary: String {
        let saves = found.filter { !$0.isState && !$0.suffix.hasSuffix("png") }.count
        let states = found.filter { $0.isState && !$0.suffix.hasSuffix("png") }.count
        if saves == 0 && states == 0 { return "No saves yet." }
        var parts: [String] = []
        if saves > 0 { parts.append(saves == 1 ? "1 save file" : "\(saves) save files") }
        if states > 0 { parts.append(states == 1 ? "1 save state" : "\(states) save states") }
        return parts.joined(separator: " · ")
    }

    private var unsupportedNote: String {
        switch emulator?.name {
        case "PCSX2"?: return "PS2 saves live on PCSX2’s shared memory card. Import and export there via Settings → Memory Cards."
        case "Dolphin"?: return "Dolphin manages GameCube and Wii saves itself: Tools → Memory Card Manager or import/export saves."
        default: return "RetroSlim doesn’t manage saves for this emulator directly – use the emulator itself."
        }
    }

    private func reload() {
        guard supported, let system, let emulator else { found = []; return }
        found = SaveStateService.find(for: game, system: system, emulator: emulator)
    }

    private func runExport() {
        let list = found
        Task { message = await SaveStateService.export(list, game: game) }
    }

    private func runImport() {
        guard let system, let emulator, !isRunning else { return }
        message = SaveStateService.importFiles(for: game, system: system, emulator: emulator)
        reload()
    }
}

/// Screenshot of a save state with its slot.
private struct SaveStatePreview: View {
    let state: SaveStateService.Found
    @State private var image: NSImage?

    private var label: String {
        let raw: String = state.suffix.replacingOccurrences(of: ".png", with: "")
        if raw == "state.auto" { return "Auto save" }
        let slot: String = raw.replacingOccurrences(of: "state", with: "")
        return "Slot " + (slot.isEmpty ? "0" : slot)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack {
                Color.black.opacity(0.2)
                if let image { Image(nsImage: image).resizable().interpolation(.none).aspectRatio(contentMode: .fit) }
            }
            .aspectRatio(4.0 / 3.0, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            Text(label).font(Theme.font(12, .medium)).foregroundStyle(Theme.secondaryText)
        }
        .task(id: state.url) {
            let url: URL = state.url
            let data: Data? = await Task.detached(priority: .utility) { try? Data(contentsOf: url) }.value
            image = data.flatMap { NSImage(data: $0) }
        }
    }
}
