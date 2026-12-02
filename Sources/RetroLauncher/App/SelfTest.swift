import Foundation

/// `RetroLauncher --selftest` – prüft Konfiguration, Systemerkennung, Startaufrufe, INI-Patcher und Hilfsfunktionen ohne GUI.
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
        print("RetroLauncher Selbsttest")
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
                check(content.contains("video_fullscreen = \"false\"") && content.contains("video_window_show_decorations = \"false\"")
                      && content.contains("video_windowed_position_width = \"800\""), "Randloses Fenster mit berechneter Größe")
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
        check(SkinCatalog.builtIn.count == BuiltInSkins.json.count && SkinCatalog.builtIn.count >= 6, "Eingebaute Skins lesbar (\(SkinCatalog.builtIn.count))")
        check(Set(SkinCatalog.builtIn.map(\.id)).count == SkinCatalog.builtIn.count, "Skin-IDs eindeutig")
        let custom = ##"{"id":"t","name":"Test","colors":{"page":"#101010","card":{"light":"#FFFFFF","dark":"#000000"},"secondaryText":"#777777","accent":"#FF0000"}}"##
        check((try? JSONDecoder().decode(Skin.self, from: Data(custom.utf8)))?.colors.card.dark == "#000000", "Eigene Skin-Datei (Kurz- und Langform der Farben)")
        check(Set(ShaderPreset.all.map(\.id)).count == ShaderPreset.all.count, "Shader-IDs eindeutig")
        check(config.systems.allSatisfy { ShaderPreset.find(config.shaderID(for: $0)) != nil }, "Jedes System hat einen gültigen Shader")
        let article = "Intro.\n== Entwicklung ==\nDas Spiel wurde in nur neun Monaten von einem kleinen Team in Kyoto entwickelt und mehrfach verschoben. Danach kam mehr.\n== Weblinks ==\nNichts hier, das ist ein langer Satz ohne jede Bedeutung für Fakten hier."
        let facts = MetadataService.extractFacts(from: article, language: "de")
        check(facts.count == 1 && facts[0].hasPrefix("Das Spiel wurde"), "Wissenswertes aus passenden Abschnitten", "\(facts)")
        check(SpeedrunService.format(4521.25) == "1:15:21,250" && SpeedrunService.format(83) == "1:23", "Speedrun-Zeiten formatiert")

        // 7. Prozessüberwachung
        let ok = Process(); ok.executableURL = URL(fileURLWithPath: "/usr/bin/true")
        let bad = Process(); bad.executableURL = URL(fileURLWithPath: "/usr/bin/false")
        try? ok.run(); try? bad.run(); ok.waitUntilExit(); bad.waitUntilExit()
        check(ok.terminationStatus == 0 && bad.terminationStatus != 0, "Exit-Codes von Kindprozessen werden erkannt")

        print(failures == 0 ? "Alle Tests bestanden." : "\(failures) Test(s) fehlgeschlagen.")
        return failures == 0 ? 0 : 1
    }
}
