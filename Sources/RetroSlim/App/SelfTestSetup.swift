import Foundation

/// First start (task 10): where the setup looks for games – usual places first, external drives only as fallback.
extension SelfTest {
    static func setupTests(base: URL, config: AppConfig, check: (Bool, String, String) -> Void) {
        let fm = FileManager.default
        let root = base.appendingPathComponent("setup", isDirectory: true)
        try? fm.removeItem(at: root)
        let places = SetupPlaces.current
        check(places.homeFolders.contains("ROMs") && !places.volumeFolders.isEmpty && !places.biosFolders.isEmpty,
              "Setup places come from the updatable catalog", "\(places.homeFolders)")
        guard let snes = config.systems.first(where: { $0.id == "snes" }) else {
            check(false, "Setup: SNES system in the default config", "")
            return
        }
        func game(_ dir: URL) {
            let folder = dir.appendingPathComponent(snes.folder, isDirectory: true)
            try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
            fm.createFile(atPath: folder.appendingPathComponent("Test Game (USA).sfc").path, contents: Data(count: 16))
        }
        let systems = config.systems
        let ignore = config.ignoreFolders
        let emptyHome = root.appendingPathComponent("home-empty", isDirectory: true)
        try? fm.createDirectory(at: emptyHome, withIntermediateDirectories: true)
        let stick = root.appendingPathComponent("Volumes/Stick", isDirectory: true)
        game(stick.appendingPathComponent("ROMs", isDirectory: true))

        // Nothing at home → the external drive is the fallback
        let fromDrive = AutoSetup.suggestFolders(systems: systems, ignoreFolders: ignore, places: places, home: emptyHome,
                                                 volumes: { [stick] })
        check(fromDrive == [stick.appendingPathComponent("ROMs").path.abbreviatingTilde], "Setup: games on an external drive found as fallback", "\(fromDrive)")

        // Games at home → drives aren't even looked at
        let home = root.appendingPathComponent("home", isDirectory: true)
        game(home.appendingPathComponent("ROMs", isDirectory: true))
        let drivesAsked = Counter()
        let fromHome = AutoSetup.suggestFolders(systems: systems, ignoreFolders: ignore, places: places, home: home,
                                                volumes: { drivesAsked.value += 1; return [stick] })
        check(fromHome == [home.appendingPathComponent("ROMs").path.abbreviatingTilde] && drivesAsked.value == 0,
              "Setup: games at home win, external drives stay untouched", "\(fromHome) asked \(drivesAsked.value)")

        // Desktop/Retro-Emulator/ROMs before any drive
        let desktopHome = root.appendingPathComponent("home-desktop", isDirectory: true)
        game(desktopHome.appendingPathComponent("Desktop/Retro-Emulator/ROMs", isDirectory: true))
        let fromDesktop = AutoSetup.suggestFolders(systems: systems, ignoreFolders: ignore, places: places, home: desktopHome,
                                                   volumes: { [stick] })
        check(fromDesktop == [desktopHome.appendingPathComponent("Desktop/Retro-Emulator/ROMs").path.abbreviatingTilde],
              "Setup: Desktop folders before external drives", "\(fromDesktop)")

        // A drive called “Retro …” counts as a whole; the system disk never shows up as a drive
        let retroDrive = root.appendingPathComponent("Volumes/RetroDrive", isDirectory: true)
        check(AutoSetup.candidates(onVolume: retroDrive, places: places).first == retroDrive,
              "Setup: a drive named like a collection is a candidate itself", "")
        check(!AutoSetup.externalVolumes().contains { $0.path == "/" || !$0.path.hasPrefix("/Volumes/") },
              "Setup: only real external drives, never the system disk", "\(AutoSetup.externalVolumes().map(\.path))")
        check(AutoSetup.isOnExternalDrive("/Volumes/Stick/ROMs") && !AutoSetup.isOnExternalDrive("~/ROMs"),
              "Setup: external drive wording", "")
        try? fm.removeItem(at: root)
    }

    private final class Counter: @unchecked Sendable { var value = 0 }
}
