import AppKit
import SwiftUI

/// Image of a story – loaded once, permanently cached.
/// Large images fill the area; small ones aren't stretched but shown at original size
/// on a calm color background made from the same image.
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

    /// Does the image fill the area without visible upscaling? (image size in pixels, area in points)
    static func fills(_ image: NSImage, _ size: CGSize) -> Bool {
        guard image.size.width > 0, image.size.height > 0 else { return false }
        let scale = max(size.width / image.size.width, size.height / image.size.height)
        return scale <= 1.35
    }
}

enum NewsImageCache {
    static var folder: URL { AppPaths.caches.appendingPathComponent("news-images", isDirectory: true) }

    /// Try the larger version of the image first, then the original.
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

    var categoryColor: Color { Self.color(for: category) }

    static func color(for category: String) -> Color {
        switch category {
        case "retro": return Color(red: 0.98, green: 0.45, blue: 0.2)
        case "mods": return Color(red: 0.2, green: 0.72, blue: 0.45)
        case "homebrew": return Color(red: 0.72, green: 0.32, blue: 0.95)
        case "history": return Color(red: 0.86, green: 0.66, blue: 0.24)
        case "emulation": return Color(red: 0.2, green: 0.55, blue: 0.98)
        default: return .gray
        }
    }

    var categoryLabel: String { NewsCategory(rawValue: category)?.label ?? "" }
}

// MARK: - Retro news page

struct NewsPage: View {
    @Environment(NewsService.self) private var news
    @Environment(ConfigStore.self) private var store
    @Binding var openArticle: NewsItem?
    @Binding var category: NewsCategory
    @AppStorage(SectionPage.news.key) private var sectionOrder = ""
    /// Compact list: this many stories, “Show more” adds the next batch
    @State private var limit = NewsPage.batch
    private static let batch = 24

