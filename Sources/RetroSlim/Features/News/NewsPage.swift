import AppKit
import SwiftUI

/// Bild einer Meldung – einmal geladen, dauerhaft im Cache.
/// Große Bilder füllen die Fläche; kleine werden nicht hochgezogen, sondern in Originalgröße
/// auf einem ruhigen Farbgrund aus demselben Bild gezeigt.
struct NewsImage: View {
    let url: String?
    var maxPixel = 1000
    @State private var image: NSImage?
    @State private var failed = false

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            ZStack {
                LinearGradient(colors: [Theme.accent.opacity(0.35), Theme.accent2.opacity(0.25)], startPoint: .topLeading, endPoint: .bottomTrailing)
                if failed || url == nil {
                    Image(systemName: "newspaper")
                        .font(.system(size: 30, weight: .light))
                        .foregroundStyle(.white.opacity(0.7))
                }
                if let image {
                    if Self.fills(image, size) {
                        Image(nsImage: image)
                            .resizable()
                            .interpolation(.high)
                            .aspectRatio(contentMode: .fill)
                            .frame(width: size.width, height: size.height)
                            .transition(.opacity)
                    } else {
                        ZStack {
                            Image(nsImage: image)
                                .resizable()
                                .interpolation(.high)
                                .aspectRatio(contentMode: .fill)
                                .frame(width: size.width, height: size.height)
                                .opacity(0.5)
                            Color.black.opacity(0.35)
                            Image(nsImage: image)
                                .resizable()
                                .interpolation(.high)
                                .aspectRatio(contentMode: .fit)
                                .frame(maxWidth: min(size.width - 24, image.size.width), maxHeight: min(size.height - 24, image.size.height))
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                .shadow(color: .black.opacity(0.4), radius: 12, y: 6)
                        }
                        .transition(.opacity)
                    }
                }
            }
            .frame(width: size.width, height: size.height)
        }
        .clipped()
        .contentShape(Rectangle())
        .task(id: url) {
            image = nil
            failed = false
            guard let url else { return }
            guard let file = await NewsImageCache.file(candidates: NewsImageCache.candidates(url)),
                  let loaded = await ImageLoader.shared.image(file, maxPixel: maxPixel) else { failed = true; return }
            withAnimation(.easeOut(duration: 0.25)) { image = loaded }
        }
    }

    /// Füllt das Bild die Fläche ohne sichtbares Hochskalieren? (Bildgröße in Pixeln, Fläche in Punkten)
    static func fills(_ image: NSImage, _ size: CGSize) -> Bool {
        guard image.size.width > 0, image.size.height > 0 else { return false }
        let scale = max(size.width / image.size.width, size.height / image.size.height)
        return scale <= 1.35
    }
}

enum NewsImageCache {
    static var folder: URL { AppPaths.caches.appendingPathComponent("news-images", isDirectory: true) }

    /// Erst die größere Fassung des Bildes versuchen, dann das Original.
    static func candidates(_ url: String) -> [String] {
        let larger = HTMLText.largerImage(url)
        return larger == url ? [url] : [larger, url]
    }

    static func file(candidates: [String]) async -> URL? {
        for candidate in candidates {
            if let file = await file(for: candidate) { return file }
        }
        return nil
    }

    static func file(for urlString: String) async -> URL? {
        let target = folder.appendingPathComponent("\(urlString.stableHash & Int.max).img")
        if FileManager.default.fileExists(atPath: target.path) { return target }
        guard let url = URL(string: urlString),
              let result = try? await CoverService.get(url), result.1 == 200, CoverService.isImage(result.0) else { return nil }
        let data = result.0
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: target, options: .atomic)
        return target
    }
}

extension NewsItem {
    var relativeDate: String {
        guard let date else { return "" }
        return date.formatted(.relative(presentation: .named))
    }

    var categoryColor: Color {
        switch category {
        case "retro": return Color(red: 0.98, green: 0.45, blue: 0.2)
        case "mods": return Color(red: 0.2, green: 0.72, blue: 0.45)
        case "homebrew": return Color(red: 0.72, green: 0.32, blue: 0.95)
        case "emulation": return Color(red: 0.2, green: 0.55, blue: 0.98)
        default: return .gray
        }
    }

