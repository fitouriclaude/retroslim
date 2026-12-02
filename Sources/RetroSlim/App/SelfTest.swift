import AppKit
import Foundation
import SwiftUI

/// `RetroSlim --selftest` – prüft Konfiguration, Systemerkennung, Startaufrufe, INI-Patcher und Hilfsfunktionen ohne GUI.
enum SelfTest {
    private static var failures = 0

    private static func check(_ condition: Bool, _ name: String, _ detail: @autoclosure () -> String = "") {
        if condition {
            print("  ✔︎ \(name)")
        } else {
            failures += 1
            print("  ✘ \(name) \(detail())")
        }
    }

    static func run() -> Int32 {
        print("RetroSlim Selbsttest")
        LaunchPlanner.includeProjectFolder = false
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent("retrolauncher-selftest-\(UUID().uuidString)").resolvingSymlinksInPath()
        try? fm.createDirectory(at: tmp, withIntermediateDirectories: true)
        let base = tmp.resolvingSymlinksInPath()
        defer { try? fm.removeItem(at: base) }

        // 1. Standardkonfiguration
        var config = DefaultConfig.make()
        check(config.version == AppConfig.currentVersion, "Standardkonfiguration lesbar (\(config.systems.count) Systeme, \(config.emulators.count) Emulatoren)")
        check(config.systems.allSatisfy { config.emulators[$0.emulator] != nil }, "Alle Systeme verweisen auf definierte Emulatoren")
        check(config.systems.filter { $0.emulator == "retroarch" }.allSatisfy { $0.core != nil }, "Alle RetroArch-Systeme haben einen Core")
        check(Set(config.systems.map(\.id)).count == config.systems.count, "System-IDs eindeutig")
        let badOptions = config.systems.flatMap { s in (s.options ?? []).filter { config.emulators[$0.emulator] == nil }.map { "\(s.id):\($0.emulator)" } }
        check(badOptions.isEmpty, "Emulator-Optionen gültig", "\(badOptions)")
        check(config.emulators.values.allSatisfy { $0.install != nil }, "Jeder Emulator hat eine Download-Quelle")
        check(config.systems.first { $0.id == "n64" }?.basePatches?.contains { $0.key == "video_driver" && $0.remove == true } == true,
              "Früherer Grafiktreiber-Override für N64 wird zurückgenommen")
        let qt = Data(base64Encoded: IniPatcher.qtGeometry(x: 100, y: 50, width: 800, height: 600)) ?? Data()
        check(qt.count == 66 && qt.prefix(4) == Data([0x01, 0xD9, 0xD0, 0xCB]), "Fenstergröße im Qt-Format (PCSX2)", "\(qt.count)")
        var iniLines = ["a = 1", "video_driver = \"glcore\"", "b = 2"]
        check(IniPatcher.remove(&iniLines, section: "", key: "video_driver") && iniLines == ["a = 1", "b = 2"], "INI-Schlüssel lassen sich entfernen")

        // 2. Automatische Systemerkennung bei beliebiger Ordnerstruktur
        let root = base.appendingPathComponent("Sammlung")
        let files = [
            "Nintendo - Super Nintendo Entertainment System/Super Test (USA) [!].zip",
            "Nintendo - Nintendo Entertainment System (Headered)/Nes Test (Europe).zip",
            "Nintendo - Nintendo 64 (BigEndian)/Mario Test (USA).zip",
            "Sega - Mega Drive - Genesis/Sonic Test (World).zip",
            "Playstation/Disc Game (Disc 1).cue",
            "Playstation/Disc Game (Disc 2).cue",
            "Playstation/Disc Game.m3u",
            "PS2/ROMS/Racing Test (USA).iso",
            "PS2/PS2_BIOS/ps2-0230a.bin",
            "PS2/Textures/gta/a.dds",
            "Dreamcast/Shenmue (Disc 1 of 4).cdi",
            "Durcheinander/Pokemon Test.gba",
            "Durcheinander/Unbekannt.iso",
            "Durcheinander/readme.txt",
            "Arcade/game.zip",
            "Switch/Spiel.nsp",
            "ps3/Demo Game/PS3_GAME/USRDIR/EBOOT.BIN",
        ]
        for file in files {
            let url = root.appendingPathComponent(file)
            try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let content = file.hasSuffix(".m3u") ? Data("Disc Game (Disc 1).cue\nDisc Game (Disc 2).cue\n".utf8) : Data(count: 16)
            fm.createFile(atPath: url.path, contents: content)
        }
        for i in config.systems.indices where config.systems[i].id == "ps3" { config.systems[i].enabled = true }
        let scan = LibraryScanner.scan(folders: [root.path], systems: config.systems, ignoreFolders: config.ignoreFolders)
        func ids(_ system: String) -> [String] { (scan.games[system] ?? []).map(\.fileName) }
        check(ids("snes") == ["Super Test (USA) [!].zip"], "Erkennt „Nintendo - Super Nintendo …“ als SNES", "\(ids("snes"))")
        check(ids("nes") == ["Nes Test (Europe).zip"], "Erkennt „… Nintendo Entertainment System (Headered)“ als NES", "\(ids("nes"))")
        check(ids("n64").count == 1, "Erkennt „Nintendo 64 (BigEndian)“", "\(ids("n64"))")
        check(ids("megadrive").count == 1, "Erkennt „Mega Drive - Genesis“", "\(ids("megadrive"))")
        check(ids("psx") == ["Disc Game.m3u"], "PlayStation: Mehrdisc-Playlist statt Einzeldiscs", "\(ids("psx"))")
        check(ids("ps2") == ["Racing Test (USA).iso"], "PS2: Unterordner „ROMS“ erkannt, BIOS-/Textur-Ordner ignoriert", "\(ids("ps2"))")
        check(ids("dreamcast").count == 1, "Dreamcast (.cdi) erkannt")
        check(ids("gba") == ["Pokemon Test.gba"], "Eindeutige Endung ohne passenden Ordner (.gba)", "\(ids("gba"))")
        check(ids("arcade").count == 1, "Arcade-Ordner erkannt")
        check(ids("ps3").count == 1 && scan.games["ps3"]?.first?.title == "Demo Game", "PS3-Spielordner erkannt")
        check(scan.unassigned == 2, "Nicht zuordenbare Dateien gezählt (.iso, .nsp)", "\(scan.unassigned)")
        check(LibraryScanner.cleanTitle("Legend of Zelda, The - A Link to the Past (USA)") == "The Legend of Zelda - A Link to the Past", "Titel mit nachgestelltem Artikel")

        // 3. Startaufruf RetroArch (Core, Upscaling, appendconfig, BIOS-Ordner)
        let cores = base.appendingPathComponent("cores")
        try? fm.createDirectory(at: cores, withIntermediateDirectories: true)
        fm.createFile(atPath: cores.appendingPathComponent("snes9x_libretro.dylib").path, contents: Data())
        let shader = base.appendingPathComponent("test.slangp")
        fm.createFile(atPath: shader.path, contents: Data())
        var test = config
        test.emulators["retroarch"]?.path = "/usr/bin/true"
        test.emulators["retroarch"]?.coresDir = cores.path
        test.upscaling.retroarchShader = shader.path
        test.biosDir = base.appendingPathComponent("BIOS").path

        if let game = scan.games["snes"]?.first, var snes = test.systems.first(where: { $0.id == "snes" }) {
            do {
                // Shader „Aus“: kein --set-shader
                snes.shader = "none"
                let plan = try LaunchPlanner.plan(game: game, system: snes, config: test,
                                                  extra: ["winX": "10", "winY": "20", "winW": "800", "winH": "600"])
                let cfg = plan.generatedFile?.url.path ?? "?"
                let expected = ["--appendconfig", cfg, "-L", cores.appendingPathComponent("snes9x_libretro.dylib").path, game.url.path]
                check(plan.arguments == expected, "Startaufruf RetroArch (Core, Zusatz-Config)", "\(plan.arguments)")
                let content = plan.generatedFile?.content ?? ""
                check(content.contains("system_directory = \"\(test.biosDir)\""), "RetroArch nutzt den BIOS-Ordner", content)
                check(content.contains("savestate_auto_load = \"true\""), "Weiterspielen aktiv")
                check(content.contains("input_menu_toggle_gamepad_combo = \"2\""), "Menü über L3 + R3")
                check(content.contains("network_cmd_enable = \"true\"") && content.contains("network_cmd_port = \"55355\""),
                      "Spielleiste: Netzwerksteuerung aktiv")
                check(content.contains("video_fullscreen = \"false\"") && content.contains("video_window_show_decorations = \"true\"")
                      && content.contains("video_windowed_position_width = \"800\""), "Fenster mit Rahmen und berechneter Größe")
            } catch {
                check(false, "Startaufruf RetroArch", error.localizedDescription)
            }
            // Shader gewählt: installiert → --set-shader, sonst Hinweis und Start ohne Shader
            snes.shader = "crt-royale"
            if let plan = try? LaunchPlanner.plan(game: game, system: snes, config: test) {
                let installed = ShaderPreset.find("crt-royale")?.isInstalled == true
                let ok = installed ? plan.arguments.contains("--set-shader")
                                   : (!plan.arguments.contains("--set-shader") && plan.warnings.contains { $0.contains("Shader") })
                check(ok, installed ? "Gewählter Shader wird übergeben" : "Fehlender Shader wird gemeldet statt abzubrechen",
                      "\(plan.arguments)")
            }
            // Vollbild-Modus
            var full = test
            full.game = GameWindowConfig(mode: "fullscreen", showGameBar: true, defaultShader: "none", showFPS: false, retroarchPort: 55355)
            check((try? LaunchPlanner.plan(game: game, system: snes, config: full))?.generatedFile?.content.contains("video_fullscreen = \"true\"") == true,
                  "Vollbild-Modus umschaltbar")
            var broken = test
            broken.emulators["retroarch"]?.coresDir = base.appendingPathComponent("nichts").path
            check((try? LaunchPlanner.plan(game: game, system: snes, config: broken)) == nil, "Fehlender Core wird erkannt")
            broken.emulators["retroarch"]?.path = "/Applications/GibtEsNicht.app"
            check((try? LaunchPlanner.plan(game: game, system: snes, config: broken)) == nil, "Fehlender Emulator wird erkannt")
        } else {
            check(false, "SNES-Testspiel vorhanden")
        }

        // 4. PCSX2: Aufruf + PS4-Controller + BIOS + Upscaling in der INI (Datei wird angelegt)
        let ini = base.appendingPathComponent("inis/PCSX2.ini")
        var pcsx = test
        pcsx.upscaling.factor = 4
        pcsx.emulators["pcsx2"]?.path = "/usr/bin/true"
        func redirect(_ list: [IniPatch]?) -> [IniPatch]? { list?.map { var p = $0; p.file = ini.path; return p } }
        if var emu = pcsx.emulators["pcsx2"] {
            emu.iniPatches = redirect(emu.iniPatches)
            emu.basePatches = redirect(emu.basePatches)
            let ps4 = redirect(emu.controllerPatches?["ps4"])
            emu.controllerPatches?["ps4"] = ps4
            pcsx.emulators["pcsx2"] = emu
        }
        if let game = scan.games["ps2"]?.first, let ps2 = pcsx.systems.first(where: { $0.id == "ps2" }),
           let plan = try? LaunchPlanner.plan(game: game, system: ps2, config: pcsx) {
            check(plan.arguments == ["-batch", "-nogui", "--", game.url.path], "Startaufruf PCSX2 (Fenster)", "\(plan.arguments)")
            check(plan.warnings.contains { $0.contains("BIOS") }, "Fehlendes PS2-BIOS wird gemeldet")
            IniPatcher.apply(plan.iniPatches)
            let text = (try? String(contentsOf: ini, encoding: .utf8)) ?? ""
            check(text.contains("upscale_multiplier = 4"), "PCSX2: interne Auflösung gesetzt")
            check(text.contains("Cross = SDL-0/FaceSouth") && text.contains("[Pad1]"), "PCSX2: PS4-Belegung gesetzt")
            check(text.contains("Bios = \(test.biosDir)"), "PCSX2: BIOS-Ordner gesetzt")
            // Zweiter Lauf darf nichts doppelt eintragen
            IniPatcher.apply(plan.iniPatches)
            let again = (try? String(contentsOf: ini, encoding: .utf8)) ?? ""
            check(again.components(separatedBy: "Cross = ").count == 2, "INI-Patch ist wiederholbar ohne Dubletten")
        } else {
            check(false, "Startaufruf PCSX2")
        }

        // 4b. BIOS nach System sortiert + automatische Erkennung eines Ordners „BIOS“ neben dem ROM-Ordner
        let collection = base.appendingPathComponent("Retro")
        let psxBios = collection.appendingPathComponent("BIOS/psx/scph5501.bin")
        try? fm.createDirectory(at: psxBios.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? fm.createDirectory(at: collection.appendingPathComponent("ROMs/psx"), withIntermediateDirectories: true)
        fm.createFile(atPath: psxBios.path, contents: Data(count: 4))
        var biosConfig = config
        biosConfig.biosDir = base.appendingPathComponent("leer").path
        biosConfig.libraryFolders = [collection.appendingPathComponent("ROMs").path]
        if let psx = biosConfig.systems.first(where: { $0.id == "psx" }) {
            let dir = LaunchPlanner.biosDir(for: psx, config: biosConfig)
            check(dir == psxBios.deletingLastPathComponent().path, "BIOS-Ordner neben ROM-Ordner erkannt, Unterordner pro System", dir)
            check(LaunchPlanner.biosWarnings(for: psx, vars: LaunchPlanner.variables(for: psx, config: biosConfig)).isEmpty,
                  "PS1-BIOS im Systemordner gefunden")
        }

        // 5. INI ohne Abschnitt / neuer Abschnitt
        var lines = ["a = \"1\""]
        _ = IniPatcher.set(&lines, section: "", key: "b", value: "\"2\"")
        _ = IniPatcher.set(&lines, section: "Neu", key: "c", value: "3")
        check(lines == ["a = \"1\"", "b = \"2\"", "", "[Neu]", "c = 3"], "INI ohne Abschnitt und mit neuem Abschnitt", "\(lines)")

        // 6. Hilfsfunktionen
        check(CoverService.libretroName("Tom & Jerry: Test") == "Tom _ Jerry_ Test", "libretro-Dateinamen")
        check(CoverService.isImage(Data([0x89, 0x50, 0x4E, 0x47, 0, 0])) && !CoverService.isImage(Data("<html>".utf8)), "Bilderkennung")
        check(EmulatorInstaller.matches("stable/(\\d+\\.\\d+\\.\\d+)/", in: "<a href=\"https://x/stable/1.22.2/\">", group: 1) == ["1.22.2"], "Versionserkennung RetroArch")
        check(!EmulatorInstaller.matches("macos.*\\.tar\\.xz$", in: "pcsx2-v2.8.2-macos-Qt.tar.xz").isEmpty, "Asset-Erkennung PCSX2")
        check(MetadataService.searchTerm(Game(id: "x", url: base, title: "", fileName: "", stem: "Street Fighter Alpha 3 - Saturn (Europe)",
                                               systemId: "x", size: 0, baseDir: base)) == "Street Fighter Alpha 3: Saturn", "Suchbegriff für Spielinfos")
        check("abc".stableHash == "abc".stableHash && "abc".stableHash != "abd".stableHash, "Stabiler Hash")

        // 6b. Cover-Suche, Arcade-Namen, Bestenliste
        check(ThumbnailService.key("Legend of Zelda, The - A Link to the Past (USA)") == ThumbnailService.key("The Legend of Zelda: A Link to the Past"),
              "Cover-Abgleich ignoriert Region, Artikel und Satzzeichen")
        check(ThumbnailService.repoName("Sony - PlayStation 2") == "Sony_-_PlayStation_2", "Archivname für Cover")
        let dat = "<game name=\"sf2\" cloneof=\"x\">\n\t\t<description>Street Fighter II - The World Warrior (World 910522)</description>"
        check(ArcadeNames.parse(dat)["sf2"] == "Street Fighter II - The World Warrior (World 910522)", "Arcade-Kurznamen werden übersetzt")
        check(TopGames.all.count == 100 && Set(TopGames.all.map(\.rank)) == Set(1...100), "Bestenliste: 100 eindeutige Plätze")
        check(TopGames.all.allSatisfy { entry in config.systems.contains { $0.id == entry.system } }, "Bestenliste: alle Systeme bekannt")
        let fake = Game(id: "f", url: base, title: "Super Metroid", fileName: "Super Metroid (USA).sfc", stem: "Super Metroid (USA)",
                        systemId: "snes", size: 1, baseDir: base)
        check(TopGames.owned(in: ["snes": [fake]])[3]?.id == "f", "Bestenliste erkennt Spiele aus der Sammlung")

        // 6c. Skins, Shader, Wissenswertes
        check(SkinCatalog.builtIn.count == BuiltInSkins.json.count && SkinCatalog.builtIn.count >= 5, "Eingebaute Skins lesbar (\(SkinCatalog.builtIn.count))")
        check(Set(SkinCatalog.builtIn.map(\.id)).count == SkinCatalog.builtIn.count, "Skin-IDs eindeutig")
        let custom = ##"{"id":"t","name":"Test","colors":{"page":"#101010","card":{"light":"#FFFFFF","dark":"#000000"},"secondaryText":"#777777","accent":"#FF0000"}}"##
        check((try? JSONDecoder().decode(Skin.self, from: Data(custom.utf8)))?.colors.card.dark == "#000000", "Eigene Skin-Datei (Kurz- und Langform der Farben)")
        check(Set(ShaderPreset.all.map(\.id)).count == ShaderPreset.all.count, "Shader-IDs eindeutig")
        check(config.systems.allSatisfy { ShaderPreset.find(config.shaderID(for: $0)) != nil }, "Jedes System hat einen gültigen Shader")
        let article = "Intro.\n== Entwicklung ==\nDas Spiel wurde in nur neun Monaten von einem kleinen Team in Kyoto entwickelt und mehrfach verschoben. Danach kam mehr.\n== Weblinks ==\nNichts hier, das ist ein langer Satz ohne jede Bedeutung für Fakten hier."
        let facts = MetadataService.extractFacts(from: article, language: "de")
        check(facts.count == 1 && facts[0].hasPrefix("Das Spiel wurde"), "Wissenswertes aus passenden Abschnitten", "\(facts)")
        check(SpeedrunService.format(4521.25) == "1:15:21,250" && SpeedrunService.format(83) == "1:23", "Speedrun-Zeiten formatiert")

        // 6d. Themes mit eigenem Aufbau
        let layouts = Set(SkinCatalog.builtIn.map(\.themeLayout))
        check(layouts == Set(ThemeLayout.allCases), "Themes decken alle Aufbauten ab", "\(layouts)")
        check(Set(SkinCatalog.builtIn.map(\.id)) == ["classic", "showcase", "tv", "vaporwave", "midnight", "darkmeta", "glas"],
              "Themes: Klassisch, Showcase, TV-Modus, Vaporwave, Mitternacht, Darkmeta, Glas", "\(SkinCatalog.builtIn.map(\.id))")
        check(SkinCatalog.builtIn.first { $0.id == "vaporwave" }?.themeEffect == .vaporwave, "Vaporwave mit eigenem Hintergrund")
        let darkmeta: Skin? = SkinCatalog.builtIn.first { $0.id == "darkmeta" }
        let darkmetaOK: Bool = darkmeta?.themeEffect == ThemeEffect.meta && darkmeta?.headlineFont == "helvetica"
        check(darkmetaOK, "Darkmeta: schlichter Grund und fette Helvetica")
        check(NSFont(name: "HelveticaNeue-Bold", size: 20) != nil, "Schrift Helvetica Neue Bold vorhanden")
        let glas: Skin? = SkinCatalog.builtIn.first { $0.id == "glas" }
        check(glas?.themeEffect == ThemeEffect.frost && glas?.colorScheme == ColorScheme.light, "Glas: helles Glas-Theme")
        let sample: CGImage? = GalleryService.testPattern(width: 180, height: 120)
        let hashA: UInt64? = sample.flatMap { GalleryService.pngData($0) }.flatMap { GalleryService.dHash($0) }
        let hashB: UInt64? = sample.flatMap { GalleryService.pngData($0, jpeg: true) }.flatMap { GalleryService.dHash($0) }
        check(hashA != nil && hashB != nil && GalleryService.hamming(hashA ?? 0, hashB ?? 1) <= 6, "Bilder: Doppelte per Bild-Hash erkannt", "\(String(describing: hashA)) \(String(describing: hashB))")

        // ROM-Sprachen
        let langA: [String] = RomLanguage.detect("Super Mario Kart (Germany)")
        let langB: [String] = RomLanguage.detect("Zelda (Europe) (En,Fr,De)")
        let langC: [String] = RomLanguage.detect("Chrono Trigger (U) [T+Ger1.0]")
        let langD: [String] = RomLanguage.detect("Pokemon Red (UE) [!]")
        check(langA == ["de"] && langB == ["en", "fr", "de"] && langC == ["de"] && langD == ["en"],
              "ROM-Sprachen erkannt", "\(langA) \(langB) \(langC) \(langD)")
        let romBase = URL(fileURLWithPath: "/tmp/x")
        func rom(_ stem: String) -> Game {
            Game(id: "/tmp/x/" + stem, url: romBase, title: LibraryScanner.cleanTitle(stem), fileName: stem + ".sfc", stem: stem,
                 systemId: "snes", size: 1, baseDir: romBase)
        }
        let grouped = GroupedLibrary.build(["snes": [rom("Mario Kart (USA)"), rom("Mario Kart (Germany)"), rom("Mario Kart (USA) (Beta)"),
                                                     rom("Final Fantasy (Japan) (Disc 1)"), rom("Final Fantasy (Japan) (Disc 2)")]])
        check(grouped.games["snes"]?.count == 3 && grouped.files.values.contains { $0.count == 3 },
              "ROM-Fassungen zusammengefasst, Discs getrennt", "\(grouped.games["snes"]?.map(\.stem) ?? [])")
        let cheatTitles: [String] = ["Infinite Lives", "Start on Level 5", "Max Money", "Master Code"]
        let cheatKinds: [CheatCategory] = cheatTitles.map { CheatCategory.of($0) }
        check(cheatKinds == [CheatCategory.health, CheatCategory.progress, CheatCategory.money, CheatCategory.master], "Cheats: Rubriken", "\(cheatKinds)")

        // 6e. Retronews
        check(HTMLText.largerImage("https://images.timeextension.com/abc/small.jpg") == "https://images.timeextension.com/abc/large.jpg"
              && HTMLText.largerImage("https://x.com/wp-content/uploads/a-300x200.jpg") == "https://x.com/wp-content/uploads/a.jpg"
              && HTMLText.largerImage("https://blogger.googleusercontent.com/img/b/R29v/s72-c/pic.png") == "https://blogger.googleusercontent.com/img/b/R29v/s1600/pic.png"
              && HTMLText.largerImage("https://s.ghost.io/content/images/size/w600/2026/12/a.jpg") == "https://s.ghost.io/content/images/2026/12/a.jpg",
              "Retronews: größere Bildfassung")
        let html = ##"<p><img src="https://a.de/wp-content/uploads/bild-1024x576.jpg" width="1024"><img src="https://vg08.met.vgwort.de/na/abc" width="1" height="1"><img data-src="x" src="https://a.de/b.png"></p><iframe src="https://www.youtube.com/embed/dQw4w9WgXcQ?feature=oembed"></iframe><a href="https://vimeo.com/123456789">Video</a>"##
        let mediaImages: [String] = HTMLText.contentImages(html)
        let mediaVideos: [String] = HTMLText.videos(html)
        check(mediaImages == ["https://a.de/wp-content/uploads/bild.jpg", "https://a.de/b.png"] && mediaVideos == ["yt:dQw4w9WgXcQ", "vimeo:123456789"],
              "Retronews: Bilder ohne Zählpixel, Videos erkannt", "\(mediaImages) \(mediaVideos)")
        check(HomeSectionOrder.entries("news,-recent,unbekannt").map { "\($0.visible ? "" : "-")\($0.section.rawValue)" }.prefix(3) == ["news", "-recent", "top100"]
              && HomeSectionOrder.entries("").count == HomeSection.allCases.count, "Startseiten-Rubriken: Reihenfolge und Ausblenden")
        let newsOrder: [String] = PageSectionOrder.visible(.news, "latest,-top,quatsch")
        let detailAll: Int = PageSectionOrder.entries(.detail, "").count
        check(newsOrder == ["latest"] && detailAll == SectionPage.detail.sections.count
              && SectionPage.allCases.allSatisfy { !$0.sections.isEmpty }, "Seiten-Rubriken: Reihenfolge und Ausblenden", "\(newsOrder)")
        let rss = """
        <?xml version="1.0"?><rss version="2.0" xmlns:media="http://search.yahoo.com/mrss/" xmlns:content="http://purl.org/rss/1.0/modules/content/" xmlns:dc="http://purl.org/dc/elements/1.1/">
        <channel><title>Feed</title><image><url>https://x/logo.png</url><title>Logo</title></image>
        <item><title>Zelda &amp; Link&#8217;s Rückkehr</title><link>https://example.com/a</link>
        <pubDate>Tue, 01 Dec 2026 14:17:00 GMT</pubDate><dc:creator><![CDATA[Bob]]></dc:creator>
        <description><![CDATA[<p>Erster <b>Absatz</b>.</p>]]></description>
        <media:thumbnail url="https://img/small.jpg" /><media:content url="https://img/large.jpg" medium="image" /></item>
        <item><title>Zweite</title><link>https://example.com/b</link><pubDate>Mon, 30 Nov 2026 23:03:16 +0000</pubDate>
        <description><![CDATA[<a href="x"><img width="150" src="https://img/inline.jpg" /></a>Text]]></description></item>
        </channel></rss>
        """
        let entries = FeedParser.parse(Data(rss.utf8))
        check(entries.count == 2, "RSS: Einträge gelesen", "\(entries.count)")
        if entries.count == 2 {
            check(entries[0].title == "Zelda & Link’s Rückkehr", "RSS: Entitäten im Titel", entries[0].title)
            check(entries[0].image == "https://img/large.jpg" && entries[1].image == "https://img/inline.jpg", "RSS: Bilder aus media:content und <img>",
                  "\(entries.map(\.image))")
            check(entries[0].summary == "Erster Absatz.", "RSS: HTML entfernt", entries[0].summary)
            check(entries[0].author == "Bob" && entries[0].date != nil && entries[1].date != nil, "RSS: Autor und Datum")
        }
        let atom = """
        <feed xmlns="http://www.w3.org/2005/Atom"><title>A</title><entry><title>Atom-Eintrag</title>
        <link rel="alternate" href="https://example.com/atom"/><updated>2026-12-01T10:00:00Z</updated><summary>Kurz</summary></entry></feed>
        """
        let atomEntries = FeedParser.parse(Data(atom.utf8))
        check(atomEntries.first?.link == "https://example.com/atom" && atomEntries.first?.date != nil, "Atom-Feeds werden gelesen")
        check((config.news?.feeds.count ?? 0) >= 4 && config.news?.feeds.allSatisfy({ $0.url.hasPrefix("https://") }) == true, "News-Quellen konfiguriert")

        // 6f. HD-Texturen
        let catalog = TextureCatalog.builtIn
        check(catalog.packs.count >= 10, "Texturkatalog lesbar (\(catalog.packs.count) Pakete)")
        check(catalog.packs.allSatisfy { pack in catalog.emulators[pack.emulator]?.systems.contains(pack.system) == true },
              "Jedes Paket passt zu seinem Emulator")
        check(catalog.packs.allSatisfy { pack in config.systems.contains { $0.id == pack.system } && !pack.ids.isEmpty && pack.download.hasPrefix("https://") },
              "Pakete: System bekannt, IDs und Download vorhanden")
        check(catalog.emulators.values.allSatisfy { target in target.systems.allSatisfy { id in config.systems.first { $0.id == id }?.emulator == target.emulator } },
              "Texturziele passen zu den Standard-Emulatoren")
        func testGame(_ title: String, _ system: String, _ file: String) -> Game {
            Game(id: file, url: base.appendingPathComponent(file), title: title, fileName: file, stem: file, systemId: system, size: 1, baseDir: base)
        }
        check(catalog.packs(for: testGame("WipEout Fusion", "ps2", "WipEout Fusion (Europe).iso")).map(\.id) == ["wipeout-fusion"], "Paket wird am Titel erkannt")
        check(catalog.packs(for: testGame("Metal Gear Solid 2 - Sons of Liberty", "ps2", "x.iso")).isEmpty, "Falsches Spiel bekommt kein Paket")
        check(catalog.packs(for: testGame("Super Mario 64", "nds", "x.nds")).isEmpty, "Falsches System bekommt kein Paket")
        check(GameIdentifier.playStationSerial(fromSystemCNF: "BOOT2 = cdrom0:\\SLUS_204.62;1\r\nVER = 1.00\r\n") == "SLUS-20462", "PS2-Seriennummer aus SYSTEM.CNF")
        check(GameIdentifier.pspSerial(fromUMDData: "ULUS-10509|0001|G") == "ULUS10509", "PSP-ID aus UMD_DATA.BIN")
        check(GameIdentifier.region(fromFileName: "WipEout Fusion (Europe) (En,Fr,De).iso") == "Europe"
              && GameIdentifier.region(fromFileName: "Tekken 6 (USA).iso") == "USA"
              && GameIdentifier.region(fromFileName: "Among Us.iso") == nil, "Region aus dem Dateinamen")
        if let fusion = catalog.packs.first(where: { $0.id == "wipeout-fusion" }) {
            let europe = testGame("WipEout Fusion", "ps2", "WipEout Fusion (Europe).iso")
            check(GameIdentifier.resolve(pack: fusion, game: europe, detected: "SLUS-20462").primary == "SLUS-20462", "Gelesene ID schlägt Dateinamen")
            check(GameIdentifier.resolve(pack: fusion, game: europe, detected: nil).primary == "SCES-50005", "Region aus Dateiname wählt die ID")
            let unknown = GameIdentifier.resolve(pack: fusion, game: testGame("WipEout Fusion", "ps2", "wf.chd"), detected: nil)
            check(unknown.primary == "SLUS-20462" && unknown.alsoLink == ["SCES-50005"], "Unklare Fassung: alle Regionen eingerichtet")

            // Kleines ISO-9660-Abbild mit SYSTEM.CNF bauen und auslesen
            var iso = Data(count: 20 * ISO9660.sector)
            func put32(_ value: Int, _ at: Int) {
                for i in 0..<4 { iso[at + i] = UInt8((value >> (8 * i)) & 0xFF) }
            }
            let pvd = 16 * ISO9660.sector
            iso[pvd] = 1
            iso.replaceSubrange((pvd + 1)..<(pvd + 6), with: Data("CD001".utf8))
            iso[pvd + 156] = 34
            put32(18, pvd + 156 + 2)
            put32(ISO9660.sector, pvd + 156 + 10)
            let cnf = Data("BOOT2 = cdrom0:\\SCES_500.05;1\nVER = 1.00\n".utf8)
            var dir = 18 * ISO9660.sector
            for (name, lba, size) in [("\u{0}", 18, ISO9660.sector), ("\u{1}", 18, ISO9660.sector), ("SYSTEM.CNF;1", 19, cnf.count)] {
                let nameData = Data(name.utf8)
                let length = 33 + nameData.count + (nameData.count % 2 == 0 ? 1 : 0)
                iso[dir] = UInt8(length)
                put32(lba, dir + 2)
                put32(size, dir + 10)
                iso[dir + 32] = UInt8(nameData.count)
                iso.replaceSubrange((dir + 33)..<(dir + 33 + nameData.count), with: nameData)
                dir += length
            }
            iso.replaceSubrange((19 * ISO9660.sector)..<(19 * ISO9660.sector + cnf.count), with: cnf)
            let isoURL = base.appendingPathComponent("WipEout Fusion.iso")
            try? iso.write(to: isoURL)
            let isoGame = Game(id: isoURL.path, url: isoURL, title: "WipEout Fusion", fileName: "WipEout Fusion.iso", stem: "WipEout Fusion",
                               systemId: "ps2", size: Int64(iso.count), baseDir: base)
            check(GameIdentifier.serial(for: isoGame) == "SCES-50005", "Seriennummer direkt aus dem ISO-Abbild", "\(GameIdentifier.serial(for: isoGame) ?? "nil")")

            // Ende-zu-Ende ohne Netz: Zip wie von GitHub (Hüllordner, README) entpacken und richtig ablegen
            let source = base.appendingPathComponent("zipsrc/WipEout-Fusion-HD-Texture-Pack-master")
            let deep = source.appendingPathComponent("textures/serial/replacements/Ships/FEISAR")
            try? fm.createDirectory(at: deep, withIntermediateDirectories: true)
            fm.createFile(atPath: deep.appendingPathComponent("hash1.png").path, contents: Data([1, 2, 3]))
            fm.createFile(atPath: source.appendingPathComponent("README.md").path, contents: Data("x".utf8))
            let zip = base.appendingPathComponent("pack.zip")
            let ditto = Process()
            ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            ditto.arguments = ["-c", "-k", "--keepParent", source.path, zip.path]
            try? ditto.run(); ditto.waitUntilExit()
            let texRoot = base.appendingPathComponent("PCSX2/textures")
            do {
                let folder = try TextureService.installArchive(zip, pack: fusion, root: texRoot, resolution: unknown)
                let png = texRoot.appendingPathComponent("SLUS-20462/replacements/Ships/FEISAR/hash1.png")
                check(folder.path == texRoot.appendingPathComponent("SLUS-20462/replacements").path && fm.fileExists(atPath: png.path),
                      "Zip entpackt, Inhalt in textures/<Serial>/replacements", folder.path)
                check((try? fm.destinationOfSymbolicLink(atPath: texRoot.appendingPathComponent("SCES-50005").path)) != nil,
                      "Zweite Region verlinkt statt doppelt gespeichert")
                check(fm.fileExists(atPath: TextureService.markerURL(fusion, in: folder).path), "Installation wird erkannt")
                let leftovers = (try? fm.contentsOfDirectory(atPath: texRoot.path))?.filter { $0.hasPrefix(".retrolauncher-work") } ?? []
                check(leftovers.isEmpty && !fm.fileExists(atPath: folder.appendingPathComponent("README.md").path), "Aufgeräumt, keine Repo-Dateien kopiert")
                _ = try TextureService.installArchive(zip, pack: fusion, root: texRoot, resolution: unknown)
                check(fm.fileExists(atPath: png.path), "Erneute Installation überschreibt sauber")
            } catch {
                check(false, "Zip-Paket installieren", error.localizedDescription)
            }
        }
        // PSP-Paket als .tar.gz mit textures.ini in Unterordner
        if let pure = catalog.packs.first(where: { $0.id == "wipeout-pure" }) {
            let src = base.appendingPathComponent("tarsrc/Pack/inner")
            try? fm.createDirectory(at: src.appendingPathComponent("font"), withIntermediateDirectories: true)
            fm.createFile(atPath: src.appendingPathComponent("textures.ini").path, contents: Data("[options]\n".utf8))
            fm.createFile(atPath: src.appendingPathComponent("font/a.png").path, contents: Data([9]))
            // Ordner ohne Schreibrecht im Archiv (wie bei Windows-7z) – muss trotzdem verschoben werden können
            try? fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: src.appendingPathComponent("font").path)
            let tgz = base.appendingPathComponent("pack.tar.gz")
            let tar = Process()
            tar.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
            tar.arguments = ["-czf", tgz.path, "-C", base.appendingPathComponent("tarsrc").path, "Pack"]
            try? tar.run(); tar.waitUntilExit()
            try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: src.appendingPathComponent("font").path)
            let pspRoot = base.appendingPathComponent("PSP/TEXTURES")
            let resolution = GameIdentifier.Resolution(primary: "UCES00001", alsoLink: [], how: "Test")
            do {
                let folder = try TextureService.installArchive(tgz, pack: pure, root: pspRoot, resolution: resolution)
                check(fm.fileExists(atPath: folder.appendingPathComponent("textures.ini").path) && fm.fileExists(atPath: folder.appendingPathComponent("font/a.png").path)
                      && folder.lastPathComponent == "UCES00001", "tar.gz entpackt, textures.ini liegt direkt im ID-Ordner", folder.path)
            } catch {
                check(false, "tar.gz-Paket installieren", error.localizedDescription)
            }
        }
        let texOnly = base.appendingPathComponent("nurTexturen")
        try? fm.createDirectory(at: texOnly.appendingPathComponent("Mupen64plus/hires_texture/SUPER MARIO 64"), withIntermediateDirectories: true)
        fm.createFile(atPath: texOnly.appendingPathComponent("Mupen64plus/hires_texture/SUPER MARIO 64/a.png").path, contents: Data([1]))
        fm.createFile(atPath: texOnly.appendingPathComponent("Lies mich.txt").path, contents: Data([1]))
        try? fm.createDirectory(at: texOnly.appendingPathComponent("nds"), withIntermediateDirectories: true)
        check(!LaunchPlanner.containsBIOS(texOnly.path), "Texturen und leere Systemordner gelten nicht als BIOS")
        fm.createFile(atPath: texOnly.appendingPathComponent("nds/bios7.bin").path, contents: Data([1]))
        check(LaunchPlanner.containsBIOS(texOnly.path), "BIOS-Datei im Systemordner wird erkannt")
        let mfPage = #"<a class="input popsok" aria-label="Download file" href="https://download2280.mediafire.com/abc123/fuxwb/replacements.7z" id="downloadButton">"#
        check(TextureService.mediafireLink(in: mfPage) == "https://download2280.mediafire.com/abc123/fuxwb/replacements.7z", "MediaFire-Downloadlink wird gefunden")
        check(catalog.packs(for: testGame("Grand Theft Auto - San Andreas", "ps2", "Grand Theft Auto - San Andreas (USA).iso")).map(\.id) == ["gta-sa-hd"],
              "GTA San Andreas bekommt sein HD-Paket")
        check(TextureService.iniValue("[Graphics]\nReplaceTextures = True\n[Other]\nReplaceTextures = False\n", section: "Graphics", key: "ReplaceTextures") == "True",
              "INI-Werte werden gelesen")

