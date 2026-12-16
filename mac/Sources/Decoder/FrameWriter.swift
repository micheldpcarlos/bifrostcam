import CoreVideo
import Foundation

/// Sends frames to OBS as YUV4MPEG. If OBS falls behind it gets the newest one, so the delay
/// can't grow.
final class FrameWriter {
    private let socket: Socket
    private let onGone: () -> Void
    private let condition = NSCondition()
    private let done = DispatchSemaphore(value: 0)
    private var latest: CVPixelBuffer?
    private var finished = false

    init(to socket: Socket, onGone: @escaping () -> Void) {
        self.socket = socket
        self.onGone = onGone
        let thread = Thread { [self] in run() }
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    func offer(_ frame: CVPixelBuffer) {
        condition.lock()
        latest = frame
        condition.signal()
        condition.unlock()
    }

    func finish() {
        condition.lock()
        finished = true
        condition.signal()
        condition.unlock()
        socket.shutdown()
        done.wait()
    }

    private func run() {
        defer { done.signal() }
        var size = (0, 0)
        while let frame = next() {
            let now = (CVPixelBufferGetWidth(frame), CVPixelBufferGetHeight(frame))
            var data: [UInt8] = []
            if size == (0, 0) {
                // OBS paces frames by this rate. Claiming more than the phone sends makes it show
                // each one when it arrives.
                data += "YUV4MPEG2 W\(now.0) H\(now.1) F120:1 Ip A1:1 C420mpeg2 XCOLORRANGE=LIMITED\n".utf8
                size = now
            }
            guard now == size else { break }
            data += "FRAME\n".utf8
            Self.append(frame, to: &data)
            if !socket.write(data) { break }
        }
        onGone()
    }

    private func next() -> CVPixelBuffer? {
        condition.lock()
        defer { condition.unlock() }
        while latest == nil && !finished { condition.wait() }
        defer { latest = nil }
        return finished ? nil : latest
    }

    private static func append(_ frame: CVPixelBuffer, to data: inout [UInt8]) {
        CVPixelBufferLockBaseAddress(frame, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(frame, .readOnly) }
        data.reserveCapacity(data.count + CVPixelBufferGetWidth(frame) * CVPixelBufferGetHeight(frame) * 3 / 2)
        for plane in 0..<CVPixelBufferGetPlaneCount(frame) {
            let width = CVPixelBufferGetWidthOfPlane(frame, plane)
            let stride = CVPixelBufferGetBytesPerRowOfPlane(frame, plane)
            let base = CVPixelBufferGetBaseAddressOfPlane(frame, plane)!
            for row in 0..<CVPixelBufferGetHeightOfPlane(frame, plane) {
                data += UnsafeRawBufferPointer(start: base + row * stride, count: width)
            }
        }
    }
}