    var categoryLabel: String { NewsCategory(rawValue: category)?.label ?? "" }
}

// MARK: - Retronews-Seite

struct NewsPage: View {
    @Environment(NewsService.self) private var news
    @Environment(ConfigStore.self) private var store
    @Binding var openArticle: NewsItem?
    @Binding var category: NewsCategory
    @AppStorage(SectionPage.news.key) private var sectionOrder = ""

    var body: some View {
        let items = news.filtered(category)
        ScrollView {
            VStack(alignment: .leading, spacing: 38) {
                header
                if items.isEmpty {
                    empty
                } else {
                    let order: [String] = PageSectionOrder.visible(.news, sectionOrder)
                    // Ohne Top-Meldungen erscheinen alle Meldungen als Karten
                    let skip: Int = order.contains("top") ? 3 : 0
                    ForEach(order, id: \.self) { id in
                        if id == "top" {
                            topStories(Array(items.prefix(3)))
                        } else if id == "latest", items.count > skip {
                            VStack(alignment: .leading, spacing: 18) {
                                SectionHeader(title: Theme.title("Neueste Meldungen"))
                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 290, maximum: 420), spacing: 26, alignment: .top)], spacing: 30) {
                                    ForEach(items.dropFirst(skip)) { item in
                                        NewsCard(item: item) { openArticle = item }
                                    }
                                }
                            }
                        }
                    }
                    footer
                }
            }
            .padding(.horizontal, 44)
            .padding(.vertical, 34)
            .frame(maxWidth: 1400, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .themePage()
        .popup(item: $openArticle) { item in ArticleView(item: item) }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(Theme.title("Retronews")).font(Theme.hero(54)).tracking(-1)
                    Text("Szene, Mods, Homebrew und Emulation – das Neueste aus der Retro-Welt.")
                        .font(.system(size: 19, weight: .medium))
                        .foregroundStyle(Theme.secondaryText)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 5) {
                    Button { news.refresh(config: store.config.news) } label: {
                        Label(news.isLoading ? "Prüfe …" : "Aktualisieren", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(PillButtonStyle(prominent: false))
                    .disabled(news.isLoading)
                    .help("Nach neuen Meldungen suchen")
                    Group {
                        if news.isLoading {
                            Text("Suche nach neuen Meldungen …")
                        } else if let result = news.lastResult {
                            Text(result)
                        } else if let last = news.lastUpdate {
                            Text("Stand: \(last.formatted(.relative(presentation: .named)))")
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
                }
            }
            HStack(spacing: 8) {
                ForEach(NewsCategory.allCases) { cat in
                    CategoryPill(category: cat, selected: category == cat, count: cat == .all ? nil : news.filtered(cat).count) {
                        withAnimation(.easeInOut(duration: 0.25)) { category = cat }
                    }
                }
                Spacer()
                if !news.failedFeeds.isEmpty {
                    Label("Nicht erreichbar: \(news.failedFeeds.joined(separator: ", "))", systemImage: "wifi.exclamationmark")
                        .font(.caption).foregroundStyle(.orange).lineLimit(1)
                }
            }
        }
    }

    @ViewBuilder
    private func topStories(_ items: [NewsItem]) -> some View {
        HStack(alignment: .top, spacing: 24) {
            if let lead = items.first {
                Button { openArticle = lead } label: { LeadStory(item: lead) }
                    .buttonStyle(.plain)
                    .frame(maxWidth: .infinity)
            }
            if items.count > 1 {
                VStack(spacing: 24) {
                    ForEach(items.dropFirst()) { item in
                        Button { openArticle = item } label: { SideStory(item: item) }.buttonStyle(.plain)
                    }
                }
                .frame(width: 380)
            }
        }
        .frame(height: 470)
    }

    private var footer: some View {
        let names = (store.config.news?.feeds ?? []).filter { $0.enabled ?? true }.map(\.name)
        return Text("Quellen: \(names.joined(separator: ", ")). Ein Klick öffnet die Meldung, der ganze Artikel liegt beim Herausgeber.")
            .font(.caption)
            .foregroundStyle(Theme.secondaryText)
    }

    private var empty: some View {
        VStack(spacing: 14) {
            if news.isLoading {
                ProgressView()
                Text("Meldungen werden geladen …").foregroundStyle(Theme.secondaryText)
            } else {
                Image(systemName: "newspaper").font(.system(size: 40, weight: .light)).foregroundStyle(Theme.secondaryText)
                Text("Noch keine Meldungen").font(.system(size: 22, weight: .bold))
                Text(store.config.news?.enabled == false ? "Retronews sind in den Einstellungen ausgeschaltet." : "Keine Verbindung zu den Quellen. Später erneut versuchen.")
                    .foregroundStyle(Theme.secondaryText)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(60)
        .card()
    }
}

private struct CategoryPill: View {
    let category: NewsCategory
    let selected: Bool
    let count: Int?
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: category.icon).font(.system(size: 11, weight: .semibold))
                Text(category.label).font(Theme.font(13, .semibold))
                if let count, count > 0 {
                    Text("\(count)")
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .opacity(0.6)
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
            .foregroundStyle(selected ? Theme.onAccent : Theme.text)
            .background(selected ? Theme.accent : (hovering ? Theme.text.opacity(0.08) : Theme.card), in: Capsule())
            .overlay(Capsule().strokeBorder(Theme.secondaryText.opacity(selected ? 0 : 0.2), lineWidth: 0.5))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
    }
}

/// Große Aufmacher-Geschichte mit Bild und Titel darüber.
private struct LeadStory: View {
    let item: NewsItem
    @State private var hovering = false

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            NewsImage(url: item.image, maxPixel: 1800)
                .scaleEffect(hovering ? 1.025 : 1)
            LinearGradient(stops: [.init(color: .clear, location: 0.35), .init(color: .black.opacity(0.88), location: 1)],
                           startPoint: .top, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 12) {
                CategoryBadge(item: item)
                Text(item.title)
                    .font(Theme.hero(34))
                    .tracking(-0.5)
                    .foregroundStyle(.white)
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
                Text(item.summary)
                    .font(Theme.font(15))
                    .foregroundStyle(.white.opacity(0.8))
                    .lineLimit(2)
                SourceTag(item: item, onDark: true)
            }
            .padding(30)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius + 6, style: .continuous))
        .shadow(color: .black.opacity(hovering ? 0.3 : 0.15), radius: hovering ? 26 : 16, y: 10)
        .contentShape(Rectangle())
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: hovering)
        .onHover { hovering = $0 }
    }
}