        // 6g. Homebrew
        let hb = ##"{"results":3,"page_total":2,"page_current":1,"entries":[{"slug":"speed-kidd","title":"SPEED KIDD","platform":"GBC","typetag":"game","developer":{"name":"Studio 77"},"files":[{"filename":"speed-kidd.gbc","playable":true,"default":true}],"screenshots":["title.png"],"basepath":"database-gb","baserepo":"https://github.com/gbdev/database","date":"2025-12-25"},{"slug":"annalog","title":"Annalog","platform":"NES","typetag":"game","developer":[{"name":"mdsteele"}],"files":[{"filename":"annalog.nes","playable":true},{"filename":"annalog-manual.pdf","type":"manual","playable":false}],"screenshots":[],"gameLicense":"GPL-3.0-or-later","website":["https://mdsteele.games/annalog/"],"baserepo":"https://github.com/nesdev-org/homebrew-db"},{"slug":"tool","title":"Tool","platform":"GB","typetag":"tool","files":[],"baserepo":"https://github.com/gbdev/database"}]}"##
        let parsed = HomebrewService.parse(Data(hb.utf8))
        check(parsed.pages == 2 && parsed.games.map(\.slug) == ["speed-kidd", "annalog"], "Homebrew-Katalog wird gelesen (nur Spiele)", "\(parsed.games.map(\.slug))")
        check(parsed.games.first?.fileURL("speed-kidd.gbc")?.absoluteString == "https://raw.githubusercontent.com/gbdev/database/master/entries/speed-kidd/speed-kidd.gbc",
              "Homebrew-Download-Adresse")
        check(parsed.games.last?.developer == "mdsteele" && parsed.games.last?.license == "GPL-3.0-or-later" && parsed.games.last?.file == "annalog.nes",
              "Homebrew: Entwickler, Lizenz, Spieldatei")
        check(config.homebrew?.highlights.isEmpty == false && config.news?.feeds.contains { $0.category == "homebrew" } == true, "Homebrew-Highlights und -News konfiguriert")

