import AppKit
import Foundation
import Observation

/// A classic adventure that its makers released for free (hosted by the ScummVM project).
struct FreeAdventure: Identifiable, Hashable, Sendable {
    enum Kind: String, Hashable, Sendable, CaseIterable {
        case classic, indie, demo
        var label: String {
            switch self {
            case .classic: return "Classics"
            case .indie: return "Indie & fan"
            case .demo: return "Demos"
            }
        }
        var icon: String {
            switch self {
            case .classic: return "star.fill"
            case .indie: return "heart.fill"
            case .demo: return "play.rectangle.fill"
            }
        }
    }

    struct Variant: Hashable, Sendable {
        /// ScummVM language code (en, de, fr …)
        let language: String
        /// Paths below downloads.scummvm.org/frs/extras/, extracted into the same folder in this order
        let files: [String]
    }

    let id: String          // folder-safe slug
    let scummId: String     // engine:game as in ScummVM
    let title: String
    let year: String?
    let developer: String
    let genre: String
    let blurb: String
    var mature = false
    var note: String? = nil
    var kind: Kind = .classic
    /// false = let ScummVM detect the game in the folder (demos and indie games: IDs can differ per release)
    var launchById = true
    let variants: [Variant]

    /// Folder in the library – demos get "(Demo)", which the scanner strips from the shown title (covers and info stay right)
    var folderName: String {
        let base = title.replacingOccurrences(of: ":", with: " -").replacingOccurrences(of: "/", with: "-")
        return kind == .demo ? base + " (Demo)" : base
    }

    var plainId: String { ScummVMDetect.plainId(scummId) ?? scummId }
    var languages: [String] { variants.map(\.language) }
    func variant(_ language: String) -> Variant { variants.first { $0.language == language } ?? variants[0] }
}

extension FreeAdventure {
    /// Single-file English game (indie games, demos)
    static func one(_ id: String, _ scummId: String, _ title: String, _ year: String?, _ developer: String, _ genre: String,
                    _ blurb: String, kind: Kind, file: String, more: [Variant] = []) -> FreeAdventure {
        FreeAdventure(id: id, scummId: scummId, title: title, year: year, developer: developer, genre: genre, blurb: blurb,
                      kind: kind, launchById: kind == .classic, variants: [Variant(language: "en", files: [file])] + more)
    }

    static let catalog: [FreeAdventure] = classics + indies + demos

