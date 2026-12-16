import Foundation

/// A blocking TCP socket on this computer only.
final class Socket {
    private let fd: Int32

    private init(_ fd: Int32) {
        self.fd = fd
        var on: Int32 = 1
        setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &on, socklen_t(MemoryLayout<Int32>.size))
    }

    convenience init?(listeningOn port: UInt16) {
        self.init(socket(AF_INET, SOCK_STREAM, 0))
        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &on, socklen_t(MemoryLayout<Int32>.size))
        guard Self.withLoopback(port, { bind(fd, $0, $1) }) == 0, listen(fd, 1) == 0 else {
            close()
            return nil
        }
    }

    convenience init?(connectingTo port: UInt16) {
        self.init(socket(AF_INET, SOCK_STREAM, 0))
        guard Self.withLoopback(port, { connect(fd, $0, $1) }) == 0 else {
            close()
            return nil
        }
    }

    func accept() -> Socket? {
        let client = Darwin.accept(fd, nil, nil)
        return client < 0 ? nil : Socket(client)
    }

    /// Waits for data. Nil once the other side is gone.
    func read() -> [UInt8]? {
        let data = [UInt8](unsafeUninitializedCapacity: 1 << 16) { buffer, count in
            count = max(0, recv(fd, buffer.baseAddress, buffer.count, 0))
        }
        return data.isEmpty ? nil : data
    }

    func write(_ data: [UInt8]) -> Bool {
        data.withUnsafeBytes { bytes in
            var sent = 0
            while sent < bytes.count {
                let count = send(fd, bytes.baseAddress! + sent, bytes.count - sent, 0)
                if count <= 0 { return false }
                sent += count
            }
            return true
        }
    }

    /// Wakes up a thread blocked on this socket, which `close` alone doesn't.
    func shutdown() { Darwin.shutdown(fd, SHUT_RDWR) }

    func close() { Darwin.close(fd) }

    private static func withLoopback(_ port: UInt16, _ body: (UnsafePointer<sockaddr>, socklen_t) -> Int32) -> Int32 {
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = port.bigEndian
        address.sin_addr.s_addr = INADDR_LOOPBACK.bigEndian
        return withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                body($0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
    }
}
