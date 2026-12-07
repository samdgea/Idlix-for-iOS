import Foundation
import AVFoundation
import CoreMedia
import AudioToolbox

// MARK: - Packet sync detection

enum TransportStreamPacketScanner {
    static let packetSize = 188
    static let syncByte: UInt8 = 0x47

    /// Returns the byte offset of the first valid 188-byte MPEG-TS packet, if present.
    static func syncOffset(in data: Data) -> Int? {
        let count = data.count
        guard count >= packetSize else { return nil }
        let searchLimit = min(count - packetSize, packetSize * 2)
        return data.withUnsafeBytes { raw -> Int? in
            guard let base = raw.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return nil }
            for offset in 0...searchLimit {
                guard base[offset] == syncByte else { continue }
                if offset + packetSize * 2 < count {
                    if base[offset + packetSize] == syncByte && base[offset + packetSize * 2] == syncByte {
                        return offset
                    }
                } else if offset + packetSize < count {
                    if base[offset + packetSize] == syncByte {
                        return offset
                    }
                } else {
                    return offset
                }
            }
            return nil
        }
    }
}

// MARK: - Remuxer entry point

enum TransportStreamRemuxer {
    static func remux(
        video: LocalHlsTrack,
        audio: LocalHlsTrack?,
        audioContainer: HlsSegmentContainer?,
        output: URL,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws {
        let reader = HlsSegmentPayloadReader()
        let videoDemuxer = TsDemuxer(extractVideo: true, extractAudio: audio == nil)
        let audioDemuxer: TsDemuxer? = (audio != nil && audioContainer == .mpegTS)
            ? TsDemuxer(extractVideo: false, extractAudio: true)
            : nil
        let adtsReader: AdtsStreamParser? = (audio != nil && audioContainer == .adts)
            ? AdtsStreamParser()
            : nil

        let session = try Mp4PassthroughWriter(outputURL: output, expectAudio: audio != nil)

        let totalSegments = max(1, video.segments.count + (audio?.segments.count ?? 0))
        var processedSegments = 0

        var videoIndex = 0
        var audioIndex = 0
        let audioSegments = audio?.segments ?? []

        // Interleave separate tracks by their latest parsed timestamp so AVAssetWriter
        // receives audio and video in roughly chronological order without buffering the whole file.
        while videoIndex < video.segments.count || audioIndex < audioSegments.count {
            try Task.checkCancellation()

            let readVideoNext: Bool
            if videoIndex >= video.segments.count {
                readVideoNext = false
            } else if audioIndex >= audioSegments.count {
                readVideoNext = true
            } else {
                let vTime = videoDemuxer.lastTimestampSeconds
                let aTime = audioDemuxer?.lastTimestampSeconds ?? adtsReader?.lastTimestampSeconds ?? 0
                readVideoNext = vTime <= aTime
            }

            if readVideoNext {
                let seg = video.segments[videoIndex]
                videoIndex += 1
                let samples = try autoreleasepool {
                    let data = try reader.payload(for: seg)
                    return videoDemuxer.feed(data)
                }
                for sample in samples {
                    try await session.enqueue(sample)
                }
            } else {
                let seg = audioSegments[audioIndex]
                audioIndex += 1
                let samples = try autoreleasepool { () -> [DemuxedSample] in
                    let data = try reader.payload(for: seg)
                    if let audioDemuxer {
                        return audioDemuxer.feed(data)
                    } else if let adtsReader {
                        return adtsReader.feedSegment(data)
                    }
                    return []
                }
                for sample in samples {
                    try await session.enqueue(sample)
                }
            }

            processedSegments += 1
            progress(min(0.95, Double(processedSegments) / Double(totalSegments) * 0.95))
        }

        for sample in videoDemuxer.flush() {
            try await session.enqueue(sample)
        }
        if let audioDemuxer {
            for sample in audioDemuxer.flush() {
                try await session.enqueue(sample)
            }
        }
        if let adtsReader {
            for sample in adtsReader.flush() {
                try await session.enqueue(sample)
            }
        }

        try await session.finish()
        progress(1.0)
    }
}

// MARK: - Demuxed sample representation

private enum DemuxedSample {
    case video(VideoSample)
    case audio(AudioSample)
}

private struct VideoSample {
    let data: Data
    let pts: Int64 // 90 kHz ticks
    let dts: Int64 // 90 kHz ticks
    let isKeyframe: Bool
    let formatDescription: CMVideoFormatDescription
}

private struct AudioSample {
    let data: Data
    let pts: Int64 // 90 kHz ticks
    let sampleCount: Int
    let sampleRate: Int
    let formatDescription: CMAudioFormatDescription
}

// MARK: - MPEG-TS Demuxer

private final class TsDemuxer {
    private enum VideoCodec {
        case h264
        case h265
    }