    static let classics: [FreeAdventure] = [
        FreeAdventure(id: "beneath-a-steel-sky", scummId: "sky:sky", title: "Beneath a Steel Sky", year: "1994", developer: "Revolution Software",
                      genre: "Cyberpunk adventure",
                      blurb: "Robert Foster and his wisecracking robot Joey take on a dystopian city ruled by a computer. Comic art by Dave Gibbons, full speech – a true classic.",
                      note: "Full English speech; German, French, Italian and Spanish subtitles can be chosen in ScummVM.",
                      variants: [Variant(language: "en", files: ["Beneath a Steel Sky/bass-cd-1.2.zip"])]),
        FreeAdventure(id: "flight-of-the-amazon-queen", scummId: "queen:queen", title: "Flight of the Amazon Queen", year: "1995", developer: "Interactive Binary Illusions",
                      genre: "Comedy adventure",
                      blurb: "Pilot Joe King crash-lands in the Amazon jungle and stumbles into a mad scientist’s plot. Pulp adventure with plenty of jokes and full speech.",
                      variants: [Variant(language: "en", files: ["Flight of the Amazon Queen/FOTAQ_Talkie-original.zip"]),
                                 Variant(language: "de", files: ["Flight of the Amazon Queen/FOTAQ_Ger_talkie-1.0.zip"]),
                                 Variant(language: "fr", files: ["Flight of the Amazon Queen/FOTAQ_Fr_Talkie_1.0.zip"]),
                                 Variant(language: "it", files: ["Flight of the Amazon Queen/FOTAQ_It_Talkie_1.0.zip"])]),
        FreeAdventure(id: "broken-sword-2-5", scummId: "sword25:sword25", title: "Broken Sword 2.5: The Return of the Templars", year: "2008", developer: "mindFactory",
                      genre: "Fan-made adventure",
                      blurb: "George and Nico are back: a full-length, lovingly made fan sequel set between Broken Sword 2 and 3, with speech and hand-drawn backgrounds.",
                      variants: [Variant(language: "en", files: ["Broken Sword 2.5/sword25-v1.0.zip"]),
                                 Variant(language: "de", files: ["Broken Sword 2.5/sword25-v1.0.zip"])]),
        FreeAdventure(id: "lure-of-the-temptress", scummId: "lure:lure", title: "Lure of the Temptress", year: "1992", developer: "Revolution Software",
                      genre: "Fantasy adventure",
                      blurb: "Revolution’s first game: escape the dungeon and free the town of Turnvale from the sorceress Selena. Its townsfolk go about their own lives.",
                      variants: [Variant(language: "en", files: ["Lure of the Temptress/lure-1.1.zip"]),
                                 Variant(language: "de", files: ["Lure of the Temptress/lure-de-1.1.zip"]),
                                 Variant(language: "fr", files: ["Lure of the Temptress/lure-fr-1.1.zip"]),
                                 Variant(language: "it", files: ["Lure of the Temptress/lure-it-1.1.zip"]),
                                 Variant(language: "es", files: ["Lure of the Temptress/lure-es-1.1.zip"])]),
        FreeAdventure(id: "drascula", scummId: "drascula:drascula", title: "Drascula: The Vampire Strikes Back", year: "1996", developer: "Alcachofa Soft",
                      genre: "Horror comedy",
                      blurb: "John Hacker has to rescue his girlfriend from Count Drascula. A silly Spanish spoof of vampire films – includes the CD music.",
                      variants: [Variant(language: "en", files: ["Drascula_ The Vampire Strikes Back/drascula-1.0.zip",
                                                                 "Drascula_ The Vampire Strikes Back/drascula-audio-mp3-2.0.zip"]),
                                 Variant(language: "de", files: ["Drascula_ The Vampire Strikes Back/drascula-1.0.zip",
                                                                 "Drascula_ The Vampire Strikes Back/drascula-int-1.1.zip",
                                                                 "Drascula_ The Vampire Strikes Back/drascula-audio-mp3-2.0.zip"]),
                                 Variant(language: "fr", files: ["Drascula_ The Vampire Strikes Back/drascula-1.0.zip",
                                                                 "Drascula_ The Vampire Strikes Back/drascula-int-1.1.zip",
                                                                 "Drascula_ The Vampire Strikes Back/drascula-audio-mp3-2.0.zip"]),
                                 Variant(language: "it", files: ["Drascula_ The Vampire Strikes Back/drascula-1.0.zip",
                                                                 "Drascula_ The Vampire Strikes Back/drascula-int-1.1.zip",
                                                                 "Drascula_ The Vampire Strikes Back/drascula-audio-mp3-2.0.zip"]),
                                 Variant(language: "es", files: ["Drascula_ The Vampire Strikes Back/drascula-1.0.zip",
                                                                 "Drascula_ The Vampire Strikes Back/drascula-int-1.1.zip",
                                                                 "Drascula_ The Vampire Strikes Back/drascula-audio-mp3-2.0.zip"])]),
        FreeAdventure(id: "dreamweb", scummId: "dreamweb:dreamweb", title: "Dreamweb", year: "1994", developer: "Creative Reality",
                      genre: "Cyberpunk thriller", blurb: "Ryan dreams that seven people must die to save the world – a dark, top-down cyberpunk thriller and cult classic. Strictly for adults.",
                      mature: true,
                      variants: [Variant(language: "en", files: ["Dreamweb/dreamweb-cd-uk-1.1.zip"]),
                                 Variant(language: "de", files: ["Dreamweb/dreamweb-cd-de-1.1.zip"]),
                                 Variant(language: "fr", files: ["Dreamweb/dreamweb-cd-fr-1.1.zip"]),
                                 Variant(language: "it", files: ["Dreamweb/dreamweb-cd-it-1.1.zip"]),
                                 Variant(language: "es", files: ["Dreamweb/dreamweb-cd-es-1.1.zip"])]),
        FreeAdventure(id: "nippon-safes", scummId: "parallaction:nippon", title: "Nippon Safes, Inc.", year: "1992", developer: "Dynabyte",
                      genre: "Comedy adventure", blurb: "Three oddball crooks, one big job: an Italian comedy adventure where you switch between three characters.",
                      variants: ["en", "de", "fr", "it"].map { Variant(language: $0, files: ["Nippon Safes/nippon-1.0.zip"]) }),
        FreeAdventure(id: "soltys", scummId: "cge:soltys", title: "Soltys", year: "1995", developer: "LK Avalon",
                      genre: "Puzzle adventure", blurb: "A quirky Polish point-and-click adventure full of odd characters and hand-drawn scenes.",
                      variants: [Variant(language: "en", files: ["Soltys/soltys-en-v1.0.zip"]),
                                 Variant(language: "de", files: ["Soltys/soltys-de-v1.0.zip"]),
                                 Variant(language: "es", files: ["Soltys/soltys-es-v1.0.zip"]),
                                 Variant(language: "pl", files: ["Soltys/soltys-pl-v1.0.zip"])]),
        FreeAdventure(id: "sfinx", scummId: "cge2:sfinx", title: "Sfinx", year: "1994", developer: "LK Avalon",
                      genre: "Fairy-tale adventure", blurb: "A colourful fairy-tale adventure from Poland – control two heroes and combine their skills.",
                      variants: [Variant(language: "en", files: ["Sfinx/sfinx-en-v1.1.zip"]),
                                 Variant(language: "de", files: ["Sfinx/sfinx-de-v1.1.zip"]),
                                 Variant(language: "pl", files: ["Sfinx/sfinx-pl-v1.1.zip"])]),
        FreeAdventure(id: "griffon-legend", scummId: "griffon:griffon", title: "The Griffon Legend", year: nil, developer: "Syn9",
                      genre: "Action RPG", blurb: "A compact action RPG in the spirit of the 16-bit classics – swords, magic and boss fights.",
                      kind: .indie, variants: [Variant(language: "en", files: ["Griffon Legend/griffon-1.0.zip"])]),
        FreeAdventure(id: "god-of-thunder", scummId: "got:got", title: "God of Thunder", year: "1993", developer: "Software Creations",
                      genre: "Action puzzle", blurb: "Play Thor in a top-down mix of action and puzzles across Midgard – released as freeware by its author.",
                      variants: [Variant(language: "en", files: ["God of Thunder/gotfree.zip"])]),
        FreeAdventure(id: "mystery-house", scummId: "adl:hires1", title: "Mystery House", year: "1980", developer: "On-Line Systems",
                      genre: "Text & graphics adventure", blurb: "The very first adventure with graphics: a murder mystery in an abandoned Victorian mansion. Public domain, Apple II.",
                      variants: [Variant(language: "en", files: ["Mystery House/MYSTHOUS.zip"]),
                                 Variant(language: "fr", files: ["Mystery House/mysthous-fr.zip"])]),
        FreeAdventure(id: "helga-deep-in-trouble", scummId: "wintermute:helga", title: "Helga Deep in Trouble", year: nil, developer: "Wintermute community",
                      genre: "Indie adventure", blurb: "A small free indie point-and-click adventure made with the Wintermute engine.",
                      kind: .indie, launchById: false, variants: [Variant(language: "en", files: ["Wintermute/helga_deep_in_trouble.zip"])]),
    ]

