import AppKit
import Foundation

/// RetroArch cores come as nightly builds from the libretro buildbot. Its `.index-extended` lists every core with
/// build date and checksum; RetroSlim remembers which build it installed (core-builds.json) and calls a core
/// “newer” only when the buildbot has a different build. Cores installed before that (or by RetroArch itself)
/// are judged by the file date. The buildbot rebuilds nearly every core every night, so a build counts as
/// newer only once it is `staleDays` ahead – otherwise every core would want an update every day.
enum CoreUpdates {
    struct Build: Codable, Equatable, Sendable {
        /// yyyy-MM-dd as the buildbot writes it
        var date: String
        var crc: String
    }

    static var file: JSONFileStore<[String: Build]> { .support("core-builds.json") }

    /// `.index-extended` next to the core downloads: “2026-12-06 7af21369 snes9x_libretro.dylib.zip”
    nonisolated static func indexURL(template: String) -> URL? {
        guard let slash = template.range(of: "/", options: .backwards) else { return nil }
        return URL(string: String(template[..<slash.upperBound]) + ".index-extended")
    }

    nonisolated static func parseIndex(_ text: String) -> [String: Build] {
        var builds: [String: Build] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: " ")
            guard parts.count == 3, parts[2].hasSuffix("_libretro.dylib.zip") else { continue }
            let core = String(parts[2].dropLast("_libretro.dylib.zip".count))
            builds[core] = Build(date: String(parts[0]), crc: String(parts[1]))
        }
        return builds
    }

    nonisolated static func fetchIndex(template: String) async throws -> [String: Build] {
        guard let url = indexURL(template: template) else { throw SimpleError("No core index for this download address.") }
        return parseIndex(try await EmulatorInstaller.fetchText(url))
    }

    /// Remember the build that was just installed (unknown build: today's date, so it counts as current).
    static func installed(_ core: String, build: Build?) {
        var all = file.load() ?? [:]
        all[core] = build ?? Build(date: day(Date()), crc: "")
        file.save(all)
    }

    /// Cores on disk (name without _libretro.dylib).
    nonisolated static func installedCores(in dir: URL) -> [String: Date] {
        let items = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        var result: [String: Date] = [:]
        for item in items where item.lastPathComponent.hasSuffix("_libretro.dylib") {
            let name = String(item.lastPathComponent.dropLast("_libretro.dylib".count))
            result[name] = (try? item.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
        }
        return result
    }

    /// Days a nightly build must be ahead before it counts as an update.
    nonisolated static let staleDays = 30

    /// Cores with a clearly newer build on the buildbot. Cores the buildbot doesn't know (own builds) are left alone.
    nonisolated static func outdated(installed: [String: Date], known: [String: Build], index: [String: Build],
                                     staleDays: Int = staleDays) -> [String] {
        installed.compactMap { core, modified -> String? in
            guard let latest = index[core], let latestDate = date(latest.date) else { return nil }
            let mine: Date
            if let build = known[core] {
                if !build.crc.isEmpty, build.crc == latest.crc { return nil }
                mine = date(build.date) ?? modified
            } else {
                mine = date(day(modified)) ?? modified
            }
            return latestDate.timeIntervalSince(mine) >= Double(staleDays) * 86_400 ? core : nil
        }.sorted()
    }

    nonisolated static func date(_ day: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.date(from: day)
    }

    nonisolated static func day(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
}

/// What may stop an emulator update right now.
enum EmulatorUpdates {
    /// A reason not to touch the app (it's open), nil if it's free.
    @MainActor static func blocker(for key: String, path: String) -> String? {
        let target = URL(fileURLWithPath: path.expandingTilde).standardizedFileURL.path
        let open = NSWorkspace.shared.runningApplications.contains { $0.bundleURL?.standardizedFileURL.path == target }
        guard open else { return nil }
        let name = URL(fileURLWithPath: target).deletingPathExtension().lastPathComponent
        return "\(name) is open – quit it first, then try again."
    }
}
