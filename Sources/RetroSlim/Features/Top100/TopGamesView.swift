import SwiftUI

struct TopGamesPage: View {
    @Environment(ConfigStore.self) private var store
    @Environment(LibraryStore.self) private var library
    @Environment(\.gameActions) private var actions
    @AppStorage("topFilterSystem") private var filterSystem = "all"
    @AppStorage("topOnlyOwned") private var onlyOwned = false
    @AppStorage(SectionPage.top100.key) private var sectionOrder = ""

    private var systemsInList: [SystemConfig] {
        let ids = Set(TopGames.all.map(\.system))
        return store.config.systems.filter { ids.contains($0.id) }
    }

    var body: some View {
        let owned = TopGames.owned(in: library.games)
        let entries = TopGames.all.filter { entry in
            (filterSystem == "all" || entry.system == filterSystem) && (!onlyOwned || owned[entry.rank] != nil)
        }
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("TOP LIST")
                        .font(Theme.eyebrow).tracking(0.6)
                        .foregroundStyle(Theme.secondaryText)
                    Text("The 100 best games.")
                        .font(Theme.hero(54)).tracking(-1.2)
                    Text("Classics that critics and fans keep ranking at the top – from NES to PS2. \(owned.count) of them are already in your collection – the rest is homework.")
                        .font(.system(size: 19, weight: .medium))
                        .foregroundStyle(Theme.secondaryText)
                        .frame(maxWidth: 760, alignment: .leading)
                }

                ForEach(PageSectionOrder.visible(.top100, sectionOrder), id: \.self) { id in
                    if id == "filter" {
                        filterBar(owned: owned)
                    } else if id == "list" {
                        list(entries, owned: owned)
                    }
                }
            }
            .padding(.horizontal, Theme.pageMargin)
            .padding(.top, 30)
            .padding(.bottom, 60)
            .pageColumn()
            .frame(maxWidth: .infinity)
        }
        .themePage(shared: true)
    }

    @ViewBuilder
    private func list(_ entries: [TopGame], owned: [Int: Game]) -> some View {
                if entries.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "list.number").font(.system(size: 40, weight: .light)).foregroundStyle(Theme.secondaryText)
                        Text("None of these in your collection. Yet.").foregroundStyle(Theme.secondaryText)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(50)
                    .card()
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 460), spacing: 18)], spacing: 14) {
                        ForEach(entries) { entry in
                            TopRow(entry: entry, owned: owned[entry.rank])
                        }
                    }
                }
    }

    private func filterBar(owned: [Int: Game]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            FlowLayout(spacing: 8, lineSpacing: 8) {
                chip("All", count: TopGames.all.count, selected: filterSystem == "all") { filterSystem = "all" }
                ForEach(systemsInList) { system in
                    chip(system.name, count: TopGames.all.filter { $0.system == system.id }.count,
                         selected: filterSystem == system.id) { filterSystem = system.id }
                }
            }
            Toggle(isOn: $onlyOwned) { Text("Only games from my collection") }
                .toggleStyle(.switch)
                .controlSize(.small)
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.85), value: filterSystem)
    }

    private func chip(_ title: String, count: Int, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(title)
                Text("\(count)").foregroundStyle(selected ? .white.opacity(0.75) : Theme.secondaryText)
            }
            .font(Theme.font(13, .medium))
            .fixedSize()
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .foregroundStyle(selected ? Color.white : Color.primary)
            .background(selected ? AnyShapeStyle(Theme.blue) : AnyShapeStyle(Theme.card), in: Capsule())
            .overlay(Capsule().strokeBorder(Color.black.opacity(selected ? 0 : 0.08), lineWidth: 0.5))
        }
        .buttonStyle(.plain).controllerFocusable()
    }
}

/// A row of the top list.
struct TopRow: View {
    @Environment(ConfigStore.self) private var store
    @Environment(\.gameActions) private var actions
    let entry: TopGame
    let owned: Game?
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 18) {
            Text("\(entry.rank)")
                .font(.system(size: 30, weight: .bold, design: .rounded))
                .foregroundStyle(entry.rank <= 3 ? Theme.accent : Theme.secondaryText)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .fixedSize()
                .frame(width: 64, alignment: .trailing)
            CoverArt(game: owned ?? entry.pseudoGame)
                .frame(width: 66, height: 88)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                .shadow(color: .black.opacity(0.12), radius: 6, y: 3)
                .saturation(owned == nil ? 0.35 : 1)
                .opacity(owned == nil ? 0.75 : 1)
            VStack(alignment: .leading, spacing: 4) {
                Text(entry.title).font(.system(size: 16, weight: .semibold)).lineLimit(2)
                Text("\(store.system(entry.system)?.name ?? entry.system) · \(String(entry.year))")
                    .font(.system(size: 13)).foregroundStyle(Theme.secondaryText)
            }
            Spacer(minLength: 8)
            if let owned {
                Button { actions.play(owned) } label: { Label("Play", systemImage: "play.fill") }
                    .buttonStyle(PillButtonStyle())
            } else {
                Text("Not in collection")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.secondaryText)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(Theme.page, in: Capsule())
            }
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 16)
        .card(radius: 18)
        .scaleEffect(hovering && owned != nil ? 1.025 : 1)
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: hovering)
        .onHover { hovering = $0 }
        .controllerFocusable(primary: owned.map { g -> () -> Void in { actions.details(g) } })
        .onTapGesture { if let owned { actions.details(owned) } }
    }
}

/// Icon and text tight together (Label's default spacing is too wide for a caption).
struct OwnedLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) { configuration.icon; configuration.title.foregroundStyle(Theme.secondaryText) }
    }
}
