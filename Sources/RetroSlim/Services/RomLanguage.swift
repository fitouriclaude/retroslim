import Foundation

/// Erkennt Sprachen aus ROM-Dateinamen (No-Intro, GoodTools, Übersetzungs-Patches) und
/// fasst Fassungen desselben Spiels zusammen – z. B. „Super Mario Kart (Germany)“ und „(USA)“.
enum RomLanguage {
    /// Anzeigenamen der Sprachen (ISO 639-1)
    static let names: [String: String] = [
        "de": "Deutsch", "en": "Englisch", "fr": "Französisch", "es": "Spanisch", "it": "Italienisch",
        "nl": "Niederländisch", "sv": "Schwedisch", "pt": "Portugiesisch", "ja": "Japanisch", "ko": "Koreanisch",
        "zh": "Chinesisch", "ru": "Russisch", "da": "Dänisch", "no": "Norwegisch", "fi": "Finnisch", "pl": "Polnisch",
    ]

    static func name(_ code: String) -> String { names[code] ?? code.uppercased() }

    /// Regionen (No-Intro, ausgeschrieben) und ihre übliche Sprache
    private static let regions: [String: String] = [
        "usa": "en", "europe": "en", "world": "en", "uk": "en", "australia": "en", "canada": "en", "asia": "en",
        "japan": "ja", "germany": "de", "austria": "de", "switzerland": "de", "france": "fr", "spain": "es",
        "italy": "it", "netherlands": "nl", "holland": "nl", "sweden": "sv", "brazil": "pt", "portugal": "pt",
        "korea": "ko", "china": "zh", "taiwan": "zh", "hong kong": "zh", "russia": "ru", "denmark": "da",
        "norway": "no", "finland": "fi", "poland": "pl", "scandinavia": "sv",
    ]

    /// GoodTools-Kürzel: (U), (E), (J), (G), (UE), (JU) …
    private static let goodTools: [Character: String] = [
        "U": "en", "E": "en", "W": "en", "A": "en", "J": "ja", "G": "de", "F": "fr", "S": "es", "I": "it",
        "B": "pt", "K": "ko", "C": "zh", "H": "nl",
    ]

    /// Dreibuchstabige Kürzel in Übersetzungs-Tags wie [T+Ger] oder [T-Eng]
    private static let threeLetter: [String: String] = [
        "ger": "de", "deu": "de", "eng": "en", "fre": "fr", "fra": "fr", "spa": "es", "esp": "es", "ita": "it",
        "por": "pt", "bra": "pt", "dut": "nl", "nld": "nl", "swe": "sv", "rus": "ru", "pol": "pl", "jap": "ja",
        "jpn": "ja", "kor": "ko", "chi": "zh", "dan": "da", "nor": "no", "fin": "fi",
    ]

    /// Sprachen einer Datei, in der Reihenfolge des Namens. Leer, wenn nichts erkennbar ist.
    static func detect(_ stem: String) -> [String] {
        let groups = tags(in: stem)
        // 1. Übersetzungs-Patch: diese Sprache gilt
        for tag in groups.brackets {
            let lower = tag.lowercased()
            if lower.hasPrefix("t+") || lower.hasPrefix("t-") {
                let code = String(lower.dropFirst(2).prefix(3))
                if let lang = threeLetter[code] { return [lang] }
            }
        }
        // 2. Ausdrückliche Sprachliste (No-Intro): (En,Fr,De) oder (En+Ja)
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
        // 4. Hinweise im Titel
        let lower = stem.lowercased()
        if lower.contains("german") || lower.contains("deutsch") { found.insert("de", at: 0) }
        return unique(found)
    }

    /// Wie „gut“ eine Datei ist: geprüft und neueste Revision vorne, Betas, Protos, Hacks und Defekte hinten.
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

    /// Schlüssel für „dasselbe Spiel“: System + bereinigter Titel; Disc-Nummern bleiben getrennt.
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

    /// Bevorzugte Sprachen: Systemsprachen des Macs, dann Englisch.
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

/// Eine Sprachfassung eines Spiels: Sprache und die beste Datei dafür.
struct LanguageVariant: Identifiable, Hashable {
    let language: String
    let game: Game
    var id: String { language }
    var name: String { RomLanguage.name(language) }
}

/// Ergebnis der Zusammenfassung: angezeigte Spiele und ihre Fassungen.
struct GroupedLibrary: Sendable {
    var games: [String: [Game]] = [:]
    /// Haupteintrag-ID → alle Dateien der Gruppe (nur bei mehr als einer Datei)
    var files: [String: [Game]] = [:]
    /// Datei-ID → Haupteintrag-ID
    var primaryOf: [String: String] = [:]
    /// Datei-ID → erkannte Sprachen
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

    /// Haupteintrag: beste Datei in der bevorzugten Sprache, sonst die beste überhaupt.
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
            return a.fileName > b.fileName   // gleich gut: alphabetisch erste gewinnt (stabil)
        }
    }
}
