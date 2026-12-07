import Foundation

/// Writes small data files (play time, favorites …) off the main thread, in order.
/// `flush()` waits for everything pending – called when the app quits.
enum BackgroundWriter {
    private static let queue = DispatchQueue(label: "retroslim.writer", qos: .utility)

    static func write(_ data: Data, to url: URL) {
        queue.async {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: url, options: .atomic)
        }
    }

    static func flush() { queue.sync {} }
}