    static let indies: [FreeAdventure] = [
        one("out-of-order", "sludge:outoforder", "Out of Order", "2003", "Hungry Software", "Surreal comedy",
            "A surreal comedy adventure from the makers of the SLUDGE engine – strange places, stranger people.",
            kind: .indie, file: "SLUDGE/outoforder.zip"),
        one("life-flashes-by", "sludge:life", "Life Flashes By", "2009", "Deirdra Kiai", "Interactive story",
            "After a car accident, Delia relives the turning points of her life – a thoughtful, beautifully written story game.",
            kind: .indie, file: "SLUDGE/lifeflashesby.zip"),
        one("frasse", "sludge:frasse", "Frasse and the Peas of Kejick", nil, "Indie · SLUDGE", "Comedy adventure",
            "A cheerful little point-and-click comedy made with the SLUDGE engine.", kind: .indie, file: "SLUDGE/frasse-2.03.zip"),
        one("robins-rescue", "sludge:robinsrescue", "Robin's Rescue", nil, "Indie · SLUDGE", "Short adventure",
            "A short, sweet rescue adventure – perfect for an evening.", kind: .indie, file: "SLUDGE/robinsrescue.zip"),
        one("tremendous-corporation", "sludge:tsotc", "The Secret of Tremendous Corporation", nil, "Indie · SLUDGE", "Comedy adventure",
            "A tongue-in-cheek comedy adventure in the tradition of the LucasArts classics.", kind: .indie, file: "SLUDGE/tsotc-v6.zip"),
        one("cubert-badbone", "sludge:cubert", "Cubert Badbone, P.I.", nil, "Indie · SLUDGE", "Detective comedy",
            "A hard-boiled private eye with a soft spot for puns – a small noir comedy.", kind: .indie, file: "SLUDGE/cubert.zip"),
        one("leptons-quest", "sludge:leptonsquest", "Lepton's Quest", nil, "Indie · SLUDGE", "Puzzle adventure",
            "A tiny hero on a big quest – a free puzzle adventure made with the SLUDGE engine.", kind: .indie, file: "SLUDGE/leptonsquest.zip"),
    ]

