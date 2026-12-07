import AppKit
import Foundation
import SwiftUI

/// `RetroSlim --selftest` – checks configuration, system detection, launch commands, INI patcher and helpers without a GUI.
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
        check(config.systems.allSatisfy { config.emulators[$0.emulator] != nil }, "All systems point to defined emulators")
        check(config.systems.filter { $0.emulator == "retroarch" }.allSatisfy { $0.core != nil }, "All RetroArch systems have a core")
        check(Set(config.systems.map(\.id)).count == config.systems.count, "System-IDs eindeutig")
        let badOptions = config.systems.flatMap { s in (s.options ?? []).filter { config.emulators[$0.emulator] == nil }.map { "\(s.id):\($0.emulator)" } }
        check(badOptions.isEmpty, "Emulator options valid", "\(badOptions)")
        check(config.emulators.values.allSatisfy { $0.install != nil }, "Every emulator has a download source")
        check(config.systems.first { $0.id == "n64" }?.basePatches?.contains { $0.key == "video_driver" && $0.remove == true } == true,
              "Earlier N64 video driver override is reverted")
        let qt = Data(base64Encoded: IniPatcher.qtGeometry(x: 100, y: 50, width: 800, height: 600)) ?? Data()
        check(qt.count == 66 && qt.prefix(4) == Data([0x01, 0xD9, 0xD0, 0xCB]), "Window size in Qt format (PCSX2)", "\(qt.count)")
        let qtIni = IniPatcher.qtByteArray(Data([0x01, 0xD9, 0x00, 0x3A, 0xFF]).base64EncodedString())
        check(qtIni == #"@ByteArray(\x1\xd9\x0\x3a\xff)"# && config.emulators["dolphin"]?.basePatches?.contains {
                  $0.file.hasSuffix("Qt.ini") && $0.section == "renderwidget" && $0.value == "{qtGeometryIni}" } == true,
              "Window size in QSettings spelling (Dolphin's game window)", qtIni)
        var iniLines = ["a = 1", "video_driver = \"glcore\"", "b = 2"]
        check(IniPatcher.remove(&iniLines, section: "", key: "video_driver") && iniLines == ["a = 1", "b = 2"], "INI keys can be removed")

        // 2. Automatic system detection with any folder structure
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
        check(ids("snes") == ["Super Test (USA) [!].zip"], "Erkennt “Nintendo - Super Nintendo …” als SNES", "\(ids("snes"))")
        check(ids("nes") == ["Nes Test (Europe).zip"], "Erkennt “… Nintendo Entertainment System (Headered)” als NES", "\(ids("nes"))")
        check(ids("n64").count == 1, "Erkennt “Nintendo 64 (BigEndian)”", "\(ids("n64"))")
        check(ids("megadrive").count == 1, "Erkennt “Mega Drive - Genesis”", "\(ids("megadrive"))")
        check(ids("psx") == ["Disc Game.m3u"], "PlayStation: multi-disc playlist instead of single discs", "\(ids("psx"))")
        check(ids("ps2") == ["Racing Test (USA).iso"], "PS2: “ROMS” subfolder detected, BIOS/texture folders ignored", "\(ids("ps2"))")
        check(ids("dreamcast").count == 1, "Dreamcast (.cdi) detected")
        check(ids("gba") == ["Pokemon Test.gba"], "Unique extension without matching folder (.gba)", "\(ids("gba"))")
        check(ids("arcade").count == 1, "Arcade folder detected")
        check(ids("ps3").count == 1 && scan.games["ps3"]?.first?.title == "Demo Game", "PS3 game folder detected")
        check(scan.unassigned == 2, "Unassignable files counted (.iso, .nsp)", "\(scan.unassigned)")
        check(LibraryScanner.cleanTitle("Legend of Zelda, The - A Link to the Past (USA)") == "The Legend of Zelda - A Link to the Past", "Title with trailing article")

        // 3. RetroArch launch command (core, upscaling, appendconfig, BIOS folder)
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
                // Shader “Off”: no --set-shader
                snes.shader = "none"
                let plan = try LaunchPlanner.plan(game: game, system: snes, config: test,
                                                  extra: ["winX": "10", "winY": "20", "winW": "800", "winH": "600"])
                let cfg = plan.generatedFile?.url.path ?? "?"
                let expected = ["--appendconfig", cfg, "-L", cores.appendingPathComponent("snes9x_libretro.dylib").path, game.url.path]
                check(plan.arguments == expected, "Startaufruf RetroArch (Core, Zusatz-Config)", "\(plan.arguments)")
                let content = plan.generatedFile?.content ?? ""
                check(content.contains("system_directory = \"\(test.biosDir)\""), "RetroArch uses the BIOS folder", content)
                check(content.contains("savestate_auto_load = \"true\""), "Weiterspielen aktiv")
                check(content.contains("input_menu_toggle_gamepad_combo = \"2\""), "Menu via L3 + R3")
                check(content.contains("network_cmd_enable = \"true\"") && content.contains("network_cmd_port = \"55355\""),
                      "Game bar: network control active")
                check(content.contains("video_fullscreen = \"false\"") && content.contains("video_window_show_decorations = \"true\"")
                      && content.contains("video_windowed_position_width = \"800\""), "Normal window with calculated size")
            } catch {
                check(false, "Startaufruf RetroArch", error.localizedDescription)
            }
            // Shader chosen: installed → --set-shader, otherwise a hint and launch without shader
            snes.shader = "crt-royale"
            if let plan = try? LaunchPlanner.plan(game: game, system: snes, config: test) {
                let installed = ShaderPreset.find("crt-royale")?.isInstalled == true
                let ok = installed ? plan.arguments.contains("--set-shader")
                                   : (!plan.arguments.contains("--set-shader") && plan.warnings.contains { $0.contains("Shader") })
                check(ok, installed ? "Chosen shader is passed on" : "Missing shader is reported instead of aborting",
                      "\(plan.arguments)")
            }
            // Fullscreen mode
            var full = test
            full.game = GameWindowConfig(mode: "fullscreen", showGameBar: true, defaultShader: "none", showFPS: false, retroarchPort: 55355)
            check((try? LaunchPlanner.plan(game: game, system: snes, config: full))?.generatedFile?.content.contains("video_fullscreen = \"true\"") == true,
                  "Fullscreen mode umschaltbar")
            // Fullscreen with a known screen: borderless window over the whole screen first, RetroSlim switches later
            let fsContent = (try? LaunchPlanner.plan(game: game, system: snes, config: full,
                                                     extra: ["winX": "10", "winY": "20", "winW": "800", "winH": "600", "raWinY": "30",
                                                             "fsX": "1728", "fsY": "37", "fsW": "1920", "fsH": "1050"]))?.generatedFile?.content ?? ""
            check(fsContent.contains("video_fullscreen = \"false\"") && fsContent.contains("video_window_show_decorations = \"false\"")
                  && fsContent.contains("video_windowed_position_x = \"1728\"") && fsContent.contains("video_windowed_position_height = \"1050\""),
                  "RetroArch fullscreen starts as a borderless window on the game's screen", fsContent)
            // Exclusive fullscreen makes RetroArch grab the mouse: the pointer freezes and the game bar can't be used
            check(fsContent.contains("video_windowed_fullscreen = \"true\""), "RetroArch fullscreen leaves the mouse free for the game bar", fsContent)
            // The bar's volume starts at 0 dB, unmuted – RetroArch must start there too, or the slider is off
            check(fsContent.contains("audio_volume = \"0.0\"") && fsContent.contains("audio_mute_enable = \"false\""), "Game bar volume starts in step with RetroArch", fsContent)
            let holdProfile = RetroArchHold.parse("input_device = \"mFi Controller\"\ninput_l2_axis = \"+4\"\ninput_r2_btn = \"7\"\n")
            let holdL2 = RetroArchHold.binding("l2", in: holdProfile), holdR2 = RetroArchHold.binding("r2", in: holdProfile)
            check(holdL2?.kind == "axis" && holdL2?.value == "+4" && holdR2?.kind == "btn" && holdR2?.value == "7",
                  "Rewind/fast forward binding read from RetroArch autoconfig")
            check((try? LaunchPlanner.plan(game: game, system: snes, config: test))?.generatedFile?.content.contains("input_rewind = \"r\"") == true,
                  "Rewind hold key in RetroArch config")
            var broken = test
            broken.emulators["retroarch"]?.coresDir = base.appendingPathComponent("nichts").path
            check((try? LaunchPlanner.plan(game: game, system: snes, config: broken)) == nil, "Missing core is detected")
            broken.emulators["retroarch"]?.path = "/Applications/GibtEsNicht.app"
            check((try? LaunchPlanner.plan(game: game, system: snes, config: broken)) == nil, "Missing emulator is detected")
        } else {
            check(false, "SNES-Testspiel vorhanden")
        }

        // 4. PCSX2: command + PS4 controller + BIOS + upscaling in the INI (file is created)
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
            check(plan.arguments == ["-batch", "-nogui", "--", game.url.path], "PCSX2 launch command (window)", "\(plan.arguments)")
            check(plan.warnings.contains { $0.contains("BIOS") }, "Missing PS2 BIOS is reported")
            IniPatcher.apply(plan.iniPatches)
            let text = (try? String(contentsOf: ini, encoding: .utf8)) ?? ""
            check(text.contains("upscale_multiplier = 4"), "PCSX2: internal resolution set")
            check(text.contains("Cross = SDL-0/FaceSouth") && text.contains("[Pad1]"), "PCSX2: PS4 mapping set")
            check(text.contains("Bios = \(test.biosDir)"), "PCSX2: BIOS folder set")
            // A second run must not add anything twice
            IniPatcher.apply(plan.iniPatches)
            let again = (try? String(contentsOf: ini, encoding: .utf8)) ?? ""
            check(again.components(separatedBy: "Cross = ").count == 2, "INI patch is repeatable without duplicates")
        } else {
            check(false, "Startaufruf PCSX2")
        }

        // 4b. BIOS sorted by system + automatic detection of a “BIOS” folder next to the ROM folder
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
            check(dir == psxBios.deletingLastPathComponent().path, "BIOS folder next to ROM folder detected, subfolder per system", dir)
            check(LaunchPlanner.biosWarnings(for: psx, vars: LaunchPlanner.variables(for: psx, config: biosConfig)).isEmpty,
                  "PS1 BIOS found in system folder")
        }

        // 5. INI without section / new section
        var lines = ["a = \"1\""]
        _ = IniPatcher.set(&lines, section: "", key: "b", value: "\"2\"")
        _ = IniPatcher.set(&lines, section: "New", key: "c", value: "3")
        check(lines == ["a = \"1\"", "b = \"2\"", "", "[New]", "c = 3"], "INI without section and with new section", "\(lines)")

        // 6. Hilfsfunktionen
        check(CoverService.libretroName("Tom & Jerry: Test") == "Tom _ Jerry_ Test", "libretro file names")
        check(CoverService.isImage(Data([0x89, 0x50, 0x4E, 0x47, 0, 0])) && !CoverService.isImage(Data("<html>".utf8)), "Image detection")
        check(EmulatorInstaller.matches("stable/(\\d+\\.\\d+\\.\\d+)/", in: "<a href=\"https://x/stable/1.22.2/\">", group: 1) == ["1.22.2"], "Versionserkennung RetroArch")
        check(!EmulatorInstaller.matches("macos.*\\.tar\\.xz$", in: "pcsx2-v2.8.2-macos-Qt.tar.xz").isEmpty, "Asset-Erkennung PCSX2")
        check(MetadataService.searchTerm(Game(id: "x", url: base, title: "", fileName: "", stem: "Street Fighter Alpha 3 - Saturn (Europe)",
                                               systemId: "x", size: 0, baseDir: base)) == "Street Fighter Alpha 3: Saturn", "Search term for game info")
        check("abc".stableHash == "abc".stableHash && "abc".stableHash != "abd".stableHash, "Stabiler Hash")

        // 6a. Artwork sources
        check(ThumbnailService.key("Final Fantasy VII (USA)") == ThumbnailService.key("Final Fantasy 7"), "Cover matching: Roman numerals")
        check(ThumbnailService.key("Mega Man X") != ThumbnailService.key("Mega Man 10"), "Cover matching: X stays X")
        check(ArtworkRegistry.all.map { $0.id } == ["libretro", "launchbox", "hasheous", "steamgriddb"], "Artwork providers registered")
        let defaults = DefaultConfig.make()
        check(!defaults.covers.sources.contains("screenscraper") && defaults.covers.sources.contains("launchbox"), "Cover sources without ScreenScraper")
        check(defaults.systems.filter { $0.enabled }.allSatisfy { $0.launchBoxPlatform != nil }, "LaunchBox platform for every system")
        let coverGame = Game(id: "x", url: base, title: "T", fileName: "T.nes", stem: "T", systemId: "nes", size: 0, baseDir: base)
        check(ManualCover.file(for: coverGame) == ManualCover.file(for: coverGame)
              && ManualCover.file(for: coverGame) != ManualCover.file(for: Game(id: "y", url: base, title: "T", fileName: "U.nes", stem: "U", systemId: "nes", size: 0, baseDir: base)),
              "Manual cover file name is stable and per game")

        // 6b. Cover search, arcade names, top list
        check(ThumbnailService.key("Legend of Zelda, The - A Link to the Past (USA)") == ThumbnailService.key("The Legend of Zelda: A Link to the Past"),
              "Cover matching ignores region, articles and punctuation")
        check(ThumbnailService.repoName("Sony - PlayStation 2") == "Sony_-_PlayStation_2", "Archive name for covers")
        let dat = "<game name=\"sf2\" cloneof=\"x\">\n\t\t<description>Street Fighter II - The World Warrior (World 910522)</description>"
        check(ArcadeNames.parse(dat)["sf2"] == "Street Fighter II - The World Warrior (World 910522)", "Arcade short names are translated")
        check(TopGames.all.count == 100 && Set(TopGames.all.map(\.rank)) == Set(1...100), "Top list: 100 unique ranks")
        check(TopGames.all.allSatisfy { entry in config.systems.contains { $0.id == entry.system } }, "Top list: all systems known")
        let fake = Game(id: "f", url: base, title: "Super Metroid", fileName: "Super Metroid (USA).sfc", stem: "Super Metroid (USA)",
                        systemId: "snes", size: 1, baseDir: base)
        check(TopGames.owned(in: ["snes": [fake]])[3]?.id == "f", "Top list recognizes games from the collection")

        // 6c. Skins, shaders, trivia
        check(SkinCatalog.builtIn.count == BuiltInSkins.json.count && SkinCatalog.builtIn.count >= 5, "Eingebaute Skins lesbar (\(SkinCatalog.builtIn.count))")
        check(Set(SkinCatalog.builtIn.map(\.id)).count == SkinCatalog.builtIn.count, "Skin-IDs eindeutig")
        let custom = ##"{"id":"t","name":"Test","colors":{"page":"#101010","card":{"light":"#FFFFFF","dark":"#000000"},"secondaryText":"#777777","accent":"#FF0000"}}"##
        check((try? JSONDecoder().decode(Skin.self, from: Data(custom.utf8)))?.colors.card.dark == "#000000", "Custom skin file (short and long color form)")
        check(Set(ShaderPreset.all.map(\.id)).count == ShaderPreset.all.count, "Shader-IDs eindeutig")
        check(config.systems.allSatisfy { ShaderPreset.find(config.shaderID(for: $0)) != nil }, "Every system has a valid shader")
        let article = "Intro.\n== Development ==\nThe game was developed in only nine months by a small team in Kyoto and was delayed several times. More followed.\n== Reception ==\nThe game received generally positive reviews from critics, who praised its graphics and sound.\n== External links ==\nNothing here, this is a long sentence without any meaning for facts here at all."
        let stories = MetadataService.extractStories(from: article)
        check(stories.count == 1 && stories[0].topic == "Making of" && stories[0].text.hasPrefix("The game was"),
              "Backstory: telling sentences only, routine ones dropped", "\(stories)")
        let curated: [NewsItem] = NewsService.curate([
            NewsItem(title: "Black Friday deals on retro handhelds", link: "a", date: Date(), summary: "", body: "", sourceId: "x", sourceName: "X", category: "retro"),
            NewsItem(title: "Lost prototype found", link: "b", date: Date(), summary: "", body: "", sourceId: "y", sourceName: "Y", category: "history"),
            NewsItem(title: "Lost Prototype Found!", link: "c", date: Date(), summary: "", body: "", sourceId: "z", sourceName: "Z", category: "history"),
        ])
        check(curated.count == 1 && curated[0].link != "a", "News: deals and duplicate stories dropped", "\(curated.map(\.link))")
        check(SpeedrunService.format(4521.25) == "1:15:21.250" && SpeedrunService.format(83) == "1:23", "Speedrun-Zeiten formatiert")

        // 6d. Themes with their own layout
        let layouts = Set(SkinCatalog.builtIn.map(\.themeLayout))
        check(layouts == Set(ThemeLayout.allCases), "Themes cover all layouts", "\(layouts)")
        check(Set(SkinCatalog.builtIn.map(\.id)).isSuperset(of: ["classic", "showcase", "tv", "vaporwave", "midnight", "darkmeta", "glas", "steam", "steam-bigpicture"]),
              "Themes: Classic, Showcase, TV, Vaporwave, Midnight, Darkmeta, Glass, Steam, Big Picture, LayLow", "\(SkinCatalog.builtIn.map(\.id))")
        check(SkinCatalog.builtIn.first { $0.id == "vaporwave" }?.themeEffect == .vaporwave, "Vaporwave with its own background")
        let darkmeta: Skin? = SkinCatalog.builtIn.first { $0.id == "darkmeta" }
        let darkmetaOK: Bool = darkmeta?.themeEffect == ThemeEffect.meta && darkmeta?.headlineFont == "helvetica"
        check(darkmetaOK, "Darkmeta: plain background and bold Helvetica")
        check(NSFont(name: "HelveticaNeue-Bold", size: 20) != nil, "Font Helvetica Neue Bold available")
        let glas: Skin? = SkinCatalog.builtIn.first { $0.id == "glas" }
        check(glas?.themeEffect == ThemeEffect.frost && glas?.colorScheme == ColorScheme.light, "Glas: helles Glas-Theme")
        check(SkinCatalog.builtIn.first { $0.id == "steam" }?.themeEffect == ThemeEffect.steam, "Steam theme")
        check(SkinCatalog.builtIn.first { $0.id == "steam-bigpicture" }?.themeLayout == ThemeLayout.tv, "Steam Big Picture uses the TV layout")
        check(Set(SkinCatalog.builtIn.filter { $0.themeEffect == ThemeEffect.laylow }.map(\.id)) == ["laylow", "laylow-v2", "laylow-v3"], "LayLow themes (original + v2 + v3)")
        let v2 = SkinCatalog.builtIn.first { $0.id == "laylow-v2" }
        let v1 = SkinCatalog.builtIn.first { $0.id == "laylow" }
        check(v2?.boxes3D == true && v2?.heroStage == "box" && v2?.headlineFont == "futura" && v1?.boxes3D == nil && v1?.headlineFont == nil,
              "LayLow v2: 3D boxes, box header, Futura – original LayLow unchanged")
        let v3 = SkinCatalog.builtIn.first { $0.id == "laylow-v3" }
        check(v3?.calm == true && v3?.boxes3D == true && v3?.colors.accent2 == v3?.colors.accent, "LayLow v3: calm, single hue")
        // RetroAchievements: hashing like rcheevos, title matching
        var nes = Data([0x4E, 0x45, 0x53, 0x1A] + [UInt8](repeating: 0, count: 12) + [1, 2, 3])
        check(AchievementService.hashROM(&nes, system: "nes") == AchievementService.md5(Data([1, 2, 3])), "RA: NES hash skips the iNES header")
        let v64 = AchievementService.n64BigEndian(Data([0x37, 0x80, 0x40, 0x12]))
        check(v64 == Data([0x80, 0x37, 0x12, 0x40]), "RA: N64 .v64 is byte-swapped to big endian")
        check(AchievementService.normalize("Legend of Zelda, The: A Link to the Past (USA) [!]") == AchievementService.normalize("The Legend of Zelda - A Link to the Past"),
              "RA: title matching ignores article, region and punctuation")
        check(AchievementService.retroArchLines().first?.hasPrefix("cheevos_enable") == true, "RA: RetroArch lines")
        let sample: CGImage? = GalleryService.testPattern(width: 180, height: 120)
        let hashA: UInt64? = sample.flatMap { GalleryService.pngData($0) }.flatMap { GalleryService.dHash($0) }
        let hashB: UInt64? = sample.flatMap { GalleryService.pngData($0, jpeg: true) }.flatMap { GalleryService.dHash($0) }
        check(hashA != nil && hashB != nil && GalleryService.hamming(hashA ?? 0, hashB ?? 1) <= 6, "Images: duplicates detected via image hash", "\(String(describing: hashA)) \(String(describing: hashB))")

        // ROM languages
        let langA: [String] = RomLanguage.detect("Super Mario Kart (Germany)")
        let langB: [String] = RomLanguage.detect("Zelda (Europe) (En,Fr,De)")
        let langC: [String] = RomLanguage.detect("Chrono Trigger (U) [T+Ger1.0]")
        let langD: [String] = RomLanguage.detect("Pokemon Red (UE) [!]")
        check(langA == ["de"] && langB == ["en", "fr", "de"] && langC == ["de"] && langD == ["en"],
              "ROM languages detected", "\(langA) \(langB) \(langC) \(langD)")
        let romBase = URL(fileURLWithPath: "/tmp/x")
        func rom(_ stem: String) -> Game {
            Game(id: "/tmp/x/" + stem, url: romBase, title: LibraryScanner.cleanTitle(stem), fileName: stem + ".sfc", stem: stem,
                 systemId: "snes", size: 1, baseDir: romBase)
        }
        let grouped = GroupedLibrary.build(["snes": [rom("Mario Kart (USA)"), rom("Mario Kart (Germany)"), rom("Mario Kart (USA) (Beta)"),
                                                     rom("Final Fantasy (Japan) (Disc 1)"), rom("Final Fantasy (Japan) (Disc 2)")]])
        check(grouped.games["snes"]?.count == 3 && grouped.files.values.contains { $0.count == 3 },
              "ROM versions merged, discs kept separate", "\(grouped.games["snes"]?.map(\.stem) ?? [])")
        let cheatTitles: [String] = ["Infinite Lives", "Start on Level 5", "Max Money", "Master Code"]
        let cheatKinds: [CheatCategory] = cheatTitles.map { CheatCategory.of($0) }
        check(cheatKinds == [CheatCategory.health, CheatCategory.progress, CheatCategory.money, CheatCategory.master], "Cheats: categories", "\(cheatKinds)")

        // 6e. Retronews
        check(HTMLText.largerImage("https://images.timeextension.com/abc/small.jpg") == "https://images.timeextension.com/abc/large.jpg"
              && HTMLText.largerImage("https://x.com/wp-content/uploads/a-300x200.jpg") == "https://x.com/wp-content/uploads/a.jpg"
              && HTMLText.largerImage("https://blogger.googleusercontent.com/img/b/R29v/s72-c/pic.png") == "https://blogger.googleusercontent.com/img/b/R29v/s1600/pic.png"
              && HTMLText.largerImage("https://s.ghost.io/content/images/size/w600/2026/12/a.jpg") == "https://s.ghost.io/content/images/2026/12/a.jpg",
              "Retro news: larger image version")
        let html = ##"<p><img src="https://a.de/wp-content/uploads/bild-1024x576.jpg" width="1024"><img src="https://vg08.met.vgwort.de/na/abc" width="1" height="1"><img data-src="x" src="https://a.de/b.png"></p><iframe src="https://www.youtube.com/embed/dQw4w9WgXcQ?feature=oembed"></iframe><a href="https://vimeo.com/123456789">Video</a>"##
        let mediaImages: [String] = HTMLText.contentImages(html)
        let mediaVideos: [String] = HTMLText.videos(html)
        check(mediaImages == ["https://a.de/wp-content/uploads/bild.jpg", "https://a.de/b.png"] && mediaVideos == ["yt:dQw4w9WgXcQ", "vimeo:123456789"],
              "Retro news: images without tracking pixels, videos detected", "\(mediaImages) \(mediaVideos)")
        check(HomeSectionOrder.entries("news,-recent,unbekannt").map { "\($0.visible ? "" : "-")\($0.section.rawValue)" }.prefix(3) == ["news", "-recent", "favorites"]
              && HomeSectionOrder.entries("").count == HomeSection.allCases.count, "Home sections: order and hiding")
        let newsOrder: [String] = PageSectionOrder.visible(.news, "latest,-top,quatsch")
        let detailAll: Int = PageSectionOrder.entries(.detail, "").count
        check(newsOrder == ["latest", "deepcuts", "homebrew"] && detailAll == SectionPage.detail.sections.count
              && SectionPage.allCases.allSatisfy { !$0.sections.isEmpty }, "Page sections: order and hiding", "\(newsOrder)")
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
        check(entries.count == 2, "RSS: entries parsed", "\(entries.count)")
        if entries.count == 2 {
            check(entries[0].title == "Zelda & Link’s Rückkehr", "RSS: entities in title", entries[0].title)
            check(entries[0].image == "https://img/large.jpg" && entries[1].image == "https://img/inline.jpg", "RSS: images from media:content and <img>",
                  "\(entries.map(\.image))")
            check(entries[0].summary == "Erster Absatz.", "RSS: HTML entfernt", entries[0].summary)
            check(entries[0].author == "Bob" && entries[0].date != nil && entries[1].date != nil, "RSS: author and date")
        }
        let atom = """
        <feed xmlns="http://www.w3.org/2005/Atom"><title>A</title><entry><title>Atom entry</title>
        <link rel="alternate" href="https://example.com/atom"/><updated>2026-12-01T10:00:00Z</updated><summary>Kurz</summary></entry></feed>
        """
        let atomEntries = FeedParser.parse(Data(atom.utf8))
        check(atomEntries.first?.link == "https://example.com/atom" && atomEntries.first?.date != nil, "Atom feeds are parsed")
        check((config.news?.feeds.count ?? 0) >= 4 && config.news?.feeds.allSatisfy({ $0.url.hasPrefix("https://") }) == true, "News-Quellen konfiguriert")

        // 6f. HD-Texturen
        let catalog = TextureCatalog.builtIn
        check(catalog.packs.count >= 10, "Texturkatalog lesbar (\(catalog.packs.count) Pakete)")
        check(catalog.packs.allSatisfy { pack in catalog.emulators[pack.emulator]?.systems.contains(pack.system) == true },
              "Every pack matches its emulator")
        check(catalog.packs.allSatisfy { pack in config.systems.contains { $0.id == pack.system } && !pack.ids.isEmpty && pack.download.hasPrefix("https://") },
              "Packs: system known, IDs and download present")
        check(catalog.emulators.values.allSatisfy { target in target.systems.allSatisfy { id in config.systems.first { $0.id == id }?.emulator == target.emulator } },
              "Texture targets match the default emulators")
        func testGame(_ title: String, _ system: String, _ file: String) -> Game {
            Game(id: file, url: base.appendingPathComponent(file), title: title, fileName: file, stem: file, systemId: system, size: 1, baseDir: base)
        }
        check(catalog.packs(for: testGame("WipEout Fusion", "ps2", "WipEout Fusion (Europe).iso")).map(\.id) == ["wipeout-fusion"], "Pack is matched by title")
        check(catalog.packs(for: testGame("Metal Gear Solid 2 - Sons of Liberty", "ps2", "x.iso")).isEmpty, "Wrong game gets no pack")
        check(catalog.packs(for: testGame("Super Mario 64", "nds", "x.nds")).isEmpty, "Wrong system gets no pack")
        check(GameIdentifier.playStationSerial(fromSystemCNF: "BOOT2 = cdrom0:\\SLUS_204.62;1\r\nVER = 1.00\r\n") == "SLUS-20462", "PS2 serial from SYSTEM.CNF")
        check(GameIdentifier.pspSerial(fromUMDData: "ULUS-10509|0001|G") == "ULUS10509", "PSP ID from UMD_DATA.BIN")
        check(GameIdentifier.region(fromFileName: "WipEout Fusion (Europe) (En,Fr,De).iso") == "Europe"
              && GameIdentifier.region(fromFileName: "Tekken 6 (USA).iso") == "USA"
              && GameIdentifier.region(fromFileName: "Among Us.iso") == nil, "Region from the file name")
        if let fusion = catalog.packs.first(where: { $0.id == "wipeout-fusion" }) {
            let europe = testGame("WipEout Fusion", "ps2", "WipEout Fusion (Europe).iso")
            check(GameIdentifier.resolve(pack: fusion, game: europe, detected: "SLUS-20462").primary == "SLUS-20462", "ID read from disc beats file name")
            check(GameIdentifier.resolve(pack: fusion, game: europe, detected: nil).primary == "SCES-50005", "Region from file name picks the ID")
            let unknown = GameIdentifier.resolve(pack: fusion, game: testGame("WipEout Fusion", "ps2", "wf.chd"), detected: nil)
            check(unknown.primary == "SLUS-20462" && unknown.alsoLink == ["SCES-50005"], "Unclear version: all regions set up")

            // Build a small ISO 9660 image with SYSTEM.CNF and read it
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
            check(GameIdentifier.serial(for: isoGame) == "SCES-50005", "Serial straight from the ISO image", "\(GameIdentifier.serial(for: isoGame) ?? "nil")")

            // End to end without network: extract a zip like GitHub's (wrapper folder, README) and place it correctly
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
                      "Second region linked instead of stored twice")
                check(fm.fileExists(atPath: TextureService.markerURL(fusion, in: folder).path), "Installation is detected")
                let leftovers = (try? fm.contentsOfDirectory(atPath: texRoot.path))?.filter { $0.hasPrefix(".retrolauncher-work") } ?? []
                check(leftovers.isEmpty && !fm.fileExists(atPath: folder.appendingPathComponent("README.md").path), "Cleaned up, no repo files copied")
                _ = try TextureService.installArchive(zip, pack: fusion, root: texRoot, resolution: unknown)
                check(fm.fileExists(atPath: png.path), "Reinstall overwrites cleanly")
            } catch {
                check(false, "Zip-Paket installieren", error.localizedDescription)
            }
        }
        // PSP pack as .tar.gz with textures.ini in a subfolder
        if let pure = catalog.packs.first(where: { $0.id == "wipeout-pure" }) {
            let src = base.appendingPathComponent("tarsrc/Pack/inner")
            try? fm.createDirectory(at: src.appendingPathComponent("font"), withIntermediateDirectories: true)
            fm.createFile(atPath: src.appendingPathComponent("textures.ini").path, contents: Data("[options]\n".utf8))
            fm.createFile(atPath: src.appendingPathComponent("font/a.png").path, contents: Data([9]))
            // Folder without write permission in the archive (like Windows 7z) – must still be movable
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
                      && folder.lastPathComponent == "UCES00001", "tar.gz extracted, textures.ini sits directly in the ID folder", folder.path)
            } catch {
                check(false, "tar.gz-Paket installieren", error.localizedDescription)
            }
        }
        let texOnly = base.appendingPathComponent("nurTexturen")
        try? fm.createDirectory(at: texOnly.appendingPathComponent("Mupen64plus/hires_texture/SUPER MARIO 64"), withIntermediateDirectories: true)
        fm.createFile(atPath: texOnly.appendingPathComponent("Mupen64plus/hires_texture/SUPER MARIO 64/a.png").path, contents: Data([1]))
        fm.createFile(atPath: texOnly.appendingPathComponent("Lies mich.txt").path, contents: Data([1]))
        try? fm.createDirectory(at: texOnly.appendingPathComponent("nds"), withIntermediateDirectories: true)
        check(!LaunchPlanner.containsBIOS(texOnly.path), "Textures and empty system folders don’t count as BIOS")
        fm.createFile(atPath: texOnly.appendingPathComponent("nds/bios7.bin").path, contents: Data([1]))
        check(LaunchPlanner.containsBIOS(texOnly.path), "BIOS file in system folder is detected")
        let mfPage = #"<a class="input popsok" aria-label="Download file" href="https://download2280.mediafire.com/abc123/fuxwb/replacements.7z" id="downloadButton">"#
        check(TextureService.mediafireLink(in: mfPage) == "https://download2280.mediafire.com/abc123/fuxwb/replacements.7z", "MediaFire download link is found")
        check(catalog.packs(for: testGame("Grand Theft Auto - San Andreas", "ps2", "Grand Theft Auto - San Andreas (USA).iso")).map(\.id) == ["gta-sa-hd"],
              "GTA San Andreas bekommt sein HD-Paket")
        check(TextureService.iniValue("[Graphics]\nReplaceTextures = True\n[Other]\nReplaceTextures = False\n", section: "Graphics", key: "ReplaceTextures") == "True",
              "INI values are read")

        // 6g. Homebrew
        let hb = ##"{"results":3,"page_total":2,"page_current":1,"entries":[{"slug":"speed-kidd","title":"SPEED KIDD","platform":"GBC","typetag":"game","developer":{"name":"Studio 77"},"files":[{"filename":"speed-kidd.gbc","playable":true,"default":true}],"screenshots":["title.png"],"basepath":"database-gb","baserepo":"https://github.com/gbdev/database","date":"2025-12-25"},{"slug":"annalog","title":"Annalog","platform":"NES","typetag":"game","developer":[{"name":"mdsteele"}],"files":[{"filename":"annalog.nes","playable":true},{"filename":"annalog-manual.pdf","type":"manual","playable":false}],"screenshots":[],"gameLicense":"GPL-3.0-or-later","website":["https://mdsteele.games/annalog/"],"baserepo":"https://github.com/nesdev-org/homebrew-db"},{"slug":"tool","title":"Tool","platform":"GB","typetag":"tool","files":[],"baserepo":"https://github.com/gbdev/database"}]}"##
        let parsed = HomebrewService.parse(Data(hb.utf8))
        check(parsed.pages == 2 && parsed.games.map(\.slug) == ["speed-kidd", "annalog"], "Homebrew catalog is parsed (games only)", "\(parsed.games.map(\.slug))")
        check(parsed.games.first?.fileURL("speed-kidd.gbc")?.absoluteString == "https://raw.githubusercontent.com/gbdev/database/master/entries/speed-kidd/speed-kidd.gbc",
              "Homebrew-Download-Adresse")
        check(parsed.games.last?.developer == "mdsteele" && parsed.games.last?.license == "GPL-3.0-or-later" && parsed.games.last?.file == "annalog.nes",
              "Homebrew: developer, license, game file")
        check(config.homebrew?.highlights.isEmpty == false && config.news?.feeds.contains { $0.category == "homebrew" } == true, "Homebrew highlights and news configured")

        // 7. Process monitoring
        let ok = Process(); ok.executableURL = URL(fileURLWithPath: "/usr/bin/true")
        let bad = Process(); bad.executableURL = URL(fileURLWithPath: "/usr/bin/false")
        try? ok.run(); try? bad.run(); ok.waitUntilExit(); bad.waitUntilExit()
        check(ok.terminationStatus == 0 && bad.terminationStatus != 0, "Exit codes of child processes are detected")

        // Monochrome logos: red area with white text on white → red becomes ink, white transparent, edges trimmed
        do {
            let space = CGColorSpaceCreateDeviceRGB()
            if let ctx = CGContext(data: nil, width: 100, height: 60, bitsPerComponent: 8, bytesPerRow: 400, space: space,
                                   bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
                ctx.setFillColor(red: 1, green: 1, blue: 1, alpha: 1); ctx.fill(CGRect(x: 0, y: 0, width: 100, height: 60))
                ctx.setFillColor(red: 0.85, green: 0.1, blue: 0.1, alpha: 1); ctx.fill(CGRect(x: 20, y: 10, width: 60, height: 40))
                ctx.setFillColor(red: 1, green: 1, blue: 1, alpha: 1); ctx.fill(CGRect(x: 40, y: 25, width: 20, height: 10))
                let mono = ctx.makeImage().flatMap { LogoProcessor.monochrome($0) }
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
                check(ok, "Logos are turned monochrome and cut out")
                // Tightly cropped logo: black text touches the corner, transparent background
                if let tight = CGContext(data: nil, width: 80, height: 20, bitsPerComponent: 8, bytesPerRow: 320, space: space,
                                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
                    tight.clear(CGRect(x: 0, y: 0, width: 80, height: 20))
                    tight.setFillColor(red: 0, green: 0, blue: 0, alpha: 1)
                    tight.fill(CGRect(x: 0, y: 0, width: 6, height: 20)); tight.fill(CGRect(x: 30, y: 4, width: 10, height: 12))
                    check(tight.makeImage().flatMap { LogoProcessor.monochrome($0) } != nil, "Tightly cropped logos are detected")
                }
            }
        }


        // First click into inactive windows (status button, game bar)
        MainActor.assumeIsolated {
            let host = NSHostingView(rootView: Text("Test"))
            let before = host.acceptsFirstMouse(for: nil)
            FirstMouse.patch(type(of: host))
            check(host.acceptsFirstMouse(for: nil), "Erster Klick wirkt in SwiftUI-Fenstern", "vorher: \(before)")
            let plain = NSView()
            FirstMouse.patch(NSView.self)
            check(!plain.acceptsFirstMouse(for: nil), "AppKit views stay unchanged")
        }

        // Read cheats (libretro format) and write them with a selection
        let cht = "cheats = 2\n\ncheat0_desc = \"Unendlich Leben\"\ncheat0_code = \"7E0DBE:63\"\ncheat0_enable = false\n\ncheat1_desc = \"Mond-Sprung\"\ncheat1_code = \"ABCD\"\n"
        if let parsed = CheatFile.parse(cht) {
            check(parsed.cheats.map(\.title) == ["Unendlich Leben", "Mond-Sprung"], "Cheat file is parsed")
            let rendered = parsed.render(enabled: [1])
            let again = CheatFile.parse(rendered)
            check(rendered.contains("cheat0_enable = false") && rendered.contains("cheat1_enable = true") && again?.entries.count == 2,
                  "Cheat selection is written for RetroArch")
            // Launch file: chosen cheat first, joined codes split (Mesen ignores "A+B")
            let multi = CheatFile.parse("cheats = 2\n\ncheat0_desc = \"A\"\ncheat0_code = \"AAAA\"\n\ncheat1_desc = \"B\"\ncheat1_code = \"SXIOPO+GZIOPO\"\n")
            if let multi {
                let (text, layout) = multi.renderForLaunch(first: [1])
                let loaded = CheatFile.parse(text)
                check(layout.positions[1] == [0, 1] && layout.positions[0] == [2] && layout.total == 3 && loaded?.entries.count == 3
                      && text.contains("cheat0_code = \"SXIOPO\"") && text.contains("cheat1_code = \"GZIOPO\""),
                      "Cheats: chosen first, joined codes split for RetroArch", text)
            }
        } else {
            check(false, "Cheat file is parsed")
        }
        check(CheatService.cheatFileNames(for: URL(fileURLWithPath: "/r/Super Mario Bros. (World).zip")) == ["Super Mario Bros. (World).cht", "Super Mario Bros.cht"]
              && CheatService.cheatFileNames(for: URL(fileURLWithPath: "/r/Contra (USA).nes")) == ["Contra (USA).cht"],
              "Cheats: file name as RetroArch builds it (titles with a dot)")
        check(CheatService.match(stem: "Super Test (Europe)", in: ["Super Test (USA)", "Other (USA)"]) == ["Super Test (USA)"],
              "Cheats are found for other regions too")
        if let ra = config.emulators["retroarch"] {
            check(CheatService.coreNames(core: "snes9x", emulator: ra).contains("Snes9x"), "Core names for the cheat folder known")
        }

        // Saves: detect file suffixes
        check(SaveStateService.suffix(of: "Mario (USA).srm") == "srm" && SaveStateService.suffix(of: "Mario (USA).state3") == "state3"
              && SaveStateService.suffix(of: "Mario.state.auto") == "state.auto" && SaveStateService.suffix(of: "Mario.zip") == nil,
              "Save files are detected")

        // BIOS check: MD5 and status
        let biosDir = base.appendingPathComponent("bios-check/gba", isDirectory: true)
        try? fm.createDirectory(at: biosDir, withIntermediateDirectories: true)
        try? Data("abc".utf8).write(to: biosDir.appendingPathComponent("gba_bios.bin"))
        check(BiosCheck.md5(of: biosDir.appendingPathComponent("gba_bios.bin")) == "900150983cd24fb0d6963f7d28e17f72", "BIOS: MD5 is computed")
        let biosFiles = BiosCheck.index([biosDir.deletingLastPathComponent().path])
        let gbaGroup = BiosCheck.groups.first { $0.system == "gba" }!
        let psxGroup = BiosCheck.groups.first { $0.system == "psx" }!
        check(BiosCheck.status(of: gbaGroup, files: biosFiles) == .unknownVersion("gba_bios.bin")
              && BiosCheck.status(of: psxGroup, files: biosFiles) == .missing, "BIOS: wrong checksum and missing file are reported")
        check(BiosCheck.groups.allSatisfy { g in g.options.allSatisfy { $0.md5.count == 32 } && config.systems.contains { $0.id == g.system } },
              "BIOS: known checksums belong to configured systems")

        // Import from ES-DE: gamelist.xml
        let gamelist = """
        <?xml version="1.0"?><gameList><game><path>./Super Test (USA).sfc</path><name>Super Test</name><favorite>true</favorite>
        <playcount>3</playcount><lastplayed>20250102T101500</lastplayed></game><game><path>./Other.sfc</path><name>Other</name></game></gameList>
        """
        let imported = ImportService.GamelistParser.parse(Data(gamelist.utf8))
        check(imported.count == 1 && imported[0].fileName == "Super Test (USA).sfc" && imported[0].favorite && imported[0].playCount == 3
              && imported[0].lastPlayed != nil, "Import: ES-DE gamelist is parsed", "\(imported)")

        check(config.systems.allSatisfy { BoxForm.form(for: $0.id).depthFactor > 0.05 && BoxForm.form(for: $0.id).chamferFactor < 0.05 },
              "3D box: every system has a case form")
        check(BoxForm.form(for: "ps2") == .keepCase && BoxForm.form(for: "psx") == .jewel && BoxForm.form(for: "snes") == .cardboard
              && BoxForm.form(for: "megadrive") == .clamshell && BoxForm.form(for: "nds") == .smallCase, "3D box: case forms per system")

        // Package 7: ScummVM, BIOS-free launch, new emulators
        let scummRoot = base.appendingPathComponent("p7/ScummVM")
        for file in ["Monkey Island/MONKEY.000", "LucasArts/Loom/LOOM.LFL", "LucasArts/Loom/Extras/readme.txt", "dott.scummvm"] {
            let url = scummRoot.appendingPathComponent(file)
            try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            fm.createFile(atPath: url.path, contents: Data("tentacle\n".utf8))
        }
        let scummScan = LibraryScanner.scan(folders: [scummRoot.deletingLastPathComponent().path], systems: config.systems, ignoreFolders: config.ignoreFolders)
        let scummNames = (scummScan.games["scummvm"] ?? []).map(\.fileName).sorted()
        check(scummNames == ["Loom", "Monkey Island", "dott.scummvm"], "ScummVM: game folders and .scummvm files are games", "\(scummNames)")
        let detectOut = """
        GameID                         Description                                                Full Path
        ------------------------------ ---------------------------------------------------------- ---------
        scumm:monkey                   The Secret of Monkey Island (CD/DOS/English)               /x
        """
        let scummParsed = ScummVMDetect.parse(detectOut)
        check(scummParsed?.id == "scumm:monkey" && scummParsed?.title == "The Secret of Monkey Island (CD/DOS/English)"
              && ScummVMDetect.plainId("scumm:monkey") == "monkey", "ScummVM: detection table is read", "\(String(describing: scummParsed))")
        if let dott = scummScan.games["scummvm"]?.first(where: { $0.fileName == "dott.scummvm" }) {
            let target = ScummVMDetect.target(for: dott)
            check(target.id == "tentacle" && URL(fileURLWithPath: target.dir).resolvingSymlinksInPath().path == scummRoot.resolvingSymlinksInPath().path, "ScummVM: .scummvm file gives the game ID", "\(target)")
        }
        check(config.emulators["scummvm"] != nil && config.emulators["flycast"] != nil && config.emulators["vita3k"] != nil
              && config.systems.contains { $0.id == "scummvm" && $0.gameFolders == true } && config.systems.contains { $0.id == "vita" },
              "New emulators: ScummVM, Flycast, Vita3K")
        var noBios = config
        noBios.biosDir = base.appendingPathComponent("p7/empty-bios").path
        noBios.libraryFolders = []
        if let psx = noBios.systems.first(where: { $0.id == "psx" }), let saturn = noBios.systems.first(where: { $0.id == "saturn" }),
           let ps2 = noBios.systems.first(where: { $0.id == "ps2" }) {
            let a = BiosFallback.adjust(psx, config: noBios)
            let b = BiosFallback.adjust(saturn, config: noBios)
            check(a.system.core == "pcsx_rearmed" && a.system.bios == nil && a.note != nil
                  && b.system.core == "yabasanshiro" && BiosFallback.adjust(ps2, config: noBios).note == nil,
                  "Without BIOS: PS1/Saturn start with built-in replacement, PS2 unchanged", "\(a.system.core ?? "-") \(b.system.core ?? "-")")
            let biosDir = base.appendingPathComponent("p7/bios")
            try? fm.createDirectory(at: biosDir, withIntermediateDirectories: true)
            fm.createFile(atPath: biosDir.appendingPathComponent("scph5501.bin").path, contents: Data(count: 8))
            noBios.biosDir = biosDir.path
            check(BiosFallback.adjust(psx, config: noBios).system.core == psx.core, "With own BIOS: configured core stays")
        }
        check(BiosFallback.extraCores(for: config.systems).contains("pcsx_rearmed"), "Fallback cores are installed with the rest")
        if let scumm = config.systems.first(where: { $0.id == "scummvm" }), let loom = scummScan.games["scummvm"]?.first(where: { $0.fileName == "Loom" }) {
            var scummConfig = config
            scummConfig.emulators["scummvm"]?.path = "/bin/echo"
            if let plan = try? LaunchPlanner.plan(game: loom, system: scumm, config: scummConfig) {
                check(plan.arguments.last == "--auto-detect" && plan.arguments.first?.hasPrefix("--path=") == true && plan.arguments.count == 2,
                      "ScummVM: game folder via --path, target last", "\(plan.arguments)")
            } else {
                check(false, "ScummVM: launch plan")
            }
        }

        // Free adventures
        let advCatalog = FreeAdventure.catalog
        check(Set(advCatalog.map { $0.id }).count == advCatalog.count && advCatalog.allSatisfy { !$0.variants.isEmpty && $0.scummId.contains(":") },
              "Free adventures: catalog complete (\(advCatalog.count) games)")
        let draUrl = FreeAdventures.url(FreeAdventures.base, "Drascula_ The Vampire Strikes Back/drascula-1.0.zip")?.absoluteString ?? ""
        check(draUrl == "https://downloads.scummvm.org/frs/extras/Drascula_%20The%20Vampire%20Strikes%20Back/drascula-1.0.zip",
              "Free adventures: download address", draUrl)
        let kinds = Set(advCatalog.map { $0.kind })
        check(kinds == Set(FreeAdventure.Kind.allCases) && advCatalog.filter { $0.kind == .demo }.allSatisfy { !$0.launchById && $0.folderName.hasSuffix("(Demo)") },
              "Free adventures: classics, indie games and demos")
        let demoUrls = FreeAdventures.urls(for: "/frs/demos/scumm/ft-dos-demo-en.zip").map { $0.absoluteString }
        check(demoUrls == ["https://downloads.scummvm.org/frs/demos/scumm/ft-dos-demo-en.zip",
                           "https://downloads.sourceforge.net/project/scummvm/demos/scumm/ft-dos-demo-en.zip"],
              "Free adventures: demo download addresses", "\(demoUrls)")
        check(LibraryScanner.cleanTitle("Full Throttle (Demo)") == "Full Throttle", "Demo folders keep the real title")
        let yaml = """
        -
            category: games
            game_id: lure:lure
            url: 'Lure of the Temptress/lure-de-1.2.zip'
        -
            game_id: sky:sky
            url: "Beneath a Steel Sky/bass-cd-1.2.zip"
        """
        let paths = FreeAdventures.catalogPaths(yaml)
        check(paths["lure:lure"] == ["Lure of the Temptress/lure-de-1.2.zip"] && paths["sky:sky"]?.count == 1,
              "Free adventures: ScummVM download list is read", "\(paths)")

        let rbXML = """
        <gameList><game><path>./oldtowers.bin</path><name>Old Towers</name><desc>Climb &amp; collect.</desc>
        <image>./oldtowers.png</image><releasedate>20180000T000000</releasedate><developer>RetroSouls</developer></game>
        <game><path>./ultimatetetris.bin</path><name>Ultimate Tetris</name></game>
        <game><path>./bucket.smc</path><name>Bucket</name><releasedate>00000000T000000</releasedate><developer>HOMEBREW ROM</developer></game></gameList>
        """
        let rbMD = Retrobrews.parse(rbXML, repo: "md-games", allowed: ["oldtowers"])
        check(rbMD.count == 1 && rbMD[0].title == "Old Towers" && rbMD[0].year == "2018" && rbMD[0].summary == "Climb & collect."
              && rbMD[0].shot == "oldtowers.png" && rbMD[0].systemId == "megadrive",
              "Retrobrews: list read, only curated games", "\(rbMD)")
        let rbSN = Retrobrews.parse(rbXML, repo: "snes-games", allowed: ["bucket"])
        check(rbSN.first?.developer == nil && rbSN.first?.year == nil && rbSN.first?.platform == "SNES", "Retrobrews: placeholders dropped")
        check(Retrobrews.curated.allSatisfy { !$0.stems.contains("ultimatetetris") && !$0.stems.contains("dkarcade2600") },
              "Retrobrews: no ports of other companies' games")
        let mixed = "Historia / Story\n\nEn la selva vive Cheril, una chica sencilla y normal como todas las demás chicas de su edad.\n\ncart 201501051550470\n\nIn the jungle lives Cheril, a common girl, just like every other girl of her age. She eats coconuts and hunts panthers with her bare teeth."
        let cleaned = ArchiveGames.englishOnly(mixed)
        check(cleaned == "In the jungle lives Cheril, a common girl, just like every other girl of her age. She eats coconuts and hunts panthers with her bare teeth.",
              "Internet Archive: only the English half of two-language texts", cleaned)

        // Package 8: DOS & eXo
        dosTests(base: base, config: config) { condition, name, detail in check(condition, name, detail) }

        // Foundation 2026: storage, theme format, catalogs, router
        foundationTests(base: base) { condition, name, detail in check(condition, name, detail) }

        // 6.21: Settings → Updates (versions, rollback, cores, lists, release notes), GameCube homebrew
        updateTests(base: base, config: config) { condition, name, detail in check(condition, name, detail) }

        // Task 10: first start – where the setup looks
        setupTests(base: base, config: config) { condition, name, detail in check(condition, name, detail) }

        print(failures == 0 ? "All tests passed." : "\(failures) test(s) failed.")
        return failures == 0 ? 0 : 1
    }
}