    private let extractVideo: Bool
    private let extractAudio: Bool

    private var pmtPid: UInt16?
    private var videoPid: UInt16?
    private var audioPid: UInt16?
    private var videoCodec: VideoCodec?

    private var videoPesBuffer = Data()
    private var videoPts: Int64?
    private var videoDts: Int64?
    private var hasActiveVideoPes = false

    private var audioPesBuffer = Data()
    private var audioPts: Int64?
    private var hasActiveAudioPes = false

    // Parameter sets for video format description
    private var h264Sps: Data?
    private var h264Pps: Data?
    private var h265Vps: Data?
    private var h265Sps: Data?
    private var h265Pps: Data?
    private var videoFormatDesc: CMVideoFormatDescription?

    // ADTS parser for audio PES payload
    private let adtsParser = AdtsStreamParser()

    // 33-bit 90kHz PTS rollover tracking
    private var lastRawPts: Int64?
    private var ptsRolloverOffset: Int64 = 0

    private(set) var lastTimestampSeconds: Double = 0

    init(extractVideo: Bool, extractAudio: Bool) {
        self.extractVideo = extractVideo
        self.extractAudio = extractAudio
    }

    func feed(_ data: Data) -> [DemuxedSample] {
        guard let startOffset = TransportStreamPacketScanner.syncOffset(in: data) else {
            return []
        }

        var output: [DemuxedSample] = []
        let packetSize = TransportStreamPacketScanner.packetSize
        let count = data.count

        data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
            var offset = startOffset
            while offset + packetSize <= count {
                if base[offset] != TransportStreamPacketScanner.syncByte {
                    // Attempt resync within remaining data
                    offset += 1
                    continue
                }
                parsePacket(base + offset, output: &output)
                offset += packetSize
            }
        }
        return output
    }

    func flush() -> [DemuxedSample] {
        var output: [DemuxedSample] = []
        if hasActiveVideoPes {
            flushVideoPes(into: &output)
        }
        if hasActiveAudioPes {
            flushAudioPes(into: &output)
        }
        output.append(contentsOf: adtsParser.flush())
        return output
    }

    private func parsePacket(_ pkt: UnsafePointer<UInt8>, output: inout [DemuxedSample]) {
        let tei = (pkt[1] & 0x80) != 0
        if tei { return }

        let pusi = (pkt[1] & 0x40) != 0
        let pid = (UInt16(pkt[1] & 0x1F) << 8) | UInt16(pkt[2])
        let adaptationControl = (pkt[3] >> 4) & 0x03
        let hasAdaptation = (adaptationControl & 0x02) != 0
        let hasPayload = (adaptationControl & 0x01) != 0
        guard hasPayload else { return }

        var payloadStart = 4
        if hasAdaptation {
            let adaptationLength = Int(pkt[4])
            payloadStart = 5 + adaptationLength
        }
        guard payloadStart < 188 else { return }
        let payloadLength = 188 - payloadStart

        if pid == 0x0000 {
            parsePAT(pkt + payloadStart, length: payloadLength, pusi: pusi)
        } else if let pmt = pmtPid, pid == pmt {
            parsePMT(pkt + payloadStart, length: payloadLength, pusi: pusi)
        } else if extractVideo, let vPid = videoPid, pid == vPid {
            if pusi {
                if hasActiveVideoPes {
                    flushVideoPes(into: &output)
                }
                startPes(pkt + payloadStart, length: payloadLength, isVideo: true)
            } else if hasActiveVideoPes {
                videoPesBuffer.append(pkt + payloadStart, count: payloadLength)
            }
        } else if extractAudio, let aPid = audioPid, pid == aPid {
            if pusi {
                if hasActiveAudioPes {
                    flushAudioPes(into: &output)
                }
                startPes(pkt + payloadStart, length: payloadLength, isVideo: false)
            } else if hasActiveAudioPes {
                audioPesBuffer.append(pkt + payloadStart, count: payloadLength)
            }
        }
    }

    private func parsePAT(_ ptr: UnsafePointer<UInt8>, length: Int, pusi: Bool) {
        var pos = 0
        if pusi {
            guard length > 1 else { return }
            pos = 1 + Int(ptr[0])
        }
        guard pos + 8 <= length else { return }
        guard ptr[pos] == 0x00 else { return } // table_id == PAT

        let sectionLength = (Int(ptr[pos + 1] & 0x0F) << 8) | Int(ptr[pos + 2])
        let sectionEnd = min(length, pos + 3 + sectionLength - 4) // exclude CRC32
        var i = pos + 8
        while i + 4 <= sectionEnd {
            let programNumber = (UInt16(ptr[i]) << 8) | UInt16(ptr[i + 1])
            let pid = (UInt16(ptr[i + 2] & 0x1F) << 8) | UInt16(ptr[i + 3])
            if programNumber != 0 {
                pmtPid = pid
                return
            }
            i += 4
        }
    }