    var body: some View {
        let items = news.filtered(category)
        ScrollView {
            VStack(alignment: .leading, spacing: 30) {
                header
                if items.isEmpty {
                    if category == .saved { savedEmpty } else { empty }
                } else {
                    let savedMode: Bool = category == .saved
                    let order: [String] = savedMode ? ["latest"] : PageSectionOrder.visible(.news, sectionOrder)
                    // Lead stories need a picture; stories without one go to the cards
                    let pictured: [NewsItem] = items.prefix(12).filter { $0.image != nil }
                    // Magazine front: one lead, four quick ones beside it, four in a calm row below
                    let top: [NewsItem] = order.contains("top") && !savedMode
                        ? Array((pictured.count >= 5 ? pictured : Array(items)).prefix(MagazineFront.capacity)) : []
                    let topLinks: Set<String> = Set(top.map(\.link))
                    // On “All”, two hand-made strips: the scene's deep cuts and its homebrew
                    let strips: Bool = category == .all
                    let deep: [NewsItem] = strips && order.contains("deepcuts")
                        ? Array(news.filtered(.history).filter { !topLinks.contains($0.link) }.prefix(4)) : []
                    let deepLinks: Set<String> = Set(deep.map(\.link))
                    let brew: [NewsItem] = strips && order.contains("homebrew")
                        ? Array(news.filtered(.homebrew).filter { !topLinks.contains($0.link) && !deepLinks.contains($0.link) }.prefix(4)) : []
                    let shownAbove: Set<String> = topLinks.union(deepLinks).union(brew.map(\.link))
                    if category == .homebrew { FreshFreeGames() }
                    ForEach(order, id: \.self) { id in
                        if id == "top", !top.isEmpty {
                            MagazineFront(items: top) { openArticle = $0 }
                        } else if id == "deepcuts", !deep.isEmpty {
                            NewsStrip(category: .history, items: deep, open: { openArticle = $0 }) {
                                withAnimation(.easeInOut(duration: 0.25)) { category = .history }
                            }
                        } else if id == "homebrew", !brew.isEmpty {
                            NewsStrip(category: .homebrew, items: brew, open: { openArticle = $0 }) {
                                withAnimation(.easeInOut(duration: 0.25)) { category = .homebrew }
                            }
                        } else if id == "latest", items.contains(where: { !shownAbove.contains($0.link) }) {
                            VStack(alignment: .leading, spacing: 18) {
                                if savedMode {
                                    SectionHeader(title: Theme.title("Saved stories"),
                                                  subtitle: "\(items.count) saved – kept even after they drop out of the feed. Click the heart to remove.")
                                } else {
                                    SectionHeader(title: Theme.title("Latest stories"))
                                }
                                let rest: [NewsItem] = items.filter { !shownAbove.contains($0.link) }
                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 380), spacing: 18, alignment: .top)], spacing: 6) {
                                    ForEach(rest.prefix(limit)) { item in
                                        NewsRow(item: item) { openArticle = item }
                                    }
                                }
                                // The rows carry 10 pt of hover room – pull them out so the pictures line up with the page edge
                                .padding(.horizontal, -10)
                                if rest.count > limit {
                                    Button { limit += Self.batch } label: {
                                        Text("Show \(min(Self.batch, rest.count - limit)) more").frame(minWidth: 160)
                                    }
                                    .buttonStyle(PillButtonStyle(prominent: false))
                                    .frame(maxWidth: .infinity)
                                    .padding(.top, 6)
                                }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, Theme.pageMargin)
            .padding(.vertical, 34)
            .pageColumn()
            .frame(maxWidth: .infinity)
        }
        .themePage(shared: true)
        .onChange(of: category) { limit = Self.batch }
        .popup(item: $openArticle) { item in ArticleView(item: item) }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(Theme.title("Retronews")).font(Theme.hero(44)).tracking(-0.8)
                    Text("The retro world’s best stories – from the scene, its archivists and its tinkerers.")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(Theme.secondaryText)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 5) {
                    Button { news.refresh(config: store.config.news) } label: {
                        Label(news.isLoading ? "Checking …" : "Refresh", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(PillButtonStyle(prominent: false))
                    .disabled(news.isLoading)
                    .help("Check for new stories")
                    Group {
                        if news.isLoading {
                            Text("Checking what the retro world has been up to …")
                        } else if let result = news.lastResult {
                            Text(result)
                        } else if let last = news.lastUpdate {
                            Text("Updated \(last.formatted(.relative(presentation: .named)))")
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
                }
            }
            // Wraps to a second line in a narrow window instead of squeezing the labels
            FlowLayout(spacing: 8, lineSpacing: 8) {
                ForEach(NewsCategory.allCases) { cat in
                    CategoryPill(category: cat, selected: category == cat, count: cat == .all ? nil : news.filtered(cat).count) {
                        withAnimation(.easeInOut(duration: 0.25)) { category = cat }
                    }
                    .fixedSize()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var savedEmpty: some View {
        VStack(spacing: 14) {
            Image(systemName: "heart").font(.system(size: 40, weight: .light)).foregroundStyle(Theme.secondaryText)
            Text("Nothing saved yet").font(.system(size: 22, weight: .bold))
            Text("Tap the heart on any story and it stays here – even after the feed has moved on.")
                .foregroundStyle(Theme.secondaryText)
            Button { withAnimation(.easeInOut(duration: 0.25)) { category = .all } } label: { Text("Browse all stories") }
                .buttonStyle(PillButtonStyle(prominent: false))
                .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(60)
        .card()
    }

    private var empty: some View {
        VStack(spacing: 14) {
            if news.isLoading {
                ProgressView()
                Text("Loading stories …").foregroundStyle(Theme.secondaryText)
            } else {
                Image(systemName: "newspaper").font(.system(size: 40, weight: .light)).foregroundStyle(Theme.secondaryText)
                Text("No stories yet").font(.system(size: 22, weight: .bold))
                Text(store.config.news?.enabled == false ? "Retro news is turned off in Settings." : "Can’t reach the sources. Try again later.")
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
        .buttonStyle(.plain).controllerFocusable()
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
    }
}

/// Front page of Retronews in magazine style: a large lead on the left, four quick stories beside it, four more
/// in a row below. Everything sits on one grid: the side column starts with the lead's picture and ends with its
/// text, the row below has equal columns – every height is calculated, so no box ever juts out.
private struct MagazineFront: View {
    static let capacity = 9
    let items: [NewsItem]
    let open: (NewsItem) -> Void
    @State private var width: CGFloat = 1000

    private static let gap: CGFloat = 26
    private static let sideGap: CGFloat = 16

    var body: some View {
        let leadW: CGFloat = ((width - Self.gap) * 1.35 / 2.35).rounded()
        let sideW: CGFloat = max(0, width - Self.gap - leadW)
        let imageH: CGFloat = (leadW * 9 / 16).rounded()
        // Text block under the lead: two headline lines, two summary lines, the date at its foot
        let compact: Bool = leadW < 560
        let leadText: CGFloat = compact ? 150 : 172
        let blockH: CGFloat = imageH + 14 + leadText
        let side: [NewsItem] = Array(items.dropFirst().prefix(4))
        let rowH: CGFloat = ((blockH - Self.sideGap * 3) / 4).rounded(.down)
        let more: [NewsItem] = Array(items.dropFirst(5).prefix(4))
        VStack(alignment: .leading, spacing: 24) {
            HStack(alignment: .top, spacing: Self.gap) {
                if let lead = items.first {
                    MagazineLead(item: lead, imageHeight: imageH, textHeight: leadText, titleSize: compact ? 22 : 28) { open(lead) }
                        .frame(width: leadW, height: blockH, alignment: .top)
                }
                if !side.isEmpty {
                    VStack(alignment: .leading, spacing: Self.sideGap) {
                        ForEach(side) { item in
                            MagazineQuick(item: item, height: rowH, thumbWidth: min((rowH * 4 / 3).rounded(), (sideW * 0.42).rounded())) { open(item) }
                        }
                    }
                    .frame(width: sideW, height: blockH, alignment: .top)
                }
            }
            if !more.isEmpty {
                VStack(spacing: 18) {
                    Rectangle().fill(Theme.secondaryText.opacity(0.18)).frame(height: 1)
                    HStack(alignment: .top, spacing: 18) {
                        ForEach(more) { item in MagazineCard(item: item) { open(item) } }
                        // Missing stories keep their column, so the row never stretches
                        ForEach(more.count..<4, id: \.self) { _ in Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
                    }
                }
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        .background {
            GeometryReader { geo in
                Color.clear
                    .onAppear { width = geo.size.width }
                    .onChange(of: geo.size.width) { _, new in if abs(new - width) >= 1 { width = new } }
            }
        }
    }
}

/// The lead: 16:9 picture, then category, headline, two lines of summary and the date – in a fixed text block.
private struct MagazineLead: View {
    let item: NewsItem
    let imageHeight: CGFloat
    let textHeight: CGFloat
    let titleSize: CGFloat
    let open: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 14) {
                NewsImage(url: item.image, maxPixel: 1800)
                    .scaleEffect(hovering ? 1.02 : 1)
                    .frame(height: imageHeight)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
                    .overlay(alignment: .topTrailing) { SaveHeart(item: item, size: 34).padding(14) }
                VStack(alignment: .leading, spacing: 8) {
                    CategoryBadge(item: item)
                    Text(item.title)
                        .font(Theme.hero(titleSize)).tracking(-0.4)
                        .foregroundStyle(hovering ? Theme.accent : Theme.text)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    if !item.summary.isEmpty {
                        Text(item.summary)
                            .font(Theme.font(15))
                            .foregroundStyle(Theme.secondaryText)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                    // The date sits on the block's foot – level with the last story beside it
                    Spacer(minLength: 0)
                    SourceTag(item: item)
                }
                .frame(maxWidth: .infinity, minHeight: textHeight, maxHeight: textHeight, alignment: .topLeading)
                .clipped()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).controllerFocusable()
        .onHover { hovering = $0 }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: hovering)
    }
}

/// Quick story beside the lead: 4:3 picture and text, always exactly one grid row high.
private struct MagazineQuick: View {
    let item: NewsItem
    let height: CGFloat
    let thumbWidth: CGFloat
    let open: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: open) {
            HStack(alignment: .center, spacing: 14) {
                NewsImage(url: item.image, maxPixel: 500)
                    .frame(width: thumbWidth, height: height)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading, spacing: 5) {
                    CategoryBadge(item: item)
                    Text(item.title)
                        .font(Theme.font(16, .bold))
                        .foregroundStyle(hovering ? Theme.accent : Theme.text)
                        .lineLimit(height >= 120 ? 3 : 2)
                        .multilineTextAlignment(.leading)
                    SourceTag(item: item)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: height)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).controllerFocusable()
        .overlay(alignment: .topTrailing) {
            if hovering { SaveHeart(item: item, size: 26).padding(6).transition(.opacity) }
        }
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
    }
}

/// Story in the row below: 16:10 picture, headline with room for two lines (so all four end level), date.
private struct MagazineCard: View {
    let item: NewsItem
    let open: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 10) {
                Color.clear
                    .aspectRatio(16 / 10, contentMode: .fit)
                    .overlay { NewsImage(url: item.image, maxPixel: 700).scaleEffect(hovering ? 1.03 : 1) }
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 6) {
                    // Fixed line height, so a story without category doesn't lift its headline out of line
                    CategoryBadge(item: item).frame(height: 12, alignment: .leading)
                    Text(item.title)
                        .font(Theme.font(15, .bold))
                        .foregroundStyle(hovering ? Theme.accent : Theme.text)
                        .lineLimit(2, reservesSpace: true)
                        .multilineTextAlignment(.leading)
                    SourceTag(item: item)
                }
            }
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .topLeading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).controllerFocusable()
        .overlay(alignment: .topTrailing) {
            if hovering { SaveHeart(item: item, size: 26).padding(8).transition(.opacity) }
        }
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.18), value: hovering)
    }
}

/// One story in the compact list: small picture, category, headline, time. The heart shows on hover.
struct NewsRow: View {
    @Environment(NewsService.self) private var news
    let item: NewsItem
    let open: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: open) {
            HStack(spacing: 14) {
                NewsImage(url: item.image, maxPixel: 420)
                    .frame(width: 124, height: 78)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading, spacing: 5) {
                    CategoryBadge(item: item)
                    Text(item.title)
                        .font(Theme.font(15, .bold))
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    SourceTag(item: item)
                }
                .padding(.trailing, 30)
                Spacer(minLength: 0)
            }
            .padding(10)
            .background(Theme.text.opacity(hovering ? 0.06 : 0), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).controllerFocusable()
        .overlay(alignment: .topTrailing) {
            if hovering || news.isSaved(item) { SaveHeart(item: item, size: 26).padding(12).transition(.opacity) }
        }
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
    }
}

