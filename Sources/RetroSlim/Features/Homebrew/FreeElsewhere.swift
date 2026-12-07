import SwiftUI

/// Free games their makers only hand out in their own store (DOS classics on GOG): a link each, RetroSlim downloads
/// nothing. The list lives in the configuration (`systems[].freeElsewhere`), so it can change without an app update.
struct FreeElsewhereSection: View {
    @Environment(ConfigStore.self) private var store

    private struct Entry: Identifiable {
        let game: FreeElsewhere
        let system: SystemConfig
        var id: String { game.url }
    }

    private var entries: [Entry] {
        store.config.systems.filter(\.enabled).flatMap { system in
            (system.freeElsewhere ?? []).map { Entry(game: $0, system: system) }
        }
    }

    var body: some View {
        let list = entries
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                SectionHeader(title: Theme.title("Free in their makers’ stores"),
                              subtitle: "Classics given away for good – grab them there, drop the game folder into your library, done.")
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 14)], alignment: .leading, spacing: 14) {
                    ForEach(list) { entry in card(entry) }
                }
            }
        }
    }

    private func card(_ entry: Entry) -> some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: entry.system.symbol)
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(Color(hex: entry.system.accent, fallback: Theme.accent))
                .frame(width: 44, height: 44)
                .background(Theme.text.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.game.title)
                    .font(Theme.font(15, .semibold))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                Text([entry.system.short ?? entry.system.name, entry.game.year].compactMap { $0 }.joined(separator: " · "))
                    .font(Theme.font(12, .medium))
                    .foregroundStyle(Theme.secondaryText)
                if let note = entry.game.note {
                    Text(note)
                        .font(Theme.font(12))
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 8)
            if let url = URL(string: entry.game.url), url.scheme == "https" {
                Link(destination: url) {
                    Label("Free on \(entry.game.store)", systemImage: "arrow.up.forward")
                }
                .buttonStyle(PillButtonStyle(prominent: false))
                .help(url.absoluteString)
            }
        }
        .padding(14)
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.text.opacity(0.08), lineWidth: 1))
    }
}