    private func parsePMT(_ ptr: UnsafePointer<UInt8>, length: Int, pusi: Bool) {
        var pos = 0
        if pusi {
            guard length > 1 else { return }
            pos = 1 + Int(ptr[0])
        }
        guard pos + 12 <= length else { return }
        guard ptr[pos] == 0x02 else { return } // table_id == PMT

        let sectionLength = (Int(ptr[pos + 1] & 0x0F) << 8) | Int(ptr[pos + 2])
        let programInfoLength = (Int(ptr[pos + 10] & 0x0F) << 8) | Int(ptr[pos + 11])
        let sectionEnd = min(length, pos + 3 + sectionLength - 4)
        var i = pos + 12 + programInfoLength

        while i + 5 <= sectionEnd {
            let streamType = ptr[i]
            let elementaryPid = (UInt16(ptr[i + 1] & 0x1F) << 8) | UInt16(ptr[i + 2])
            let esInfoLength = (Int(ptr[i + 3] & 0x0F) << 8) | Int(ptr[i + 4])

            switch streamType {
            case 0x1B: // H.264 / AVC
                if videoPid == nil {
                    videoPid = elementaryPid
                    videoCodec = .h264
                }
            case 0x24: // H.265 / HEVC
                if videoPid == nil {
                    videoPid = elementaryPid
                    videoCodec = .h265
                }
            case 0x0F: // AAC ADTS
                if audioPid == nil {
                    audioPid = elementaryPid
                }
            default:
                break
            }

            i += 5 + esInfoLength
        }
    }

    private func startPes(_ ptr: UnsafePointer<UInt8>, length: Int, isVideo: Bool) {
        guard length >= 9, ptr[0] == 0x00, ptr[1] == 0x00, ptr[2] == 0x01 else {
            return
        }
        let ptsDtsFlags = (ptr[7] >> 6) & 0x03
        let headerDataLength = Int(ptr[8])
        let payloadOffset = 9 + headerDataLength
        guard payloadOffset <= length else { return }

        var pts: Int64?
        var dts: Int64?
        if (ptsDtsFlags == 0x02 || ptsDtsFlags == 0x03), length >= 14 {
            pts = unwrapTimestamp(parsePesTimestamp(ptr + 9))
        }
        if ptsDtsFlags == 0x03, length >= 19 {
            dts = unwrapTimestamp(parsePesTimestamp(ptr + 14))
        } else {
            dts = pts
        }

        if let pts {
            lastTimestampSeconds = max(lastTimestampSeconds, Double(pts) / 90_000.0)
        }

        if isVideo {
            videoPesBuffer.removeAll(keepingCapacity: true)
            videoPesBuffer.append(ptr + payloadOffset, count: length - payloadOffset)
            videoPts = pts
            videoDts = dts
            hasActiveVideoPes = true
        } else {
            audioPesBuffer.removeAll(keepingCapacity: true)
            audioPesBuffer.append(ptr + payloadOffset, count: length - payloadOffset)
            audioPts = pts
            hasActiveAudioPes = true
        }
    }

    private func parsePesTimestamp(_ ptr: UnsafePointer<UInt8>) -> Int64 {
        let p0 = Int64((ptr[0] >> 1) & 0x07) << 30
        let p1 = Int64(ptr[1]) << 22
        let p2 = Int64((ptr[2] >> 1) & 0x7F) << 15
        let p3 = Int64(ptr[3]) << 7
        let p4 = Int64((ptr[4] >> 1) & 0x7F)
        return p0 | p1 | p2 | p3 | p4
    }

    private func unwrapTimestamp(_ raw: Int64) -> Int64 {
        let period: Int64 = 1 << 33
        if let prev = lastRawPts {
            let diff = raw - prev
            if diff < -(period / 2) {
                ptsRolloverOffset += period
            } else if diff > (period / 2) {
                // Out-of-order B-frame across rollover boundary
                return raw + ptsRolloverOffset - period
            }
        }
        lastRawPts = raw
        return raw + ptsRolloverOffset
    }