/// Heart that saves a story (top right on cards, in the article popup).
struct SaveHeart: View {
    @Environment(NewsService.self) private var news
    let item: NewsItem
    var size: CGFloat = 32
    @State private var hovering = false

    var body: some View {
        let on: Bool = news.isSaved(item)
        let tint: Color = Theme.calm ? Theme.accent : Color.pink
        Button {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.55)) { news.toggleSaved(item) }
        } label: {
            Image(systemName: on ? "heart.fill" : "heart")
                .font(.system(size: size * 0.44, weight: .semibold))
                .foregroundStyle(on ? tint : Color.white)
                .scaleEffect(on ? 1.08 : 1)
                .frame(width: size, height: size)
                .background(Color.black.opacity(hovering ? 0.62 : 0.45), in: Circle())
                .overlay(Circle().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(on ? "Remove from saved" : "Save story")
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
    }
}

/// Colored category label (“Scene”, “Hardware & mods” …).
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
            if !item.relativeDate.isEmpty {
                Text(item.relativeDate).font(.system(size: 11.5, weight: .medium))
            }
        }
        .foregroundStyle(onDark ? Color.white.opacity(0.8) : Theme.secondaryText)
        .lineLimit(1)
    }
}

// MARK: - Artikel

/// A story in one wide popup without scrolling: media stage on the left (pictures and ad-free videos
/// as a gallery), headline and text on the right. Long text fades out – the rest is one click away.
struct ArticleView: View {
    @Environment(NewsService.self) private var news
    let item: NewsItem
    @State private var copied = false
    @State private var index = 0

