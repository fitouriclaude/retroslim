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

    private let pacer = DispatchQueue(label: "retroslim.retroarch-link.pacer")
    private let lock = NSLock()
    private var nextSlot = DispatchTime.now()

    /// Commands as in the RetroArch documentation, e.g. PAUSE_TOGGLE, SAVE_STATE, SET_SHADER <path>, QUIT.
    /// RetroArch reads one command per frame and treats hotkey commands like a key press (edge-triggered):
    /// two identical commands in consecutive frames count only once. So every command gets its own slot
    /// with a free frame in between – otherwise cheat pointers, save slots and volume steps got lost.
    func send(_ command: String) {
        lock.lock()
        let now = DispatchTime.now()
        let at: DispatchTime = max(now, nextSlot)
        nextSlot = at + .milliseconds(Self.spacingMs)
        lock.unlock()
        let data = Data(command.utf8)
        pacer.asyncAfter(deadline: at) { [connection] in
            connection.send(content: data, completion: .contentProcessed { _ in })
        }
    }

    /// Gap between two commands (≈ 3 frames at 60 Hz, > 2 frames at 50 Hz)
    static let spacingMs = 50

    func send(_ command: String, times: Int) {
        guard times > 0 else { return }
        for _ in 0..<times { send(command) }
    }

    func close() { connection.cancel() }

    deinit { connection.cancel() }
}
