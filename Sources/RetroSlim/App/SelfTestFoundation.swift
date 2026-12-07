import Foundation

/// Foundation 2026: one JSON store, per-game settings file with migration, theme format 2, catalogs, router.
/// Kept apart from `SelfTest.run` (its body is long enough).
extension SelfTest {
    static func foundationTests(base: URL, check: (Bool, String, String) -> Void) {
        let fm = FileManager.default
        let dir = base.appendingPathComponent("foundation", isDirectory: true)

        // JSONFileStore: both date formats survive a round trip; background save lands after flush; remove
        struct Sample: Codable, Equatable { var name: String; var when: Date; var count: Int }
        let sample = Sample(name: "Test", when: Date(timeIntervalSince1970: 1_765_000_000), count: 3)
        let plain = JSONFileStore<Sample>(dir.appendingPathComponent("plain.json"))
        plain.saveNow(sample)
        check(plain.load() == sample, "JSONFileStore: round trip (standard dates)", "")
        let iso = JSONFileStore<Sample>(dir.appendingPathComponent("sub/iso.json"), dates: .iso8601)
        iso.save(sample)
        BackgroundWriter.flush()
        let isoText = (try? String(contentsOf: iso.url, encoding: .utf8)) ?? ""
        check(iso.load() == sample && isoText.contains("2025-12-06T"), "JSONFileStore: background save, ISO dates, folder created", isoText)
        try? "not json".write(to: plain.url, atomically: true, encoding: .utf8)
        check(plain.load() == nil, "JSONFileStore: a broken file reads as nil (caller keeps its default)", "")
        iso.remove()
        check(!iso.exists, "JSONFileStore: remove", "")
        // userdata.json as written by older versions (ISO dates) still reads
        let oldUser = #"{"snes:Super Test":{"favorite":true,"playCount":2,"playSeconds":600,"lastPlayed":"2026-12-01T20:15:00Z"}}"#
        let userFile = JSONFileStore<[String: GameStats]>(dir.appendingPathComponent("userdata.json"), dates: .iso8601)
        try? Data(oldUser.utf8).write(to: userFile.url)
        let stats = userFile.load()?["snes:Super Test"]
        check(stats?.favorite == true && stats?.playCount == 2 && stats?.lastPlayed != nil, "userdata.json of older versions reads unchanged", "\(String(describing: stats))")

        // Per-game settings: UserDefaults → game-settings.json, nothing lost, old keys removed only after writing
        let suite = "retroslim-selftest-\(UUID().uuidString)"
        if let defaults = UserDefaults(suiteName: suite) {
            defaults.set(["snes:A": ["shader": "crt-guest", "factor": 3], "psx:B": ["factor": 2]], forKey: GameSettingsStore.legacyOverridesKey)
            defaults.set(["gba:C": "de"], forKey: GameSettingsStore.legacyLanguagesKey)
            defaults.set("fr", forKey: GameSettingsStore.legacyAdventurePrefix + "sky")
            let store = JSONFileStore<PerGameSettings>(dir.appendingPathComponent("game-settings.json"))
            var settings = PerGameSettings()
            settings.overrides["snes:A"] = PerGameSettings.Override(shader: "none", factor: nil)   // file has an older value
            settings.romLanguages["nes:D"] = "en"
            GameSettingsStore.migrate(into: &settings, defaults: defaults, store: store)
            let a = settings.overrides["snes:A"]
            check(a?.shader == "crt-guest" && a?.factor == 3 && settings.overrides["psx:B"]?.factor == 2,
                  "Game settings: shader/resolution per game moved over", "\(settings.overrides)")
            check(settings.romLanguages == ["gba:C": "de", "nes:D": "en"] && settings.adventureLanguages == ["sky": "fr"],
                  "Game settings: language choices moved over, own entries kept", "\(settings.romLanguages) \(settings.adventureLanguages)")
            check(store.load() == settings, "Game settings: written to game-settings.json", "")
            check(defaults.object(forKey: GameSettingsStore.legacyOverridesKey) == nil && defaults.object(forKey: GameSettingsStore.legacyLanguagesKey) == nil
                  && defaults.object(forKey: GameSettingsStore.legacyAdventurePrefix + "sky") == nil,
                  "Game settings: old preference keys removed after writing", "")
            var again = settings
            GameSettingsStore.migrate(into: &again, defaults: defaults, store: store)
            check(again == settings, "Game settings: second start changes nothing", "")
            let readOnly = JSONFileStore<PerGameSettings>(URL(fileURLWithPath: "/dev/null/x/game-settings.json"))
            defaults.set(["gba:E": "es"], forKey: GameSettingsStore.legacyLanguagesKey)
            var failed = PerGameSettings()
            GameSettingsStore.migrate(into: &failed, defaults: defaults, store: readOnly)
            check(defaults.object(forKey: GameSettingsStore.legacyLanguagesKey) != nil, "Game settings: old keys stay when writing fails", "")
            defaults.removePersistentDomain(forName: suite)
        }
        let tolerant = try? JSONDecoder().decode(PerGameSettings.self, from: Data(#"{"overrides":{"x":{"factor":2}}}"#.utf8))
        check(tolerant?.overrides["x"]?.factor == 2 && tolerant?.romLanguages.isEmpty == true, "Game settings: missing groups read as empty", "")

        // Theme format 2: one file, grouped; format 1 (flat) reads to the same theme
        let flat = #"""
        {"id": "vaporwave", "order": 4, "name": "Vaporwave", "description": "Sunset, neon grid, pink and turquoise – A E S T H E T I C.",
         "appearance": "dark", "font": "default", "cornerRadius": 6, "shadowOpacity": 0.55, "layout": "showcase", "effect": "vaporwave",
         "headline": "upper", "colors": {"page": "#1A0B2E", "card": "#2A1250", "sidebar": "#140726", "text": "#FFF0FB",
         "secondaryText": "#C9A6E8", "accent": "#FF4FD8", "accent2": "#22F2FF"}}
        """#
        let v1 = try? JSONDecoder().decode(Skin.self, from: Data(flat.utf8))
        let builtIn = SkinCatalog.builtIn.first { $0.id == "vaporwave" }
        check(v1 != nil && v1 == builtIn && builtIn?.headline == "upper" && builtIn?.themeLayout == .showcase && builtIn?.themeEffect == .vaporwave,
              "Theme format 1 (flat) and 2 (grouped) give the same theme", "\(String(describing: v1)) vs \(String(describing: builtIn))")
        check(SkinCatalog.builtIn.count == BuiltInSkins.json.count, "All built-in themes read (format 2)", "\(SkinCatalog.builtIn.count)/\(BuiltInSkins.json.count)")
        let roundTrip = SkinCatalog.builtIn.allSatisfy { skin in
            (try? JSONEncoder().encode(skin)).flatMap { try? JSONDecoder().decode(Skin.self, from: $0) } == skin
        }
        check(roundTrip, "Themes: writing and reading again changes nothing", "")
        let laylow = SkinCatalog.builtIn.first { $0.id == "laylow-v3" }
        check(laylow?.boxes3D == true && laylow?.heroStage == "box" && laylow?.calm == true && laylow?.headlineFont == "futura"
              && laylow?.cornerRadius == 12, "Theme format 2: layout, effects, fonts, shape groups", "\(String(describing: laylow))")
        let withAssets = #"""
        {"format": "retroslim-theme", "version": 2, "id": "kit", "name": "Kit",
         "colors": {"page": "#000000", "card": "#111111", "secondaryText": "#888888", "accent": "#FF0000"},
         "assets": {"background": "bg.png", "fonts": ["Pixel.ttf"], "sounds": {"launch": "go.wav"}, "future": 1}}
        """#
        if var kit = try? JSONDecoder().decode(Skin.self, from: Data(withAssets.utf8)) {
            kit.folder = dir
            try? Data([0]).write(to: dir.appendingPathComponent("bg.png"))
            check(kit.assets?.allPaths.sorted() == ["Pixel.ttf", "bg.png", "go.wav"] && kit.missingAssets.sorted() == ["Pixel.ttf", "go.wav"]
                  && kit.asset("bg.png")?.lastPathComponent == "bg.png", "Theme assets: read, resolved next to the file, missing ones named", "\(kit.missingAssets)")
        } else {
            check(false, "Theme assets: read, resolved next to the file, missing ones named", "not readable")
        }

        // Catalogs: every built-in one reads; a newer readable copy wins, older/broken/foreign ones don't
        let feeds = CatalogStore.load("news-feeds", as: NewsFeedsCatalog.self)
        check(feeds?.feeds.count == 19 && feeds?.retired == ["retrododo"] && NewsService.builtInFeeds.first?.id == "timeextension",
              "Catalog news-feeds (19 sources)", "\(feeds?.feeds.count ?? -1)")
        check(TopGames.all.map(\.rank) == Array(1...100) && TopGames.all.first?.title == "The Legend of Zelda: Ocarina of Time"
              && TopGames.all.first { $0.rank == 16 }?.match == "Final Fantasy III", "Catalog top-games (100, in order)", "\(TopGames.all.count)")
        check(ShaderPreset.all.count == 13 && ShaderPreset.find("none")?.path == nil && ShaderPreset.find("crt-guest")?.group == .crt
              && ShaderPreset.find("gb-pocket")?.group == .lcd, "Catalog shaders (13)", "\(ShaderPreset.all.count)")
        check(ArchiveGames.curated.count == 18 && Retrobrews.curated.map(\.stems.count) == [13, 47, 20]
              && Retrobrews.missingFromList["md-games"]?["oldtowers"]?.year == "2017", "Catalog free-curated", "\(ArchiveGames.curated.count)")
        check(CatalogStore.list().count == BuiltInCatalogs.json.count, "Catalog list for the Updates area", "")
        let builtInTop = BuiltInCatalogs.json["top-games"].map { Data($0.utf8) }
        let newer = Data(#"{"catalog": "top-games", "version": 99, "items": [{"rank": 1, "title": "X", "system": "nes", "year": 1990}]}"#.utf8)
        let older = Data(#"{"catalog": "top-games", "version": 0, "items": [{"rank": 1, "title": "X", "system": "nes", "year": 1990}]}"#.utf8)
        let foreign = Data(#"{"catalog": "shaders", "version": 99, "items": []}"#.utf8)
        let broken = Data(#"{"catalog": "top-games", "version": 99, "items": [{"rank": "one"}]}"#.utf8)
        check(CatalogStore.pick("top-games", builtIn: builtInTop, updated: newer, as: [TopGame].self)?.first?.title == "X"
              && CatalogStore.pick("top-games", builtIn: builtInTop, updated: older, as: [TopGame].self)?.count == 100
              && CatalogStore.pick("top-games", builtIn: builtInTop, updated: foreign, as: [TopGame].self)?.count == 100
              && CatalogStore.pick("top-games", builtIn: builtInTop, updated: broken, as: [TopGame].self)?.count == 100,
              "Catalog updates: only a newer, readable copy of the same catalog wins", "")

        // Emulator history (base for rollback)
        let record = EmulatorInstallRecord(emulator: "dosbox", version: "0.83.1", path: "~/Applications/DOSBox Staging.app",
                                           source: "https://example.org/x.dmg", date: Date(timeIntervalSince1970: 1_765_000_000))
        let history = JSONFileStore<[EmulatorInstallRecord]>(dir.appendingPathComponent("emulator-history.json"), dates: .iso8601)
        history.saveNow([record])
        check(history.load() == [record], "Emulator history: stored with version and source", "")

        // Router: one place for moving around (mouse, keys, controller, later TV)
        MainActor.assumeIsolated {
            let router = AppRouter()
            var config = DefaultConfig.make()
            config.news?.enabled = true
            let systems = config.systems.filter { ["nes", "snes"].contains($0.id) }
            let order = AppRouter.order(config: config, systems: systems, controllerConnected: true)
            check(order.first == .home && order.contains(.system("snes")) && order.last == .settings && order.contains(.news),
                  "Router: page order follows the sidebar", "\(order)")
            router.step(1, in: order)
            check(router.route == .top100, "Router: L1/R1 steps through the pages", "\(String(describing: router.route))")
            router.step(-5, in: order)
            check(router.route == .home, "Router: stepping stops at the first page", "")
            router.openNews(nil)
            check(router.route == .news && router.newsCategory == .all, "Router: open Retronews", "")
            router.go(.favorites)
            check(router.current == .favorites && AppRouter.key(.favorites) == "route-favorites", "Router: go + focus key", "")
            router.search = "  mario "
            check(router.query == "mario", "Router: search query trimmed", "")
        }
        try? fm.removeItem(at: dir)
    }
}
