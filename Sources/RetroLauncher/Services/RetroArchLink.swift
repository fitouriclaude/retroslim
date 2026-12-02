import Foundation
import Network

/// Steuert ein laufendes RetroArch über dessen Netzwerkbefehle (UDP, nur lokal).
/// Voraussetzung: network_cmd_enable = true (setzt der Launcher beim Start).
final class RetroArchLink: @unchecked Sendable {
    private let connection: NWConnection

    init(port: Int) {
        let nwPort = NWEndpoint.Port(rawValue: UInt16(clamping: port)) ?? 55355
        connection = NWConnection(host: NWEndpoint.Host("127.0.0.1"), port: nwPort, using: .udp)
        connection.start(queue: DispatchQueue(label: "retrolauncher.retroarch-link"))
    }

    /// Befehle laut RetroArch-Dokumentation, z. B. PAUSE_TOGGLE, SAVE_STATE, SET_SHADER <Pfad>, QUIT.
    func send(_ command: String) {
        connection.send(content: Data(command.utf8), completion: .contentProcessed { _ in })
    }

    func send(_ command: String, times: Int) {
        guard times > 0 else { return }
        for _ in 0..<times { send(command) }
    }

    func close() { connection.cancel() }

    deinit { connection.cancel() }
}