    static let demos: [FreeAdventure] = [
        one("monkey-island-demo", "scumm:monkey", "The Secret of Monkey Island", "1990", "LucasArts", "Pirate comedy",
            "Guybrush Threepwood wants to be a pirate – the playable EGA demo of the legendary comedy adventure.",
            kind: .demo, file: "/frs/demos/scumm/monkey1-dos-ega-demo-en.zip",
            more: [Variant(language: "de", files: ["/frs/demos/scumm/monkey1-dos-ega-demo-de.zip"])]),
        one("atlantis-demo", "scumm:atlantis", "Indiana Jones and the Fate of Atlantis", "1992", "LucasArts", "Action adventure",
            "Indy races the Nazis to the lost city of Atlantis – play the opening of one of LucasArts' finest.",
            kind: .demo, file: "/frs/demos/scumm/atlantis-dos-demo1-en.zip"),
        one("sam-and-max-demo", "scumm:samnmax", "Sam & Max Hit the Road", "1993", "LucasArts", "Comedy adventure",
            "The Freelance Police on a road trip through America’s weirdest tourist traps.",
            kind: .demo, file: "/frs/demos/scumm/samnmax-dos-demo-en.zip",
            more: [Variant(language: "de", files: ["/frs/demos/scumm/samnmax-dos-demo-de.zip"])]),
        one("full-throttle-demo", "scumm:ft", "Full Throttle", "1995", "LucasArts", "Biker adventure",
            "Biker Ben gets framed for murder – rough, cinematic and full of attitude.", kind: .demo, file: "/frs/demos/scumm/ft-dos-demo-en.zip"),
        one("the-dig-demo", "scumm:dig", "The Dig", "1995", "LucasArts", "Sci-fi adventure",
            "Astronauts stranded on an alien world – a moody sci-fi adventure based on an idea by Steven Spielberg.",
            kind: .demo, file: "/frs/demos/scumm/dig-dos-demo-en.zip"),
        one("curse-of-monkey-island-demo", "scumm:comi", "The Curse of Monkey Island", "1997", "LucasArts", "Pirate comedy",
            "Guybrush accidentally turns Elaine into gold – hand-drawn cartoon style and full speech.",
            kind: .demo, file: "/frs/demos/scumm/comi-win-large-demo-en.zip"),
        one("broken-sword-demo", "sword1:sword1", "Broken Sword: The Shadow of the Templars", "1996", "Revolution Software", "Mystery adventure",
            "A café in Paris explodes and George Stobbart is drawn into a Templar conspiracy.",
            kind: .demo, file: "/frs/demos/sword1/sword1-win-demo-en.zip"),
        one("broken-sword-2-demo", "sword2:sword2", "Broken Sword II: The Smoking Mirror", "1997", "Revolution Software", "Mystery adventure",
            "George and Nico follow a Mayan mystery from Paris to Central America.",
            kind: .demo, file: "/frs/demos/sword2/sword2-win-demo-en.zip"),
        one("simon-the-sorcerer-demo", "agos:simon1", "Simon the Sorcerer", "1993", "Adventure Soft", "Fantasy comedy",
            "A cheeky teenager falls into a fairy-tale world – very British humour, full speech.",
            kind: .demo, file: "/frs/demos/agos/simon1-dos-cd-demo-en.zip"),
        one("simon-the-sorcerer-2-demo", "agos:simon2", "Simon the Sorcerer II", "1995", "Adventure Soft", "Fantasy comedy",
            "Simon is back – and the evil sorcerer Sordid wants revenge.", kind: .demo, file: "/frs/demos/agos/simon2-dos-cd-demo-en.zip",
            more: [Variant(language: "de", files: ["/frs/demos/agos/simon2-dos-cd-demo-de.zip"])]),
        one("discworld-demo", "tinsel:dw", "Discworld", "1995", "Perfect Entertainment", "Fantasy comedy",
            "Rincewind the hapless wizard versus a dragon – Terry Pratchett’s world, voiced by Eric Idle.",
            kind: .demo, file: "/frs/demos/tinsel/dw-dos-cd-demo-en.zip"),
        one("discworld-2-demo", "tinsel:dw2", "Discworld II: Missing Presumed…!?", "1996", "Perfect Entertainment", "Fantasy comedy",
            "Death has gone on holiday – and Rincewind has to bring him back.", kind: .demo, file: "/frs/demos/tinsel/dw2-win-demo-en.zip"),
        one("toonstruck-demo", "toon:toon", "Toonstruck", "1996", "Burst Studios", "Cartoon adventure",
            "Christopher Lloyd plays a cartoonist who gets sucked into his own cartoon world.",
            kind: .demo, file: "/frs/demos/toon/toon-demo.zip",
            more: [Variant(language: "de", files: ["/frs/demos/toon/toon-dos-demo-de.zip"])]),
        one("touche-demo", "touche:touche", "Touché: The Adventures of the Fifth Musketeer", "1995", "Clipper Software", "Swashbuckling comedy",
            "A would-be musketeer and his servant on a comic cloak-and-dagger adventure.", kind: .demo, file: "/frs/demos/touche/touche-dos-demo-en.zip"),
        one("inherit-the-earth-demo", "saga:ite", "Inherit the Earth: Quest for the Orb", "1994", "The Dreamers Guild", "Fantasy adventure",
            "Rif the fox searches for a stolen orb in a world of talking animals.", kind: .demo, file: "/frs/demos/saga/ite-win-new-demo-en.zip"),
        one("gabriel-knight-demo", "sci:gk1", "Gabriel Knight: Sins of the Fathers", "1993", "Sierra On-Line", "Mystery thriller",
            "A New Orleans writer investigates the voodoo murders – Sierra’s dark, atmospheric classic.",
            kind: .demo, file: "/frs/demos/sci/gk1-dos-demo-en.zip"),
        one("kyrandia-2-demo", "kyra:kyra2", "The Legend of Kyrandia: Hand of Fate", "1993", "Westwood Studios", "Fantasy adventure",
            "The young mystic Zanthia has to save the crumbling land of Kyrandia.", kind: .demo, file: "/frs/demos/kyra/kyra2-dos-cd-demo-en.zip"),
        one("lands-of-lore-demo", "kyra:lol", "Lands of Lore: The Throne of Chaos", "1993", "Westwood Studios", "Role-playing",
            "A first-person fantasy role-playing classic, narrated by Patrick Stewart.", kind: .demo, file: "/frs/demos/kyra/lol-dos-cd-demo-en.zip"),
    ]


