import SwiftUI

/// Cheats in the overview: loaded once from the libretro database when opened.
/// Long lists are grouped by category, searchable and drawn only where visible (fast even with hundreds of cheats).
/// Checked cheats are active at launch; in game they can be toggled via the game bar.
struct CheatSection: View {
    @Environment(ConfigStore.self) private var store
    let game: Game
    /// Own tab on the game page: categories left, full list right, controller focus
    var fullPage = false
    @Environment(DetailNav.self) private var nav
    @State private var cheats: [CheatEntry] = []
    @State private var enabled: Set<Int> = []
    @State private var loading = true
    @State private var filter = ""
    /// Search text after a short pause in typing (filtering 1,700+ cheats per keystroke made typing stutter)
    @State private var query = ""
    /// Groups/counts are computed once per change and reused within the same frame (never a stale frame)
    @State private var memo = CheatMemo()
    /// Cheats shown under “Active”: taken when the filter is chosen, so switching one off
    /// doesn't make it vanish (it stays, unchecked, until you leave the filter)
    @State private var activeSnapshot: Set<Int> = []
    @State private var scope: Scope = .all
    /// Show list and filters only on click or when searching
    @State private var expanded = false

    private var showsList: Bool { fullPage || expanded || !filter.trimmingCharacters(in: .whitespaces).isEmpty }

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
                        Text("\(cheats.count) codes").font(Theme.font(12)).foregroundStyle(Theme.secondaryText)
                    }
                    Spacer()
                    if !enabled.isEmpty {
                        Button {
                            enabled.removeAll()
                            CheatService.setEnabled(enabled, for: game)
                        } label: {
                            Text("\(enabled.count) active · all off").font(Theme.font(12, .medium))
                        }
                        .buttonStyle(.plain).controllerFocusable()
                        .foregroundStyle(Theme.accent)
                    }
                }
                if loading {
                    HStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        Text("Looking for cheats … we won’t tell anyone.").foregroundStyle(Theme.secondaryText)
                    }
                    .padding(.vertical, 6)
                } else if cheats.isEmpty {
                    Text("No cheats for this one. Looks like you’ll have to get good.")
                        .font(Theme.font(14)).foregroundStyle(Theme.secondaryText)
                } else {
                    HStack(spacing: 10) {
                        searchField
                        if !fullPage {
                        Button {
                            withAnimation(.easeInOut(duration: 0.25)) { expanded.toggle() }
                        } label: {
                            Label(expanded ? "Collapse" : "Show all \(cheats.count.formatted())",
                                  systemImage: expanded ? "chevron.up" : "chevron.down")
                        }
                        .buttonStyle(PillButtonStyle(prominent: false))
                        }
                    }
                    if fullPage {
                        HStack(alignment: .top, spacing: 22) {
                            categoryColumn
                            pageList
                        }
                    } else if showsList {
                        Group {
                            controls
                            list
                        }
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                    Text("Checked cheats are active at launch. In game, toggle them via “Cheats” in the game bar.")
                        .font(Theme.font(12)).foregroundStyle(Theme.secondaryText)
                }
            }
            .task(id: game.id) { await load() }
            .task(id: filter) {
                if !filter.isEmpty { try? await Task.sleep(nanoseconds: 160_000_000) }
                if !Task.isCancelled { query = filter }
            }
            .onChange(of: rowKey) { if fullPage { nav.rowCount = flat.count; nav.row = min(nav.row, flat.count - 1) } }
            .onChange(of: nav.activateToken) {
                guard fullPage, nav.tab == .cheats, nav.row >= 0, nav.row < flat.count else { return }
                toggle(flat[nav.row])
            }
            .onChange(of: nav.categoryStep) { old, new in
                guard fullPage else { return }
                let list = scopes
                let i = list.firstIndex(of: scope) ?? 0
                select(list[(i + (new > old ? 1 : -1) + list.count) % list.count])
                nav.row = -1
            }
        }
    }

    // MARK: Full page

    private var scopes: [Scope] {
        let counts = counts
        var list: [Scope] = [.all]
        if !enabled.isEmpty || scope == .active { list.append(.active) }
        list += CheatCategory.allCases.filter { counts[$0] != nil }.map { Scope.category($0) }
        return list
    }

    private var flat: [CheatEntry] { groups.flatMap { $0.1 } }
    private var rowKey: String { "\(cheats.count)|\(query)|\(scope)|\(enabled.count)" }

    private var categoryColumn: some View {
        let counts = counts
        return VStack(alignment: .leading, spacing: 4) {
            categoryButton("All", icon: "square.grid.2x2", count: cheats.count, scope: .all)
            if !enabled.isEmpty || scope == .active {
                categoryButton("Active", icon: "checkmark.circle.fill", count: enabled.count, scope: .active)
            }
            Divider().padding(.vertical, 4)
            ForEach(CheatCategory.allCases.filter { counts[$0] != nil }) { category in
                categoryButton(category.label, icon: category.icon, count: counts[category] ?? 0, scope: .category(category))
            }
        }
        .frame(width: 230)
    }

    private func categoryButton(_ title: String, icon: String, count: Int, scope target: Scope) -> some View {
        let selected: Bool = scope == target
        return Button { select(target); nav.row = -1 } label: {
            HStack(spacing: 9) {
                Image(systemName: icon).font(.system(size: 12, weight: .semibold)).frame(width: 18)
                Text(title).font(Theme.font(13.5, .semibold)).lineLimit(1)
                Spacer(minLength: 4)
                Text("\(count)").font(.system(size: 11.5, weight: .semibold).monospacedDigit()).opacity(0.65)
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .foregroundStyle(selected ? Theme.onAccent : Theme.text)
            .background(selected ? Theme.accent : Color.clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).controllerFocusable()
    }

    /// One flat list with stable IDs (header per category, row per cheat). Before, rows carried
    /// position IDs (“row-3”) – after filtering or toggling, a row could show another cheat's
    /// title or checkmark.
    private enum PageItem: Identifiable {
        case header(CheatCategory, Int)
        case cheat(CheatEntry)
        var id: String {
            switch self {
            case .header(let category, _): return "h-" + category.rawValue
            case .cheat(let cheat): return "c-" + String(cheat.index)
            }
        }
    }

    private var pageList: some View {
        let groups = groups
        var items: [PageItem] = []
        let showHeaders: Bool = groups.count > 1
        for (category, list) in groups {
            if showHeaders { items.append(.header(category, list.count)) }
            items += list.map { PageItem.cheat($0) }
        }
        let count: Int = items.count
        return Group {
            if count == 0 {
                Text(emptyText)
                    .font(Theme.font(13)).foregroundStyle(Theme.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .card()
            } else {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(items) { item in
                        switch item {
                        case .header(let category, let n):
                            HStack(spacing: 6) {
                                Image(systemName: category.icon).font(.system(size: 11, weight: .semibold))
                                Text(category.label.uppercased()).font(.system(size: 11, weight: .bold)).tracking(0.6)
                                Text("\(n)").font(.system(size: 11).monospacedDigit()).opacity(0.6)
                                Spacer()
                            }
                            .foregroundStyle(Theme.secondaryText)
                            .padding(.horizontal, 18).padding(.top, 12).padding(.bottom, 6)
                        case .cheat(let cheat):
                            CheatRow(title: cheat.title, on: enabled.contains(cheat.index), info: cheat) { toggle(cheat) }
                        }
                    }
                }
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .card()
            }
        }
    }

    // MARK: Filter

    private var counts: [CheatCategory: Int] {
        memo.counts(key: cheats.count) { Dictionary(grouping: cheats, by: \.category).mapValues(\.count) }
    }

    private var regroupKey: String { "\(cheats.count)|\(query)|\(scope)|\(scope == .active ? activeSnapshot.sorted().description : "")" }

    private func select(_ target: Scope) {
        if target == .active { activeSnapshot = enabled }
        scope = target
    }



    private var controls: some View {
        let counts = counts
        return VStack(alignment: .leading, spacing: 10) {
            if counts.count > 1 || !enabled.isEmpty || scope == .active {
                FlowLayout(spacing: 6) {
                    chip("All", icon: "square.grid.2x2", count: cheats.count, selected: scope == .all) { select(.all) }
                    if !enabled.isEmpty || scope == .active {
                        chip("Active", icon: "checkmark.circle.fill", count: enabled.count, selected: scope == .active) { select(.active) }
                    }
                    ForEach(CheatCategory.allCases.filter { counts[$0] != nil }) { category in
                        chip(category.label, icon: category.icon, count: counts[category] ?? 0, selected: scope == .category(category)) {
                            select(.category(category))
                        }
                    }
                }
            }
        }
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(Theme.secondaryText)
            TextField("Search cheats", text: $filter)
                .textFieldStyle(.plain)
            if !filter.isEmpty {
                Button { filter = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.secondaryText) }
                    .buttonStyle(.plain).controllerFocusable()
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
        .buttonStyle(.plain).controllerFocusable()
    }

    private func chipFill(_ selected: Bool) -> Color {
        selected ? Theme.accent : Theme.text.opacity(0.06)
    }

    // MARK: List

    /// Filtered by search and category, grouped in a fixed category order.
    private var groups: [(CheatCategory, [CheatEntry])] {
        memo.groups(key: regroupKey) { computeGroups() }
    }

    private func computeGroups() -> [(CheatCategory, [CheatEntry])] {
        let text = query.trimmingCharacters(in: .whitespaces)
        let filtered = cheats.filter { cheat in matches(cheat, text: text) }
        let grouped = Dictionary(grouping: filtered, by: \.category)
        return CheatCategory.allCases.compactMap { category in grouped[category].map { (category, $0) } }
    }

    private func matches(_ cheat: CheatEntry, text: String) -> Bool {
        if !text.isEmpty && !cheat.title.localizedCaseInsensitiveContains(text) { return false }
        switch scope {
        case .all: return true
        case .active: return activeSnapshot.contains(cheat.index)
        case .category(let category): return cheat.category == category
        }
    }

    private static let twoColumns: [GridItem] = [GridItem(.flexible(), spacing: 0, alignment: .leading),
                                                 GridItem(.flexible(), spacing: 0, alignment: .leading)]

    private var list: some View {
        let groups = groups
        let total: Int = groups.reduce(0) { $0 + $1.1.count }
        let showHeaders = groups.count > 1
        // Height by content, at most ~9 rows – the rest scrolls (only what's visible is drawn)
        let headerHeight: Int = showHeaders ? groups.count * 34 : 0
        // two columns: rows = half the cheats per group, rounded up
        let rows: Int = groups.reduce(0) { $0 + ($1.1.count + 1) / 2 }
        let height: CGFloat = min(CGFloat(rows * 37 + headerHeight + 12), 420)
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
                                LazyVGrid(columns: Self.twoColumns, alignment: .leading, spacing: 0) {
                                    ForEach(items) { cheat in
                                        CheatRow(title: cheat.title, on: enabled.contains(cheat.index), info: cheat) { toggle(cheat) }
                                    }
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
        filter.isEmpty ? "No cheats in this category." : "No cheat matches “" + filter + "”."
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
        // Read and sort the file in the background – large lists would otherwise block the interface
        if let cached = await Task.detached(priority: .userInitiated, operation: { CheatService.cached(for: current)?.cheats }).value {
            cheats = cached
        } else if let system {
            cheats = await CheatService.shared.cheats(for: game, system: system)?.cheats ?? []
        }
        // Selections from older cheat lists that no longer exist don't count
        let valid: Set<Int> = enabled.filter { $0 < cheats.count }
        if valid != enabled {
            enabled = valid
            CheatService.setEnabled(valid, for: game)
        }
        loading = false
    }
}

/// Light row with a checkmark (faster than many Toggle controls).
private struct CheatRow: View {
    let title: String
    let on: Bool
    var focused = false
    /// Cheat for the small info bubble (full name, category, code).
    var info: CheatEntry? = nil
    let action: () -> Void
    @State private var hovering = false
    @State private var infoHover = false
    @State private var focusID = UUID().uuidString

    /// Bubble shows while the pointer is on the i – or while the controller rests on this row.
    private var showInfo: Bool {
        guard info != nil else { return false }
        return infoHover || focused || (FocusEngine.shared.active && FocusEngine.shared.focusedID == focusID)
    }

    var body: some View {
        HStack(spacing: 0) {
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
                .padding(.leading, 18)
                .frame(height: 37)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if info != nil {
                Image(systemName: "info.circle")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.secondaryText.opacity(infoHover || showInfo ? 1 : (hovering ? 0.8 : 0.45)))
                    .frame(width: 34, height: 37)
                    .contentShape(Rectangle())
                    .onHover { infoHover = $0 }
                    .popover(isPresented: Binding(get: { showInfo }, set: { if !$0 { infoHover = false } }), arrowEdge: .trailing) {
                        if let info { CheatInfo(cheat: info) }
                    }
            } else {
                Spacer().frame(width: 18)
            }
        }
        .background(focused ? Theme.accent.opacity(0.18) : (hovering ? Theme.text.opacity(0.05) : Color.clear))
        .overlay { if focused { RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.accent, lineWidth: 2) } }
        .controllerFocusable(id: focusID, primary: action)
        .onHover { hovering = $0 }
        .help(info == nil ? title : "")
    }
}

