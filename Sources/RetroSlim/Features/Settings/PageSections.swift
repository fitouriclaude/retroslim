import SwiftUI

/// Eine verschiebbare Rubrik einer Seite.
struct PageSectionInfo: Identifiable {
    let id: String
    let title: String
    let detail: String
    let icon: String
    let tint: Color
}

/// Seiten mit Rubriken – Reihenfolge und Sichtbarkeit stellt man in den Einstellungen unter „Seiten“ ein.
enum SectionPage: String, CaseIterable, Identifiable {
    case home, homebrew, news, top100, system, detail

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: return "Startseite"
        case .homebrew: return "Homebrew"
        case .news: return "Retronews"
        case .top100: return "Top 100"
        case .system: return "Systemseiten"
        case .detail: return "Spieldetails"
        }
    }

    var hint: String {
        switch self {
        case .home: return "Titelbild und Begrüßung bleiben immer oben."
        case .homebrew, .news, .top100: return "Überschrift und „Aktualisieren“ bleiben immer oben."
        case .system: return "Gilt für alle Konsolen. Überschrift und Logo bleiben immer oben."
        case .detail: return "Reiter „Übersicht“ im Detail-Fenster. Titel, Cover und Knöpfe bleiben oben."
        }
    }

    /// Schlüssel in den Benutzereinstellungen (Startseite: bisheriger Schlüssel)
    var key: String { self == .home ? HomeSectionOrder.key : "pageSections." + rawValue }

    var sections: [PageSectionInfo] {
        switch self {
        case .home:
            return HomeSection.allCases.map { PageSectionInfo(id: $0.rawValue, title: $0.title, detail: $0.detail, icon: $0.icon, tint: $0.tint) }
        case .homebrew:
            return [
                PageSectionInfo(id: "hero", title: "Titelbild", detail: "Wechselnde Höhepunkte im Großformat", icon: "photo.fill", tint: .blue),
                PageSectionInfo(id: "added", title: "Neu hinzugekommen", detail: "Seit der letzten Prüfung neu im Katalog", icon: "plus.circle.fill", tint: .green),
                PageSectionInfo(id: "highlights", title: "Highlights", detail: "Die Perlen der Szene", icon: "star.fill", tint: .orange),
                PageSectionInfo(id: "newest", title: "Neu erschienen", detail: "Frisch aus der Homebrew-Werkstatt", icon: "sparkles", tint: .teal),
                PageSectionInfo(id: "platforms", title: "Nach System", detail: "Je eine Reihe für GB, GBC, GBA und NES", icon: "square.grid.2x2.fill", tint: .indigo),
                PageSectionInfo(id: "news", title: "Homebrew-News", detail: "Meldungen aus der Homebrew-Szene", icon: "newspaper.fill", tint: .red),
            ]
        case .news:
            return [
                PageSectionInfo(id: "top", title: "Top-Meldungen", detail: "Die drei neuesten im Großformat", icon: "star.square.fill", tint: .orange),
                PageSectionInfo(id: "latest", title: "Neueste Meldungen", detail: "Alle weiteren Meldungen als Karten", icon: "square.grid.2x2.fill", tint: .blue),
            ]
        case .top100:
            return [
                PageSectionInfo(id: "filter", title: "Filter", detail: "Systeme und „Nur meine Sammlung“", icon: "line.3.horizontal.decrease.circle.fill", tint: .gray),
                PageSectionInfo(id: "list", title: "Bestenliste", detail: "Die 100 besten Spiele", icon: "trophy.fill", tint: .orange),
            ]
        case .system:
            return [
                PageSectionInfo(id: "setup", title: "Einrichtung", detail: "Hinweise, wenn Emulator, Core oder BIOS fehlen", icon: "wrench.and.screwdriver.fill", tint: .orange),
                PageSectionInfo(id: "games", title: "Spiele", detail: "Raster mit allen Spielen der Konsole", icon: "square.grid.3x3.fill", tint: .blue),
            ]
        case .detail:
            return [
                PageSectionInfo(id: "summary", title: "Beschreibung", detail: "Text aus Wikipedia", icon: "text.alignleft", tint: .blue),
                PageSectionInfo(id: "facts", title: "Eckdaten", detail: "Entwickler, Jahr, Spielzeit, Datei …", icon: "list.bullet.rectangle.fill", tint: .indigo),
                PageSectionInfo(id: "cheats", title: "Cheats", detail: "Codes aus der libretro-Datenbank", icon: "wand.and.stars", tint: .purple),
                PageSectionInfo(id: "saves", title: "Spielstände", detail: "Importieren und exportieren", icon: "externaldrive.fill", tint: .teal),
                PageSectionInfo(id: "textures", title: "HD-Texturen", detail: "Texturpakete, wenn vorhanden", icon: "sparkles.rectangle.stack.fill", tint: .orange),
            ]
        }
    }
}

