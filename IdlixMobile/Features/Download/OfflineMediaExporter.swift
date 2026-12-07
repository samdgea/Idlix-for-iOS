import Foundation
import AVFoundation
import CommonCrypto

public enum OfflineExportError: LocalizedError {
    case playlistMissing
    case noSegments
    case unsupportedEncryption(String)
    case unsupportedFormat(String)
    case missingCodecConfiguration
    case insufficientStorage(needed: Int64, available: Int64)
    case writerFailed(String)
    case validationFailed

    public var errorDescription: String? {
        switch self {
        case .playlistMissing:
            return "Playlist unduhan tidak ditemukan"
        case .noSegments:
            return "Segmen video tidak ditemukan"
        case .unsupportedEncryption(let method):
            return "Enkripsi \(method) tidak didukung"
        case .unsupportedFormat(let detail):
            return "Format video tidak didukung (\(detail))"
        case .missingCodecConfiguration:
            return "Informasi codec video tidak ditemukan"
        case .insufficientStorage(let needed, let available):
            return "Ruang penyimpanan tidak cukup (butuh \(OfflineDownloadItem.formatBytes(needed)), tersisa \(OfflineDownloadItem.formatBytes(available)))"
        case .writerFailed(let message):
            return "Gagal membuat file MP4: \(message)"
        case .validationFailed:
            return "File MP4 hasil konversi tidak valid"
        }
    }
}

// MARK: - Local playlist model

struct HlsKeyInfo: Equatable {
    let method: String
    let keyURL: URL?
    let iv: Data?
}

struct LocalHlsSegment {
    let url: URL
    let key: HlsKeyInfo?
    let mediaSequence: UInt64
}

struct LocalHlsTrack {
    let playlistURL: URL
    let segments: [LocalHlsSegment]
    let initSectionURL: URL?
    let initSectionKey: HlsKeyInfo?

    /// Parses a playlist written by `HlsPlaylistParser.parseMediaPlaylist`, whose URIs are
    /// relative to the playlist's folder.
    static func parse(playlistURL: URL) throws -> LocalHlsTrack {
        guard let text = try? String(contentsOf: playlistURL, encoding: .utf8) else {
            throw OfflineExportError.playlistMissing
        }
        let baseDir = playlistURL.deletingLastPathComponent()

        var segments: [LocalHlsSegment] = []
        var currentKey: HlsKeyInfo?
        var initURL: URL?
        var initKey: HlsKeyInfo?
        var sequence: UInt64 = 0

        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            let upper = line.uppercased()

            if upper.hasPrefix("#EXT-X-MEDIA-SEQUENCE:") {
                let value = line.dropFirst("#EXT-X-MEDIA-SEQUENCE:".count)
                sequence = UInt64(value.trimmingCharacters(in: .whitespaces)) ?? 0
            } else if upper.hasPrefix("#EXT-X-KEY:") {
                let attrs = parseAttributes(String(line.dropFirst("#EXT-X-KEY:".count)))
                let method = (attrs["METHOD"] ?? "NONE").uppercased()
                if method == "NONE" {
                    currentKey = nil
                } else {
                    let keyURL = attrs["URI"].map { resolve($0, relativeTo: baseDir) }
                    currentKey = HlsKeyInfo(method: method, keyURL: keyURL, iv: attrs["IV"].flatMap(parseHexIV))
                }
            } else if upper.hasPrefix("#EXT-X-MAP:") {
                // Only the first initialization section is used; HLS streams that switch
                // init sections mid-way are not produced by the downloader's single-variant selection.
                if initURL == nil {
                    let attrs = parseAttributes(String(line.dropFirst("#EXT-X-MAP:".count)))
                    if let uri = attrs["URI"] {
                        initURL = resolve(uri, relativeTo: baseDir)
                        initKey = currentKey
                    }
                }
            } else if line.hasPrefix("#") {
                continue
            } else {
                segments.append(
                    LocalHlsSegment(url: resolve(line, relativeTo: baseDir), key: currentKey, mediaSequence: sequence)
                )
                sequence += 1
            }
        }

