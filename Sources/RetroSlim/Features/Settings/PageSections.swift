import SwiftUI

/// A movable section of a page.
struct PageSectionInfo: Identifiable {
    let id: String
    let title: String
    let detail: String
    let icon: String
    let tint: Color
}

/// Pages with sections – order and visibility are set in Settings under “Pages”.
enum SectionPage: String, CaseIterable, Identifiable {
    case home, homebrew, news, top100, system, detail

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: return "Home"
        case .homebrew: return "Free games"
        case .news: return "Retronews"
        case .top100: return "Top 100"
        case .system: return "System pages"
        case .detail: return "Game details"
        }
    }

    var hint: String {
        switch self {
        case .home: return "Hero and greeting always stay on top."
        case .homebrew: return "Discover tab of Free games. Heading and tabs always stay on top."
        case .news, .top100: return "Heading and “Refresh” always stay on top."
        case .system: return "Applies to all consoles. Heading and logo always stay on top."
        case .detail: return "“Overview” tab of the game page (cheats and save states have their own tabs). Title, cover and Play bar stay on top."
        }
    }

    /// Key in the user defaults (home page: the previous key)
    var key: String { self == .home ? HomeSectionOrder.key : "pageSections." + rawValue }

    var sections: [PageSectionInfo] {
        switch self {
        case .home:
            return HomeSection.allCases.map { PageSectionInfo(id: $0.rawValue, title: $0.title, detail: $0.detail, icon: $0.icon, tint: $0.tint) }
        case .homebrew:
            return [
                PageSectionInfo(id: "spotlight", title: "Spotlight", detail: "One hand-picked game at a time, large", icon: "sparkles.tv.fill", tint: .teal),
                PageSectionInfo(id: "systems", title: "Systems", detail: "Consoles with free games, engine and ready status", icon: "square.stack.3d.up.fill", tint: .green),
                PageSectionInfo(id: "fresh", title: "Fresh releases", detail: "The newest games, one row", icon: "clock.fill", tint: .blue),
            ]
        case .news:
            return [
                PageSectionInfo(id: "top", title: "Top stories", detail: "Magazine front: one lead, eight more", icon: "star.square.fill", tint: .orange),
                PageSectionInfo(id: "deepcuts", title: "Deep cuts", detail: "Preservation, prototypes and long reads (on “All”)", icon: "archivebox.fill", tint: .yellow),
                PageSectionInfo(id: "homebrew", title: "Homebrew scene", detail: "New games for old hardware (on “All”)", icon: "hammer.fill", tint: .purple),
                PageSectionInfo(id: "latest", title: "Latest stories", detail: "All other stories as cards", icon: "square.grid.2x2.fill", tint: .blue),
            ]
        case .top100:
            return [
                PageSectionInfo(id: "filter", title: "Filter", detail: "Systems and “Only my collection”", icon: "line.3.horizontal.decrease.circle.fill", tint: .gray),
                PageSectionInfo(id: "list", title: "Top list", detail: "The 100 best games", icon: "list.number", tint: .orange),
            ]
        case .system:
            return [
                PageSectionInfo(id: "setup", title: "Setup", detail: "Hints when an emulator, core or BIOS is missing", icon: "wrench.and.screwdriver.fill", tint: .orange),
                PageSectionInfo(id: "games", title: "Games", detail: "Grid with all games of the console", icon: "square.grid.3x3.fill", tint: .blue),
            ]
        case .detail:
            return [
                PageSectionInfo(id: "summary", title: "Description", detail: "Text from Wikipedia", icon: "text.alignleft", tint: .blue),
                PageSectionInfo(id: "facts", title: "Key facts", detail: "Developer, year, playtime, file …", icon: "list.bullet.rectangle.fill", tint: .indigo),
                PageSectionInfo(id: "cheats", title: "Cheats", detail: "Codes from the libretro database", icon: "wand.and.stars", tint: .purple),
                PageSectionInfo(id: "saves", title: "Saves", detail: "Import and export", icon: "externaldrive.fill", tint: .teal),
                PageSectionInfo(id: "textures", title: "HD textures", detail: "Texture packs, if available", icon: "sparkles.rectangle.stack.fill", tint: .orange),
            ]
        }
    }
}

struct PageSectionEntry: Identifiable, Equatable {
    var id: String
    var visible: Bool
}

/// Stored as text, e.g. "latest,-top" (“-” = hidden). Unknown entries drop out, new ones are appended visible.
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

// MARK: - Settings

/// “Pages” tab: choose a page, below it sort the sections by drag & drop and show or hide them.
struct PageSectionsSettings: View {
    @State private var page: SectionPage = .home

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Page sections").font(.system(size: 15, weight: .semibold))
                Text("Choose a page, then drag the handles to reorder and use the switch to show or hide.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Picker("Page", selection: $page) {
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
                Text("\(entries.filter(\.visible).count) of \(entries.count) sections visible")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Restore default") {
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