struct PageSectionEntry: Identifiable, Equatable {
    var id: String
    var visible: Bool
}

/// Gespeichert als Text, z. B. "latest,-top" („-“ = ausgeblendet). Unbekanntes fällt weg, Neues kommt sichtbar hinten dazu.
enum PageSectionOrder {
    static func entries(_ page: SectionPage, _ raw: String) -> [PageSectionEntry] {
        let known: [String] = page.sections.map(\.id)
        var list: [PageSectionEntry] = []
        for part in raw.split(separator: ",") {
            let hidden: Bool = part.hasPrefix("-")
            let id = String(hidden ? part.dropFirst() : part)
            guard known.contains(id), !list.contains(where: { $0.id == id }) else { continue }
            list.append(PageSectionEntry(id: id, visible: !hidden))
        }
        for id in known where !list.contains(where: { $0.id == id }) {
            list.append(PageSectionEntry(id: id, visible: true))
        }
        return list
    }

    static func encode(_ entries: [PageSectionEntry]) -> String {
        entries.map { ($0.visible ? "" : "-") + $0.id }.joined(separator: ",")
    }

    static func visible(_ page: SectionPage, _ raw: String) -> [String] {
        entries(page, raw).filter(\.visible).map(\.id)
    }
}

// MARK: - Einstellungen

/// Reiter „Seiten“: Seite wählen, darunter die Rubriken per Drag & Drop sortieren und ein- oder ausblenden.
struct PageSectionsSettings: View {
    @State private var page: SectionPage = .home

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Rubriken der Seiten").font(.system(size: 15, weight: .semibold))
                Text("Seite wählen, dann zum Sortieren an den Griffen ziehen und mit dem Schalter aus- oder einblenden.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Picker("Seite", selection: $page) {
                ForEach(SectionPage.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            PageSectionList(page: page)
                .id(page)
            Spacer(minLength: 0)
        }
        .padding(24)
    }
}

private struct PageSectionList: View {
    let page: SectionPage
    @State private var raw = ""
    @State private var entries: [PageSectionEntry] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(page.hint).font(.caption).foregroundStyle(.secondary)
            List {
                ForEach($entries) { $entry in
                    if let info = page.sections.first(where: { $0.id == entry.id }) {
                        PageSectionRow(info: info, entry: $entry) { save() }
                    }
                }
                .onMove { from, to in
                    entries.move(fromOffsets: from, toOffset: to)
                    save()
                }
            }
            .listStyle(.inset(alternatesRowBackgrounds: false))
            .scrollDisabled(entries.count <= 7)
            .frame(height: CGFloat(min(entries.count, 7)) * 54 + 14)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
            HStack {
                Text("\(entries.filter(\.visible).count) von \(entries.count) Rubriken sichtbar")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Standard wiederherstellen") {
                    withAnimation(.snappy) { entries = PageSectionOrder.entries(page, "") }
                    raw = ""
                    UserDefaults.standard.removeObject(forKey: page.key)
                }
                .disabled(raw.isEmpty)
            }
        }
        .onAppear {
            raw = UserDefaults.standard.string(forKey: page.key) ?? ""
            entries = PageSectionOrder.entries(page, raw)
        }
    }

    private func save() {
        raw = PageSectionOrder.encode(entries)
        UserDefaults.standard.set(raw, forKey: page.key)
    }
}

private struct PageSectionRow: View {
    let info: PageSectionInfo
    @Binding var entry: PageSectionEntry
    let changed: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.tertiary)
                .opacity(hovering ? 1 : 0.6)
                .frame(width: 16)
            Image(systemName: info.icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.white)
                .frame(width: 28, height: 28)
                .background(info.tint.gradient, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .saturation(entry.visible ? 1 : 0)
            VStack(alignment: .leading, spacing: 1) {
                Text(info.title).font(.system(size: 13, weight: .semibold))
                Text(info.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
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