        // 7. Prozessüberwachung
        let ok = Process(); ok.executableURL = URL(fileURLWithPath: "/usr/bin/true")
        let bad = Process(); bad.executableURL = URL(fileURLWithPath: "/usr/bin/false")
        try? ok.run(); try? bad.run(); ok.waitUntilExit(); bad.waitUntilExit()
        check(ok.terminationStatus == 0 && bad.terminationStatus != 0, "Exit-Codes von Kindprozessen werden erkannt")

        // Einfarbige Logos: rote Fläche mit weißer Schrift auf Weiß → Rot wird Tinte, Weiß durchsichtig, Ränder beschnitten
        do {
            let space = CGColorSpaceCreateDeviceRGB()
            if let ctx = CGContext(data: nil, width: 100, height: 60, bitsPerComponent: 8, bytesPerRow: 400, space: space,
                                   bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
                ctx.setFillColor(red: 1, green: 1, blue: 1, alpha: 1); ctx.fill(CGRect(x: 0, y: 0, width: 100, height: 60))
                ctx.setFillColor(red: 0.85, green: 0.1, blue: 0.1, alpha: 1); ctx.fill(CGRect(x: 20, y: 10, width: 60, height: 40))
                ctx.setFillColor(red: 1, green: 1, blue: 1, alpha: 1); ctx.fill(CGRect(x: 40, y: 25, width: 20, height: 10))
                let mono = ctx.makeImage().flatMap(LogoProcessor.monochrome)
                var ok = false
                if let mono, let read = CGContext(data: nil, width: mono.width, height: mono.height, bitsPerComponent: 8,
                                                  bytesPerRow: mono.width * 4, space: space,
                                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
                    read.draw(mono, in: CGRect(x: 0, y: 0, width: mono.width, height: mono.height))
                    if let raw = read.data {
                        let px = raw.bindMemory(to: UInt8.self, capacity: mono.width * mono.height * 4)
                        let alpha = { (x: Int, y: Int) in px[(y * mono.width + x) * 4 + 3] }
                        ok = mono.width <= 66 && mono.height <= 46 && alpha(4, 4) > 200 && alpha(mono.width / 2, mono.height / 2) < 20
                    }
                }
                check(ok, "Logos werden einfarbig freigestellt")
                // Eng beschnittenes Logo: schwarze Schrift berührt die Ecke, Hintergrund durchsichtig
                if let tight = CGContext(data: nil, width: 80, height: 20, bitsPerComponent: 8, bytesPerRow: 320, space: space,
                                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
                    tight.clear(CGRect(x: 0, y: 0, width: 80, height: 20))
                    tight.setFillColor(red: 0, green: 0, blue: 0, alpha: 1)
                    tight.fill(CGRect(x: 0, y: 0, width: 6, height: 20)); tight.fill(CGRect(x: 30, y: 4, width: 10, height: 12))
                    check(tight.makeImage().flatMap(LogoProcessor.monochrome) != nil, "Eng beschnittene Logos werden erkannt")
                }
            }
        }


