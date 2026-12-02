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
