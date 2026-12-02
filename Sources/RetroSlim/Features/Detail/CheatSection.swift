import SwiftUI

/// Cheats in der Übersicht: werden beim Öffnen einmalig aus der libretro-Datenbank geladen.
/// Lange Listen werden nach Rubrik gruppiert, sind durchsuchbar und werden nur sichtbar gezeichnet (schnell auch bei Hunderten Cheats).
/// Angehakte Cheats sind beim Spielstart aktiv; im Spiel lassen sie sich über die Spielleiste umschalten.
struct CheatSection: View {
    @Environment(ConfigStore.self) private var store
    let game: Game
    @State private var cheats: [CheatEntry] = []
    @State private var enabled: Set<Int> = []
    @State private var loading = true
    @State private var filter = ""
    @State private var scope: Scope = .all
    /// Liste und Filter erst auf Klick oder bei der Suche zeigen
    @State private var expanded = false

    private var showsList: Bool { expanded || !filter.trimmingCharacters(in: .whitespaces).isEmpty }

    enum Scope: Hashable {
        case all, active
        case category(CheatCategory)
    }

    private var system: SystemConfig? { store.system(game.systemId) }
    private var supported: Bool { system.map { CheatService.isSupported($0, config: store.config) } ?? false }

    var body: some View {
        if supported {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Cheats").font(Theme.font(20, .bold))
                    if !cheats.isEmpty {
                        Text("\(cheats.count) aus der libretro-Datenbank").font(Theme.font(12)).foregroundStyle(Theme.secondaryText)
                    }
                    Spacer()
                    if !enabled.isEmpty {
                        Button {
                            enabled.removeAll()
                            CheatService.setEnabled(enabled, for: game)
                        } label: {
                            Text("\(enabled.count) aktiv · alle aus").font(Theme.font(12, .medium))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Theme.accent)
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
                    HStack(spacing: 10) {
                        searchField
                        Button {
                            withAnimation(.easeInOut(duration: 0.25)) { expanded.toggle() }
                        } label: {
                            Label(expanded ? "Einklappen" : "Alle \(cheats.count.formatted()) anzeigen",
                                  systemImage: expanded ? "chevron.up" : "chevron.down")
                        }
                        .buttonStyle(PillButtonStyle(prominent: false))
                    }
                    if showsList {
                        Group {
                            controls
                            list
                        }
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                    Text("Angehakte Cheats sind beim Start aktiv. Im Spiel schaltest du sie über „Cheats“ in der Spielleiste um.")
                        .font(Theme.font(12)).foregroundStyle(Theme.secondaryText)
                }
            }
            .task(id: game.id) { await load() }
        }
    }

    // MARK: Filter

    private var counts: [CheatCategory: Int] {
        Dictionary(grouping: cheats, by: \.category).mapValues(\.count)
    }

    private var controls: some View {
        let counts = counts
        return VStack(alignment: .leading, spacing: 10) {
            if counts.count > 1 || !enabled.isEmpty {
                FlowLayout(spacing: 6) {
                    chip("Alle", icon: "square.grid.2x2", count: cheats.count, selected: scope == .all) { scope = .all }
                    if !enabled.isEmpty {
                        chip("Aktiv", icon: "checkmark.circle.fill", count: enabled.count, selected: scope == .active) { scope = .active }
                    }
                    ForEach(CheatCategory.allCases.filter { counts[$0] != nil }) { category in
                        chip(category.label, icon: category.icon, count: counts[category] ?? 0, selected: scope == .category(category)) {
                            scope = .category(category)
                        }
                    }
                }
            }
        }
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(Theme.secondaryText)
            TextField("Cheats durchsuchen", text: $filter)
                .textFieldStyle(.plain)
            if !filter.isEmpty {
                Button { filter = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.secondaryText) }
                    .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(Theme.text.opacity(0.06), in: Capsule())
        .frame(maxWidth: 340)
    }

