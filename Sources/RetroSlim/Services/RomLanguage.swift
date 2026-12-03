import Foundation

/// Detects languages from ROM file names (No-Intro, GoodTools, translation patches) and
/// merges versions of the same game – e.g. “Super Mario Kart (Germany)” and “(USA)”.
enum RomLanguage {
    /// Display names of the languages (ISO 639-1)
    static let names: [String: String] = [
        "de": "German", "en": "English", "fr": "French", "es": "Spanish", "it": "Italian",
        "nl": "Dutch", "sv": "Swedish", "pt": "Portuguese", "ja": "Japanese", "ko": "Korean",
        "zh": "Chinese", "ru": "Russian", "da": "Danish", "no": "Norwegian", "fi": "Finnish", "pl": "Polish",
    ]

    static func name(_ code: String) -> String { names[code] ?? code.uppercased() }

    /// Regions (No-Intro, spelled out) and their usual language
    private static let regions: [String: String] = [
        "usa": "en", "europe": "en", "world": "en", "uk": "en", "australia": "en", "canada": "en", "asia": "en",
        "japan": "ja", "germany": "de", "austria": "de", "switzerland": "de", "france": "fr", "spain": "es",
        "italy": "it", "netherlands": "nl", "holland": "nl", "sweden": "sv", "brazil": "pt", "portugal": "pt",
        "korea": "ko", "china": "zh", "taiwan": "zh", "hong kong": "zh", "russia": "ru", "denmark": "da",
        "norway": "no", "finland": "fi", "poland": "pl", "scandinavia": "sv",
    ]

    /// GoodTools codes: (U), (E), (J), (G), (UE), (JU) …
    private static let goodTools: [Character: String] = [
        "U": "en", "E": "en", "W": "en", "A": "en", "J": "ja", "G": "de", "F": "fr", "S": "es", "I": "it",
        "B": "pt", "K": "ko", "C": "zh", "H": "nl",
    ]

    /// Three-letter codes in translation tags like [T+Ger] or [T-Eng]
    private static let threeLetter: [String: String] = [
        "ger": "de", "deu": "de", "eng": "en", "fre": "fr", "fra": "fr", "spa": "es", "esp": "es", "ita": "it",
        "por": "pt", "bra": "pt", "dut": "nl", "nld": "nl", "swe": "sv", "rus": "ru", "pol": "pl", "jap": "ja",
        "jpn": "ja", "kor": "ko", "chi": "zh", "dan": "da", "nor": "no", "fin": "fi",
    ]

    /// Languages of a file, in the order of the name. Empty if nothing is recognizable.
    static func detect(_ stem: String) -> [String] {
        let groups = tags(in: stem)
        // 1. Translation patch: this language applies
        for tag in groups.brackets {
            let lower = tag.lowercased()
            if lower.hasPrefix("t+") || lower.hasPrefix("t-") {
                let code = String(lower.dropFirst(2).prefix(3))
                if let lang = threeLetter[code] { return [lang] }
            }
        }
        // 2. Explicit language list (No-Intro): (En,Fr,De) or (En+Ja)
        for tag in groups.parens {
            let parts = tag.split(whereSeparator: { $0 == "," || $0 == "+" }).map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
            if !parts.isEmpty, parts.allSatisfy({ $0.count == 2 && names[$0] != nil }) {
                return unique(parts)
            }
        }
        // 3. Region(en): (USA, Europe), (Germany), GoodTools (UE)
        var found: [String] = []
        for tag in groups.parens {
            for part in tag.split(separator: ",").map({ $0.trimmingCharacters(in: .whitespaces) }) {
                if let lang = regions[part.lowercased()] {
                    found.append(lang)
                } else if (1...4).contains(part.count), part.allSatisfy({ goodTools[$0] != nil }) {
                    found += part.compactMap { goodTools[$0] }
                }
            }
        }
        // 4. Hints in the title
        let lower = stem.lowercased()
        if lower.contains("german") || lower.contains("deutsch") { found.insert("de", at: 0) }
        return unique(found)
    }