    private func flushVideoPes(into output: inout [DemuxedSample]) {
        hasActiveVideoPes = false
        guard !videoPesBuffer.isEmpty, let pts = videoPts, let codec = videoCodec else {
            videoPesBuffer.removeAll(keepingCapacity: true)
            return
        }
        let dts = videoDts ?? pts
        let nalUnits = splitAnnexBNalUnits(videoPesBuffer)
        videoPesBuffer.removeAll(keepingCapacity: true)

        var framePayload = Data()
        var isKeyframe = false

        switch codec {
        case .h264:
            for nal in nalUnits {
                guard let firstByte = nal.first else { continue }
                let nalType = firstByte & 0x1F
                switch nalType {
                case 7: // SPS
                    if h264Sps != nal {
                        h264Sps = nal
                        rebuildH264FormatDescription()
                    }
                case 8: // PPS
                    if h264Pps != nal {
                        h264Pps = nal
                        rebuildH264FormatDescription()
                    }
                case 9, 10, 11: // AUD, End of Seq, End of Stream
                    continue
                default:
                    if nalType == 5 { isKeyframe = true }
                    appendLengthPrefixed(nal, to: &framePayload)
                }
            }
        case .h265:
            for nal in nalUnits {
                guard let firstByte = nal.first else { continue }
                let nalType = (firstByte >> 1) & 0x3F
                switch nalType {
                case 32: // VPS
                    if h265Vps != nal {
                        h265Vps = nal
                        rebuildH265FormatDescription()
                    }
                case 33: // SPS
                    if h265Sps != nal {
                        h265Sps = nal
                        rebuildH265FormatDescription()
                    }
                case 34: // PPS
                    if h265Pps != nal {
                        h265Pps = nal
                        rebuildH265FormatDescription()
                    }
                case 35: // AUD
                    continue
                default:
                    if (16...21).contains(nalType) { isKeyframe = true }
                    appendLengthPrefixed(nal, to: &framePayload)
                }
            }
        }

        guard !framePayload.isEmpty, let formatDesc = videoFormatDesc else { return }
        output.append(.video(VideoSample(
            data: framePayload,
            pts: pts,
            dts: dts,
            isKeyframe: isKeyframe,
            formatDescription: formatDesc
        )))
    }

    private func flushAudioPes(into output: inout [DemuxedSample]) {
        hasActiveAudioPes = false
        guard !audioPesBuffer.isEmpty else { return }
        let samples = adtsParser.feedPes(audioPesBuffer, pts: audioPts)
        audioPesBuffer.removeAll(keepingCapacity: true)
        output.append(contentsOf: samples)
    }

    private func appendLengthPrefixed(_ nal: Data, to buffer: inout Data) {
        var len = UInt32(nal.count).bigEndian
        withUnsafeBytes(of: &len) { buffer.append(contentsOf: $0) }
        buffer.append(nal)
    }

    private func rebuildH264FormatDescription() {
        guard let sps = h264Sps, let pps = h264Pps else { return }
        var desc: CMVideoFormatDescription?
        let status: OSStatus = sps.withUnsafeBytes { spsBuf in
            pps.withUnsafeBytes { ppsBuf in
                guard let spsPtr = spsBuf.baseAddress?.assumingMemoryBound(to: UInt8.self),
                      let ppsPtr = ppsBuf.baseAddress?.assumingMemoryBound(to: UInt8.self) else {
                    return -1
                }
                let ptrs: [UnsafePointer<UInt8>] = [spsPtr, ppsPtr]
                let sizes: [Int] = [sps.count, pps.count]
                return CMVideoFormatDescriptionCreateFromH264ParameterSets(
                    allocator: kCFAllocatorDefault,
                    parameterSetCount: 2,
                    parameterSetPointers: ptrs,
                    parameterSetSizes: sizes,
                    nalUnitHeaderLength: 4,
                    formatDescriptionOut: &desc
                )
            }
        }
        if status == noErr, let desc {
            videoFormatDesc = desc
        }
    }

    private func rebuildH265FormatDescription() {
        guard let vps = h265Vps, let sps = h265Sps, let pps = h265Pps else { return }
        var desc: CMVideoFormatDescription?
        let status: OSStatus = vps.withUnsafeBytes { vpsBuf in
            sps.withUnsafeBytes { spsBuf in
                pps.withUnsafeBytes { ppsBuf in
                    guard let vpsPtr = vpsBuf.baseAddress?.assumingMemoryBound(to: UInt8.self),
                          let spsPtr = spsBuf.baseAddress?.assumingMemoryBound(to: UInt8.self),
                          let ppsPtr = ppsBuf.baseAddress?.assumingMemoryBound(to: UInt8.self) else {
                        return -1
                    }
                    let ptrs: [UnsafePointer<UInt8>] = [vpsPtr, spsPtr, ppsPtr]
                    let sizes: [Int] = [vps.count, sps.count, pps.count]
                    return CMVideoFormatDescriptionCreateFromHEVCParameterSets(
                        allocator: kCFAllocatorDefault,
                        parameterSetCount: 3,
                        parameterSetPointers: ptrs,
                        parameterSetSizes: sizes,
                        nalUnitHeaderLength: 4,
                        extensions: nil,
                        formatDescriptionOut: &desc
                    )
                }
            }
        }
        if status == noErr, let desc {
            videoFormatDesc = desc
        }
    }

