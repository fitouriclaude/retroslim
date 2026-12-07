import Foundation
import Observation

/// A story from an RSS/Atom feed.
struct NewsItem: Codable, Identifiable, Hashable {
    var id: String { link }
    var title: String
    var link: String
    var date: Date?
    var summary: String
    var body: String
    var image: String?
    var sourceId: String
    var sourceName: String
    var category: String
    var author: String?
    /// All images from the post (largest version, without ads/tracking pixels)
    var images: [String]? = nil
    /// Videos from the post: "yt:<ID>" or "vimeo:<ID>"
    var videos: [String]? = nil
}

struct NewsFeed: Codable, Equatable, Hashable, Identifiable {
    var id: String
    var name: String
    var url: String
    /// "retro" (scene) | "mods" | "homebrew" | "emulation"
    var category: String
    var enabled: Bool?
}

struct NewsConfig: Codable, Equatable {
    var enabled: Bool
    /// After how many hours it reloads automatically at launch (0 = manual only)
    var refreshHours: Double
    var feeds: [NewsFeed]
}

enum NewsCategory: String, CaseIterable, Identifiable {
    case all, retro, history, homebrew, mods, emulation, saved
    var id: String { rawValue }
    var label: String {
        switch self {
        case .all: return "All"
        case .retro: return "Scene"
        case .history: return "Deep cuts"
        case .mods: return "Hardware & mods"
        case .homebrew: return "Homebrew"
        case .emulation: return "Emulation"
        case .saved: return "Saved"
        }
    }
    var icon: String {
        switch self {
        case .all: return "square.grid.2x2"
        case .retro: return "gamecontroller"
        case .history: return "archivebox"
        case .mods: return "wrench.and.screwdriver"
        case .homebrew: return "hammer"
        case .emulation: return "cpu"
        case .saved: return "heart"
        }
    }
}

extension NewsCategory {
    /// One line on what the category is about (shown under the pills).
    var blurb: String {
        switch self {
        case .all: return "The best of the retro world, balanced across every source."
        case .retro: return "What’s happening: releases, re-releases, events and the people behind them."
        case .history: return "Preservation, prototypes, lost and unreleased games, translated interviews and long reads."
        case .homebrew: return "New games for old hardware – from the homebrew scene and the Free games portal."
        case .mods: return "Mods, repairs, scalers and clever hardware hacks."
        case .emulation: return "Emulator progress reports, releases and the tech behind them."
        case .saved: return "Stories you kept."
        }
    }
}

/// Loads retro news once, stores it and refreshes only when it's old or on request.
@MainActor @Observable
final class NewsService {
    private(set) var items: [NewsItem] = []
    private(set) var lastUpdate: Date?
    private(set) var isLoading = false
    private(set) var failedFeeds: [String] = []
    /// Result of the last check (“5 new stories”, “All up to date”)
    private(set) var lastResult: String?

    private static var cacheFile: JSONFileStore<Cache> { .cache("news.json", dates: .iso8601) }
    /// Saved stories live in Application Support (not the cache) and keep their own copy,
    /// so they survive refreshes and stories dropping out of the feed.
    private static var savedFile: JSONFileStore<[NewsItem]> { .support("saved-news.json", dates: .iso8601) }
    /// Newest saved first.
    private(set) var saved: [NewsItem] = []
    private var savedLinks: Set<String> = []

    private struct Cache: Codable {
        var updated: Date
        var items: [NewsItem]
    }

    init() {
        if let cache = Self.cacheFile.load() {
            items = Self.curate(cache.items)
            lastUpdate = cache.updated
        }
        if let list = Self.savedFile.load() {
            saved = list
            savedLinks = Set(list.map(\.link))
        }
    }

    /// Saved copies take over fresher feed data (e.g. text that an older parser missed).
    private func refreshSavedCopies() {
        guard !saved.isEmpty else { return }
        let fresh: [String: NewsItem] = Dictionary(items.map { ($0.link, $0) }, uniquingKeysWith: { a, _ in a })
        var changed = false
        for i in saved.indices {
            if let f = fresh[saved[i].link], f != saved[i] { saved[i] = f; changed = true }
        }
        if changed { persistSaved() }
    }

    func isSaved(_ item: NewsItem) -> Bool { savedLinks.contains(item.link) }

    func toggleSaved(_ item: NewsItem) {
        if savedLinks.contains(item.link) {
            saved.removeAll { $0.link == item.link }
            savedLinks.remove(item.link)
        } else {
            saved.insert(item, at: 0)
            savedLinks.insert(item.link)
        }
        persistSaved()
    }

