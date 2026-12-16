/// Takes the H.264 pictures out of the MPEG-TS that the phone's TsMuxer writes.
struct Demuxer {
    private static let packet = 188
    private static let videoPid = 0x100

    private var pending: [UInt8] = []
    private var picture: [UInt8] = []

    mutating func feed(_ data: [UInt8], onPicture: ([UInt8]) -> Void) {
        pending += data
        var offset = 0
        while pending.count - offset >= Self.packet {
            read(pending[offset..<offset + Self.packet], onPicture)
            offset += Self.packet
        }
        pending.removeFirst(offset)
    }

    private mutating func read(_ packet: ArraySlice<UInt8>, _ onPicture: ([UInt8]) -> Void) {
        let base = packet.startIndex
        let pid = Int(packet[base + 1] & 0x1F) << 8 | Int(packet[base + 2])
        guard packet[base] == 0x47, pid == Self.videoPid else { return }

        let isStart = packet[base + 1] & 0x40 != 0
        let hasAdaptation = packet[base + 3] & 0x20 != 0
        var payload = base + 4
        if hasAdaptation { payload += 1 + Int(packet[payload]) }
        guard payload < packet.endIndex else { return }

        if isStart {
            flush(onPicture)
            // Skip the PES header, whose ninth byte says how many more follow.
            guard payload + 8 < packet.endIndex else { return }
            payload += 9 + Int(packet[payload + 8])
            guard payload <= packet.endIndex else { return }
        }
        picture += packet[payload...]
        // Only a picture's first and last packets have this field, the last one to fill it up.
        // Going by that saves waiting for the next picture to know this one is complete.
        if hasAdaptation && !isStart { flush(onPicture) }
    }

    private mutating func flush(_ onPicture: ([UInt8]) -> Void) {
        guard !picture.isEmpty else { return }
        onPicture(picture)
        picture.removeAll(keepingCapacity: true)
    }
}
