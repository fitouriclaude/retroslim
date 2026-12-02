import Foundation

/// Ermittelt die Spiel-ID (Seriennummer), die Emulatoren für Texturordner nutzen:
/// PS1/PS2 aus SYSTEM.CNF, PSP aus UMD_DATA.BIN, GameCube/Wii aus dem Disc-Kopf.
/// Gelingt das nicht (z. B. bei .chd), hilft die Region im Dateinamen.
enum GameIdentifier {
    /// Echte ID aus dem Abbild, sonst nil.
    static func serial(for game: Game) -> String? {
        let ext = game.url.pathExtension.lowercased()
        switch game.systemId {
        case "ps2", "psx":
            guard ext == "iso" else { return nil }
            guard let data = ISO9660.readRootFile(at: game.url, named: "SYSTEM.CNF") else { return nil }
            return playStationSerial(fromSystemCNF: String(decoding: data, as: UTF8.self))
        case "psp":
            guard ext == "iso" else { return nil }
            guard let data = ISO9660.readRootFile(at: game.url, named: "UMD_DATA.BIN") else { return nil }
            return pspSerial(fromUMDData: String(decoding: data.prefix(64), as: UTF8.self))
        case "gc", "wii":
            guard ["iso", "gcm"].contains(ext), let handle = try? FileHandle(forReadingFrom: game.url) else { return nil }
            defer { try? handle.close() }
            guard let head = try? handle.read(upToCount: 6), head.count == 6 else { return nil }
            let id = String(decoding: head, as: UTF8.self)
            return id.allSatisfy { $0.isLetter || $0.isNumber } ? id : nil
        default:
            return nil
        }
    }

    /// „BOOT2 = cdrom0:\SLUS_204.62;1“ → „SLUS-20462“
    static func playStationSerial(fromSystemCNF text: String) -> String? {
        for line in text.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.uppercased().hasPrefix("BOOT") else { continue }
            guard let eq = trimmed.firstIndex(of: "=") else { continue }
            var path = trimmed[trimmed.index(after: eq)...].trimmingCharacters(in: .whitespaces)
            if let slash = path.lastIndex(where: { $0 == "\\" || $0 == "/" || $0 == ":" }) {
                path = String(path[path.index(after: slash)...])
            }
            if let semicolon = path.firstIndex(of: ";") { path = String(path[..<semicolon]) }
            // SLUS_204.62 → SLUS-20462
            let letters = path.prefix(while: { $0.isLetter })
            let digits = path.dropFirst(letters.count).filter(\.isNumber)
            guard letters.count == 4, digits.count == 5 else { continue }
            return "\(letters.uppercased())-\(digits)"
        }
        return nil
    }

    /// „ULUS-10509|…“ → „ULUS10509“ (PPSSPP-Schreibweise ohne Bindestrich)
    static func pspSerial(fromUMDData text: String) -> String? {
        let first = text.split(separator: "|").first.map(String.init) ?? ""
        let id = first.replacingOccurrences(of: "-", with: "").trimmingCharacters(in: .whitespaces)
        guard id.count == 9, id.prefix(4).allSatisfy(\.isLetter), id.suffix(5).allSatisfy(\.isNumber) else { return nil }
        return id.uppercased()
    }

    /// Region aus dem Dateinamen, z. B. „(USA)“, „(Europe)“, „[!] (E)“.
    static func region(fromFileName name: String) -> String? {
        let lower = name.lowercased()
        // nur Angaben in Klammern auswerten – nicht den Titel selbst („Among Us“)
        var tags: [String] = []
        var rest = lower[...]
        while let open = rest.firstIndex(where: { $0 == "(" || $0 == "[" }) {
            let closing: Character = rest[open] == "(" ? ")" : "]"
            guard let close = rest[open...].firstIndex(of: closing) else { break }
            tags.append(String(rest[rest.index(after: open)..<close]).trimmingCharacters(in: .whitespaces))
            rest = rest[rest.index(after: close)...]
        }
        for tag in tags {
            let parts = tag.components(separatedBy: CharacterSet(charactersIn: ", "))
            if parts.contains(where: { ["usa", "us", "u", "america", "ntsc-u"].contains($0) }) { return "USA" }
            if parts.contains(where: { ["europe", "eu", "e", "pal", "germany", "de", "uk", "france", "fr", "spain", "italy", "ger"].contains($0) }) { return "Europe" }
            if parts.contains(where: { ["japan", "jp", "j", "jpn", "ntsc-j"].contains($0) }) { return "Japan" }
            if parts.contains(where: { ["asia", "korea", "hong kong", "taiwan"].contains($0) }) { return "Asia" }
        }
        return nil
    }

    struct Resolution: Equatable {
        /// Ordner, in den das Paket kopiert wird
        var primary: String
        /// Weitere IDs (werden verlinkt, wenn die Fassung nicht sicher erkannt wurde)
        var alsoLink: [String]
        /// So wurde die ID gefunden
        var how: String
    }

    /// Welche ID(s) bekommt ein Paket für dieses Spiel?
    static func resolve(pack: HDTexturePack, game: Game, detected: String?) -> Resolution {
        let all = pack.orderedIDs
        if let any = pack.ids["*"] { return Resolution(primary: any, alsoLink: [], how: "Spiel-ID \(any)") }
        if let detected {
            let normalized = detected.replacingOccurrences(of: "-", with: "")
            if let hit = all.first(where: { $0.id.replacingOccurrences(of: "-", with: "") == normalized }) {
                return Resolution(primary: hit.id, alsoLink: [], how: "aus dem Abbild gelesen: \(hit.id)")
            }
        }
        if let fileRegion = region(fromFileName: game.fileName), let id = pack.ids[fileRegion] {
            return Resolution(primary: id, alsoLink: [], how: "Region \(fileRegion) laut Dateiname: \(id)")
        }
        let first = all.first?.id ?? "unknown"
        return Resolution(primary: first, alsoLink: all.dropFirst().map { $0.id }, how: "Fassung unklar – für alle Regionen eingerichtet")
    }
}