    private func persistSaved() {
        Self.savedFile.save(saved)
    }

    /// At launch: only load when there's nothing yet or the data is older than set.
    // MARK: Sources

    /// The app's own source list – hand-picked for interesting stories, including the scene's underground
    /// (preservation, prototypes, obscure games). Merged with the user's config: switched-off feeds stay off.
    nonisolated static let builtInFeeds: [NewsFeed] = CatalogStore.load("news-feeds", as: NewsFeedsCatalog.self)?.feeds ?? []

    /// Dropped for quality (mostly shopping lists and deals).
    nonisolated static let retiredFeeds: Set<String> = Set(CatalogStore.load("news-feeds", as: NewsFeedsCatalog.self)?.retired ?? [])

    /// Built-in sources plus the user's own; a feed the user switched off stays off.
    nonisolated static func feeds(_ config: NewsConfig) -> [NewsFeed] {
        var list: [NewsFeed] = config.feeds.filter { !retiredFeeds.contains($0.id) }
        for feed in builtInFeeds where !list.contains(where: { $0.id == feed.id }) { list.append(feed) }
        // Built-in feeds take the current address and category (sites move their feeds)
        for i in list.indices {
            if let own = builtInFeeds.first(where: { $0.id == list[i].id }) {
                list[i].url = own.url
                list[i].category = own.category
                list[i].name = own.name
            }
        }
        return list.filter { $0.enabled ?? true }
    }

    func refreshIfStale(config: NewsConfig?) {
        guard let config, config.enabled else { return }
        // Stop showing stories from sources that no longer exist
        let active = Set(Self.feeds(config).map(\.id))
        if items.contains(where: { !active.contains($0.sourceId) }) {
            items.removeAll { !active.contains($0.sourceId) }
            save()
        }
        let age = lastUpdate.map { Date().timeIntervalSince($0) } ?? .infinity
        // Load newly added sources right away
        let known = Set(items.map(\.sourceId))
        let hasNewFeed = Self.feeds(config).contains { !known.contains($0.id) }
        if items.isEmpty || hasNewFeed || (config.refreshHours > 0 && age > config.refreshHours * 3600) {
            refresh(config: config)
        }
    }

    func refresh(config: NewsConfig?) {
        guard let config, config.enabled, !isLoading else { return }
        isLoading = true
        lastResult = nil
        let known = Set(items.map(\.link))
        let feeds = Self.feeds(config)
        Task {
            var collected: [NewsItem] = []
            var failed: [String] = []
            await withTaskGroup(of: (NewsFeed, [NewsItem]?).self) { group in
                for feed in feeds {
                    group.addTask { (feed, await Self.load(feed)) }
                }
                for await (feed, result) in group {
                    if let result { collected += result } else { failed.append(feed.name) }
                }
            }
            if !collected.isEmpty {
                items = Self.curate(collected)
                lastUpdate = Date()
                save()
                refreshSavedCopies()
                if !known.isEmpty {
                    let added = items.filter { !known.contains($0.link) }.count
                    lastResult = added == 0 ? "All up to date" : (added == 1 ? "1 new story" : "\(added) new stories")
                }
            }
            failedFeeds = failed.sorted()
            isLoading = false
        }
    }

    /// Each story once (by link and by title), no deals or sponsored posts, at most 25 per source;
    /// sorted so that busy sites don't bury the ones that post once a week.
    nonisolated static func curate(_ list: [NewsItem]) -> [NewsItem] {
        var seenLinks = Set<String>()
        var seenTitles = Set<String>()
        var perSource: [String: Int] = [:]
        let sorted: [NewsItem] = list.sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
        var kept: [(item: NewsItem, score: Double)] = []
        for item in sorted {
            guard !isLowValue(item) else { continue }
            let key: String = item.title.lowercased().filter { $0.isLetter || $0.isNumber }
            guard seenLinks.insert(item.link).inserted, seenTitles.insert(key).inserted else { continue }
            let rank: Int = perSource[item.sourceId, default: 0]
            perSource[item.sourceId] = rank + 1
            guard rank < 25 else { continue }
            // Every further story of the same source counts six hours older
            let base: Double = item.date?.timeIntervalSince1970 ?? 0
            kept.append((item, base - Double(rank) * 6 * 3600))
        }
        return kept.sorted { $0.score > $1.score }.map(\.item)
    }

