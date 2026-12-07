import Foundation

/// The one way RetroSlim keeps its own data as JSON files (Foundation 2026, “Fundament”).
///
/// - `load()` reads and decodes; a missing or broken file gives `nil` (the caller keeps its default).
/// - `save(_:)` encodes right away and writes off the main thread through `BackgroundWriter`
///   (in order, atomic, flushed when the app quits).
/// - `saveNow(_:)` writes synchronously – only for code that already runs off the main thread.
///
/// The date strategy is part of the file format: every existing file keeps the strategy it was written
/// with, so no stored data changes its meaning.
struct JSONFileStore<Value: Codable>: Sendable {
    enum Dates: Sendable {
        /// Foundation's default (seconds since 2001 as a number)
        case standard
        /// ISO 8601 text – used by userdata, news, homebrew
        case iso8601
    }

    let url: URL
    var dates: Dates = .standard

    init(_ url: URL, dates: Dates = .standard) {
        self.url = url
        self.dates = dates
    }

    /// File in Application Support/RetroSlim (user data: kept, part of every settings backup).
    static func support(_ name: String, dates: Dates = .standard) -> JSONFileStore {
        JSONFileStore(AppPaths.support.appendingPathComponent(name), dates: dates)
    }

    /// File in Caches/RetroSlim (can always be fetched again).
    static func cache(_ name: String, dates: Dates = .standard) -> JSONFileStore {
        JSONFileStore(AppPaths.caches.appendingPathComponent(name), dates: dates)
    }

    var exists: Bool { FileManager.default.fileExists(atPath: url.path) }

    func load() -> Value? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? decoder.decode(Value.self, from: data)
    }

    func save(_ value: Value) {
        guard let data = try? encoder.encode(value) else { return }
        BackgroundWriter.write(data, to: url)
    }

    func saveNow(_ value: Value) {
        guard let data = try? encoder.encode(value) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }

    /// Deletes the file – after any write still pending for it, so nothing brings it back.
    func remove() {
        BackgroundWriter.flush()
        try? FileManager.default.removeItem(at: url)
    }

    private var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        if dates == .iso8601 { decoder.dateDecodingStrategy = .iso8601 }
        return decoder
    }

    private var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        if dates == .iso8601 { encoder.dateEncodingStrategy = .iso8601 }
        return encoder
    }
}