    static let languageNames: [String: String] = [
        "en": "English", "de": "German", "fr": "French", "it": "Italian", "es": "Spanish", "pl": "Polish", "cz": "Czech", "he": "Hebrew",
    ]
}

/// Downloads and installs the free adventures: ScummVM is set up on the side, the game lands in the library
/// (ROM folder/ScummVM/<Title>), gets its ScummVM ID and language, and can be played straight away.
@MainActor @Observable
final class FreeAdventures {
    static let shared = FreeAdventures()

    enum State: Equatable {
        case idle
        case queued
        case working(String, Double?)
        case failed(String)
    }

    private(set) var states: [String: State] = [:]
    /// Download sizes in bytes (HEAD requests, cached)
    private(set) var sizes: [String: Int64] = [:]
    /// Bumped after installs/removals so views re-check the disk
    private(set) var revision = 0
    @ObservationIgnored private var queue: [(FreeAdventure, String)] = []
    @ObservationIgnored private var running = false
    @ObservationIgnored private var sizesLoaded = false

    nonisolated static let base = "https://downloads.scummvm.org/frs/extras/"
    nonisolated static let mirror = "https://downloads.sourceforge.net/project/scummvm/extras/"
    nonisolated static let catalogYAML = URL(string: "https://raw.githubusercontent.com/scummvm/scummvm-web/master/data/en/game_downloads.yaml")!
    nonisolated static let demosYAML = URL(string: "https://raw.githubusercontent.com/scummvm/scummvm-web/master/data/en/game_demos.yaml")!
    private static let markerName = ".retroslim-adventure"