    /// Deals, shopping lists, giveaways and sponsored posts – not news.
    nonisolated static func isLowValue(_ item: NewsItem) -> Bool {
        let title: String = item.title.lowercased()
        let patterns: [String] = [
            "\\bdeals?\\b", "% off", "\\bsave \\$", "black friday", "cyber monday", "prime day", "giveaway", "sponsored",
            "\\bcoupon", "\\bdiscount", "\\bon sale\\b", "\\bbest .* to buy\\b", "gift guide", "\\bbuying guide\\b", "where to (buy|pre-?order)",
            "\\bpre-?order\\b.*\\b(now|here)\\b", "\\bpodcast episode\\b", "^episode [0-9]+", "fundraiser", "\\bpatreon\\b", "\\bkickstarter update\\b"
        ]
        return patterns.contains { title.range(of: $0, options: .regularExpression) != nil }
    }

    func filtered(_ category: NewsCategory) -> [NewsItem] {
        switch category {
        case .all: return items
        case .homebrew: return homebrewItems
        case .saved: return saved
        default: return items.filter { $0.category == category.rawValue }
        }
    }

    /// Stories from the homebrew scene: own sources plus articles that mention homebrew.
    var homebrewItems: [NewsItem] {
        items.filter { item in
            item.category == "homebrew"
                || item.title.localizedCaseInsensitiveContains("homebrew")
                || item.summary.localizedCaseInsensitiveContains("homebrew")
        }
    }

    private func save() {
        guard let lastUpdate else { return }
        Self.cacheFile.save(Cache(updated: lastUpdate, items: items))
    }

    nonisolated static func load(_ feed: NewsFeed) async -> [NewsItem]? {
        guard let url = URL(string: feed.url) else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue("RetroSlim/1.0 (macOS)", forHTTPHeaderField: "User-Agent")
        guard let result = try? await URLSession.shared.data(for: request),
              (result.1 as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        let parsed = FeedParser.parse(result.0)
        guard !parsed.isEmpty else { return nil }
        return parsed.map { entry in
            NewsItem(title: entry.title, link: entry.link, date: entry.date,
                     summary: String(entry.summary.prefix(320)), body: String(entry.body.prefix(8000)),
                     image: entry.image, sourceId: feed.id, sourceName: feed.name, category: feed.category, author: entry.author,
                     images: entry.images, videos: entry.videos)
        }
    }
}

// MARK: - RSS/Atom lesen

/// Reads RSS 2.0 and Atom; images from media:content, media:thumbnail, enclosure or the first <img>.
final class FeedParser: NSObject, XMLParserDelegate {
    struct Entry {
        var title = ""
        var link = ""
        var date: Date?
        var summary = ""
        var body = ""
        var image: String?
        var author: String?
        var images: [String] = []
        var videos: [String] = []
    }

    private var entries: [Entry] = []
    private var current: Entry?
    private var text = ""
    private var rawDescription = ""
    private var rawContent = ""
    private var dateText = ""
    private var thumbnail: String?