        guard !segments.isEmpty else { throw OfflineExportError.noSegments }
        return LocalHlsTrack(playlistURL: playlistURL, segments: segments, initSectionURL: initURL, initSectionKey: initKey)
    }

    var totalBytes: Int64 {
        let fm = FileManager.default
        var urls = segments.map(\.url)
        if let initSectionURL { urls.append(initSectionURL) }
        return urls.reduce(Int64(0)) { sum, url in
            let size = (try? fm.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value ?? 0
            return sum + size
        }
    }

    private static func resolve(_ uri: String, relativeTo baseDir: URL) -> URL {
        if let absolute = URL(string: uri), absolute.scheme == "file" {
            return absolute
        }
        if uri.hasPrefix("/") {
            return URL(fileURLWithPath: uri)
        }
        return baseDir.appendingPathComponent(uri)
    }

    static func parseAttributes(_ text: String) -> [String: String] {
        var result: [String: String] = [:]
        let pattern = #"([A-Z0-9\-]+)=("[^"]*"|[^,]*)"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return result }
        let range = NSRange(text.startIndex..., in: text)
        for match in regex.matches(in: text, range: range) {
            guard let keyRange = Range(match.range(at: 1), in: text),
                  let valueRange = Range(match.range(at: 2), in: text) else { continue }
            var value = String(text[valueRange])
            if value.hasPrefix("\""), value.hasSuffix("\""), value.count >= 2 {
                value = String(value.dropFirst().dropLast())
            }
            result[String(text[keyRange]).uppercased()] = value
        }
        return result
    }

    static func parseHexIV(_ raw: String) -> Data? {
        var hex = raw.trimmingCharacters(in: .whitespaces)
        if hex.lowercased().hasPrefix("0x") { hex = String(hex.dropFirst(2)) }
        guard hex.count % 2 == 0, !hex.isEmpty else { return nil }
        var bytes = [UInt8]()
        bytes.reserveCapacity(hex.count / 2)
        var index = hex.startIndex
        while index < hex.endIndex {
            let next = hex.index(index, offsetBy: 2)
            guard let byte = UInt8(hex[index..<next], radix: 16) else { return nil }
            bytes.append(byte)
            index = next
        }
        // Left-pad to 16 bytes; IVs shorter than a block are big-endian integers.
        if bytes.count < 16 { bytes = [UInt8](repeating: 0, count: 16 - bytes.count) + bytes }
        return Data(bytes.suffix(16))
    }
}

// MARK: - Segment payload access

/// Reads segment files and removes AES-128 encryption. Not thread-safe; use one instance per reader.
final class HlsSegmentPayloadReader {
    private var keyCache: [URL: Data] = [:]

    func payload(for segment: LocalHlsSegment) throws -> Data {
        let raw = try Data(contentsOf: segment.url, options: .mappedIfSafe)
        return try decryptIfNeeded(raw, key: segment.key, sequence: segment.mediaSequence)
    }

    func initSection(of track: LocalHlsTrack) throws -> Data? {
        guard let url = track.initSectionURL else { return nil }
        let raw = try Data(contentsOf: url)
        // Init sections use the explicit IV, or zero when the key tag has none.
        return try decryptIfNeeded(raw, key: track.initSectionKey, sequence: 0)
    }

    private func decryptIfNeeded(_ data: Data, key: HlsKeyInfo?, sequence: UInt64) throws -> Data {
        guard let key else { return data }
        guard key.method == "AES-128" else {
            throw OfflineExportError.unsupportedEncryption(key.method)
        }
        guard let keyURL = key.keyURL else {
            throw OfflineExportError.unsupportedEncryption("AES-128 tanpa kunci")
        }

        let keyData: Data
        if let cached = keyCache[keyURL] {
            keyData = cached
        } else {
            keyData = try Data(contentsOf: keyURL)
            keyCache[keyURL] = keyData
        }
        guard keyData.count == kCCKeySizeAES128 else {
            throw OfflineExportError.unsupportedEncryption("panjang kunci \(keyData.count)")
        }

        let iv = key.iv ?? Self.sequenceIV(sequence)
        return try Self.aes128CBCDecrypt(data, key: keyData, iv: iv)
    }

    static func sequenceIV(_ sequence: UInt64) -> Data {
        var bytes = [UInt8](repeating: 0, count: 16)
        var value = sequence
        for i in stride(from: 15, through: 8, by: -1) {
            bytes[i] = UInt8(value & 0xFF)
            value >>= 8
        }
        return Data(bytes)
    }

    static func aes128CBCDecrypt(_ data: Data, key: Data, iv: Data) throws -> Data {
        var output = Data(count: data.count + kCCBlockSizeAES128)
        var written = 0
        let outputCapacity = output.count
        let status = output.withUnsafeMutableBytes { outPtr in
            data.withUnsafeBytes { inPtr in
                key.withUnsafeBytes { keyPtr in
                    iv.withUnsafeBytes { ivPtr in
                        CCCrypt(
                            CCOperation(kCCDecrypt),
                            CCAlgorithm(kCCAlgorithmAES),
                            CCOptions(kCCOptionPKCS7Padding),
                            keyPtr.baseAddress, key.count,
                            ivPtr.baseAddress,
                            inPtr.baseAddress, data.count,
                            outPtr.baseAddress, outputCapacity,
                            &written
                        )
                    }
                }
            }
        }
        guard status == kCCSuccess else {
            throw OfflineExportError.unsupportedEncryption("dekripsi gagal (\(status))")
        }
        output.removeSubrange(written..<output.count)
        return output
    }
}

