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
    /// `after`: wait at least this long (ms) – still in order with everything sent before and after.
    func send(_ command: String, after delay: Int = 0) {
        lock.lock()
        let now = DispatchTime.now()
        let at: DispatchTime = max(now + .milliseconds(delay), nextSlot)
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

    /// Without the pacer: for held keys (REWIND) that must reach RetroArch in every frame.
    func sendNow(_ command: String) {
        connection.send(content: Data(command.utf8), completion: .contentProcessed { _ in })
    }

    func close() { connection.cancel() }

    /// Asks RetroArch for its version and waits briefly for the answer. It answers only once its main loop runs,
    /// i.e. the game is loaded – that is the start signal. Blocking, call it off the main thread.
    /// Never use GET_STATUS for this: RetroArch 1.22.2 crashes on it while a core starts.
    static func ping(port: Int, timeout: Double = 0.25) -> String? {
        let fd = socket(AF_INET, SOCK_DGRAM, 0)
        guard fd >= 0 else { return nil }
        defer { Darwin.close(fd) }
        var wait = timeval(tv_sec: 0, tv_usec: Int32(timeout * 1_000_000))
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &wait, socklen_t(MemoryLayout<timeval>.size))
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = in_port_t(UInt16(clamping: port).bigEndian)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        let message = Array("VERSION".utf8)
        let sent = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                sendto(fd, message, message.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard sent == message.count else { return nil }
        var buffer = [UInt8](repeating: 0, count: 128)
        let count = recv(fd, &buffer, buffer.count, 0)
        guard count > 0 else { return nil }
        let answer = String(decoding: buffer[0..<count], as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return answer.isEmpty ? nil : answer
    }

    deinit { connection.cancel() }
}
