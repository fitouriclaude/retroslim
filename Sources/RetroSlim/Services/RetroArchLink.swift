import Foundation
import Network

/// Controls a running RetroArch via its network commands (UDP, local only).
/// Requirement: network_cmd_enable = true (set by the launcher at launch).
final class RetroArchLink: @unchecked Sendable {
    private let connection: NWConnection

    init(port: Int) {
        let nwPort = NWEndpoint.Port(rawValue: UInt16(clamping: port)) ?? 55355
        connection = NWConnection(host: NWEndpoint.Host("127.0.0.1"), port: nwPort, using: .udp)
        connection.start(queue: DispatchQueue(label: "retrolauncher.retroarch-link"))
    }

    /// Commands as in the RetroArch documentation, e.g. PAUSE_TOGGLE, SAVE_STATE, SET_SHADER <path>, QUIT.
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