    private func splitAnnexBNalUnits(_ data: Data) -> [Data] {
        var units: [Data] = []
        let count = data.count
        guard count >= 4 else { return units }

        data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
            var i = 0
            var nalStart: Int?

            while i < count {
                var startCodeLen = 0
                if i + 3 < count && base[i] == 0 && base[i + 1] == 0 && base[i + 2] == 0 && base[i + 3] == 1 {
                    startCodeLen = 4
                } else if i + 2 < count && base[i] == 0 && base[i + 1] == 0 && base[i + 2] == 1 {
                    startCodeLen = 3
                }

                if startCodeLen > 0 {
                    if let start = nalStart, i > start {
                        units.append(Data(bytes: base + start, count: i - start))
                    }
                    i += startCodeLen
                    nalStart = i
                } else {
                    i += 1
                }
            }

            if let start = nalStart, count > start {
                units.append(Data(bytes: base + start, count: count - start))
            }
        }
        return units
    }
}

// MARK: - ADTS AAC Parser

private final class AdtsStreamParser {
    private static let sampleRates = [
        96_000, 88_200, 64_000, 48_000, 44_100, 32_000,
        24_000, 22_050, 16_000, 12_000, 11_025, 8_000, 7_350
    ]

    private var buffer = Data()
    private var currentPts: Int64 = 0
    private var hasPts = false
    private var formatDesc: CMAudioFormatDescription?
    private var lastConfigKey: UInt16 = 0

    private(set) var lastTimestampSeconds: Double = 0

    /// Parses a standalone HLS `.aac` segment (optional ID3v2 timestamp header followed by ADTS frames).
    func feedSegment(_ data: Data) -> [DemuxedSample] {
        var slice = data
        if let (id3Pts, endOffset) = parseLeadingID3Timestamp(slice) {
            if let id3Pts {
                currentPts = id3Pts
                hasPts = true
            }
            slice = slice.dropFirst(endOffset)
        }
        buffer.append(slice)
        return drainFrames()
    }

    func feedPes(_ data: Data, pts: Int64?) -> [DemuxedSample] {
        if let pts {
            // Re-sync to the PES PTS if this is the first packet or drift exceeds 20ms (1800 ticks)
            if !hasPts || abs(pts - currentPts) > 1800 {
                currentPts = pts
                hasPts = true
            }
        }
        buffer.append(data)
        return drainFrames()
    }

    func flush() -> [DemuxedSample] {
        let remaining = drainFrames()
        buffer.removeAll(keepingCapacity: false)
        return remaining
    }

    private func drainFrames() -> [DemuxedSample] {
        var output: [DemuxedSample] = []
        var offset = 0
        let count = buffer.count

        buffer.withUnsafeBytes { raw in
            guard let base = raw.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
            while offset + 7 <= count {
                // Find 12-bit ADTS syncword 0xFFF
                if base[offset] != 0xFF || (base[offset + 1] & 0xF6) != 0xF0 {
                    offset += 1
                    continue
                }

                let protectionAbsent = (base[offset + 1] & 0x01) != 0
                let headerSize = protectionAbsent ? 7 : 9
                let profile = Int((base[offset + 2] >> 6) & 0x03) // 0=Main, 1=LC, 2=SSR
                let freqIndex = Int((base[offset + 2] >> 2) & 0x0F)
                let channelConfig = Int(((base[offset + 2] & 0x01) << 2) | ((base[offset + 3] >> 6) & 0x03))
                let frameLength = (Int(base[offset + 3] & 0x03) << 11)
                    | (Int(base[offset + 4]) << 3)
                    | Int((base[offset + 5] >> 5) & 0x07)

                guard freqIndex < Self.sampleRates.count, frameLength >= headerSize else {
                    offset += 1
                    continue
                }
                guard offset + frameLength <= count else {
                    // Incomplete frame at end of buffer; keep for next packet
                    break
                }

                let sampleRate = Self.sampleRates[freqIndex]
                let channels = channelConfig == 7 ? 8 : max(1, channelConfig)
                let objectType = profile + 1
                let configKey = UInt16((objectType << 11) | (freqIndex << 7) | (channelConfig << 3))
                if formatDesc == nil || lastConfigKey != configKey {
                    formatDesc = Self.makeAudioFormatDescription(
                        objectType: objectType,
                        freqIndex: freqIndex,
                        channelConfig: channelConfig,
                        sampleRate: sampleRate,
                        channels: channels
                    )
                    lastConfigKey = configKey
                }

                if let formatDesc {
                    let payloadLength = frameLength - headerSize
                    let payload = Data(bytes: base + offset + headerSize, count: payloadLength)
                    let pts = currentPts
                    let frameDurationTicks = Int64((1024.0 * 90_000.0 / Double(sampleRate)).rounded())
                    currentPts += frameDurationTicks
                    lastTimestampSeconds = max(lastTimestampSeconds, Double(pts) / 90_000.0)

                    output.append(.audio(AudioSample(
                        data: payload,
                        pts: pts,
                        sampleCount: 1024,
                        sampleRate: sampleRate,
                        formatDescription: formatDesc
                    )))
                }

                offset += frameLength
            }
        }

        if offset > 0 {
            buffer.removeSubrange(0..<offset)
        }
        return output
    }