    private var videos: [String] { Array((item.videos ?? []).prefix(4)) }
    /// More images from the post (without the title image)
    private var extraImages: [String] {
        let lead: String = HTMLText.largerImage(item.image ?? "")
        return Array((item.images ?? []).filter { $0 != lead && HTMLText.largerImage($0) != lead }.prefix(10))
    }
    /// Lead picture, then videos, then the other pictures
    private var media: [ArticleMedia] {
        var list: [ArticleMedia] = []
        if let image = item.image { list.append(.image(image)) }
        list.append(contentsOf: videos.map { ArticleMedia.video($0) })
        list.append(contentsOf: extraImages.map { ArticleMedia.image($0) })
        return list
    }
    private var text: String { item.body.isEmpty ? item.summary : item.body }
    /// Feed authors like "noreply@blogger.com (Unknown)" are hidden.
    private var displayAuthor: String? {
        guard var a = item.author?.trimmingCharacters(in: .whitespaces), !a.isEmpty else { return nil }
        if a.contains("@") {
            guard let open = a.firstIndex(of: "("), let close = a.lastIndex(of: ")"), open < close else { return nil }
            a = String(a[a.index(after: open)..<close])
        }
        return a.isEmpty || a.lowercased() == "unknown" ? nil : a
    }
    private var readingMinutes: Int {
        let words: Int = text.split(whereSeparator: { $0.isWhitespace }).count
        return max(1, Int((Double(words) / 220).rounded()))
    }