    private func chip(_ title: String, icon: String, count: Int, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 10, weight: .semibold))
                Text(title).font(Theme.font(12, .semibold))
                Text("\(count)").font(.system(size: 10.5, weight: .semibold).monospacedDigit()).opacity(0.6)
            }
            .padding(.horizontal, 11).padding(.vertical, 6)
            .foregroundStyle(selected ? Theme.onAccent : Theme.text)
            .background(chipFill(selected), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func chipFill(_ selected: Bool) -> Color {
        selected ? Theme.accent : Theme.text.opacity(0.06)
    }

    // MARK: Liste

    /// Nach Suche und Rubrik gefiltert, gruppiert in fester Rubriken-Reihenfolge.
    private var groups: [(CheatCategory, [CheatEntry])] {
        let text = filter.trimmingCharacters(in: .whitespaces)
        let filtered = cheats.filter { cheat in matches(cheat, text: text) }
        let grouped = Dictionary(grouping: filtered, by: \.category)
        return CheatCategory.allCases.compactMap { category in grouped[category].map { (category, $0) } }
    }

    private func matches(_ cheat: CheatEntry, text: String) -> Bool {
        if !text.isEmpty && !cheat.title.localizedCaseInsensitiveContains(text) { return false }
        switch scope {
        case .all: return true
        case .active: return enabled.contains(cheat.index)
        case .category(let category): return cheat.category == category
        }
    }

    private var list: some View {
        let groups = groups
        let total: Int = groups.reduce(0) { $0 + $1.1.count }
        let showHeaders = groups.count > 1
        // Höhe nach Inhalt, höchstens ~9 Zeilen – der Rest scrollt (nur Sichtbares wird gezeichnet)
        let headerHeight: Int = showHeaders ? groups.count * 34 : 0
        let height: CGFloat = min(CGFloat(total * 37 + headerHeight + 12), 380)
        return Group {
            if total == 0 {
                Text(emptyText)
                    .font(Theme.font(13)).foregroundStyle(Theme.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .card()
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                        ForEach(groups, id: \.0) { category, items in
                            Section {
                                ForEach(items) { cheat in
                                    CheatRow(title: cheat.title, on: enabled.contains(cheat.index)) { toggle(cheat) }
                                }
                            } header: {
                                if showHeaders {
                                    HStack(spacing: 6) {
                                        Image(systemName: category.icon).font(.system(size: 11, weight: .semibold))
                                        Text(category.label.uppercased()).font(.system(size: 11, weight: .bold)).tracking(0.6)
                                        Text("\(items.count)").font(.system(size: 11).monospacedDigit()).opacity(0.6)
                                        Spacer()
                                    }
                                    .foregroundStyle(Theme.secondaryText)
                                    .padding(.horizontal, 18).padding(.top, 10).padding(.bottom, 6)
                                    .background(Theme.card)
                                }
                            }
                        }
                    }
                    .padding(.bottom, 6)
                }
                .frame(height: height)
                .card()
            }
        }
    }

    private var emptyText: String {
        filter.isEmpty ? "Keine Cheats in dieser Rubrik." : "Kein Cheat passt zu „" + filter + "“."
    }

    private func toggle(_ cheat: CheatEntry) {
        if enabled.contains(cheat.index) { enabled.remove(cheat.index) } else { enabled.insert(cheat.index) }
        CheatService.setEnabled(enabled, for: game)
    }

    private func load() async {
        loading = true
        scope = .all
        filter = ""
        expanded = false
        enabled = CheatService.enabled(for: game)
        let current = game
        // Datei lesen und einordnen im Hintergrund – große Listen blockieren sonst die Oberfläche
        if let cached = await Task.detached(priority: .userInitiated, operation: { CheatService.cached(for: current)?.cheats }).value {
            cheats = cached
        } else if let system {
            cheats = await CheatService.shared.cheats(for: game, system: system)?.cheats ?? []
        }
        loading = false
    }
}

/// Leichte Zeile mit Häkchen (schneller als viele Toggle-Steuerelemente).
private struct CheatRow: View {
    let title: String
    let on: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 11) {
                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 15))
                    .foregroundStyle(on ? Theme.accent : Theme.secondaryText.opacity(0.6))
                Text(title)
                    .font(Theme.font(13.5, on ? .semibold : .regular))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 18)
            .frame(height: 37)
            .background(hovering ? Theme.text.opacity(0.05) : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(title)
    }
}
