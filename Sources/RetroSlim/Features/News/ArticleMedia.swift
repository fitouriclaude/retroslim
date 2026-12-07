import AppKit
import SwiftUI
import WebKit

// MARK: - Images in the article

// MARK: - Videos in the article

/// Video from the post (YouTube via youtube-nocookie, Vimeo with dnt=1).
/// A preview first; it plays after a click in a WebView without cookies and with an ad/tracker blocker.
struct ArticleVideo: View {
    /// "yt:<ID>" or "vimeo:<ID>"
    let video: String
    /// Page of the article – serves as the referrer YouTube requires for embeds.
    let pageURL: String
    @State private var playing = false

    private var kind: String { String(video.prefix { $0 != ":" }) }
    private var id: String { String(video.drop { $0 != ":" }.dropFirst()) }

    private var embedURL: String {
        kind == "yt"
            ? "https://www.youtube-nocookie.com/embed/\(id)?autoplay=1&rel=0&modestbranding=1&playsinline=1"
            : "https://player.vimeo.com/video/\(id)?autoplay=1&dnt=1&title=0&byline=0&portrait=0"
    }

    private var thumbnail: String? {
        kind == "yt" ? "https://i.ytimg.com/vi/\(id)/hqdefault.jpg" : nil
    }

    var body: some View {
        ZStack {
            if playing {
                VideoWebView(embedURL: embedURL, pageURL: pageURL)
            } else {
                Button { playing = true } label: { preview }
                    .buttonStyle(.plain)
                    .help("Play video")
            }
        }
        .aspectRatio(16.0 / 9.0, contentMode: .fit)
        .frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var preview: some View {
        ZStack {
            Color.black
            if let thumbnail { NewsImage(url: thumbnail, maxPixel: 1000) }
            Color.black.opacity(0.25)
            Image(systemName: "play.circle.fill")
                .font(.system(size: 58, weight: .regular))
                .symbolRenderingMode(.palette)
                .foregroundStyle(Color.black.opacity(0.6), Color.white)
                .shadow(color: Color.black.opacity(0.4), radius: 10, y: 4)
        }
        .contentShape(Rectangle())
    }
}

/// WKWebView with the video – no stored data, ads and trackers are blocked.
struct VideoWebView: NSViewRepresentable {
    let embedURL: String
    let pageURL: String

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.mediaTypesRequiringUserActionForPlayback = []
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.setValue(false, forKey: "drawsBackground")
        let html = """
        <!doctype html><html><head><meta name="referrer" content="strict-origin-when-cross-origin">
        <style>html,body{margin:0;height:100%;background:#000}iframe{border:0;width:100%;height:100%}</style></head>
        <body><iframe src="\(embedURL)" allow="autoplay; fullscreen; picture-in-picture" allowfullscreen
        referrerpolicy="strict-origin-when-cross-origin"></iframe></body></html>
        """
        let base = URL(string: pageURL).flatMap { URL(string: "\($0.scheme ?? "https")://\($0.host ?? "localhost")/") }
        Task { @MainActor [weak view] in
            let rules = await VideoAdBlock.rules()
            // Popup already closed: don't start a video nobody sees (autoplay is allowed here)
            guard let view, view.superview != nil else { return }
            if let rules { view.configuration.userContentController.add(rules) }
            view.loadHTMLString(html, baseURL: base)
        }
        return view
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {}

    static func dismantleNSView(_ nsView: WKWebView, coordinator: ()) {
        nsView.loadHTMLString("", baseURL: nil)
    }
}

/// Content blocker for videos: ad networks, analytics and tracking calls of YouTube/Vimeo.
@MainActor
enum VideoAdBlock {
    private static var cached: WKContentRuleList?
    private static var tried = false

    static let json = """
    [
     {"trigger":{"url-filter":"doubleclick\\\\.net"},"action":{"type":"block"}},
     {"trigger":{"url-filter":"googlesyndication\\\\.com"},"action":{"type":"block"}},
     {"trigger":{"url-filter":"googleadservices\\\\.com"},"action":{"type":"block"}},
     {"trigger":{"url-filter":"google-analytics\\\\.com"},"action":{"type":"block"}},
     {"trigger":{"url-filter":"googletagmanager\\\\.com"},"action":{"type":"block"}},
     {"trigger":{"url-filter":"imasdk\\\\.googleapis\\\\.com"},"action":{"type":"block"}},
     {"trigger":{"url-filter":"/pagead/"},"action":{"type":"block"}},
     {"trigger":{"url-filter":"/api/stats/ads"},"action":{"type":"block"}},
     {"trigger":{"url-filter":"/api/stats/atr"},"action":{"type":"block"}},
     {"trigger":{"url-filter":"/ptracking"},"action":{"type":"block"}},
     {"trigger":{"url-filter":"/get_midroll_"},"action":{"type":"block"}},
     {"trigger":{"url-filter":"/youtubei/v1/log_event"},"action":{"type":"block"}},
     {"trigger":{"url-filter":"/generate_204"},"action":{"type":"block"}},
     {"trigger":{"url-filter":"fresnel\\\\.vimeocdn\\\\.com"},"action":{"type":"block"}},
     {"trigger":{"url-filter":"vimeo\\\\.com/ablincoln"},"action":{"type":"block"}}
    ]
    """

