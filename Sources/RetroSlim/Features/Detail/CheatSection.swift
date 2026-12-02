import SwiftUI

/// Cheats in der Übersicht: werden beim Öffnen einmalig aus der libretro-Datenbank geladen.
/// Angehakte Cheats sind beim Spielstart aktiv; im Spiel lassen sie sich über die Spielleiste umschalten.
struct CheatSection: View {
    @Environment(ConfigStore.self) private var store
    let game: Game
    @State private var cheats: [CheatEntry] = []
    @State private var enabled: Set<Int> = []
    @State private var loading = true
    @State private var expanded = false
    @State private var filter = ""

    private var system: SystemConfig? { store.system(game.systemId) }
    private var supported: Bool { system.map { CheatService.isSupported($0, config: store.config) } ?? false }

    var body: some View {
        if supported {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Cheats").font(Theme.font(20, .bold))
                    Text("libretro-Datenbank").font(Theme.font(12)).foregroundStyle(Theme.secondaryText)
                    Spacer()
                    if !enabled.isEmpty {
                        Text("\(enabled.count) aktiv beim Start").font(Theme.font(12, .medium)).foregroundStyle(Theme.accent)
                    }
                }
                if loading {
                    HStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        Text("Cheats werden gesucht …").foregroundStyle(Theme.secondaryText)
                    }
                    .padding(.vertical, 6)
                } else if cheats.isEmpty {
                    Text("Für dieses Spiel gibt es in der Datenbank keine Cheats.")
                        .font(Theme.font(14)).foregroundStyle(Theme.secondaryText)
                } else {
                    list
                    Text("Angehakte Cheats sind beim Start aktiv. Im Spiel schaltest du sie über „Cheats“ in der Spielleiste um.")
                        .font(Theme.font(12)).foregroundStyle(Theme.secondaryText)
                }
            }
            .task(id: game.id) { await load() }
        }
    }

    private var visible: [CheatEntry] {
        let text = filter.trimmingCharacters(in: .whitespaces)
        let filtered = text.isEmpty ? cheats : cheats.filter { $0.title.localizedCaseInsensitiveContains(text) }
        return expanded || !text.isEmpty ? filtered : Array(filtered.prefix(8))
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 10) {
            if cheats.count > 8 {
                TextField("Cheats durchsuchen", text: $filter)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 300)
            }
            VStack(alignment: .leading, spacing: 0) {
                let items = visible
                ForEach(items) { cheat in
                    Toggle(isOn: Binding(get: { enabled.contains(cheat.index) }, set: { on in
                        if on { enabled.insert(cheat.index) } else { enabled.remove(cheat.index) }
                        CheatService.setEnabled(enabled, for: game)
                    })) {
                        Text(cheat.title).font(Theme.font(14)).lineLimit(2)
                    }
                    .toggleStyle(.checkbox)
                    .padding(.vertical, 8)
                    .padding(.horizontal, 18)
                    if cheat.id != items.last?.id { Divider().padding(.leading, 18) }
                }
            }
            .card()
            if cheats.count > 8 && filter.isEmpty {
                Button(expanded ? "Weniger anzeigen" : "Alle \(cheats.count) Cheats anzeigen") {
                    withAnimation(.easeInOut(duration: 0.2)) { expanded.toggle() }
                }
                .buttonStyle(PillButtonStyle(prominent: false))
            }
        }
    }

    private func load() async {
        loading = true
        enabled = CheatService.enabled(for: game)
        if let cached = CheatService.cached(for: game) {
            cheats = cached.cheats
        } else if let system {
            cheats = await CheatService.shared.cheats(for: game, system: system)?.cheats ?? []
        }
        loading = false
    }
}