    private init() {
        if let stored = UserDefaults.standard.dictionary(forKey: "adventureSizes") as? [String: Int64] { sizes = stored }
    }

    // MARK: Language

    /// The user's choice, otherwise the Mac's language if the game has it, otherwise English.
    func language(for adventure: FreeAdventure) -> String {
        if let chosen = GameSettingsStore.current.adventureLanguages[adventure.id], adventure.languages.contains(chosen) { return chosen }
        for preferred in Locale.preferredLanguages {
            let code = String(preferred.prefix(2)).lowercased()
            if adventure.languages.contains(code) { return code }
        }
        return adventure.languages.first ?? "en"
    }

    func setLanguage(_ language: String, for adventure: FreeAdventure) {
        GameSettingsStore.update { $0.adventureLanguages[adventure.id] = language }
        revision += 1
    }

    // MARK: Disk

    func folder(for adventure: FreeAdventure, config: AppConfig) -> URL? {
        let roots = config.libraryFolders
        guard let system = config.systems.first(where: { $0.id == "scummvm" }),
              let root = LibraryScanner.defaultFolderURL(for: system, libraryFolders: roots.isEmpty ? [Self.fallbackRoot.path] : roots)
        else { return nil }
        return root.appendingPathComponent(adventure.folderName, isDirectory: true)
    }

    private static var fallbackRoot: URL { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("ROMs", isDirectory: true) }

    func isInstalled(_ adventure: FreeAdventure, config: AppConfig) -> Bool {
        _ = revision
        guard let folder = folder(for: adventure, config: config) else { return false }
        return FileManager.default.fileExists(atPath: folder.appendingPathComponent(Self.markerName).path)
    }

    /// Library entry (after the scan) or a stand-in for covers and direct launch.
    func game(for adventure: FreeAdventure, library: LibraryStore, config: AppConfig) -> Game? {
        guard let folder = folder(for: adventure, config: config) else { return nil }
        let path = folder.resolvingSymlinksInPath().path
        if let found = library.allGames.first(where: { $0.systemId == "scummvm" && $0.url.resolvingSymlinksInPath().path == path }) {
            return found
        }
        return Game(id: folder.path, url: folder, title: adventure.title, fileName: folder.lastPathComponent, stem: adventure.title,
                    systemId: "scummvm", size: 0, baseDir: folder.deletingLastPathComponent())
    }

    func downloadSize(_ adventure: FreeAdventure, language: String? = nil) -> Int64? {
        let files = adventure.variant(language ?? self.language(for: adventure)).files
        let values = files.compactMap { sizes[$0] }
        return values.count == files.count ? values.reduce(0, +) : nil
    }

    var isBusy: Bool { running }

    /// Free space on the volume of the folder (or its nearest existing parent)
    nonisolated static func freeSpace(near url: URL) -> Int64? {
        var probe = url
        while !FileManager.default.fileExists(atPath: probe.path), probe.pathComponents.count > 1 { probe = probe.deletingLastPathComponent() }
        let values = try? probe.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage
    }

    // MARK: Install

    func install(_ adventure: FreeAdventure, store: ConfigStore, library: LibraryStore, installer: EmulatorInstaller) {
        if case .working = states[adventure.id] ?? .idle { return }
        if states[adventure.id] == .queued { return }
        states[adventure.id] = .queued
        queue.append((adventure, language(for: adventure)))
        prepare(store: store, installer: installer)
        runQueue(store: store, library: library, installer: installer)
    }

    /// Library folder, ScummVM system and ScummVM itself – set up automatically in the background.
    private func prepare(store: ConfigStore, installer: EmulatorInstaller) {
        if store.config.libraryFolders.isEmpty {
            try? FileManager.default.createDirectory(at: Self.fallbackRoot, withIntermediateDirectories: true)
            store.config.libraryFolders = [Self.fallbackRoot.path.abbreviatingTilde]
        }
        if let index = store.config.systems.firstIndex(where: { $0.id == "scummvm" }), !store.config.systems[index].enabled {
            store.config.systems[index].enabled = true
        }
        store.save()
        ensureScummVM(store: store, installer: installer)
    }

    /// Finds ScummVM on this Mac or installs it (in the background, next to the game downloads).
    func ensureScummVM(store: ConfigStore, installer: EmulatorInstaller) {
        guard let emu = store.config.emulators["scummvm"], LaunchPlanner.executable(inApp: emu.path) == nil,
              !installer.isBusy, let system = store.system("scummvm") else { return }
        installer.startSetUp(systems: [system], store: store)
    }