    private func parseLeadingID3Timestamp(_ data: Data) -> (Int64?, Int)? {
        guard data.count >= 10 else { return nil }
        let bytes = [UInt8](data.prefix(10))
        guard bytes[0] == 0x49, bytes[1] == 0x44, bytes[2] == 0x33 else { return nil } // "ID3"
        let size = (Int(bytes[6] & 0x7F) << 21)
            | (Int(bytes[7] & 0x7F) << 14)
            | (Int(bytes[8] & 0x7F) << 7)
            | Int(bytes[9] & 0x7F)
        let totalEnd = min(data.count, 10 + size)
        let tagData = data.subdata(in: 10..<totalEnd)
        let marker = Data("com.apple.streaming.transportStreamTimestamp\0".utf8)
        if let range = tagData.range(of: marker), range.upperBound + 8 <= tagData.endIndex {
            var ts: UInt64 = 0
            for b in tagData[range.upperBound..<(range.upperBound + 8)] {
                ts = (ts << 8) | UInt64(b)
            }
            return (Int64(ts & 0x1_FFFF_FFFF), totalEnd)
        }
        return (nil, totalEnd)
    }

    private static func makeAudioFormatDescription(
        objectType: Int,
        freqIndex: Int,
        channelConfig: Int,
        sampleRate: Int,
        channels: Int
    ) -> CMAudioFormatDescription? {
        var asbd = AudioStreamBasicDescription(
            mSampleRate: Float64(sampleRate),
            mFormatID: kAudioFormatMPEG4AAC,
            mFormatFlags: 0,
            mBytesPerPacket: 0,
            mFramesPerPacket: 1024,
            mBytesPerFrame: 0,
            mChannelsPerFrame: UInt32(channels),
            mBitsPerChannel: 0,
            mReserved: 0
        )

        // CoreMedia expects an ES_Descriptor (not raw 2-byte AudioSpecificConfig) as the magic cookie
        // for kAudioFormatMPEG4AAC so AVAssetWriter writes a valid esds atom into the MP4.
        let asc0 = UInt8(((objectType & 0x1F) << 3) | ((freqIndex >> 1) & 0x07))
        let asc1 = UInt8(((freqIndex & 0x01) << 7) | ((channelConfig & 0x0F) << 3))
        let esds: [UInt8] = [
            0x03, 0x19,             // ES_Descriptor tag, length 25
            0x00, 0x00,             // ES_ID
            0x00,                   // flags
            0x04, 0x11,             // DecoderConfigDescriptor tag, length 17
            0x40,                   // objectTypeIndication = Audio ISO/IEC 14496-3 (MPEG-4 Audio)
            0x15,                   // streamType = AudioStream (0x05 << 2 | 1)
            0x00, 0x00, 0x00,       // bufferSizeDB
            0x00, 0x01, 0xF4, 0x00, // maxBitrate (128000)
            0x00, 0x01, 0xF4, 0x00, // avgBitrate (128000)
            0x05, 0x02,             // DecSpecificInfoTag, length 2
            asc0, asc1,             // AudioSpecificConfig
            0x06, 0x01, 0x02        // SLConfigDescriptor
        ]

        var desc: CMAudioFormatDescription?
        let status = esds.withUnsafeBytes { cookiePtr in
            CMAudioFormatDescriptionCreate(
                allocator: kCFAllocatorDefault,
                asbd: &asbd,
                layoutSize: 0,
                layout: nil,
                magicCookieSize: esds.count,
                magicCookie: cookiePtr.baseAddress,
                extensions: nil,
                formatDescriptionOut: &desc
            )
        }
        return status == noErr ? desc : nil
    }
}

// MARK: - Passthrough MP4 Writer

private final class Mp4PassthroughWriter {
    private let writer: AVAssetWriter
    private let expectAudio: Bool

    private var videoInput: AVAssetWriterInput?
    private var audioInput: AVAssetWriterInput?
    private var videoFormatDesc: CMVideoFormatDescription?
    private var audioFormatDesc: CMAudioFormatDescription?

    private var started = false
    private var baseTimestamp: Int64 = 0
    private var pendingVideo: [VideoSample] = []
    private var pendingAudio: [AudioSample] = []
    private var videoMarkedFinished = false
    private var audioMarkedFinished = false