    static func parse(_ data: Data) -> [Entry] {
        let delegate = FeedParser()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.shouldProcessNamespaces = false
        parser.parse()
        return delegate.entries
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes: [String: String] = [:]) {
        let name = elementName.lowercased()
        text = ""
        switch name {
        case "item", "entry":
            current = Entry()
            rawDescription = ""
            rawContent = ""
            dateText = ""
            thumbnail = nil
        case "media:content":
            let isImage = attributes["medium"] == "image" || (attributes["type"] ?? "").hasPrefix("image")
                || Self.looksLikeImage(attributes["url"])
            if isImage, current?.image == nil, let url = attributes["url"] { current?.image = url }
        case "media:thumbnail":
            if thumbnail == nil { thumbnail = attributes["url"] }
        case "enclosure":
            if (attributes["type"] ?? "").hasPrefix("image"), current?.image == nil { current?.image = attributes["url"] }
        case "link":
            // Atom: <link rel="alternate" href="…"/>
            if current != nil, let href = attributes["href"], (attributes["rel"] ?? "alternate") == "alternate", current?.link.isEmpty == true {
                current?.link = href
            }
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        text += String(decoding: CDATABlock, as: UTF8.self)
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        guard current != nil else { return }
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch elementName.lowercased() {
        case "title": current?.title = HTMLText.plain(value)
        case "link": if current?.link.isEmpty == true, !value.isEmpty { current?.link = value }
        case "pubdate", "published", "updated", "dc:date": if dateText.isEmpty { dateText = value }
        case "description", "summary", "atom:summary": rawDescription = value
        case "content:encoded", "content", "atom:content": rawContent = value
        case "dc:creator", "author", "name": if current?.author == nil, !value.isEmpty { current?.author = HTMLText.plain(value) }
        case "item", "entry":
            if var entry = current {
                entry.date = Self.date(dateText)
                let html = rawContent.isEmpty ? rawDescription : rawContent
                entry.body = HTMLText.plain(html, keepParagraphs: true)
                entry.summary = HTMLText.plain(rawDescription.isEmpty ? rawContent : rawDescription)
                let allHTML = rawContent + "\n" + rawDescription
                entry.images = HTMLText.contentImages(allHTML)
                entry.videos = HTMLText.videos(allHTML)
                if let first = entry.image, HTMLText.isAdOrTracker(first) { entry.image = nil }
                if entry.image == nil { entry.image = entry.images.first ?? thumbnail }
                if !entry.title.isEmpty, entry.link.hasPrefix("http") { entries.append(entry) }
            }
            current = nil
        default:
            break
        }
        text = ""
    }

    private static func looksLikeImage(_ url: String?) -> Bool {
        guard let url = url?.lowercased() else { return false }
        return [".jpg", ".jpeg", ".png", ".webp", ".gif"].contains { url.contains($0) }
    }

    private static let rfc822: [DateFormatter] = [
        "EEE, dd MMM yyyy HH:mm:ss Z", "EEE, dd MMM yyyy HH:mm:ss zzz", "EEE, d MMM yyyy HH:mm:ss Z",
        "EEE, d MMM yyyy HH:mm:ss zzz", "dd MMM yyyy HH:mm:ss Z", "EEE, dd MMM yyyy HH:mm Z",
    ].map { format in
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = format
        return formatter
    }

    static func date(_ text: String) -> Date? {
        let value = text.trimmingCharacters(in: .whitespaces)
        guard !value.isEmpty else { return nil }
        let iso = ISO8601DateFormatter()
        if let date = iso.date(from: value) { return date }
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = iso.date(from: value) { return date }
        for formatter in rfc822 { if let date = formatter.date(from: value) { return date } }
        return nil
    }
}

/// Small HTML helpers without WebKit (fast, usable in the background).
enum HTMLText {
    static func plain(_ html: String, keepParagraphs: Bool = false) -> String {
        var text = html
        if keepParagraphs {
            text = text.replacingOccurrences(of: "(?i)<br\\s*/?>", with: "\n", options: .regularExpression)
            text = text.replacingOccurrences(of: "(?i)</(p|div|h[1-6]|li|blockquote)>", with: "\n\n", options: .regularExpression)
        }
        text = text.replacingOccurrences(of: "(?is)<(script|style|figure|figcaption)[^>]*>.*?</\\1>", with: "", options: .regularExpression)
        if !keepParagraphs {
            // Block elements separate words, inline elements (b, a, span …) don't
            text = text.replacingOccurrences(of: "(?i)</?(p|div|br|li|ul|ol|h[1-6]|blockquote|tr|td)[^>]*>", with: " ", options: .regularExpression)
        }
        text = text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        text = decodeEntities(text)
        if keepParagraphs {
            text = text.replacingOccurrences(of: "[ \\t]+", with: " ", options: .regularExpression)
            text = text.replacingOccurrences(of: "\\n[ \\t]+", with: "\n", options: .regularExpression)
            text = text.replacingOccurrences(of: "\\n{3,}", with: "\n\n", options: .regularExpression)
        } else {
            text = text.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Larger version of a preview image (WordPress, Ghost, Blogger, Hookshot sites) so nothing gets stretched.
    static func largerImage(_ url: String) -> String {
        var u = url
        let regex = String.CompareOptions.regularExpression
        u = u.replacingOccurrences(of: "/(small|thumb|tiny|medium)\\.(jpg|jpeg|png|webp)$", with: "/large.$2", options: regex)
        u = u.replacingOccurrences(of: "-[0-9]{2,4}x[0-9]{2,4}(\\.(jpg|jpeg|png|webp|gif))", with: "$1", options: [regex, .caseInsensitive])
        u = u.replacingOccurrences(of: "/content/images/size/w[0-9]+/", with: "/content/images/", options: regex)
        if u.contains("googleusercontent.com") || u.contains("bp.blogspot.com") {
            u = u.replacingOccurrences(of: "/(s|w)[0-9]{2,4}(-[a-z0-9-]+)?/", with: "/s1600/", options: regex)
            u = u.replacingOccurrences(of: "=(s|w)[0-9]{2,4}(-[a-z0-9-]+)?$", with: "=s1600", options: regex)
        }
        return u
    }

    /// All content images of a post – largest version, without ads, tracking pixels and icons.
    static func contentImages(_ html: String, limit: Int = 12) -> [String] {
        guard html.contains("<img"), let regex = try? NSRegularExpression(pattern: "(?i)<img\\b[^>]*>") else { return [] }
        let ns = html as NSString
        var result: [String] = []
        for match in regex.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
            let tag = ns.substring(with: match.range)
            guard let src = attribute("src", in: tag), src.hasPrefix("http"), !isAdOrTracker(src) else { continue }
            if let width = attribute("width", in: tag).flatMap({ Int($0) }), width < 120 { continue }
            if let height = attribute("height", in: tag).flatMap({ Int($0) }), height < 80 { continue }
            let big = largerImage(src)
            if !result.contains(big) { result.append(big) }
            if result.count >= limit { break }
        }
        return result
    }

    /// Video embeds and links: YouTube ("yt:<ID>") and Vimeo ("vimeo:<ID>").
    static func videos(_ html: String, limit: Int = 4) -> [String] {
        let patterns: [(String, String)] = [
            ("yt", "(?i)(?:youtube(?:-nocookie)?\\.com/(?:embed/|watch\\?(?:[^\"'<>\\s]*?&(?:amp;)?)?v=|v/|shorts/)|youtu\\.be/)([A-Za-z0-9_-]{11})"),
            ("vimeo", "(?i)(?:player\\.)?vimeo\\.com/(?:video/)?([0-9]{6,12})"),
        ]
        let ns = html as NSString
        var result: [String] = []
        for (kind, pattern) in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            for match in regex.matches(in: html, range: NSRange(location: 0, length: ns.length)) where match.numberOfRanges > 1 {
                let id = kind + ":" + ns.substring(with: match.range(at: 1))
                if !result.contains(id) { result.append(id) }
                if result.count >= limit { return result }
            }
        }
        return result
    }

