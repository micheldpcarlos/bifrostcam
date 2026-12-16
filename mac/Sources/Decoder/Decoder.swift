import CoreMedia
import VideoToolbox

/// Decodes H.264 pictures one by one, each before `decode` returns.
final class Decoder {
    private let onFrame: (CVPixelBuffer) -> Void
    private var session: VTDecompressionSession?
    private var format: CMVideoFormatDescription?
    private var parameterSets: [[UInt8]] = []

    init(onFrame: @escaping (CVPixelBuffer) -> Void) { self.onFrame = onFrame }

    deinit { session.map(VTDecompressionSessionInvalidate) }

    func decode(_ picture: [UInt8]) {
        let units = Self.units(in: picture)
        let sets = units.filter { [7, 8].contains($0.first! & 0x1F) }.map(Array.init)
        if sets.count >= 2, sets != parameterSets { open(sets) }
        guard let session, let format else { return }

        // VideoToolbox wants each unit's length in front of it instead of a start code.
        var data: [UInt8] = []
        data.reserveCapacity(picture.count)
        for unit in units where [1, 5].contains(unit.first! & 0x1F) {
            withUnsafeBytes(of: UInt32(unit.count).bigEndian) { data += $0 }
            data += unit
        }
        guard !data.isEmpty, let sample = Self.sample(data, format) else { return }
        VTDecompressionSessionDecodeFrame(session, sampleBuffer: sample, flags: [], infoFlagsOut: nil) {
            [onFrame] status, _, image, _, _ in
            if status == noErr, let image { onFrame(image) }
        }
    }

    private func open(_ sets: [[UInt8]]) {
        session.map(VTDecompressionSessionInvalidate)
        session = nil
        parameterSets = sets
        let data = sets.flatMap { $0 }
        data.withUnsafeBufferPointer { bytes in
            var offset = 0
            let pointers = sets.map { set in
                defer { offset += set.count }
                return bytes.baseAddress! + offset
            }
            CMVideoFormatDescriptionCreateFromH264ParameterSets(
                allocator: nil, parameterSetCount: sets.count, parameterSetPointers: pointers,
                parameterSetSizes: sets.map(\.count), nalUnitHeaderLength: 4, formatDescriptionOut: &format
            )
        }
        guard let format else { return }
        let pixels = [kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_420YpCbCr8Planar] as CFDictionary
        VTDecompressionSessionCreate(
            allocator: nil, formatDescription: format, decoderSpecification: nil,
            imageBufferAttributes: pixels, outputCallback: nil, decompressionSessionOut: &session
        )
        if let session {
            VTSessionSetProperty(session, key: kVTDecompressionPropertyKey_RealTime, value: kCFBooleanTrue)
            // Phones use the matrix of older TVs. YUV4MPEG can't say so, and OBS assumes the HD one.
            VTSessionSetProperty(
                session, key: kVTDecompressionPropertyKey_PixelTransferProperties,
                value: [kVTPixelTransferPropertyKey_DestinationYCbCrMatrix: kCVImageBufferYCbCrMatrix_ITU_R_709_2] as CFDictionary
            )
        } else {
            print("bifrostcam: this Mac couldn't start its video decoder")
        }
    }

    private static func sample(_ data: [UInt8], _ format: CMVideoFormatDescription) -> CMSampleBuffer? {
        var block: CMBlockBuffer?
        CMBlockBufferCreateWithMemoryBlock(
            allocator: nil, memoryBlock: nil, blockLength: data.count, blockAllocator: nil,
            customBlockSource: nil, offsetToData: 0, dataLength: data.count,
            flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block
        )
        guard let block else { return nil }
        CMBlockBufferReplaceDataBytes(with: data, blockBuffer: block, offsetIntoDestination: 0, dataLength: data.count)
        var sample: CMSampleBuffer?
        CMSampleBufferCreateReady(
            allocator: nil, dataBuffer: block, formatDescription: format, sampleCount: 1,
            sampleTimingEntryCount: 0, sampleTimingArray: nil, sampleSizeEntryCount: 1,
            sampleSizeArray: [data.count], sampleBufferOut: &sample
        )
        return sample
    }

    /// Splits on the 00 00 01 start codes, without the zeros that may come before one.
    private static func units(in picture: [UInt8]) -> [ArraySlice<UInt8>] {
        var units: [ArraySlice<UInt8>] = []
        picture.withUnsafeBufferPointer { bytes in
            var start: Int?
            func end(at index: Int) {
                guard let start else { return }
                var end = index
                while end > start, bytes[end - 1] == 0 { end -= 1 }
                if end > start { units.append(picture[start..<end]) }
            }
            var i = 0
            while i + 2 < bytes.count {
                if bytes[i + 2] > 1 {
                    i += 3
                } else if bytes[i] == 0, bytes[i + 1] == 0, bytes[i + 2] == 1 {
                    end(at: i)
                    start = i + 3
                    i += 3
                } else {
                    i += 1
                }
            }
            end(at: bytes.count)
        }
        return units
    }
}