    private func runQueue(store: ConfigStore, library: LibraryStore, installer: EmulatorInstaller) {
        guard !running else { return }
        running = true
        Task { @MainActor in
            while !queue.isEmpty {
                let (adventure, language) = queue.removeFirst()
                await perform(adventure, language: language, store: store)
            }
            running = false
            revision += 1
            library.scan(config: store.config)
            // ScummVM may still be installing (e.g. several games were queued very fast)
            ensureScummVM(store: store, installer: installer)
        }
    }

    private func perform(_ adventure: FreeAdventure, language: String, store: ConfigStore) async {
        guard let target = folder(for: adventure, config: store.config) else {
            states[adventure.id] = .failed("No game folder set up yet")
            return
        }
        let files = adventure.variant(language).files
        let fm = FileManager.default
        if let needed = downloadSize(adventure, language: language), let free = Self.freeSpace(near: target),
           free < needed * 5 / 2 + 300_000_000 {
            states[adventure.id] = .failed("Not enough free disk space – needs about \(ByteCountFormatter.string(fromByteCount: needed * 5 / 2, countStyle: .file)).")
            return
        }
        let work = fm.temporaryDirectory.appendingPathComponent("retroslim-adventure-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: work) }
        do {
            try fm.createDirectory(at: work, withIntermediateDirectories: true)
            let staging = work.appendingPathComponent("game", isDirectory: true)
            try fm.createDirectory(at: staging, withIntermediateDirectories: true)
            for (index, file) in files.enumerated() {
                let label = files.count > 1 ? "Downloading part \(index + 1) of \(files.count)" : "Downloading"
                states[adventure.id] = .working(label, 0)
                let downloaded = try await download(file, adventure: adventure, label: label)
                states[adventure.id] = .working("Unpacking", nil)
                try await Task.detached(priority: .userInitiated) {
                    try Self.extract(downloaded, into: staging)
                    try? FileManager.default.removeItem(at: downloaded.deletingLastPathComponent())
                }.value
            }
            // Move into the library only when everything is complete
            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            if fm.fileExists(atPath: target.path) { try fm.removeItem(at: target) }
            try fm.moveItem(at: staging, to: target)
            let marker = ["id": adventure.scummId, "language": language, "title": adventure.title]
            try JSONSerialization.data(withJSONObject: marker, options: [.prettyPrinted]).write(to: target.appendingPathComponent(Self.markerName))
            ScummVMDetect.remember(folder: target, id: adventure.launchById ? adventure.scummId : nil, title: adventure.title, language: language)
            states[adventure.id] = .idle
        } catch is CancellationError {
            states[adventure.id] = .idle
        } catch {
            states[adventure.id] = .failed(EmulatorInstaller.describe(error))
        }
    }

    /// Official server first, then the SourceForge mirror, then the current file name from ScummVM's own download list.
    private func download(_ file: String, adventure: FreeAdventure, label: String) async throws -> URL {
        var candidates = Self.urls(for: file)
        var lastError: Error = SimpleError("Download failed")
        var triedCatalog = false
        while true {
            for url in candidates {
                do {
                    let id = adventure.id
                    let last = LastValue()
                    return try await EmulatorInstaller.download(url, meterKey: "adv-" + id) { written, total in
                        guard total > 0 else { return }
                        let percent = Int(Double(written) / Double(total) * 100)
                        guard last.swap(percent) != percent else { return }
                        Task { @MainActor in
                            FreeAdventures.shared.states[id] = .working(label, Double(percent) / 100)
                        }
                    }
                } catch {
                    if error is CancellationError { throw error }
                    lastError = error
                }
            }
            if triedCatalog { throw lastError }
            triedCatalog = true
            guard let replacement = await Self.currentPath(for: file, scummId: adventure.scummId) else { throw lastError }
            candidates = Self.urls(for: replacement)
        }
    }

    /// Official server first, then the SourceForge mirror. Paths: "Folder/file.zip" (extras), "/frs/demos/…" (demos) or a full URL.
    nonisolated static func urls(for file: String) -> [URL] {
        if file.hasPrefix("http") { return [URL(string: file)].compactMap { $0 } }
        if file.hasPrefix("/frs/") {
            return [url("https://downloads.scummvm.org", file), url("https://downloads.sourceforge.net/project/scummvm", String(file.dropFirst(4)))]
                .compactMap { $0 }
        }
        return [url(base, file), url(mirror, file)].compactMap { $0 }
    }

    nonisolated static func url(_ base: String, _ path: String) -> URL? {
        path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed).flatMap { URL(string: base + $0) }
    }