    /// How “good” a file is: verified and newest revision first, betas, protos, hacks and bad dumps last.
    static func quality(_ stem: String) -> Double {
        let lower = stem.lowercased()
        var score = 0.0
        if lower.contains("[!]") { score += 3 }
        if let range = lower.range(of: #"\(rev ?([0-9a-z]+)\)"#, options: .regularExpression) {
            let value = lower[range].filter(\.isNumber)
            score += Double(Int(value) ?? 1) * 0.1
        }
        if lower.range(of: #"\(v([0-9.]+)\)"#, options: .regularExpression) != nil { score += 0.05 }
        let bad: [(String, Double)] = [
            ("(beta", 10), ("(proto", 10), ("(demo", 8), ("(sample", 8), ("(kiosk", 6), ("(pirate", 9), ("(unl)", 2),
            ("(hack", 9), ("[h", 9), ("[b", 12), ("[o", 4), ("[a", 1), ("[p", 5), ("[f", 2), ("(virtual console", 1),
        ]
        for (marker, penalty) in bad where lower.contains(marker) { score -= penalty }
        return score
    }

    /// Key for “the same game”: system + cleaned title; disc numbers stay separate.
    static func groupKey(_ game: Game) -> String {
        var key = game.title.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .lowercased()
            .filter { $0.isLetter || $0.isNumber }
        let lower = game.stem.lowercased()
        if let range = lower.range(of: #"\((disc|disk|cd|side) ?[0-9a-z]+\)"#, options: .regularExpression) {
            key += "#" + lower[range].filter { $0.isLetter || $0.isNumber }
        }
        return game.systemId + "|" + key
    }

    /// Preferred languages: the Mac's system languages, then English.
    static var preferred: [String] {
        var list = Locale.preferredLanguages.compactMap { Locale(identifier: $0).language.languageCode?.identifier }
        if !list.contains("en") { list.append("en") }
        return unique(list)
    }

    private static func tags(in stem: String) -> (parens: [String], brackets: [String]) {
        var parens: [String] = []
        var brackets: [String] = []
        var depth: Character?
        var current = ""
        for ch in stem {
            if depth == nil, ch == "(" || ch == "[" {
                depth = ch
                current = ""
            } else if let open = depth, (open == "(" && ch == ")") || (open == "[" && ch == "]") {
                if open == "(" { parens.append(current) } else { brackets.append(current) }
                depth = nil
            } else if depth != nil {
                current.append(ch)
            }
        }
        return (parens, brackets)
    }

    private static func unique(_ list: [String]) -> [String] {
        var seen = Set<String>()
        return list.filter { seen.insert($0).inserted }
    }
}

/// A language version of a game: language and the best file for it.
struct LanguageVariant: Identifiable, Hashable {
    let language: String
    let game: Game
    var id: String { language }
    var name: String { RomLanguage.name(language) }
}

/// Result of the merge: games shown and their versions.
struct GroupedLibrary: Sendable {
    var games: [String: [Game]] = [:]
    /// Main entry ID → all files of the group (only with more than one file)
    var files: [String: [Game]] = [:]
    /// File ID → main entry ID
    var primaryOf: [String: String] = [:]
    /// File ID → detected languages
    var languages: [String: [String]] = [:]

    static func build(_ scanned: [String: [Game]]) -> GroupedLibrary {
        var result = GroupedLibrary()
        let preferred = RomLanguage.preferred
        for (system, list) in scanned {
            var groups: [String: [Game]] = [:]
            var order: [String] = []
            for game in list {
                result.languages[game.id] = RomLanguage.detect(game.stem)
                let key = RomLanguage.groupKey(game)
                if groups[key] == nil { order.append(key) }
                groups[key, default: []].append(game)
            }
            var shown: [Game] = []
            for key in order {
                guard let members = groups[key] else { continue }
                let primary = pickPrimary(members, languages: result.languages, preferred: preferred)
                shown.append(primary)
                if members.count > 1 {
                    result.files[primary.id] = members
                    for member in members { result.primaryOf[member.id] = primary.id }
                }
            }
            result.games[system] = shown
        }
        return result
    }

    /// Main entry: the best file in the preferred language, otherwise the best overall.
    static func pickPrimary(_ members: [Game], languages: [String: [String]], preferred: [String]) -> Game {
        for lang in preferred {
            let matching = members.filter { languages[$0.id]?.contains(lang) == true }
            if let best = best(matching) { return best }
        }
        return best(members) ?? members[0]
    }

    static func best(_ list: [Game]) -> Game? {
        list.max { a, b in
            let qa = RomLanguage.quality(a.stem), qb = RomLanguage.quality(b.stem)
            if qa != qb { return qa < qb }
            return a.fileName > b.fileName   // equally good: alphabetically first wins (stable)
        }
    }
}