private struct SideStory: View {
    let item: NewsItem
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            NewsImage(url: item.image, maxPixel: 900)
                .frame(height: 132)
            VStack(alignment: .leading, spacing: 7) {
                CategoryBadge(item: item)
                Text(item.title)
                    .font(Theme.font(16, .bold))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                SourceTag(item: item)
            }
            .padding(16)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .card()
        .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
        .offset(y: hovering ? -3 : 0)
        .shadow(color: .black.opacity(hovering ? 0.18 : 0), radius: 18, y: 10)
        .contentShape(Rectangle())
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: hovering)
        .onHover { hovering = $0 }
    }
}

struct NewsCard: View {
    let item: NewsItem
    let open: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 0) {
                Color.clear
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .overlay { NewsImage(url: item.image, maxPixel: 900) }
                    .clipped()
                VStack(alignment: .leading, spacing: 8) {
                    CategoryBadge(item: item)
                    Text(item.title)
                        .font(Theme.font(17, .bold))
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(item.summary)
                        .font(Theme.font(13))
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    SourceTag(item: item).padding(.top, 2)
                }
                .padding(16)
            }
            .card()
            .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
            .offset(y: hovering ? -4 : 0)
            .shadow(color: .black.opacity(hovering ? 0.18 : 0), radius: 18, y: 10)
            .animation(.spring(response: 0.3, dampingFraction: 0.8), value: hovering)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

/// Farbiges Rubrik-Etikett („Szene“, „Hardware & Mods“ …).
struct CategoryBadge: View {
    let item: NewsItem