    /// A newer file of the same game and kind from ScummVM's download list (e.g. lure-de-1.2.zip instead of lure-de-1.1.zip).
    nonisolated static func currentPath(for file: String, scummId: String) async -> String? {
        let source = file.hasPrefix("/frs/demos/") ? demosYAML : catalogYAML
        guard let text = try? await EmulatorInstaller.fetchText(source) else { return nil }
        let paths = catalogPaths(text)[scummId] ?? []
        let name = (file as NSString).lastPathComponent.lowercased()
        let stem = name.replacingOccurrences(of: #"[-_]?v?\d+(\.\d+)*\.zip$"#, with: "", options: .regularExpression)
        return paths.first { ($0 as NSString).lastPathComponent.lowercased().hasPrefix(stem) && $0 != file }
    }

    /// game_id → url entries of ScummVM's game_downloads.yaml (simple line parser, enough for this file).
    nonisolated static func catalogPaths(_ yaml: String) -> [String: [String]] {
        var result: [String: [String]] = [:]
        var current: String?
        for raw in yaml.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            func value(_ key: String) -> String? {
                guard line.hasPrefix(key + ":") else { return nil }
                return line.dropFirst(key.count + 1).trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "'\""))
            }
            if let id = value("game_id") ?? value("id") { current = id }
            if let url = value("url"), let current, !url.hasPrefix("http") { result[current, default: []].append(url) }
        }
        return result
    }

    /// Extracts a zip and merges it into the target (a single top folder in the archive is unwrapped).
    nonisolated static func extract(_ zip: URL, into target: URL) throws {
        let fm = FileManager.default
        let out = zip.deletingLastPathComponent().appendingPathComponent("x-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: out, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: out) }
        try EmulatorInstaller.run("/usr/bin/ditto", ["-x", "-k", zip.path, out.path], timeout: 600)
        var source = out
        let items = ((try? fm.contentsOfDirectory(at: out, includingPropertiesForKeys: [.isDirectoryKey])) ?? [])
            .filter { !$0.lastPathComponent.hasPrefix(".") && $0.lastPathComponent != "__MACOSX" }
        if items.count == 1, (try? items[0].resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true { source = items[0] }
        guard !items.isEmpty else { throw SimpleError("The download was empty.") }
        try EmulatorInstaller.run("/usr/bin/ditto", [source.path, target.path], timeout: 600)
    }

    // MARK: Remove

    func remove(_ adventure: FreeAdventure, store: ConfigStore, library: LibraryStore) {
        guard let folder = folder(for: adventure, config: store.config) else { return }
        do {
            try FileManager.default.trashItem(at: folder, resultingItemURL: nil)
        } catch {
            try? FileManager.default.removeItem(at: folder)
        }
        states[adventure.id] = .idle
        revision += 1
        library.scan(config: store.config)
    }

    // MARK: Sizes

    /// Asks the server once for the download sizes (HEAD, tiny) – shown on the cards.
    func loadSizesIfNeeded() {
        guard !sizesLoaded else { return }
        sizesLoaded = true
        let files = Set(FreeAdventure.catalog.flatMap { $0.variants.flatMap(\.files) }).filter { sizes[$0] == nil }
        guard !files.isEmpty else { return }
        Task { @MainActor in
            await withTaskGroup(of: (String, Int64?).self) { group in
                for file in files {
                    group.addTask {
                        guard let url = FreeAdventures.urls(for: file).first else { return (file, nil) }
                        var request = URLRequest(url: url, timeoutInterval: 15)
                        request.httpMethod = "HEAD"
                        guard let (_, response) = try? await URLSession.shared.data(for: request),
                              let http = response as? HTTPURLResponse, http.statusCode == 200, http.expectedContentLength > 0
                        else { return (file, nil) }
                        return (file, http.expectedContentLength)
                    }
                }
                for await (file, size) in group { if let size { sizes[file] = size } }
            }
            UserDefaults.standard.set(sizes, forKey: "adventureSizes")
        }
    }
}