    /// Ads, tracking pixels (e.g. VG Wort), icons – leave out when in doubt.
    static func isAdOrTracker(_ url: String) -> Bool {
        let u = url.lowercased()
        let hints = ["doubleclick", "googlesyndication", "googleadservices", "adservice", "amazon-adsystem", "/ads/", "/ad/",
                     "banner", "affiliate", "sponsor", "werbung", "anzeige", "feedburner", "feedblitz", "/pixel", "pixel.gif", "pixel.png", "tracking",
                     "vgwort", "stats.wp.com", "pixel.wp.com", "/emoji/", "smilies", "gravatar.com", "/share", "logo-small"]
        return hints.contains { u.contains($0) }
    }

    static func attribute(_ name: String, in tag: String) -> String? {
        guard let range = tag.range(of: "(?i)(?<![a-z-])\(name)\\s*=\\s*[\"']([^\"']+)[\"']", options: .regularExpression) else { return nil }
        var value = String(tag[range])
        value = value.replacingOccurrences(of: "(?i)^\(name)\\s*=\\s*[\"']", with: "", options: .regularExpression)
        value.removeLast()
        return decodeEntities(value)
    }

    static func firstImage(_ html: String) -> String? {
        guard let range = html.range(of: "(?i)<img[^>]+src=[\"']([^\"']+)[\"']", options: .regularExpression) else { return nil }
        let tag = String(html[range])
        guard let src = tag.range(of: "(?i)src=[\"']([^\"']+)", options: .regularExpression) else { return nil }
        let value = tag[src].dropFirst(5)
        let url = decodeEntities(String(value))
        return url.hasPrefix("http") ? url : nil
    }

    static func decodeEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        let named: [String: String] = [
            "&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&apos;": "'", "&#039;": "'", "&nbsp;": " ",
            "&hellip;": "…", "&mdash;": "—", "&ndash;": "–", "&rsquo;": "’", "&lsquo;": "‘", "&rdquo;": "”",
            "&ldquo;": "“", "&eacute;": "é", "&uuml;": "ü", "&ouml;": "ö", "&auml;": "ä", "&szlig;": "ß", "&trade;": "™",
            "&copy;": "©", "&reg;": "®",
        ]
        var result = text
        for (entity, char) in named { result = result.replacingOccurrences(of: entity, with: char) }
        // numeric entities &#8217; / &#x2019;
        while let range = result.range(of: "&#(x[0-9a-fA-F]+|[0-9]+);", options: .regularExpression) {
            let code = result[range].dropFirst(2).dropLast()
            let value = code.hasPrefix("x") ? UInt32(code.dropFirst(), radix: 16) : UInt32(code)
            result.replaceSubrange(range, with: value.flatMap { Unicode.Scalar($0) }.map { String(Character($0)) } ?? "")
        }
        return result
    }
}