/// Small bubble with what the cheat file knows about a cheat.
private struct CheatInfo: View {
    let cheat: CheatEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(cheat.title)
                .font(Theme.font(13, .semibold))
                .fixedSize(horizontal: false, vertical: true)
            Label(cheat.category.label, systemImage: cheat.category.icon)
                .font(Theme.font(11.5, .medium))
                .foregroundStyle(Theme.secondaryText)
            if cheat.category == .master {
                Text("Master code – usually has to stay on for the other cheats to work.")
                    .font(Theme.font(11.5))
                    .foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !cheat.code.isEmpty {
                Text(cheat.code.replacingOccurrences(of: "+", with: " + "))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Theme.text.opacity(0.8))
                    .lineLimit(4)
                    .textSelection(.enabled)
                    .padding(.horizontal, 8).padding(.vertical, 5)
                    .background(Theme.text.opacity(0.06), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
        }
        .padding(14)
        .frame(width: 260, alignment: .leading)
    }
}

/// Small cache for the cheat list: filtering 1,700+ cheats only when something changed.
final class CheatMemo {
    private var groupKey = ""
    private var groupValue: [(CheatCategory, [CheatEntry])] = []
    private var countKey = -1
    private var countValue: [CheatCategory: Int] = [:]

    func groups(key: String, _ make: () -> [(CheatCategory, [CheatEntry])]) -> [(CheatCategory, [CheatEntry])] {
        if key != groupKey { groupValue = make(); groupKey = key }
        return groupValue
    }

    func counts(key: Int, _ make: () -> [CheatCategory: Int]) -> [CheatCategory: Int] {
        if key != countKey { countValue = make(); countKey = key }
        return countValue
    }
}