    /// Maximum samples to buffer while waiting for the first audio/video format descriptions.
    private let maxBootstrapSamples = 180

    init(outputURL: URL, expectAudio: Bool) throws {
        try? FileManager.default.removeItem(at: outputURL)
        self.writer = try AVAssetWriter(outputURL: outputURL, fileType: .mp4)
        self.writer.shouldOptimizeForNetworkUse = false
        self.expectAudio = expectAudio
    }

    func enqueue(_ sample: DemuxedSample) async throws {
        switch sample {
        case .video(let v):
            if videoFormatDesc == nil { videoFormatDesc = v.formatDescription }
            pendingVideo.append(v)
        case .audio(let a):
            if audioFormatDesc == nil { audioFormatDesc = a.formatDescription }
            pendingAudio.append(a)
        }

        if !started {
            let haveVideo = videoFormatDesc != nil
            let haveAudio = audioFormatDesc != nil
            if haveVideo && (haveAudio || (pendingVideo.count + pendingAudio.count) >= maxBootstrapSamples) {
                try startWritingSession()
                try await drainQueues(isFinishing: false)
            }
            return
        }

        try await drainQueues(isFinishing: false)
    }

    func finish() async throws {
        if !started {
            guard videoFormatDesc != nil else {
                throw OfflineExportError.missingCodecConfiguration
            }
            try startWritingSession()
        }

        try await drainQueues(isFinishing: true)

        if !videoMarkedFinished {
            videoInput?.markAsFinished()
            videoMarkedFinished = true
        }
        if !audioMarkedFinished {
            audioInput?.markAsFinished()
            audioMarkedFinished = true
        }

        await writer.finishWriting()
        if writer.status != .completed {
            throw OfflineExportError.writerFailed(writer.error?.localizedDescription ?? "status \(writer.status.rawValue)")
        }
    }

    private func startWritingSession() throws {
        guard let vDesc = videoFormatDesc else {
            throw OfflineExportError.missingCodecConfiguration
        }

        let vInput = AVAssetWriterInput(mediaType: .video, outputSettings: nil, sourceFormatHint: vDesc)
        vInput.expectsMediaDataInRealTime = false
        guard writer.canAdd(vInput) else {
            throw OfflineExportError.writerFailed("tidak dapat menambah track video")
        }
        writer.add(vInput)
        videoInput = vInput

        if let aDesc = audioFormatDesc {
            let aInput = AVAssetWriterInput(mediaType: .audio, outputSettings: nil, sourceFormatHint: aDesc)
            aInput.expectsMediaDataInRealTime = false
            if writer.canAdd(aInput) {
                writer.add(aInput)
                audioInput = aInput
            }
        }

        let minVideo = pendingVideo.map { min($0.pts, $0.dts) }.min()
        let minAudio = pendingAudio.map(\.pts).min()
        switch (minVideo, minAudio) {
        case let (v?, a?): baseTimestamp = min(v, a)
        case let (v?, nil): baseTimestamp = v
        case let (nil, a?): baseTimestamp = a
        case (nil, nil): baseTimestamp = 0
        }

        guard writer.startWriting() else {
            throw OfflineExportError.writerFailed(writer.error?.localizedDescription ?? "startWriting gagal")
        }
        writer.startSession(atSourceTime: .zero)
        started = true
    }

    /// Drains pending video and audio samples without deadlocking AVAssetWriter's interleaver.
    private func drainQueues(isFinishing: Bool) async throws {
        if audioInput == nil {
            pendingAudio.removeAll(keepingCapacity: false)
        }

        while true {
            if writer.status == .failed || writer.status == .cancelled {
                throw OfflineExportError.writerFailed(writer.error?.localizedDescription ?? "writer berhenti")
            }
            try Task.checkCancellation()

            var progressed = false

            if let vInput = videoInput, !pendingVideo.isEmpty, vInput.isReadyForMoreMediaData {
                let sample = pendingVideo.removeFirst()
                if let buffer = makeVideoSampleBuffer(sample) {
                    if !vInput.append(buffer) {
                        throw OfflineExportError.writerFailed(writer.error?.localizedDescription ?? "gagal menulis frame video")
                    }
                }
                progressed = true
            }

            if let aInput = audioInput, !pendingAudio.isEmpty, aInput.isReadyForMoreMediaData {
                let sample = pendingAudio.removeFirst()
                if let buffer = makeAudioSampleBuffer(sample) {
                    if !aInput.append(buffer) {
                        throw OfflineExportError.writerFailed(writer.error?.localizedDescription ?? "gagal menulis frame audio")
                    }
                }
                progressed = true
            }

            if isFinishing {
                if pendingVideo.isEmpty, !videoMarkedFinished, let vInput = videoInput {
                    vInput.markAsFinished()
                    videoMarkedFinished = true
                    progressed = true
                }
                if pendingAudio.isEmpty, !audioMarkedFinished, let aInput = audioInput {
                    aInput.markAsFinished()
                    audioMarkedFinished = true
                    progressed = true
                }
                if pendingVideo.isEmpty && pendingAudio.isEmpty {
                    break
                }
            }

            if !progressed {
                if !isFinishing {
                    // If one track has no queued samples yet, return so the caller can feed it
                    // instead of waiting on an input blocked by the interleaver.
                    let waitingOnEmptyTrack = (videoInput != nil && pendingVideo.isEmpty)
                        || (audioInput != nil && pendingAudio.isEmpty)
                    if waitingOnEmptyTrack || (pendingVideo.isEmpty && pendingAudio.isEmpty) {
                        break
                    }
                }
                try await Task.sleep(nanoseconds: 2_000_000)
            }
        }
    }