// MARK: - Container detection

enum HlsSegmentContainer: String {
    case mpegTS = "MPEG-TS"
    case fragmentedMP4 = "fMP4"
    case adts = "AAC"

    static func detect(_ data: Data, hasInitSection: Bool) -> HlsSegmentContainer? {
        if hasInitSection { return .fragmentedMP4 }
        if TransportStreamPacketScanner.syncOffset(in: data) != nil { return .mpegTS }

        let bytes = [UInt8](data.prefix(12))
        if bytes.count >= 8 {
            let boxType = String(bytes: bytes[4..<8], encoding: .ascii) ?? ""
            if ["ftyp", "styp", "moof", "sidx", "emsg", "prft", "moov"].contains(boxType) {
                return .fragmentedMP4
            }
        }
        if bytes.count >= 3, bytes[0] == 0x49, bytes[1] == 0x44, bytes[2] == 0x33 { return .adts } // "ID3"
        if bytes.count >= 2, bytes[0] == 0xFF, (bytes[1] & 0xF6) == 0xF0 { return .adts }
        return nil
    }
}

// MARK: - Exporter

public enum OfflineMediaExporter {
    static let tempFileName = "export-in-progress.mp4"

    /// Converts the HLS download in `downloadDir` into a single MP4 at `destination`.
    /// The HLS files are left untouched; the caller decides when to delete them.
    public static func export(
        downloadDir: URL,
        destination: URL,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws {
        let fm = FileManager.default
        let separateVideo = downloadDir.appendingPathComponent("video.m3u8")
        let separateAudio = downloadDir.appendingPathComponent("audio.m3u8")
        let single = downloadDir.appendingPathComponent("playlist.m3u8")

        let videoTrack: LocalHlsTrack
        var audioTrack: LocalHlsTrack?
        if fm.fileExists(atPath: separateVideo.path) {
            videoTrack = try LocalHlsTrack.parse(playlistURL: separateVideo)
            if fm.fileExists(atPath: separateAudio.path) {
                audioTrack = try LocalHlsTrack.parse(playlistURL: separateAudio)
            }
        } else if fm.fileExists(atPath: single.path) {
            videoTrack = try LocalHlsTrack.parse(playlistURL: single)
        } else {
            throw OfflineExportError.playlistMissing
        }

        let reader = HlsSegmentPayloadReader()
        let videoContainer = try detectContainer(of: videoTrack, reader: reader)
        let audioContainer = try audioTrack.map { try detectContainer(of: $0, reader: reader) }

        let sourceBytes = videoTrack.totalBytes + (audioTrack?.totalBytes ?? 0)
        // fMP4 is concatenated into temporary files before the passthrough export.
        let multiplier: Double = videoContainer == .fragmentedMP4 ? 2.1 : 1.1
        try ensureFreeSpace(needed: Int64(Double(sourceBytes) * multiplier) + 50_000_000, at: downloadDir)

        let tempOutput = downloadDir.appendingPathComponent(tempFileName)
        try? fm.removeItem(at: tempOutput)

        switch (videoContainer, audioContainer) {
        case (.fragmentedMP4, nil), (.fragmentedMP4, .fragmentedMP4?):
            try await FragmentedMP4Exporter.export(
                video: videoTrack,
                audio: audioTrack,
                workDir: downloadDir,
                output: tempOutput,
                progress: progress
            )
        case (.mpegTS, nil), (.mpegTS, .mpegTS?), (.mpegTS, .adts?):
            try await TransportStreamRemuxer.remux(
                video: videoTrack,
                audio: audioTrack,
                audioContainer: audioContainer,
                output: tempOutput,
                progress: progress
            )
        default:
            let audioName = audioContainer?.rawValue ?? "-"
            throw OfflineExportError.unsupportedFormat("video \(videoContainer.rawValue), audio \(audioName)")
        }

        try await validate(tempOutput)

        try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: destination.path) {
            try fm.removeItem(at: destination)
        }
        try fm.moveItem(at: tempOutput, to: destination)
        var mutableDestination = destination
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? mutableDestination.setResourceValues(values)
        progress(1.0)
    }

    static func detectContainer(of track: LocalHlsTrack, reader: HlsSegmentPayloadReader) throws -> HlsSegmentContainer {
        guard let first = track.segments.first else { throw OfflineExportError.noSegments }
        let data = try reader.payload(for: first)
        guard let container = HlsSegmentContainer.detect(data, hasInitSection: track.initSectionURL != nil) else {
            throw OfflineExportError.unsupportedFormat(first.url.pathExtension)
        }
        return container
    }