    var body: some View {
        let list = media
        Group {
            if list.isEmpty {
                textPane
                    .frame(maxWidth: 780, maxHeight: 640)
            } else {
                HStack(spacing: 0) {
                    ArticleStage(media: list, index: $index, pageURL: item.link)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    textPane
                        .frame(width: 420)
                }
                .frame(maxWidth: 1180, maxHeight: 660)
            }
        }
        .themePage()
    }

    private var textPane: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                CategoryBadge(item: item)
                SourceTag(item: item)
            }
            Text(item.title)
                .font(Theme.hero(28))
                .tracking(-0.4)
                .lineLimit(5)
                .minimumScaleFactor(0.8)
                .fixedSize(horizontal: false, vertical: true)
            meta
            Rectangle().fill(Theme.secondaryText.opacity(0.18)).frame(height: 1)
            ArticleText(text: text)
                .frame(maxHeight: .infinity, alignment: .top)
            actions
        }
        .padding(.horizontal, 32)
        .padding(.top, 44)
        .padding(.bottom, 22)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private var meta: some View {
        HStack(spacing: 14) {
            if let author = displayAuthor {
                Label(author, systemImage: "person").lineLimit(1)
            }
            Label("\(readingMinutes) min read", systemImage: "clock")
        }
        .font(.callout)
        .foregroundStyle(Theme.secondaryText)
    }

    private var actions: some View {
        let on: Bool = news.isSaved(item)
        return HStack(spacing: 8) {
            Button {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.55)) { news.toggleSaved(item) }
            } label: {
                Image(systemName: on ? "heart.fill" : "heart")
            }
            .buttonStyle(PillButtonStyle(prominent: false))
            .help(on ? "Remove from saved" : "Save story")
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(item.link, forType: .string)
                copied = true
                Task { try? await Task.sleep(for: .seconds(1.6)); copied = false }
            } label: {
                Image(systemName: copied ? "checkmark" : "link")
            }
            .buttonStyle(PillButtonStyle(prominent: false))
            .help(copied ? "Copied" : "Copy link")
            Spacer(minLength: 0)
            if let url = URL(string: item.link) {
                Button { NSWorkspace.shared.open(url) } label: { Label("Read full article", systemImage: "safari") }
                    .buttonStyle(PillButtonStyle())
                    .keyboardShortcut(.defaultAction)
            }
        }
    }
}

enum ArticleMedia: Hashable {
    case image(String)
    case video(String)
}

/// The story text: lead paragraph a little bigger, the rest scrolls inside its column
/// (the popup itself never scrolls); soft fades at the edges.
struct ArticleText: View {
    let text: String

    private var paragraphs: [String] {
        text.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { line in
            // Feed footers name the source ("Read the full article on …", "The post … appeared first on …") – sources live under About
            let lower: String = line.lowercased()
            return !line.isEmpty && !lower.hasPrefix("read the full article") && !lower.contains("appeared first on")
        }
    }

    var body: some View {
        let list: [String] = paragraphs
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(Array(list.enumerated()), id: \.offset) { pair in
                    Text(pair.element)
                        .font(pair.offset == 0 ? Theme.font(17, .semibold) : Theme.font(15.5))
                        .foregroundStyle(pair.offset == 0 ? Theme.text : Theme.text.opacity(0.86))
                        .lineSpacing(pair.offset == 0 ? 4 : 5)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 10)
        }
        .mask {
            LinearGradient(stops: [.init(color: Color.clear, location: 0),
                                   .init(color: Color.black, location: 0.04),
                                   .init(color: Color.black, location: 0.9),
                                   .init(color: Color.clear, location: 1)],
                           startPoint: .top, endPoint: .bottom)
        }
    }
}

// MARK: - Retro news on the home page

/// Four headlines in one calm row – the page itself has the rest.
struct NewsTeaser: View {
    @Environment(NewsService.self) private var news
    @Environment(ConfigStore.self) private var store
    @Environment(\.gameActions) private var actions
    var title = "Retronews"
    var subtitle = "Today’s best stories from the retro world."

