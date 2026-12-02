import AppKit
import SwiftUI

/// Bild einer Nachricht – einmal geladen, dauerhaft im Cache.
struct NewsImage: View {
    let url: String?
    var maxPixel = 900
    @State private var file: URL?
    @State private var failed = false

    var body: some View {
        // Die Fläche bestimmt die Größe, das Bild füllt sie nur aus (sonst drückt ein großes Bild das Layout auseinander)
        LinearGradient(colors: [Theme.accent.opacity(0.35), Theme.accent2.opacity(0.25)], startPoint: .topLeading, endPoint: .bottomTrailing)
            .overlay {
                if failed || url == nil {
                    Image(systemName: "newspaper")
                        .font(.system(size: 30, weight: .light))
                        .foregroundStyle(.white.opacity(0.7))
                }
            }
            .overlay {
                if let file {
                    AsyncFileImage(url: file, maxPixel: maxPixel, contentMode: .fill)
                }
            }
            .clipped()
        .task(id: url) {
            file = nil
            failed = false
            guard let url else { return }
            file = await NewsImageCache.file(for: url)
            failed = file == nil
        }
    }
}

enum NewsImageCache {
    static var folder: URL { AppPaths.caches.appendingPathComponent("news-images", isDirectory: true) }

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
        case "retro": return Color(red: 0.95, green: 0.45, blue: 0.2)
        case "nintendo": return Color(red: 0.9, green: 0.1, blue: 0.15)
        case "playstation": return Color(red: 0.0, green: 0.36, blue: 0.85)
        case "nerd": return Color(red: 0.2, green: 0.7, blue: 0.4)
        case "homebrew": return Color(red: 0.75, green: 0.3, blue: 0.95)
        default: return .gray
        }
    }
}

// MARK: - News-Seite

struct NewsPage: View {
    @Environment(NewsService.self) private var news
    @Environment(ConfigStore.self) private var store
    @Binding var openArticle: NewsItem?
    @Binding var category: NewsCategory

    var body: some View {
        let items = news.filtered(category)
        ScrollView {
            VStack(alignment: .leading, spacing: 34) {
                header
                if items.isEmpty {
                    empty
                } else {
                    topStories(Array(items.prefix(3)))
                    if items.count > 3 {
                        SectionHeader(title: Theme.title("Weitere Meldungen"))
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 280, maximum: 420), spacing: 24, alignment: .top)], spacing: 28) {
                            ForEach(items.dropFirst(3)) { item in
                                NewsCard(item: item) { openArticle = item }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 44)
            .padding(.vertical, 34)
            .frame(maxWidth: 1400, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .themePage()
        .sheet(item: $openArticle) { item in ArticleView(item: item) }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(Theme.title("Gaming-News")).font(Theme.hero(54)).tracking(-1)
                    Text("Retro, Nerdkram und das Neueste aus der Spielewelt.")
                        .font(.system(size: 19, weight: .medium))
                        .foregroundStyle(Theme.secondaryText)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    Button {
                        news.refresh(config: store.config.news)
                    } label: {
                        Label(news.isLoading ? "Lädt …" : "Aktualisieren", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(PillButtonStyle(prominent: false))
                    .disabled(news.isLoading)
                    if let last = news.lastUpdate {
                        Text("Stand: \(last.formatted(.relative(presentation: .named)))")
                            .font(.caption).foregroundStyle(Theme.secondaryText)
                    }
                }
            }
            HStack(spacing: 8) {
                ForEach(NewsCategory.allCases) { cat in
                    Button { withAnimation(.easeInOut(duration: 0.25)) { category = cat } } label: {
                        Text(cat.label)
                            .font(Theme.font(13, .semibold))
                            .padding(.horizontal, 14).padding(.vertical, 7)
                            .foregroundStyle(category == cat ? Theme.onAccent : Theme.text)
                            .background(category == cat ? Theme.accent : Theme.card, in: Capsule())
                            .overlay(Capsule().strokeBorder(Theme.secondaryText.opacity(category == cat ? 0 : 0.2), lineWidth: 0.5))
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
                if !news.failedFeeds.isEmpty {
                    Label("Nicht erreichbar: \(news.failedFeeds.joined(separator: ", "))", systemImage: "wifi.exclamationmark")
                        .font(.caption).foregroundStyle(.orange)
                }
            }
        }
    }

    @ViewBuilder
    private func topStories(_ items: [NewsItem]) -> some View {
        HStack(alignment: .top, spacing: 22) {
            if let lead = items.first {
                Button { openArticle = lead } label: { LeadStory(item: lead) }
                    .buttonStyle(.plain)
                    .frame(maxWidth: .infinity)
            }
            if items.count > 1 {
                VStack(spacing: 22) {
                    ForEach(items.dropFirst()) { item in
                        Button { openArticle = item } label: { SideStory(item: item) }.buttonStyle(.plain)
                    }
                }
                .frame(width: 360)
            }
        }
        .frame(height: 440)
    }

    private var empty: some View {
        VStack(spacing: 14) {
            if news.isLoading {
                ProgressView()
                Text("Nachrichten werden geladen …").foregroundStyle(Theme.secondaryText)
            } else {
                Image(systemName: "newspaper").font(.system(size: 40, weight: .light)).foregroundStyle(Theme.secondaryText)
                Text("Noch keine Nachrichten").font(.system(size: 22, weight: .bold))
                Text(store.config.news?.enabled == false ? "News sind in den Einstellungen ausgeschaltet." : "Keine Verbindung zu den Nachrichtenquellen. Später erneut versuchen.")
                    .foregroundStyle(Theme.secondaryText)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(60)
        .card()
    }
}

/// Große Aufmacher-Geschichte mit Bild und Titel darüber.
private struct LeadStory: View {
    let item: NewsItem
    @State private var hovering = false

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            NewsImage(url: item.image, maxPixel: 1400)
                .scaleEffect(hovering ? 1.03 : 1)
            LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: .center, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 10) {
                SourceTag(item: item, onDark: true)
                Text(item.title)
                    .font(Theme.hero(34))
                    .tracking(-0.4)
                    .foregroundStyle(.white)
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
                Text(item.summary)
                    .font(Theme.font(15))
                    .foregroundStyle(.white.opacity(0.8))
                    .lineLimit(2)
            }
            .padding(28)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius + 6, style: .continuous))
        .shadow(color: .black.opacity(hovering ? 0.3 : 0.15), radius: hovering ? 26 : 16, y: 10)
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: hovering)
        .onHover { hovering = $0 }
    }
}

