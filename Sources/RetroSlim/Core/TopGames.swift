import Foundation

/// Redaktionelle Bestenliste: 100 Klassiker, die in Kritiker- und Fan-Rankings immer wieder ganz oben stehen.
struct TopGame: Identifiable, Hashable {
    let rank: Int
    let title: String
    let system: String
    let year: Int
    /// Name, wie er in ROM-Sets und im Cover-Archiv heißt (falls abweichend).
    var match: String?

    var id: Int { rank }
    var matchKey: String { ThumbnailService.key(match ?? title) }

    /// Platzhalter-„Spiel“, um Cover auch für Titel zu laden, die nicht in der Sammlung sind.
    var pseudoGame: Game {
        let name = match ?? title
        let base = AppPaths.caches.appendingPathComponent("top", isDirectory: true)
        return Game(id: "top:\(system):\(rank)", url: base.appendingPathComponent(name), title: title, fileName: name,
                    stem: name, systemId: system, size: 0, baseDir: base)
    }
}

enum TopGames {
    static let all: [TopGame] = [
        TopGame(rank: 1, title: "The Legend of Zelda: Ocarina of Time", system: "n64", year: 1998),
        TopGame(rank: 2, title: "Super Mario 64", system: "n64", year: 1996),
        TopGame(rank: 3, title: "Super Metroid", system: "snes", year: 1994),
        TopGame(rank: 4, title: "The Legend of Zelda: A Link to the Past", system: "snes", year: 1991),
        TopGame(rank: 5, title: "Chrono Trigger", system: "snes", year: 1995),
        TopGame(rank: 6, title: "Final Fantasy VII", system: "psx", year: 1997),
        TopGame(rank: 7, title: "Metal Gear Solid", system: "psx", year: 1998),
        TopGame(rank: 8, title: "Super Mario Bros. 3", system: "nes", year: 1988),
        TopGame(rank: 9, title: "Super Mario World", system: "snes", year: 1990),
        TopGame(rank: 10, title: "Shadow of the Colossus", system: "ps2", year: 2005),
        TopGame(rank: 11, title: "Grand Theft Auto: San Andreas", system: "ps2", year: 2004),
        TopGame(rank: 12, title: "Super Mario Galaxy", system: "wii", year: 2007),
        TopGame(rank: 13, title: "Metroid Prime", system: "gc", year: 2002),
        TopGame(rank: 14, title: "The Legend of Zelda: The Wind Waker", system: "gc", year: 2002),
        TopGame(rank: 15, title: "Castlevania: Symphony of the Night", system: "psx", year: 1997),
        TopGame(rank: 16, title: "Final Fantasy VI", system: "snes", year: 1994, match: "Final Fantasy III"),
        TopGame(rank: 17, title: "Street Fighter II: The World Warrior", system: "arcade", year: 1991),
        TopGame(rank: 18, title: "Tetris", system: "gb", year: 1989),
        TopGame(rank: 19, title: "Pokémon Rot", system: "gb", year: 1996, match: "Pokemon - Red Version"),
        TopGame(rank: 20, title: "Resident Evil 4", system: "gc", year: 2005),
        TopGame(rank: 21, title: "Metal Gear Solid 3: Snake Eater", system: "ps2", year: 2004),
        TopGame(rank: 22, title: "Super Mario Kart", system: "snes", year: 1992),
        TopGame(rank: 23, title: "GoldenEye 007", system: "n64", year: 1997),
        TopGame(rank: 24, title: "The Legend of Zelda: Majora's Mask", system: "n64", year: 2000),
        TopGame(rank: 25, title: "Sonic the Hedgehog 2", system: "megadrive", year: 1992),
        TopGame(rank: 26, title: "Soulcalibur", system: "dreamcast", year: 1999),
        TopGame(rank: 27, title: "Shenmue", system: "dreamcast", year: 1999),
        TopGame(rank: 28, title: "Final Fantasy X", system: "ps2", year: 2001),
        TopGame(rank: 29, title: "Gran Turismo", system: "psx", year: 1997),
        TopGame(rank: 30, title: "Tony Hawk's Pro Skater 2", system: "psx", year: 2000),
        TopGame(rank: 31, title: "Pokémon Gold", system: "gbc", year: 1999, match: "Pokemon - Gold Version"),
        TopGame(rank: 32, title: "The Legend of Zelda: Link's Awakening DX", system: "gbc", year: 1998),
        TopGame(rank: 33, title: "Metroid Fusion", system: "gba", year: 2002),
        TopGame(rank: 34, title: "Advance Wars", system: "gba", year: 2001),
        TopGame(rank: 35, title: "The Legend of Zelda: The Minish Cap", system: "gba", year: 2004),
        TopGame(rank: 36, title: "Pokémon Smaragd", system: "gba", year: 2004, match: "Pokemon - Emerald Version"),
        TopGame(rank: 37, title: "Castlevania: Aria of Sorrow", system: "gba", year: 2003),
        TopGame(rank: 38, title: "Super Smash Bros. Melee", system: "gc", year: 2001),
        TopGame(rank: 39, title: "Super Mario Sunshine", system: "gc", year: 2002),
        TopGame(rank: 40, title: "Paper Mario: The Thousand-Year Door", system: "gc", year: 2004),
        TopGame(rank: 41, title: "Super Mario Galaxy 2", system: "wii", year: 2010),
        TopGame(rank: 42, title: "The Legend of Zelda: Twilight Princess", system: "wii", year: 2006),
        TopGame(rank: 43, title: "Mario Kart Wii", system: "wii", year: 2008),
        TopGame(rank: 44, title: "Xenoblade Chronicles", system: "wii", year: 2010),
        TopGame(rank: 45, title: "Super Smash Bros. Brawl", system: "wii", year: 2008),
        TopGame(rank: 46, title: "Ōkami", system: "ps2", year: 2006, match: "Okami"),
        TopGame(rank: 47, title: "God of War", system: "ps2", year: 2005),
        TopGame(rank: 48, title: "Kingdom Hearts", system: "ps2", year: 2002),
        TopGame(rank: 49, title: "Ico", system: "ps2", year: 2001),
        TopGame(rank: 50, title: "Silent Hill 2", system: "ps2", year: 2001),
        TopGame(rank: 51, title: "Jak and Daxter: The Precursor Legacy", system: "ps2", year: 2001),
        TopGame(rank: 52, title: "Ratchet & Clank", system: "ps2", year: 2002),
        TopGame(rank: 53, title: "Tekken 3", system: "psx", year: 1998),
        TopGame(rank: 54, title: "Crash Bandicoot: Warped", system: "psx", year: 1998, match: "Crash Bandicoot - Warped"),
        TopGame(rank: 55, title: "Spyro the Dragon", system: "psx", year: 1998),
        TopGame(rank: 56, title: "Resident Evil 2", system: "psx", year: 1998),
        TopGame(rank: 57, title: "Final Fantasy IX", system: "psx", year: 2000),
        TopGame(rank: 58, title: "Silent Hill", system: "psx", year: 1999),
        TopGame(rank: 59, title: "Final Fantasy Tactics", system: "psx", year: 1998),
        TopGame(rank: 60, title: "Banjo-Kazooie", system: "n64", year: 1998),
        TopGame(rank: 61, title: "Perfect Dark", system: "n64", year: 2000),
        TopGame(rank: 62, title: "Mario Kart 64", system: "n64", year: 1997),
        TopGame(rank: 63, title: "Crisis Core: Final Fantasy VII", system: "psp", year: 2008),
        TopGame(rank: 64, title: "Star Fox 64", system: "n64", year: 1997),
        TopGame(rank: 65, title: "Paper Mario", system: "n64", year: 2001),
        TopGame(rank: 66, title: "God of War: Chains of Olympus", system: "psp", year: 2008),
        TopGame(rank: 67, title: "Donkey Kong Country 2: Diddy's Kong Quest", system: "snes", year: 1995),
        TopGame(rank: 68, title: "Super Mario RPG: Legend of the Seven Stars", system: "snes", year: 1996),
        TopGame(rank: 69, title: "EarthBound", system: "snes", year: 1995),
        TopGame(rank: 70, title: "Secret of Mana", system: "snes", year: 1993),
        TopGame(rank: 71, title: "Super Mario World 2: Yoshi's Island", system: "snes", year: 1995),
        TopGame(rank: 72, title: "Mega Man 2", system: "nes", year: 1989),
        TopGame(rank: 73, title: "The Legend of Zelda", system: "nes", year: 1987),
        TopGame(rank: 74, title: "Metroid", system: "nes", year: 1987),
        TopGame(rank: 75, title: "Mike Tyson's Punch-Out!!", system: "nes", year: 1987),
        TopGame(rank: 76, title: "Castlevania", system: "nes", year: 1987),
        TopGame(rank: 77, title: "Contra", system: "nes", year: 1988),
        TopGame(rank: 78, title: "Super Mario Bros.", system: "nes", year: 1985),
        TopGame(rank: 79, title: "Sonic the Hedgehog", system: "megadrive", year: 1991),
        TopGame(rank: 80, title: "Streets of Rage 2", system: "megadrive", year: 1992),
        TopGame(rank: 81, title: "Gunstar Heroes", system: "megadrive", year: 1993),
        TopGame(rank: 82, title: "Phantasy Star IV", system: "megadrive", year: 1994, match: "Phantasy Star IV - The End of the Millennium"),
        TopGame(rank: 83, title: "Sonic the Hedgehog 3", system: "megadrive", year: 1994),
        TopGame(rank: 84, title: "Panzer Dragoon Saga", system: "saturn", year: 1998),
        TopGame(rank: 85, title: "NiGHTS into Dreams...", system: "saturn", year: 1996),
        TopGame(rank: 86, title: "Guardian Heroes", system: "saturn", year: 1996),
        TopGame(rank: 87, title: "Jet Set Radio", system: "dreamcast", year: 2000),
        TopGame(rank: 88, title: "Crazy Taxi", system: "dreamcast", year: 1999),
        TopGame(rank: 89, title: "Sonic Adventure 2", system: "dreamcast", year: 2001),
        TopGame(rank: 90, title: "Marvel vs. Capcom 2", system: "dreamcast", year: 2000, match: "Marvel vs. Capcom 2 - New Age of Heroes"),
        TopGame(rank: 91, title: "Street Fighter III: 3rd Strike", system: "arcade", year: 1999, match: "Street Fighter III 3rd Strike: Fight for the Future"),
        TopGame(rank: 92, title: "Metal Slug", system: "arcade", year: 1996, match: "Metal Slug - Super Vehicle-001"),
        TopGame(rank: 93, title: "Pac-Man", system: "arcade", year: 1980),
        TopGame(rank: 94, title: "Donkey Kong", system: "arcade", year: 1981),
        TopGame(rank: 95, title: "Galaga", system: "arcade", year: 1981),
        TopGame(rank: 96, title: "Pokémon HeartGold", system: "nds", year: 2009, match: "Pokemon - HeartGold Version"),
        TopGame(rank: 97, title: "New Super Mario Bros.", system: "nds", year: 2006),
        TopGame(rank: 98, title: "Mario Kart DS", system: "nds", year: 2005),
        TopGame(rank: 99, title: "The World Ends with You", system: "nds", year: 2008),
        TopGame(rank: 100, title: "Castlevania: Dawn of Sorrow", system: "nds", year: 2005),
    ]

    /// Ordnet jedem Eintrag ein Spiel aus der Sammlung zu (gleiches System, gleicher Titel).
    static func owned(in games: [String: [Game]]) -> [Int: Game] {
        var result: [Int: Game] = [:]
        var lookup: [String: [String: Game]] = [:]
        for (system, list) in games {
            var map: [String: Game] = [:]
            for game in list {
                let key = ThumbnailService.key(game.title)
                if map[key] == nil { map[key] = game }
            }
            lookup[system] = map
        }
        for entry in all {
            if let game = lookup[entry.system]?[entry.matchKey] ?? lookup[entry.system]?[ThumbnailService.key(entry.title)] {
                result[entry.rank] = game
            }
        }
        return result
    }
}
