import Foundation

/// Which emulator version was installed when and from where – Application Support/RetroSlim/emulator-history.json
/// (Foundation 2026). Nothing shows it yet: it is the base for the Updates area (update check, “roll back to
/// the version before”), so a later rollback knows which version and download address worked.
struct EmulatorInstallRecord: Codable, Equatable {
    var emulator: String
    /// CFBundleShortVersionString of the installed app (nil if the app doesn't say)
    var version: String?
    var path: String
    var source: String
    var date: Date
}

enum EmulatorHistory {
    static var file: JSONFileStore<[EmulatorInstallRecord]> { .support("emulator-history.json", dates: .iso8601) }
    /// Kept per emulator (newest first)
    static let keep = 10

    static func all() -> [EmulatorInstallRecord] { file.load() ?? [] }

    static func records(for emulator: String) -> [EmulatorInstallRecord] {
        all().filter { $0.emulator == emulator }.sorted { $0.date > $1.date }
    }

    /// Version an installed app reports. Read from Info.plist each time – `Bundle(path:)` caches per path and kept
    /// showing the old version after an update or a switch back at the same path.
    nonisolated static func version(ofApp path: String) -> String? {
        let plist = URL(fileURLWithPath: path.expandingTilde).appendingPathComponent("Contents/Info.plist")
        guard let info = NSDictionary(contentsOf: plist) else { return nil }
        return (info["CFBundleShortVersionString"] as? String) ?? (info["CFBundleVersion"] as? String)
    }

    static func record(emulator: String, appPath: String, source: URL) {
        var list = all()
        list.append(EmulatorInstallRecord(emulator: emulator, version: version(ofApp: appPath), path: appPath.abbreviatingTilde,
                                          source: source.absoluteString, date: Date()))
        var kept: [EmulatorInstallRecord] = []
        for key in Set(list.map(\.emulator)).sorted() {
            kept += list.filter { $0.emulator == key }.sorted { $0.date > $1.date }.prefix(keep)
        }
        file.save(kept)
    }
}