    var body: some View {
        if !item.categoryLabel.isEmpty {
            Text(item.categoryLabel.uppercased())
                .font(.system(size: 10, weight: .heavy))
                .tracking(0.8)
                .foregroundStyle(item.categoryColor)
        }
    }
}

struct SourceTag: View {
    let item: NewsItem
    var onDark = false

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(item.categoryColor).frame(width: 6, height: 6)
            Text(item.sourceName)
                .font(.system(size: 11.5, weight: .semibold))
            if !item.relativeDate.isEmpty {
                Text("· \(item.relativeDate)").font(.system(size: 11.5))
            }
        }
        .foregroundStyle(onDark ? Color.white.opacity(0.8) : Theme.secondaryText)
        .lineLimit(1)
    }
}

// MARK: - Artikel

struct ArticleView: View {
    let item: NewsItem

    private var videos: [String] { Array((item.videos ?? []).prefix(4)) }
    /// Weitere Bilder aus dem Beitrag (ohne das Titelbild)
    private var extraImages: [String] {
        let lead: String = HTMLText.largerImage(item.image ?? "")
        return Array((item.images ?? []).filter { $0 != lead && HTMLText.largerImage($0) != lead }.prefix(10))
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    NewsImage(url: item.image, maxPixel: 1800)
                        .frame(height: 360)
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 10) {
                            CategoryBadge(item: item)
                            SourceTag(item: item)
                        }
                        Text(item.title)
                            .font(Theme.hero(34))
                            .tracking(-0.4)
                            .fixedSize(horizontal: false, vertical: true)
                        if let author = item.author {
                            Text("von \(author)").font(.callout).foregroundStyle(Theme.secondaryText)
                        }
                        Divider()
                        Text(item.body.isEmpty ? item.summary : item.body)
                            .font(Theme.font(16))
                            .lineSpacing(6)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                        ForEach(videos, id: \.self) { video in
                            ArticleVideo(video: video, pageURL: item.link)
                        }
                        ForEach(extraImages, id: \.self) { url in
                            ArticleImage(url: url)
                        }
                    }
                    .padding(.horizontal, 40)
                    .padding(.bottom, 30)
                }
            }
            HStack {
                Text(item.sourceName).font(.callout).foregroundStyle(Theme.secondaryText)
                Spacer()
                if let url = URL(string: item.link) {
                    Button { NSWorkspace.shared.open(url) } label: { Label("Ganzen Artikel lesen", systemImage: "safari") }
                        .buttonStyle(PillButtonStyle())
                        .keyboardShortcut(.defaultAction)
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 14)
            .background(.bar)
        }
        .frame(maxWidth: 780, maxHeight: 740)
        .themePage()
    }
}

// MARK: - Retronews auf der Startseite

/// Die neuesten Meldungen als ruhige Reihe – mit Sprung zur Retronews-Seite.
struct NewsTeaser: View {
    @Environment(NewsService.self) private var news
    @Environment(ConfigStore.self) private var store
    @Environment(\.gameActions) private var actions
    var title = "Retronews"
    var subtitle = "Szene, Mods und Homebrew – das Neueste aus der Retro-Welt."
    /// Nur Meldungen aus der Homebrew-Szene
    var homebrewOnly = false

    private var items: [NewsItem] { homebrewOnly ? news.homebrewItems : news.items }

    var body: some View {
        if store.config.news?.enabled ?? false, !items.isEmpty {
            VStack(alignment: .leading, spacing: 16) {
                SectionHeader(title: Theme.title(title), subtitle: subtitle) {
                    Button { homebrewOnly ? actions.openNewsCategory(.homebrew) : actions.openNews(nil) } label: { Text("Alle Meldungen") }
                        .buttonStyle(PillButtonStyle(prominent: false))
                }
                PagedRow(items: Array(items.prefix(12)), spacing: 22, itemWidth: 310) { item in
                    NewsCard(item: item) { actions.openNews(item) }
                        .frame(width: 310)
                }
                .padding(.horizontal, -4)
            }
        }
    }
}
