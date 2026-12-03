import SwiftUI

/// Home page sections below the hero – order and visibility are set in Settings.
enum HomeSection: String, CaseIterable, Identifiable {
    case recent, top100, favorites, achievements, systems, discover, homebrew, news

    var id: String { rawValue }

    var title: String {
        switch self {
        case .recent: return "Recently played"
        case .top100: return "Top 100"
        case .favorites: return "Favorites"
        case .systems: return "Systems"
        case .discover: return "Discover"
        case .homebrew: return "Homebrew"
        case .news: return "Retronews"
        case .achievements: return "Achievements"
        }
    }

    var detail: String {
        switch self {
        case .recent: return "Pick up right where you left off"
        case .top100: return "The best games of all time from your collection"
        case .favorites: return "Your favorites"
        case .systems: return "Your collection by console"
        case .discover: return "A new pick every day"
        case .homebrew: return "New games for old consoles"
        case .news: return "From the retro scene"
        case .achievements: return "Recently unlocked on RetroAchievements"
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
        case .achievements: return "trophy.fill"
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
        case .achievements: return .yellow
        }
    }
}

struct HomeSectionEntry: Identifiable, Equatable {
    var section: HomeSection
    var visible: Bool
    var id: String { section.id }
}

/// Stored as text in the user defaults, e.g. "recent,top100,-favorites,…" (“-” = hidden).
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
        // New sections (or empty setting): append at the end, visible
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
