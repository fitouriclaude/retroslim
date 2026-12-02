import Foundation
import Observation

/// Optionales Modul: lädt Texturpakete von einer konfigurierten Quelle und legt sie im Zielordner ab.
@MainActor @Observable
final class TextureService {
    enum Status: Equatable {
        case idle, running
        case done(String)
        case failed(String)
    }

    var status: [String: Status] = [:]

    func download(_ pack: TexturePack) {
        guard status[pack.id] != .running else { return }
        status[pack.id] = .running
        Task {
            do {
                let message = try await Self.perform(pack)
                status[pack.id] = .done(message)
            } catch {
                status[pack.id] = .failed(error.localizedDescription)
            }
        }
    }

    nonisolated static func perform(_ pack: TexturePack) async throws -> String {
        guard let url = URL(string: pack.url), let scheme = url.scheme?.lowercased(), ["https", "http"].contains(scheme) else {
            throw SimpleError("Ungültige URL: \(pack.url)")
        }
        let target = URL(fileURLWithPath: pack.targetDir.expandingTilde, isDirectory: true)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)

        let (tempFile, response) = try await URLSession.shared.download(from: url)
        defer { try? FileManager.default.removeItem(at: tempFile) }
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw SimpleError("Server antwortete mit HTTP \(http.statusCode)")
        }
        let name = response.suggestedFilename ?? url.lastPathComponent

        if pack.unzip && name.lowercased().hasSuffix(".zip") {
            let ditto = Process()
            ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            ditto.arguments = ["-x", "-k", tempFile.path, target.path]
            try ditto.run()
            ditto.waitUntilExit()
            guard ditto.terminationStatus == 0 else { throw SimpleError("Entpacken fehlgeschlagen (ditto \(ditto.terminationStatus))") }
            return "Entpackt nach \(target.path.abbreviatingTilde)"
        }
        let destination = target.appendingPathComponent(name)
        if FileManager.default.fileExists(atPath: destination.path) { try FileManager.default.removeItem(at: destination) }
        try FileManager.default.copyItem(at: tempFile, to: destination)
        return "Gespeichert: \(destination.path.abbreviatingTilde)"
    }
}