        // Erster Klick in inaktive Fenster (Status-Knopf, Spielleiste)
        MainActor.assumeIsolated {
            let host = NSHostingView(rootView: Text("Test"))
            let before = host.acceptsFirstMouse(for: nil)
            FirstMouse.patch(type(of: host))
            check(host.acceptsFirstMouse(for: nil), "Erster Klick wirkt in SwiftUI-Fenstern", "vorher: \(before)")
            let plain = NSView()
            FirstMouse.patch(NSView.self)
            check(!plain.acceptsFirstMouse(for: nil), "AppKit-Ansichten bleiben unverändert")
        }

        // Cheats (libretro-Format) lesen und mit Auswahl schreiben
        let cht = "cheats = 2\n\ncheat0_desc = \"Unendlich Leben\"\ncheat0_code = \"7E0DBE:63\"\ncheat0_enable = false\n\ncheat1_desc = \"Mond-Sprung\"\ncheat1_code = \"ABCD\"\n"
        if let parsed = CheatFile.parse(cht) {
            check(parsed.cheats.map(\.title) == ["Unendlich Leben", "Mond-Sprung"], "Cheat-Datei wird gelesen")
            let rendered = parsed.render(enabled: [1])
            let again = CheatFile.parse(rendered)
            check(rendered.contains("cheat0_enable = false") && rendered.contains("cheat1_enable = true") && again?.entries.count == 2,
                  "Cheat-Auswahl wird für RetroArch geschrieben")
        } else {
            check(false, "Cheat-Datei wird gelesen")
        }
        check(CheatService.match(stem: "Super Test (Europe)", in: ["Super Test (USA)", "Other (USA)"]) == ["Super Test (USA)"],
              "Cheats werden auch bei anderer Region gefunden")
        if let ra = config.emulators["retroarch"] {
            check(CheatService.coreNames(core: "snes9x", emulator: ra).contains("Snes9x"), "Core-Namen für den Cheat-Ordner bekannt")
        }

        // Spielstände: Endungen erkennen
        check(SaveStateService.suffix(of: "Mario (USA).srm") == "srm" && SaveStateService.suffix(of: "Mario (USA).state3") == "state3"
              && SaveStateService.suffix(of: "Mario.state.auto") == "state.auto" && SaveStateService.suffix(of: "Mario.zip") == nil,
              "Spielstand-Dateien werden erkannt")

        print(failures == 0 ? "Alle Tests bestanden." : "\(failures) Test(s) fehlgeschlagen.")
        return failures == 0 ? 0 : 1
    }
}