private struct SideStory: View {
    let item: NewsItem
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            NewsImage(url: item.image)
                .frame(height: 120)
                .clipped()
            VStack(alignment: .leading, spacing: 6) {
                SourceTag(item: item)
                Text(item.title)
                    .font(Theme.font(16, .bold))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .card()
        .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
        .scaleEffect(hovering ? 1.015 : 1)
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
                    .overlay { NewsImage(url: item.image) }
                    .clipped()
                VStack(alignment: .leading, spacing: 8) {
                    SourceTag(item: item)
                    Text(item.title)
                        .font(Theme.font(17, .bold))
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(item.summary)
                        .font(Theme.font(13))
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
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

struct SourceTag: View {
    let item: NewsItem
    var onDark = false

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(item.categoryColor).frame(width: 7, height: 7)
            Text(item.sourceName.uppercased())
                .font(.system(size: 10.5, weight: .bold))
                .tracking(0.6)
            if !item.relativeDate.isEmpty {
                Text("· \(item.relativeDate)").font(.system(size: 11))
            }
        }
        .foregroundStyle(onDark ? Color.white.opacity(0.85) : Theme.secondaryText)
    }
}

// MARK: - Artikel

struct ArticleView: View {
    let item: NewsItem
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    NewsImage(url: item.image, maxPixel: 1600)
                        .frame(height: 330)
                        .clipped()
                    VStack(alignment: .leading, spacing: 14) {
                        SourceTag(item: item)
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
                    }
                    .padding(.horizontal, 40)
                    .padding(.bottom, 30)
                }
            }
            HStack {
                Text(item.sourceName).font(.callout).foregroundStyle(Theme.secondaryText)
                Spacer()
                Button("Schließen") { dismiss() }.keyboardShortcut(.cancelAction)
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
        .frame(width: 760, height: 720)
        .themePage()
    }
}

// MARK: - News am Ende der Startseite

/// Die neuesten Meldungen als ruhige Reihe am Ende der Startseite – mit Sprung zur News-Seite.
struct NewsTeaser: View {
    @Environment(NewsService.self) private var news
    @Environment(ConfigStore.self) private var store
    @Environment(\.gameActions) private var actions
    var title = "Gaming-News"
    var subtitle = "Retro, Nerdkram und das Neueste aus der Spielewelt."
    /// Nur Meldungen aus der Homebrew-Szene
    var homebrewOnly = false

    private var items: [NewsItem] { homebrewOnly ? news.homebrewItems : news.items }

    var body: some View {
        if store.config.news?.enabled ?? false, !items.isEmpty {
            VStack(alignment: .leading, spacing: 16) {
                SectionHeader(title: Theme.title(title), subtitle: subtitle) {
                    Button { homebrewOnly ? actions.openNewsCategory(.homebrew) : actions.openNews(nil) } label: { Text("Alle News") }
                        .buttonStyle(PillButtonStyle(prominent: false))
                }
                PagedRow(items: Array(items.prefix(12)), spacing: 20, itemWidth: 300) { item in
                    NewsCard(item: item) { actions.openNews(item) }
                        .frame(width: 300)
                }
                .padding(.horizontal, -4)
            }
        }
    }
}