/// Minimaler ISO-9660-Leser: liest eine Datei aus dem Wurzelverzeichnis.
enum ISO9660 {
    static let sector = 2048

    static func readRootFile(at url: URL, named name: String) -> Data? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        func read(_ offset: Int, _ length: Int) -> Data? {
            guard (try? handle.seek(toOffset: UInt64(offset))) != nil else { return nil }
            return try? handle.read(upToCount: length)
        }
        // Primärer Volume-Deskriptor in Sektor 16
        guard let pvd = read(16 * sector, sector), pvd.count == sector, pvd[0] == 1,
              String(decoding: pvd[1..<6], as: UTF8.self) == "CD001" else { return nil }
        let rootRecord = pvd.subdata(in: 156..<190)
        let rootLBA = Int(rootRecord.le32(2))
        let rootSize = min(Int(rootRecord.le32(10)), 1 << 20)
        guard rootLBA > 0, let directory = read(rootLBA * sector, rootSize) else { return nil }
        return entry(in: directory, named: name).flatMap { lba, size in read(lba * sector, min(size, 1 << 20)) }
    }

    /// Sucht einen Eintrag im Verzeichnis (Name ohne „;1“, Groß-/Kleinschreibung egal).
    static func entry(in directory: Data, named name: String) -> (lba: Int, size: Int)? {
        var offset = 0
        let wanted = name.uppercased()
        while offset < directory.count {
            let length = Int(directory[directory.startIndex + offset])
            if length == 0 {
                // Rest des Sektors ist leer → zum nächsten Sektor springen
                let next = (offset / sector + 1) * sector
                if next <= offset || next >= directory.count { break }
                offset = next
                continue
            }
            guard offset + length <= directory.count, length >= 34 else { break }
            let record = directory.subdata(in: (directory.startIndex + offset)..<(directory.startIndex + offset + length))
            let nameLength = Int(record[32])
            if 33 + nameLength <= record.count {
                var entryName = String(decoding: record[33..<(33 + nameLength)], as: UTF8.self).uppercased()
                if let semicolon = entryName.firstIndex(of: ";") { entryName = String(entryName[..<semicolon]) }
                if entryName.hasSuffix(".") { entryName.removeLast() }
                if entryName == wanted { return (Int(record.le32(2)), Int(record.le32(10))) }
            }
            offset += length
        }
        return nil
    }
}

extension Data {
    /// Little-Endian UInt32 ab Position (relativ zum Anfang)
    func le32(_ at: Int) -> UInt32 {
        let i = startIndex + at
        guard i + 4 <= endIndex else { return 0 }
        return UInt32(self[i]) | UInt32(self[i + 1]) << 8 | UInt32(self[i + 2]) << 16 | UInt32(self[i + 3]) << 24
    }
}