    private func makeVideoSampleBuffer(_ sample: VideoSample) -> CMSampleBuffer? {
        guard let blockBuffer = makeBlockBuffer(from: sample.data) else { return nil }

        let shiftedPts = max(0, sample.pts - baseTimestamp)
        let shiftedDts = max(0, sample.dts - baseTimestamp)
        var timing = CMSampleTimingInfo(
            duration: .invalid,
            presentationTimeStamp: CMTime(value: shiftedPts, timescale: 90_000),
            decodeTimeStamp: shiftedDts != shiftedPts
                ? CMTime(value: shiftedDts, timescale: 90_000)
                : .invalid
        )
        var sampleSize = sample.data.count
        var sampleBuffer: CMSampleBuffer?
        let status = CMSampleBufferCreateReady(
            allocator: kCFAllocatorDefault,
            dataBuffer: blockBuffer,
            formatDescription: sample.formatDescription,
            sampleCount: 1,
            sampleTimingEntryCount: 1,
            sampleTimingArray: &timing,
            sampleSizeEntryCount: 1,
            sampleSizeArray: &sampleSize,
            sampleBufferOut: &sampleBuffer
        )
        guard status == noErr, let buffer = sampleBuffer else { return nil }

        if let attachments = CMSampleBufferGetSampleAttachmentsArray(buffer, createIfNecessary: true) {
            let dict = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(
                dict,
                Unmanaged.passUnretained(kCMSampleAttachmentKey_NotSync).toOpaque(),
                Unmanaged.passUnretained(sample.isKeyframe ? kCFBooleanFalse : kCFBooleanTrue).toOpaque()
            )
        }
        return buffer
    }

    private func makeAudioSampleBuffer(_ sample: AudioSample) -> CMSampleBuffer? {
        guard let blockBuffer = makeBlockBuffer(from: sample.data) else { return nil }

        let shiftedPts = max(0, sample.pts - baseTimestamp)
        var timing = CMSampleTimingInfo(
            duration: CMTime(value: CMTimeValue(sample.sampleCount), timescale: CMTimeScale(sample.sampleRate)),
            presentationTimeStamp: CMTime(value: shiftedPts, timescale: 90_000),
            decodeTimeStamp: .invalid
        )
        var sampleSize = sample.data.count
        var sampleBuffer: CMSampleBuffer?
        let status = CMSampleBufferCreateReady(
            allocator: kCFAllocatorDefault,
            dataBuffer: blockBuffer,
            formatDescription: sample.formatDescription,
            sampleCount: 1,
            sampleTimingEntryCount: 1,
            sampleTimingArray: &timing,
            sampleSizeEntryCount: 1,
            sampleSizeArray: &sampleSize,
            sampleBufferOut: &sampleBuffer
        )
        return status == noErr ? sampleBuffer : nil
    }

    private func makeBlockBuffer(from data: Data) -> CMBlockBuffer? {
        var blockBuffer: CMBlockBuffer?
        let status = CMBlockBufferCreateWithMemoryBlock(
            allocator: kCFAllocatorDefault,
            memoryBlock: nil,
            blockLength: data.count,
            blockAllocator: kCFAllocatorDefault,
            customBlockSource: nil,
            offsetToData: 0,
            dataLength: data.count,
            flags: 0,
            blockBufferOut: &blockBuffer
        )
        guard status == kCMBlockBufferNoErr, let blockBuffer else { return nil }

        let replaceStatus = data.withUnsafeBytes { raw -> OSStatus in
            guard let base = raw.baseAddress else { return -1 }
            return CMBlockBufferReplaceDataBytes(
                with: base,
                blockBuffer: blockBuffer,
                offsetIntoDestination: 0,
                dataLength: data.count
            )
        }
        return replaceStatus == kCMBlockBufferNoErr ? blockBuffer : nil
    }
}
