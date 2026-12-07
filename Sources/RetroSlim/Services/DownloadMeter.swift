import SwiftUI

/// Byte counts the same way everywhere: “1.6 GB”, “203 MB / 1.6 GB”.
enum Bytes {
    nonisolated static func text(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    /// Running download: “203 MB / 1.6 GB”, or “203 MB” while the size is unknown.
    nonisolated static func progress(_ done: Int64, _ total: Int64) -> String {
        total > 0 ? "\(text(done)) / \(text(total))" : text(done)
    }
}

/// Every download in one place: the size before (asked from the server once, remembered) and the bytes while it
/// runs. Downloads go through `EmulatorInstaller.download(_:meterKey:)`, which reports here; views read by key.
@MainActor @Observable
final class DownloadMeter {
    static let shared = DownloadMeter()

    struct Progress: Equatable {
        var done: Int64
        var total: Int64
        var fraction: Double? { total > 0 ? min(Double(done) / Double(total), 1) : nil }
        var text: String { Bytes.progress(done, total) }
    }

    /// Running downloads by key (a free game's id, “emulator:retroarch”, a texture pack …)
    private(set) var running: [String: Progress] = [:]
    /// Known sizes by URL or key – kept for a week, sources rarely change
    private(set) var sizes: [String: Int64] = [:]
    @ObservationIgnored private var asked: Set<String> = []
    @ObservationIgnored private var stamps: [String: Double] = [:]
    private static let storeKey = "downloadSizes"
    private static let maxAge: Double = 7 * 86_400

    private init() {
        let now = Date().timeIntervalSince1970
        if let stored = UserDefaults.standard.dictionary(forKey: Self.storeKey) as? [String: [Double]] {
            for (key, pair) in stored where pair.count == 2 && now - pair[1] < Self.maxAge {
                sizes[key] = Int64(pair[0])
                stamps[key] = pair[1]
            }
        }
    }

    func progress(_ key: String?) -> Progress? { key.flatMap { running[$0] } }

    /// The download size of `url`, if known; otherwise asks the server once (HEAD) and the view updates when it answers.
    func size(of url: URL?) -> Int64? {
        guard let url, ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return nil }
        let key = url.absoluteString
        if let known = sizes[key] { return known }
        guard !asked.contains(key) else { return nil }
        asked.insert(key)
        Task { [weak self] in
            if let bytes = await Self.head(url) { self?.remember(bytes, for: key) }
        }
        return nil
    }

    /// A size learned some other way (resolved release, sum of several files).
    func size(forKey key: String) -> Int64? { sizes[key] }

    /// Asks once per key: `resolve` finds the size (e.g. looks up the latest release, then its HEAD).
    func estimate(_ key: String, _ resolve: @escaping @Sendable () async -> Int64?) {
        guard sizes[key] == nil, !asked.contains(key) else { return }
        asked.insert(key)
        Task { [weak self] in
            if let bytes = await resolve() { self?.remember(bytes, for: key) }
        }
    }

    func remember(_ bytes: Int64, for key: String) {
        guard bytes > 0 else { return }
        sizes[key] = bytes
        stamps[key] = Date().timeIntervalSince1970
        var out: [String: [Double]] = [:]
        for (k, v) in sizes { out[k] = [Double(v), stamps[k] ?? 0] }
        UserDefaults.standard.set(out, forKey: Self.storeKey)
    }

    func begin(_ key: String) { running[key] = Progress(done: 0, total: 0) }

    /// Late reports after `finish` are dropped.
    func update(_ key: String, done: Int64, total: Int64) {
        guard running[key] != nil else { return }
        running[key] = Progress(done: done, total: total)
    }

    func finish(_ key: String) { running[key] = nil }

    /// Content length from a HEAD request (follows redirects).
    nonisolated static func head(_ url: URL) async -> Int64? {
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.httpMethod = "HEAD"
        request.setValue("RetroSlim/2.0 (macOS)", forHTTPHeaderField: "User-Agent")
        guard let (_, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { return nil }
        let length = http.expectedContentLength
        return length > 0 ? length : nil
    }

    /// Progress callback for `EmulatorInstaller.download`: throttled to about every 0.5 % / 256 KB, sent to the main actor.
    nonisolated static func reporter(_ key: String, url: URL, also: @escaping @Sendable (Int64, Int64) -> Void) -> @Sendable (Int64, Int64) -> Void {
        let last = LastValue()
        return { done, total in
            also(done, total)
            let step: Int64 = max(total / 200, 262_144)
            let bucket = Int(done / step)
            guard last.swap(bucket) != bucket else { return }
            Task { @MainActor in
                DownloadMeter.shared.update(key, done: done, total: total)
                if total > 0 { DownloadMeter.shared.remember(total, for: url.absoluteString) }
            }
        }
    }
}

/// The app's one download status: thin bar plus “203 MB / 1.6 GB”. Without a running download it shows `fallback`
/// (a step name such as “Unpacking”) with an indeterminate bar.
struct DownloadStatus: View {
    let progress: DownloadMeter.Progress?
    var label: String? = nil
    var barWidth: CGFloat = 120
    var cancel: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 10) {
            Group {
                if let fraction = progress?.fraction {
                    ProgressView(value: fraction)
                } else {
                    ProgressView().progressViewStyle(.linear)
                }
            }
            .controlSize(.small)
            .tint(Theme.accent)
            .frame(width: barWidth)
            Text(caption)
                .font(Theme.font(12, .medium))
                .monospacedDigit()
                .foregroundStyle(Theme.secondaryText)
                .lineLimit(1)
                .contentTransition(.numericText())
            if let cancel {
                Button(action: cancel) { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.secondaryText) }
                    .buttonStyle(.plain)
                    .help("Cancel")
            }
        }
    }

    private var caption: String {
        let bytes: String? = progress.map(\.text)
        switch (label, bytes) {
        case let (l?, b?): return "\(l) · \(b)"
        case let (nil, b?): return b
        case let (l?, nil): return l + " …"
        default: return "Connecting …"
        }
    }
}
