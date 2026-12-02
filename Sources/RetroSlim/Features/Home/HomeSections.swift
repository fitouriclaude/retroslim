import SwiftUI

/// Rubriken der Startseite unter dem Titelbild – Reihenfolge und Sichtbarkeit stellt man in den Einstellungen ein.
enum HomeSection: String, CaseIterable, Identifiable {
    case recent, top100, favorites, systems, discover, homebrew, news

    var id: String { rawValue }

    var title: String {
        switch self {
        case .recent: return "Zuletzt gespielt"
        case .top100: return "Top 100"
        case .favorites: return "Favoriten"
        case .systems: return "Systeme"
        case .discover: return "Entdecken"
        case .homebrew: return "Homebrew"
        case .news: return "Retronews"
        }
    }

    var detail: String {
        switch self {
        case .recent: return "Genau da weitermachen, wo du aufgehört hast"
        case .top100: return "Die besten Spiele aller Zeiten aus deiner Sammlung"
        case .favorites: return "Deine Lieblingsspiele"
        case .systems: return "Deine Sammlung nach Konsole"
        case .discover: return "Jeden Tag eine neue Auswahl"
        case .homebrew: return "Neue Spiele für alte Konsolen"
        case .news: return "Aus der Retro-Szene"
        }
    }

    var icon: String {
        switch self {
        case .recent: return "clock.arrow.circlepath"
        case .top100: return "trophy.fill"
        case .favorites: return "heart.fill"
        case .systems: return "square.grid.2x2.fill"
        case .discover: return "sparkles"
        case .homebrew: return "hammer.fill"
        case .news: return "newspaper.fill"
        }
    }

    var tint: Color {
        switch self {
        case .recent: return .blue
        case .top100: return .orange
        case .favorites: return .pink
        case .systems: return .indigo
        case .discover: return .teal
        case .homebrew: return .purple
        case .news: return .red
        }
    }
}

struct HomeSectionEntry: Identifiable, Equatable {
    var section: HomeSection
    var visible: Bool
    var id: String { section.id }
}

/// Gespeichert als Text in den Benutzereinstellungen, z. B. "recent,top100,-favorites,…" („-“ = ausgeblendet).
enum HomeSectionOrder {
    static let key = "homeSections"

    static func entries(_ raw: String) -> [HomeSectionEntry] {
        var list: [HomeSectionEntry] = []
        for part in raw.split(separator: ",") {
            let hidden = part.hasPrefix("-")
            guard let section = HomeSection(rawValue: String(hidden ? part.dropFirst() : part)),
                  !list.contains(where: { $0.section == section }) else { continue }
            list.append(HomeSectionEntry(section: section, visible: !hidden))
        }
        // Neue Rubriken (oder leere Einstellung): hinten anhängen, sichtbar
        for section in HomeSection.allCases where !list.contains(where: { $0.section == section }) {
            list.append(HomeSectionEntry(section: section, visible: true))
        }
        return list
    }

    static func encode(_ entries: [HomeSectionEntry]) -> String {
        entries.map { ($0.visible ? "" : "-") + $0.section.rawValue }.joined(separator: ",")
    }

    static func visible(_ raw: String) -> [HomeSection] {
        entries(raw).filter(\.visible).map(\.section)
    }
}

// MARK: - Einstellungen

/// Rubriken per Drag & Drop sortieren und ein- oder ausblenden.
struct HomeSettings: View {
    @AppStorage(HomeSectionOrder.key) private var raw = ""
    @State private var entries: [HomeSectionEntry] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Rubriken der Startseite").font(.system(size: 15, weight: .semibold))
                Text("Zum Sortieren an den Griffen ziehen, mit dem Schalter aus- oder einblenden. Titelbild und Begrüßung bleiben immer oben.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            List {
                ForEach($entries) { $entry in
                    HomeSectionRow(entry: $entry) { save() }
                }
                .onMove { from, to in
                    entries.move(fromOffsets: from, toOffset: to)
                    save()
                }
            }
            .listStyle(.inset(alternatesRowBackgrounds: false))
            .scrollDisabled(true)
            .frame(height: CGFloat(entries.count) * 54 + 14)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
            HStack {
                Text("\(entries.filter(\.visible).count) von \(entries.count) Rubriken sichtbar")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Standard wiederherstellen") {
                    withAnimation(.snappy) { entries = HomeSectionOrder.entries("") }
                    raw = ""
                }
                .disabled(raw.isEmpty)
            }
            Spacer(minLength: 0)
        }
        .padding(24)
        .onAppear { entries = HomeSectionOrder.entries(raw) }
    }

    private func save() { raw = HomeSectionOrder.encode(entries) }
}

private struct HomeSectionRow: View {
    @Binding var entry: HomeSectionEntry
    let changed: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.tertiary)
                .opacity(hovering ? 1 : 0.6)
                .frame(width: 16)
            Image(systemName: entry.section.icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(entry.section.tint.gradient, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .saturation(entry.visible ? 1 : 0)
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.section.title).font(.system(size: 13, weight: .semibold))
                Text(entry.section.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            .opacity(entry.visible ? 1 : 0.45)
            Spacer()
            Toggle("", isOn: Binding(get: { entry.visible }, set: { value in
                withAnimation(.snappy) { entry.visible = value }
                changed()
            }))
            .toggleStyle(.switch)
            .controlSize(.small)
            .labelsHidden()
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
    }
}