    static func rules() async -> WKContentRuleList? {
        if let cached { return cached }
        if tried { return nil }
        tried = true
        let list: WKContentRuleList? = await withCheckedContinuation { continuation in
            WKContentRuleListStore.default().compileContentRuleList(
                forIdentifier: "retroslim-video-adblock", encodedContentRuleList: json
            ) { list, _ in
                continuation.resume(returning: list)
            }
        }
        cached = list
        return list
    }
}


// MARK: - Media stage in the article popup

/// Left half of the article popup: the current picture or video, never cropped,
/// with arrows and a thumbnail strip when the post has more than one.
struct ArticleStage: View {
    let media: [ArticleMedia]
    @Binding var index: Int
    let pageURL: String
    @State private var hover = false

    private var current: ArticleMedia { media[min(max(index, 0), media.count - 1)] }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                stageContent
                    .id(current)
                    .transition(.opacity)
                if media.count > 1 { arrows }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onHover { hover = $0 }
            if media.count > 1 {
                strip
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .background(Color.black.opacity(0.35))
            }
        }
        .background(Color.black.opacity(0.45))
    }

    @ViewBuilder private var stageContent: some View {
        switch current {
        case .image(let url):
            StageImage(url: url)
        case .video(let video):
            ArticleVideo(video: video, pageURL: pageURL)
                .padding(18)
                .frame(maxHeight: .infinity)
        }
    }

    private func go(_ step: Int) {
        let count: Int = media.count
        withAnimation(.easeInOut(duration: 0.2)) { index = (index + step + count) % count }
    }

    private var arrows: some View {
        HStack {
            arrowButton("chevron.left") { go(-1) }
            Spacer()
            arrowButton("chevron.right") { go(1) }
        }
        .padding(.horizontal, 10)
        .opacity(hover ? 1 : 0)
        .animation(.easeOut(duration: 0.15), value: hover)
    }

    private func arrowButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(Color.white)
                .frame(width: 36, height: 36)
                .background(Color.black.opacity(0.55), in: Circle())
        }
        .buttonStyle(.plain)
    }

    private var strip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array(media.enumerated()), id: \.offset) { pair in
                    thumb(pair.element, at: pair.offset)
                }
            }
            .padding(.horizontal, 2)
        }
        .frame(height: 58)
    }

    private func thumb(_ item: ArticleMedia, at i: Int) -> some View {
        let selected: Bool = i == index
        let url: String?
        let isVideo: Bool
        switch item {
        case .image(let u): url = u; isVideo = false
        case .video(let v):
            let id: String = String(v.drop { $0 != ":" }.dropFirst())
            url = v.hasPrefix("yt:") ? "https://i.ytimg.com/vi/\(id)/mqdefault.jpg" : nil
            isVideo = true
        }
        return Button {
            withAnimation(.easeInOut(duration: 0.2)) { index = i }
        } label: {
            ZStack {
                NewsImage(url: url, maxPixel: 240)
                if isVideo {
                    Image(systemName: "play.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Color.white)
                        .shadow(color: Color.black.opacity(0.6), radius: 4)
                }
            }
            .frame(width: 86, height: 54)
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(selected ? Theme.accent : Color.white.opacity(0.08), lineWidth: selected ? 2 : 1))
            .opacity(selected ? 1 : 0.6)
        }
        .buttonStyle(.plain)
    }
}

/// A picture on the stage: as big as fits, never cropped.
struct StageImage: View {
    let url: String
    @State private var image: NSImage?
    @State private var failed = false

    var body: some View {
        ZStack {
            if let image {
                GeometryReader { geo in
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: geo.size.width, height: geo.size.height)
                        .blur(radius: 40)
                        .opacity(0.55)
                        .clipped()
                }
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .shadow(color: Color.black.opacity(0.45), radius: 20, y: 8)
                    .padding(22)
                    .transition(.opacity)
            } else if failed {
                Image(systemName: "photo")
                    .font(.system(size: 34, weight: .light))
                    .foregroundStyle(Theme.secondaryText.opacity(0.6))
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .task(id: url) {
            guard let file = await NewsImageCache.file(candidates: NewsImageCache.candidates(url)),
                  let loaded = await ImageLoader.shared.image(file, maxPixel: 1800) else { failed = true; return }
            withAnimation(.easeOut(duration: 0.2)) { image = loaded }
        }
    }
}