    static func ensureFreeSpace(needed: Int64, at url: URL) throws {
        guard let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
              let available = values.volumeAvailableCapacityForImportantUsage,
              available > 0 else {
            return
        }
        if available < needed {
            throw OfflineExportError.insufficientStorage(needed: needed, available: available)
        }
    }

    static func validate(_ url: URL) async throws {
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration)
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        guard duration.seconds.isFinite, duration.seconds > 1, !videoTracks.isEmpty else {
            throw OfflineExportError.validationFailed
        }
    }
}

// MARK: - fMP4

enum FragmentedMP4Exporter {
    static func export(
        video: LocalHlsTrack,
        audio: LocalHlsTrack?,
        workDir: URL,
        output: URL,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws {
        let fm = FileManager.default
        let videoFile = workDir.appendingPathComponent("export-video.mp4")
        let audioFile = workDir.appendingPathComponent("export-audio.mp4")
        defer {
            try? fm.removeItem(at: videoFile)
            try? fm.removeItem(at: audioFile)
        }

        let totalSegments = Double(video.segments.count + (audio?.segments.count ?? 0))
        var done = 0.0
        let concatShare = 0.5
        let reader = HlsSegmentPayloadReader()

        try concatenate(video, reader: reader, to: videoFile) {
            done += 1
            progress(concatShare * done / totalSegments)
        }
        if let audio {
            try concatenate(audio, reader: reader, to: audioFile) {
                done += 1
                progress(concatShare * done / totalSegments)
            }
        }

        let composition = AVMutableComposition()
        var sources: [(AVAssetTrack, CMTimeRange)] = []

        let videoAsset = AVURLAsset(url: videoFile)
        let videoAssetTracks = try await videoAsset.load(.tracks)
        for track in videoAssetTracks {
            sources.append((track, try await track.load(.timeRange)))
        }
        if audio != nil {
            let audioAsset = AVURLAsset(url: audioFile)
            for track in try await audioAsset.loadTracks(withMediaType: .audio) {
                sources.append((track, try await track.load(.timeRange)))
            }
        }

        guard !sources.isEmpty else { throw OfflineExportError.validationFailed }
        // Shift every track by the same amount so A/V offsets survive while the file starts at zero.
        let earliest = sources.map(\.1.start).min() ?? .zero
        for (track, range) in sources {
            guard let compTrack = composition.addMutableTrack(
                withMediaType: track.mediaType,
                preferredTrackID: kCMPersistentTrackID_Invalid
            ) else { continue }
            try compTrack.insertTimeRange(range, of: track, at: CMTimeSubtract(range.start, earliest))
        }

        guard let session = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetPassthrough) else {
            throw OfflineExportError.writerFailed("export session")
        }
        session.shouldOptimizeForNetworkUse = false

        try await runExport(session, to: output) { fraction in
            progress(concatShare + (1 - concatShare) * fraction)
        }
    }

    static func concatenate(
        _ track: LocalHlsTrack,
        reader: HlsSegmentPayloadReader,
        to url: URL,
        onSegment: () -> Void
    ) throws {
        let fm = FileManager.default
        try? fm.removeItem(at: url)
        fm.createFile(atPath: url.path, contents: nil)
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }

        if let initData = try reader.initSection(of: track) {
            try handle.write(contentsOf: initData)
        }
        for segment in track.segments {
            try Task.checkCancellation()
            try autoreleasepool {
                try handle.write(contentsOf: reader.payload(for: segment))
            }
            onSegment()
        }
    }

    static func runExport(
        _ session: AVAssetExportSession,
        to output: URL,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws {
        if #available(iOS 18.0, macOS 15.0, *) {
            let monitor = Task {
                for await state in session.states(updateInterval: 0.5) {
                    if case .exporting(let p) = state {
                        progress(p.fractionCompleted)
                    }
                }
            }
            defer { monitor.cancel() }
            do {
                try await session.export(to: output, as: .mp4)
            } catch {
                throw OfflineExportError.writerFailed(error.localizedDescription)
            }
        } else {
            session.outputURL = output
            session.outputFileType = .mp4
            let box = ExportSessionBox(session)
            let poller = Task {
                while !Task.isCancelled {
                    progress(Double(box.session.progress))
                    try? await Task.sleep(nanoseconds: 500_000_000)
                }
            }
            defer { poller.cancel() }
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                box.session.exportAsynchronously { continuation.resume() }
            }
            if box.session.status != .completed {
                throw OfflineExportError.writerFailed(box.session.error?.localizedDescription ?? "status \(box.session.status.rawValue)")
            }
        }
    }
}

private final class ExportSessionBox: @unchecked Sendable {
    let session: AVAssetExportSession
    init(_ session: AVAssetExportSession) { self.session = session }
}