    var body: some View {
        let shown: [NewsItem] = Array(news.items.prefix(4))
        if store.config.news?.enabled ?? false, !shown.isEmpty {
            VStack(alignment: .leading, spacing: 16) {
                SectionHeader(title: Theme.title(title), subtitle: subtitle) {
                    Button { actions.openNews(nil) } label: { Text("All stories") }
                        .buttonStyle(PillButtonStyle(prominent: false))
                }
                HStack(alignment: .top, spacing: 22) {
                    ForEach(shown) { item in
                        StripStory(item: item, tint: item.categoryColor) { actions.openNews(item) }
                    }
                    ForEach(shown.count..<4, id: \.self) { _ in Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
                }
            }
        }
    }
}

// MARK: - Strips and Free games link

/// Four stories of one category in a row, with a link to the whole category.
private struct NewsStrip: View {
    let category: NewsCategory
    let items: [NewsItem]
    let open: (NewsItem) -> Void
    let showAll: () -> Void

    private var tint: Color { NewsItem.color(for: category.rawValue) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .lastTextBaseline, spacing: 12) {
                Image(systemName: category.icon).font(.system(size: 18, weight: .semibold)).foregroundStyle(tint)
                VStack(alignment: .leading, spacing: 3) {
                    Text(Theme.title(category.label)).font(Theme.sectionTitle)
                    Text(category.blurb).font(Theme.font(13.5)).foregroundStyle(Theme.secondaryText)
                }
                Spacer()
                Button(action: showAll) {
                    HStack(spacing: 5) {
                        Text("All \(category.label.lowercased())")
                        Image(systemName: "arrow.right").font(.system(size: 11, weight: .bold))
                    }
                    .font(Theme.font(13, .semibold))
                    .foregroundStyle(Theme.accent)
                }
                .buttonStyle(.plain).controllerFocusable()
            }
            HStack(alignment: .top, spacing: 20) {
                ForEach(items) { item in
                    StripStory(item: item, tint: tint) { open(item) }
                }
                ForEach(items.count..<4, id: \.self) { _ in Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
            }
        }
        .padding(22)
        .background(tint.opacity(0.06), in: RoundedRectangle(cornerRadius: Theme.cornerRadius + 4, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.cornerRadius + 4, style: .continuous).strokeBorder(tint.opacity(0.18), lineWidth: 1))
    }
}

/// Compact story: picture, source, headline – reads like a magazine's sidebar.
private struct StripStory: View {
    let item: NewsItem
    let tint: Color
    let open: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 10) {
                Color.clear
                    .aspectRatio(16 / 10, contentMode: .fit)
                    .overlay { NewsImage(url: item.image, maxPixel: 700) }
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .scaleEffect(hovering ? 1.02 : 1)
                Text(item.title)
                    .font(Theme.font(15, .bold))
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                if !item.relativeDate.isEmpty {
                    Text(item.relativeDate).font(Theme.font(11.5)).foregroundStyle(Theme.secondaryText)
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).controllerFocusable()
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.18), value: hovering)
    }
}

/// Top of the Homebrew news: the newest games of the Free games portal, one click from the story to the game.
private struct FreshFreeGames: View {
    @Environment(HomebrewService.self) private var homebrew
    @Environment(ConfigStore.self) private var store
    @Environment(LibraryStore.self) private var library
    @Environment(EmulatorInstaller.self) private var installer
    @Environment(\.gameActions) private var actions
    @AppStorage("freeTab") private var tabRaw = FreeTab.discover.rawValue
    @AppStorage("freeRoom") private var roomRaw = ""

    var body: some View {
        let ops = FreeOps(store: store, library: library, homebrew: homebrew, installer: installer)
        let fresh: [FreeItem] = homebrew.newest(24).compactMap { FreeCatalog.make(.homebrew($0), store: store) }
            .filter { !ops.isInstalled($0) }
        let shown: [FreeItem] = Array(fresh.prefix(6))
        if !shown.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .lastTextBaseline) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(Theme.title("Just released – free to play")).font(Theme.sectionTitle)
                        Text("The newest homebrew games, ready to download in Free games.").font(Theme.font(13.5)).foregroundStyle(Theme.secondaryText)
                    }
                    Spacer()
                    Button {
                        tabRaw = FreeTab.discover.rawValue
                        roomRaw = FreeCategory.homebrew.rawValue
                        actions.openHomebrew()
                    } label: {
                        HStack(spacing: 5) {
                            Text("Open Free games")
                            Image(systemName: "arrow.right").font(.system(size: 11, weight: .bold))
                        }
                        .font(Theme.font(13, .semibold)).foregroundStyle(Theme.accent)
                    }
                    .buttonStyle(.plain).controllerFocusable()
                }
                PagedRow(items: shown, spacing: 18, itemWidth: FreeStyle.cardWidth, stretches: true) { item in FreeCard(item: item, fill: true) }
                    .padding(.horizontal, -14)
            }
        }
    }
}
