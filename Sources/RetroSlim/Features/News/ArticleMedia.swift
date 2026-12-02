import AppKit
import SwiftUI
import WebKit

// MARK: - Bilder im Artikel

/// Ein Bild aus dem Beitrag – vollständig gezeigt, nie beschnitten. Winzige Bilder (Symbole, Zähler) bleiben weg.
struct ArticleImage: View {
    let url: String
    @State private var image: NSImage?
    @State private var hidden = false

    var body: some View {
        Group {
            if let image, !hidden {
                let ratio: CGFloat = image.size.height > 0 ? image.size.width / image.size.height : 1.6
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(ratio, contentMode: .fit)
                    .frame(maxWidth: .infinity, maxHeight: 460)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .transition(.opacity)
            } else if !hidden {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Theme.secondaryText.opacity(0.08))
                    .frame(height: 220)
            }
        }
        .task(id: url) {
            guard let file = await NewsImageCache.file(candidates: NewsImageCache.candidates(url)),
                  let loaded = await ImageLoader.shared.image(file, maxPixel: 1600),
                  loaded.size.width >= 200, loaded.size.height >= 120 else { hidden = true; return }
            withAnimation(.easeOut(duration: 0.25)) { image = loaded }
        }
    }
}

// MARK: - Videos im Artikel

/// Video aus dem Beitrag (YouTube über youtube-nocookie, Vimeo mit dnt=1).
/// Erst eine Vorschau; abgespielt wird nach Klick in einem WebView ohne Cookies und mit Werbe-/Trackerblocker.
struct ArticleVideo: View {
    /// "yt:<ID>" oder "vimeo:<ID>"
    let video: String
    /// Seite des Artikels – dient als Referrer, den YouTube für Einbettungen verlangt.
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
                    .help("Video abspielen")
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
            VStack {
                Spacer()
                HStack {
                    Text(kind == "yt" ? "YouTube" : "Vimeo")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(Color.black.opacity(0.55), in: Capsule())
                        .foregroundStyle(Color.white)
                    Spacer()
                }
                .padding(10)
            }
        }
        .contentShape(Rectangle())
    }
}

/// WKWebView mit dem Video – ohne gespeicherte Daten, Werbung und Tracker werden blockiert.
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
        Task { @MainActor in
            if let rules = await VideoAdBlock.rules() { view.configuration.userContentController.add(rules) }
            view.loadHTMLString(html, baseURL: base)
        }
        return view
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {}

    static func dismantleNSView(_ nsView: WKWebView, coordinator: ()) {
        nsView.loadHTMLString("", baseURL: nil)
    }
}

/// Inhaltsblocker für Videos: Werbenetze, Analyse und Tracking-Aufrufe von YouTube/Vimeo.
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
