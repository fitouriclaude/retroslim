import Foundation

/// Package 8: DOS, eXo collections, GOG – kept apart from `SelfTest.run` (its body is long enough).
extension SelfTest {
    static func dosTests(base: URL, config: AppConfig, check: (Bool, String, String) -> Void) {
        let fm = FileManager.default
        check(config.systems.contains { $0.id == "dos" && $0.emulator == "dosbox" && $0.exo?.folder == "eXoDOS" }
              && config.systems.contains { $0.id == "win3x" && $0.exo?.metaFolder == "!win3x" }
              && config.emulators["dosbox"]?.args.contains("{launchArgs}") == true,
              "DOS: systems, eXo layout and DOSBox Staging in the configuration", "")
        let elsewhere = config.systems.flatMap { $0.freeElsewhere ?? [] }
        check(!elsewhere.isEmpty && elsewhere.allSatisfy { $0.url.hasPrefix("https://") && !$0.store.isEmpty },
              "Free games: store links for DOS classics (https only, no downloads)", "\(elsewhere.map(\.url))")

        // LaunchBox catalogue
        let xml = """
        <?xml version="1.0" encoding="utf-8"?>
        <LaunchBox>
          <Game><Title>Retro Test</Title><ApplicationPath>eXo\\eXoDOS\\!dos\\rstest\\Retro Test (1993).bat</ApplicationPath>
            <ReleaseDate>1993-12-10T00:00:00-08:00</ReleaseDate><Developer>Tiny Soft</Developer><Genre>Action</Genre>
            <Notes>A test.&#13;
        Second line.</Notes><CommunityStarRating>4.25</CommunityStarRating><MaxPlayers>2</MaxPlayers><Platform>MS-DOS</Platform></Game>
          <Game><Title>No Path</Title></Game>
          <Game><Title>Evil</Title><ApplicationPath>..\\..\\x.bat</ApplicationPath></Game>
          <AlternateName><Name>ignored</Name></AlternateName>
        </LaunchBox>
        """
        let entries = ExoCatalogParser.parse(Data(xml.utf8), platform: "MS-DOS")
        check(entries.count == 1 && entries[0].launchName == "Retro Test (1993)" && entries[0].shortcode == "rstest"
              && entries[0].year == "1993" && entries[0].rating == 4.25 && entries[0].players == "2"
              && entries[0].developer == "Tiny Soft",
              "eXo: catalogue read, unusable and unsafe records dropped", "\(entries)")

        // A collection on disk: found in a library folder, games only when their zip or folder exists
        let root = base.appendingPathComponent("p8/Retro/eXoDOS")
        let games = root.appendingPathComponent("eXo/eXoDOS")
        try? fm.createDirectory(at: games.appendingPathComponent("!dos/rstest"), withIntermediateDirectories: true)
        try? fm.createDirectory(at: root.appendingPathComponent("xml/all"), withIntermediateDirectories: true)
        fm.createFile(atPath: root.appendingPathComponent("xml/all/MS-DOS.xml").path, contents: Data(xml.utf8))
        fm.createFile(atPath: games.appendingPathComponent("Retro Test (1993).zip").path, contents: Data("zip".utf8))
        check(ExoCollection.root(containing: games)?.path == root.path && ExoCollection.kinds(at: root).map(\.systemId) == ["dos"],
              "eXo: collection folder recognised from inside", "")
        let scan = LibraryScanner.scan(folders: [base.appendingPathComponent("p8").path], systems: config.systems,
                                       ignoreFolders: config.ignoreFolders)
        let dos = scan.games["dos"] ?? []
        check(dos.count == 1 && dos.first?.title == "Retro Test" && dos.first?.fileName == "Retro Test (1993).zip",
              "eXo: library scan lists the collection's games", "\(dos.map(\.title))")
        if let game = dos.first {
            let info = ExoLibrary.info(for: game)
            check(info?.year == "1993" && info?.developer == "Tiny Soft" && info?.summary?.hasPrefix("A test.") == true,
                  "eXo: game page facts from the catalogue", "\(String(describing: info))")
        }

        // Config translation: host paths absolute, guest paths untouched, ECE MIDI → Staging
        let eXoDir = root.appendingPathComponent("eXo")
        try? fm.createDirectory(at: eXoDir.appendingPathComponent("mt32"), withIntermediateDirectories: true)
        let conf = """
        [midi]\r
        mididevice=default\r
        mt32.romdir=.\\mt32\r
        mt32.reverb.mode=auto\r
        [autoexec]\r
        mount c .\\eXoDOS\\\r
        imgmount d ".\\cd\\game.cue" -t iso\r
        set PATH=Z:\\;C:\\\r
        """
        let out = DOSConfig.translate(conf, base: eXoDir)
        check(out.contains("mount c \(games.path)\n") && out.contains("imgmount d \".\\cd\\game.cue\" -t iso")
              && out.contains("set PATH=Z:\\;C:\\") && out.contains("mididevice = auto")
              && out.contains("[mt32]\nromdir = \(eXoDir.path)/mt32") && !out.contains("mt32.reverb") && !out.contains("\r"),
              "DOS: eXo config translated for DOSBox Staging", out)
        let spaced = DOSConfig.rewriteLine("mount c ..", base: base.appendingPathComponent("p8/Retro"))
        check(spaced == "mount c \(base.appendingPathComponent("p8").path)", "DOS: GOG-style “..” mounts resolved", spaced)
        check(DOSConfig.resolve("EXODOS\\RSTEST", base: eXoDir) == nil && DOSConfig.resolve("EXODOS\\!DOS", base: eXoDir) != nil,
              "DOS: host paths resolved case-insensitively, missing ones left alone", "")
        check(DOSConfig.shader(for: "crt-guest") == "crt-auto" && DOSConfig.shader(for: "none") == "sharp", "DOS: shader choice mapped", "")

        // Unzip listing → sizes for the progress
        let listing = """
        Archive:  game.zip
          Length      Date    Time    Name
        ---------  ---------- -----   ----
                0  12-10-1993 00:00   rstest/
          1048576  12-10-1993 00:00   rstest/DATA FILE.DAT
               40  12-10-1993 00:00   rstest/RSTEST.COM
        ---------                     -------
          1048616                     3 files
        """
        let sizes = DOSLaunch.parseListing(listing)
        check(sizes["rstest/DATA FILE.DAT"] == 1_048_576 && sizes.values.reduce(0, +) == 1_048_616,
              "DOS: archive sizes read for the unpack progress", "\(sizes)")

        // Own folder: the game's program, not its setup
        let own = base.appendingPathComponent("p8b/DOS/Commander Zed")
        try? fm.createDirectory(at: own.appendingPathComponent("SOUND"), withIntermediateDirectories: true)
        for (file, bytes) in [("SETUP.EXE", 90_000), ("ZED.EXE", 120_000), ("INSTALL.BAT", 200), ("SOUND/SBTEST.EXE", 300_000),
                              ("DOS4GW.EXE", 250_000)] {
            fm.createFile(atPath: own.appendingPathComponent(file).path, contents: Data(count: bytes))
        }
        let picked = StartProgram.pick(in: own)?.lastPathComponent
        check(picked == "ZED.EXE", "DOS: start program picked (setup, install and helpers skipped)", picked ?? "nil")
        let ownScan = LibraryScanner.scan(folders: [base.appendingPathComponent("p8b").path], systems: config.systems,
                                          ignoreFolders: config.ignoreFolders)
        check((ownScan.games["dos"] ?? []).map(\.title) == ["Commander Zed"], "DOS: game folders in a “DOS” folder are games",
              "\((ownScan.games["dos"] ?? []).map(\.title))")

        // GOG
        let gog = base.appendingPathComponent("p8c/Gog Game")
        try? fm.createDirectory(at: gog.appendingPathComponent("DOSBOX"), withIntermediateDirectories: true)
        for file in ["dosboxGame.conf", "dosboxGame_single.conf", "dosboxGame_settings.conf"] {
            fm.createFile(atPath: gog.appendingPathComponent(file).path, contents: Data())
        }
        let setup = GOGDOS.configs(in: gog)
        check(setup?.configs.map(\.lastPathComponent) == ["dosboxGame.conf", "dosboxGame_single.conf"]
              && setup?.workingDirectory.lastPathComponent == "DOSBOX", "DOS: GOG release recognised", "\(String(describing: setup))")
    }
}
