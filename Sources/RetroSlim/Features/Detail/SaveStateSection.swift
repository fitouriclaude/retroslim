import AppKit
import SwiftUI

/// Spielstände eines Spiels: anzeigen, exportieren, importieren und online suchen.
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
                Text("Spielstände").font(Theme.font(20, .bold))
                Spacer()
            }
            if supported {
                Text(summary).font(Theme.font(14)).foregroundStyle(Theme.secondaryText)
                HStack(spacing: 10) {
                    Button { runExport() } label: { Label("Exportieren", systemImage: "square.and.arrow.up") }
                        .buttonStyle(PillButtonStyle(prominent: false))
                        .disabled(found.isEmpty)
                        .help("Speicherdaten und Savestates als ZIP sichern")
                    Button { runImport() } label: { Label("Importieren", systemImage: "square.and.arrow.down") }
                        .buttonStyle(PillButtonStyle(prominent: false))
                        .disabled(isRunning)
                        .help(isRunning ? "Erst das Spiel beenden" : "ZIP oder .srm/.sav/.state-Dateien übernehmen")
                    if let url = SaveStateService.onlineSearchURL(for: game) {
                        Button { NSWorkspace.shared.open(url) } label: { Label("Online suchen", systemImage: "globe") }
                            .buttonStyle(PillButtonStyle(prominent: false))
                            .help("Spielstände bei GameFAQs suchen – heruntergeladene Dateien hier importieren")
                    }
                }
                if let message {
                    Text(message).font(Theme.font(12, .medium)).foregroundStyle(Theme.accent)
                }
                Text("Online: GameFAQs sammelt Spielstände vieler Spiele (Bereich „Saves“). Passende Dateien (.srm, .sav, .state oder ZIP) lassen sich direkt importieren.")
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

    private var summary: String {
        let saves = found.filter { !$0.isState && !$0.suffix.hasSuffix("png") }.count
        let states = found.filter { $0.isState && !$0.suffix.hasSuffix("png") }.count
        if saves == 0 && states == 0 { return "Noch keine Spielstände vorhanden." }
        var parts: [String] = []
        if saves > 0 { parts.append(saves == 1 ? "1 Speicherdatei" : "\(saves) Speicherdateien") }
        if states > 0 { parts.append(states == 1 ? "1 Savestate" : "\(states) Savestates") }
        return parts.joined(separator: " · ")
    }

    private var unsupportedNote: String {
        switch emulator?.name {
        case "PCSX2"?: return "PS2-Spielstände liegen auf der gemeinsamen Memory Card von PCSX2. Import und Export gehen dort über Einstellungen → Memory Cards."
        case "Dolphin"?: return "GameCube- und Wii-Spielstände verwaltet Dolphin selbst: Werkzeuge → Memory Card Manager bzw. Spielstände importieren/exportieren."
        default: return "Für diesen Emulator verwaltet RetroSlim die Spielstände nicht direkt – das geht im Emulator selbst."
        }
    }

    private func reload() {
        guard supported, let system, let emulator else { found = []; return }
        found = SaveStateService.find(for: game, system: system, emulator: emulator)
    }

    private func runExport() {
        message = SaveStateService.export(found, game: game)
    }

    private func runImport() {
        guard let system, let emulator, !isRunning else { return }
        message = SaveStateService.importFiles(for: game, system: system, emulator: emulator)
        reload()
    }
}
