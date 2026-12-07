import Foundation

/// 6.21 – Settings → Updates: version numbers, “Previous version”, core builds, lists, release notes.
extension SelfTest {
    static func updateTests(base: URL, config: AppConfig, check: (Bool, String, String) -> Void) {
        let fm = FileManager.default

        // Version numbers as apps and release pages write them
        check(EmulatorVersion.display("v1.22.2") == "1.22.2" && EmulatorVersion.display("0.83.1-8888e") == "0.83.1"
              && EmulatorVersion.display("1_19_3") == "1.19.3" && EmulatorVersion.display("2609b") == "2609",
              "Updates: versions read from tags, builds and links", "")
        check(EmulatorVersion.isNewer("v1.22.2", than: "1.22.1") == true && EmulatorVersion.isNewer("1.22.2", than: "1.22.2") == false
              && EmulatorVersion.isNewer("0.83.1", than: "0.83.1-8888e") == false && EmulatorVersion.isNewer("1.10", than: "1.9") == true
              && EmulatorVersion.isNewer("2512", than: "2609b") == false,
              "Updates: newer / not newer compares number by number", "")
        check(EmulatorVersion.isNewer("2.9.1", than: "2026.4.0") == nil && EmulatorVersion.isNewer("continuous", than: "0.2.0") == nil,
              "Updates: different numbering is never called newer", "")
        let dolphin = URL(string: "https://dl.dolphin-emu.org/releases/2512/dolphin-2512-universal.dmg")!
        let ppsspp = URL(string: "https://www.ppsspp.org/files/1_19_3/PPSSPP_macOS.dmg")!
        check(EmulatorVersion.fromLink(dolphin, pattern: nil) == "2512" && EmulatorVersion.fromLink(ppsspp, pattern: nil) == "1.19.3",
              "Updates: version from a download link", "\(String(describing: EmulatorVersion.fromLink(ppsspp, pattern: nil)))")

        // Previous version: kept on update, swapped back and forth; an app outside ~/Applications is never moved
        let root = base.appendingPathComponent("updates/previous", isDirectory: true)
        let apps = base.appendingPathComponent("updates/Applications", isDirectory: true)
        func fakeApp(_ dir: URL, _ name: String, _ version: String) -> URL {
            let app = dir.appendingPathComponent(name)
            try? fm.createDirectory(at: app.appendingPathComponent("Contents"), withIntermediateDirectories: true)
            let plist: [String: Any] = ["CFBundleShortVersionString": version, "CFBundleIdentifier": "test.\(version)"]
            (plist as NSDictionary).write(to: app.appendingPathComponent("Contents/Info.plist"), atomically: true)
            return app
        }
        let old = fakeApp(apps, "Emu.app", "1.0")
        let kept = try? EmulatorRollback.keep("emu", currentApp: old.path, root: root, applications: apps)
        check(kept?.owned == true && kept?.version == "1.0" && !fm.fileExists(atPath: old.path)
              && EmulatorRollback.record("emu", root: root)?.version == "1.0",
              "Previous version: the old app is kept before an update", "\(String(describing: kept))")
        _ = fakeApp(apps, "Emu.app", "2.0")   // the update lands
        let back = try? EmulatorRollback.swap("emu", currentApp: old.path, root: root, applications: apps)
        check(back.map { EmulatorHistory.version(ofApp: $0) } == "1.0" && EmulatorRollback.record("emu", root: root)?.version == "2.0",
              "Previous version: one click back, the newer one is kept", "\(String(describing: back))")
        let forward = try? EmulatorRollback.swap("emu", currentApp: old.path, root: root, applications: apps)
        check(forward.map { EmulatorHistory.version(ofApp: $0) } == "2.0" && EmulatorRollback.record("emu", root: root)?.version == "1.0",
              "Previous version: a second click goes forward again", "")
        let elsewhere = fakeApp(base.appendingPathComponent("updates/System", isDirectory: true), "Other.app", "3.1")
        let foreign = try? EmulatorRollback.keep("other", currentApp: elsewhere.path, root: root, applications: apps)
        check(foreign?.owned == false && fm.fileExists(atPath: elsewhere.path),
              "Previous version: an app the user put elsewhere stays where it is", "")
        check((try? EmulatorRollback.swap("none", currentApp: old.path, root: root, applications: apps)) == nil,
              "Previous version: nothing kept → clear message, nothing moved", "")

        // RetroSlim's own previous version (“Back to …”) and holding the newer one back afterwards
        let appRoot = base.appendingPathComponent("updates/AppPrevious", isDirectory: true)
        let running = fakeApp(base.appendingPathComponent("updates/Running", isDirectory: true), "RetroSlim.app", "6.21.0")
        AppRollback.keep(running, version: "6.21.0", in: appRoot)
        check(AppRollback.kept(in: appRoot)?.version == "6.21.0" && AppRollback.available(current: "6.22.0", in: appRoot)?.version == "6.21.0"
              && AppRollback.available(current: "6.21.0", in: appRoot) == nil && fm.fileExists(atPath: running.path),
              "Back to …: the replaced RetroSlim is kept, offered only from a newer one", "")
        check(AppRollback.holds("6.22.0", held: "6.22.0") && !AppRollback.holds("6.23.0", held: "6.22.0") && !AppRollback.holds("6.22.0", held: nil),
              "Back to …: the newer version waits, a later one comes by itself again", "")

        // Cores: buildbot index, newer builds only when the build changed
        let index = CoreUpdates.parseIndex("2026-12-06 7af21369 snes9x_libretro.dylib.zip\n2026-12-01 aaaa0001 mgba_libretro.dylib.zip\njunk line\n")
        check(index.count == 2 && index["snes9x"]?.crc == "7af21369", "Cores: buildbot index read", "\(index)")
        check(CoreUpdates.indexURL(template: "https://buildbot.libretro.com/nightly/apple/osx/arm64/latest/{core}_libretro.dylib.zip")?.absoluteString
              == "https://buildbot.libretro.com/nightly/apple/osx/arm64/latest/.index-extended", "Cores: index next to the downloads", "")
        let day = 86_400.0
        let dec1 = CoreUpdates.date("2026-12-01") ?? Date()
        let nightly = index.merging(["picodrive": .init(date: "2026-12-06", crc: "bbbb0002")]) { a, _ in a }
        let installedCores: [String: Date] = ["snes9x": dec1, "mgba": dec1.addingTimeInterval(-45 * day),
                                              "picodrive": dec1.addingTimeInterval(-6 * day), "own_core": dec1.addingTimeInterval(-99 * day)]
        let known: [String: CoreUpdates.Build] = ["snes9x": .init(date: "2026-12-06", crc: "7af21369")]
        let outdated = CoreUpdates.outdated(installed: installedCores, known: known, index: nightly)
        check(outdated == ["mgba"], "Cores: same build = current, a month behind = update, last week's nightly = fine, unknown core left alone", "\(outdated)")

        // Lists: what the server sends must be readable by this version
        let goodList = Data(#"{"catalog":"whats-new","version":9,"items":[{"version":"9.0.0","headline":"Hi","items":[]}]}"#.utf8)
        let badList = Data(#"{"catalog":"shaders","version":9,"items":"nope"}"#.utf8)
        check(UpdateCenter.catalogVersion(goodList, name: "whats-new") == 9 && UpdateCenter.validCatalog(goodList, name: "whats-new")
              && !UpdateCenter.validCatalog(badList, name: "shaders") && UpdateCenter.catalogVersion(goodList, name: "shaders") == nil,
              "Lists: newer list checked before it's taken", "")
        check(CatalogStore.names.allSatisfy { name in
            BuiltInCatalogs.json[name].map { UpdateCenter.validCatalog(Data($0.utf8), name: name) } ?? false
        }, "Lists: every built-in list passes the update check (no list without a reader)", "")
        check(config.updates?.catalogUrl.contains("{name}") == true, "Lists: update address configured", "")

        // App updates: release notes and “What's new” for this version
        let notes = ReleaseNotes.lines("<ul><li><b>Screensavers</b> for couch mode</li>\n<li>Faster &amp; calmer</li></ul>")
        check(notes == ["Screensavers for couch mode", "Faster & calmer"], "App update: release notes as short lines", "\(notes)")
        check(ReleaseNotes.lines("- One\n• Two\n\n") == ["One", "Two"], "App update: plain-text release notes", "")
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        if !version.isEmpty {
            check(WhatsNew.entry(for: version) != nil, "App update: “What’s new” exists for \(version)", "add it to Support/Catalogs/whats-new.json")
        }

        // GameCube homebrew: loose .dol files, named after their folder
        let gc = config.systems.first { $0.id == "gc" }
        check(gc?.extensions.contains("dol") == true, "GameCube: .dol homebrew is recognized", "")
        if let gc {
            let inFolder = URL(fileURLWithPath: "/x/gc/Meese Engine/game.dol")
            let loose = URL(fileURLWithPath: "/x/gc/Homebrew/game.dol")
            check(LibraryScanner.namedStem("game", url: inFolder, system: gc) == "Meese Engine"
                  && LibraryScanner.namedStem("game", url: loose, system: gc) == "game"
                  && LibraryScanner.namedStem("Swiss", url: inFolder, system: gc) == "Swiss",
                  "Homebrew named “game.dol” takes its folder's name", "")
        }
    }
}
