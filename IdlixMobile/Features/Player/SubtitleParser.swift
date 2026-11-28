import Foundation
import Compression

public enum ZipSubtitleExtractor {
    private struct ZipEntry {
        let fileName: String
        let compressionMethod: UInt16
        let compressedSize: Int
        let uncompressedSize: Int
        let localHeaderOffset: Int
    }

    public static func isZipData(_ data: Data) -> Bool {
        data.count >= 4 && data[0] == 0x50 && data[1] == 0x4B
    }

    public static func extractSubtitleText(from data: Data) -> String? {
        guard isZipData(data) else {
            return decodeSubtitleString(data)
        }

        let entries = parseCentralDirectory(in: data)
        let candidateEntries = entries.isEmpty ? parseLocalHeaders(in: data) : entries

        let ranked = candidateEntries
            .filter { isCandidateSubtitleFile($0.fileName) }
            .sorted { priority(for: $0.fileName) > priority(for: $1.fileName) }

        for entry in ranked {
            if let raw = extractEntryData(entry, from: data),
               let text = decodeSubtitleString(raw),
               !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return text
            }
        }
        return nil
    }

    public static func decodeSubtitleString(_ data: Data) -> String? {
        var text: String?
        if data.count >= 2 && data[0] == 0xFF && data[1] == 0xFE {
            text = String(data: data, encoding: .utf16LittleEndian)
        } else if data.count >= 2 && data[0] == 0xFE && data[1] == 0xFF {
            text = String(data: data, encoding: .utf16BigEndian)
        } else if let utf8 = String(data: data, encoding: .utf8) {
            text = utf8
        } else if let cp1252 = String(data: data, encoding: .windowsCP1252) {
            text = cp1252
        } else if let latin1 = String(data: data, encoding: .isoLatin1) {
            text = latin1
        }
        if let unwrapped = text, unwrapped.hasPrefix("\u{FEFF}") {
            return String(unwrapped.dropFirst())
        }
        return text
    }

    private static func isCandidateSubtitleFile(_ fileName: String) -> Bool {
        let lower = fileName.lowercased()
        if lower.hasSuffix("/") || lower.contains("__macosx/") {
            return false
        }
        let baseName = (lower as NSString).lastPathComponent
        if baseName.hasPrefix("._") {
            return false
        }
        return lower.hasSuffix(".srt") || lower.hasSuffix(".vtt") || lower.hasSuffix(".ass") || lower.hasSuffix(".ssa")
    }

    private static func priority(for fileName: String) -> Int {
        let lower = fileName.lowercased()
        if lower.hasSuffix(".srt") { return 3 }
        if lower.hasSuffix(".vtt") { return 2 }
        if lower.hasSuffix(".ass") || lower.hasSuffix(".ssa") { return 1 }
        return 0
    }

    private static func parseCentralDirectory(in data: Data) -> [ZipEntry] {
        guard let eocdOffset = findEndOfCentralDirectory(in: data) else { return [] }
        let entryCount = Int(readUInt16(data, at: eocdOffset + 10))
        let cdOffset = Int(readUInt32(data, at: eocdOffset + 16))
        guard cdOffset >= 0, cdOffset < data.count else { return [] }

        var entries: [ZipEntry] = []
        var cursor = cdOffset

        for _ in 0..<entryCount {
            guard cursor + 46 <= data.count, readUInt32(data, at: cursor) == 0x02014B50 else { break }

            let method = readUInt16(data, at: cursor + 10)
            let compSize = Int(readUInt32(data, at: cursor + 20))
            let uncompSize = Int(readUInt32(data, at: cursor + 24))
            let nameLen = Int(readUInt16(data, at: cursor + 28))
            let extraLen = Int(readUInt16(data, at: cursor + 30))
            let commentLen = Int(readUInt16(data, at: cursor + 32))
            let localOffset = Int(readUInt32(data, at: cursor + 42))

            let nameStart = cursor + 46
            let nameEnd = nameStart + nameLen
            guard nameEnd <= data.count else { break }

            let nameData = data.subdata(in: nameStart..<nameEnd)
            let name = String(data: nameData, encoding: .utf8) ?? String(data: nameData, encoding: .isoLatin1) ?? ""

            entries.append(ZipEntry(
                fileName: name,
                compressionMethod: method,
                compressedSize: compSize,
                uncompressedSize: uncompSize,
                localHeaderOffset: localOffset
            ))

            cursor = nameEnd + extraLen + commentLen
        }

        return entries
    }

    private static func parseLocalHeaders(in data: Data) -> [ZipEntry] {
        var entries: [ZipEntry] = []
        var cursor = 0

        while cursor + 30 <= data.count {
            guard readUInt32(data, at: cursor) == 0x04034B50 else { break }
            let flags = readUInt16(data, at: cursor + 6)
            let method = readUInt16(data, at: cursor + 8)
            let compSize = Int(readUInt32(data, at: cursor + 18))
            let uncompSize = Int(readUInt32(data, at: cursor + 22))
            let nameLen = Int(readUInt16(data, at: cursor + 26))
            let extraLen = Int(readUInt16(data, at: cursor + 28))

            let nameStart = cursor + 30
            let nameEnd = nameStart + nameLen
            let dataStart = nameEnd + extraLen
            guard dataStart <= data.count, (flags & 0x08) == 0, dataStart + compSize <= data.count else { break }

            let nameData = data.subdata(in: nameStart..<nameEnd)
            let name = String(data: nameData, encoding: .utf8) ?? String(data: nameData, encoding: .isoLatin1) ?? ""

            entries.append(ZipEntry(
                fileName: name,
                compressionMethod: method,
                compressedSize: compSize,
                uncompressedSize: uncompSize,
                localHeaderOffset: cursor
            ))

            cursor = dataStart + compSize
        }

        return entries
    }

    private static func extractEntryData(_ entry: ZipEntry, from data: Data) -> Data? {
        let headerOffset = entry.localHeaderOffset
        guard headerOffset + 30 <= data.count, readUInt32(data, at: headerOffset) == 0x04034B50 else {
            return nil
        }
        let nameLen = Int(readUInt16(data, at: headerOffset + 26))
        let extraLen = Int(readUInt16(data, at: headerOffset + 28))
        let payloadStart = headerOffset + 30 + nameLen + extraLen
        let payloadEnd = payloadStart + entry.compressedSize
        guard payloadStart >= 0, payloadEnd <= data.count, payloadEnd >= payloadStart else {
            return nil
        }

        let compressedSlice = data.subdata(in: payloadStart..<payloadEnd)
        switch entry.compressionMethod {
        case 0:
            return compressedSlice
        case 8:
            return inflateRawDeflate(compressedSlice)
        default:
            return nil
        }
    }

    private static func inflateRawDeflate(_ compressed: Data) -> Data? {
        guard !compressed.isEmpty else { return Data() }

        let dummyPtr = UnsafeMutablePointer<UInt8>.allocate(capacity: 1)
        defer { dummyPtr.deallocate() }

        var stream = compression_stream(
            dst_ptr: dummyPtr,
            dst_size: 0,
            src_ptr: UnsafePointer(dummyPtr),
            src_size: 0,
            state: nil
        )
        guard compression_stream_init(&stream, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB) == COMPRESSION_STATUS_OK else {
            return nil
        }
        defer { compression_stream_destroy(&stream) }

        let chunkSize = 65_536
        let dstBuffer = UnsafeMutablePointer<UInt8>.allocate(capacity: chunkSize)
        defer { dstBuffer.deallocate() }

        var output = Data()

        return compressed.withUnsafeBytes { rawBuffer -> Data? in
            guard let baseAddr = rawBuffer.bindMemory(to: UInt8.self).baseAddress else { return nil }
            stream.src_ptr = baseAddr
            stream.src_size = compressed.count

            while true {
                stream.dst_ptr = dstBuffer
                stream.dst_size = chunkSize

                let status = compression_stream_process(&stream, Int32(COMPRESSION_STREAM_FINALIZE.rawValue))
                let produced = chunkSize - stream.dst_size
                if produced > 0 {
                    output.append(dstBuffer, count: produced)
                }

                if status == COMPRESSION_STATUS_END {
                    return output
                } else if status == COMPRESSION_STATUS_OK {
                    if produced == 0 && stream.src_size == 0 {
                        return output
                    }
                    continue
                } else {
                    return nil
                }
            }
        }
    }

    private static func findEndOfCentralDirectory(in data: Data) -> Int? {
        let minSize = 22
        guard data.count >= minSize else { return nil }
        let lowerBound = max(0, data.count - 65_557)
        for idx in stride(from: data.count - minSize, through: lowerBound, by: -1) {
            if readUInt32(data, at: idx) == 0x06054B50 {
                return idx
            }
        }
        return nil
    }

    private static func readUInt16(_ data: Data, at offset: Int) -> UInt16 {
        UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8)
    }

    private static func readUInt32(_ data: Data, at offset: Int) -> UInt32 {
        UInt32(data[offset])
            | (UInt32(data[offset + 1]) << 8)
            | (UInt32(data[offset + 2]) << 16)
            | (UInt32(data[offset + 3]) << 24)
    }
}

public enum SubtitleParser {
    public static func parse(content: String) -> [SubtitleCue] {
        let normalized = content
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let lines = normalized.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        var cues: [SubtitleCue] = []

        var i = 0
        while i < lines.count {
            let line = lines[i]

            // Look for timestamp line (00:01:23.456 --> 00:01:28.789 [VTT settings...])
            if line.contains("-->") {
                let parts = line.components(separatedBy: "-->")
                if parts.count == 2 {
                    let startStr = parts[0].trimmingCharacters(in: .whitespaces)
                    let rightTokens = parts[1]
                        .trimmingCharacters(in: .whitespaces)
                        .components(separatedBy: .whitespaces)
                        .filter { !$0.isEmpty }

                    guard let endStr = rightTokens.first else {
                        i += 1
                        continue
                    }

                    let settingsTokens = Array(rightTokens.dropFirst())
                    let parsedSettings = parseCueSettings(settingsTokens)

                    let startTime = parseTimestamp(startStr)
                    let endTime = parseTimestamp(endStr)

                    var textLines: [String] = []
                    i += 1
                    while i < lines.count && !lines[i].isEmpty && !lines[i].contains("-->") {
                        let cleaned = cleanText(lines[i])
                        if !cleaned.isEmpty {
                            textLines.append(cleaned)
                        }
                        i += 1
                    }

                    let fullText = textLines.joined(separator: "\n")
                    if !fullText.isEmpty && endTime > startTime {
                        cues.append(
                            SubtitleCue(
                                startTime: startTime,
                                endTime: endTime,
                                text: fullText,
                                line: parsedSettings.line,
                                lineType: parsedSettings.lineType,
                                position: parsedSettings.position
                            )
                        )
                    }
                    continue
                }
            }
            i += 1
        }

        if cues.isEmpty {
            cues = parseAssSsa(lines: lines)
        }

        return cues.sorted { $0.startTime < $1.startTime }
    }

    private static func parseAssSsa(lines: [String]) -> [SubtitleCue] {
        var cues: [SubtitleCue] = []
        for line in lines {
            guard line.lowercased().hasPrefix("dialogue:") else { continue }
            let payload = String(line.dropFirst("dialogue:".count)).trimmingCharacters(in: .whitespaces)
            // Standard ASS/SSA format: Layer,Start,End,Style,Name,MarginL,MarginR,MarginV,Effect,Text
            let fields = payload.split(separator: ",", maxSplits: 9, omittingEmptySubsequences: false)
            guard fields.count >= 10 else { continue }

            let startTime = parseTimestamp(String(fields[1]).trimmingCharacters(in: .whitespaces))
            let endTime = parseTimestamp(String(fields[2]).trimmingCharacters(in: .whitespaces))
            let rawText = String(fields[9])
                .replacingOccurrences(of: "\\N", with: "\n")
                .replacingOccurrences(of: "\\n", with: "\n")
                .replacingOccurrences(of: "\\h", with: " ")
            let cleaned = cleanText(rawText)
            if !cleaned.isEmpty && endTime > startTime {
                cues.append(SubtitleCue(startTime: startTime, endTime: endTime, text: cleaned, line: nil, lineType: nil, position: nil))
            }
        }
        return cues
    }

    private static func parseCueSettings(_ tokens: [String]) -> (line: CGFloat?, lineType: SubtitleLineType?, position: CGFloat?) {
        var parsedLine: CGFloat? = nil
        var parsedLineType: SubtitleLineType? = nil
        var parsedPosition: CGFloat? = nil

        for token in tokens {
            let lower = token.lowercased()
            if lower.hasPrefix("line:") {
                let rawVal = String(token.dropFirst(5)).components(separatedBy: ",").first ?? ""
                if rawVal.hasSuffix("%"), let pct = Double(rawVal.dropLast()) {
                    parsedLine = CGFloat(pct / 100.0)
                    parsedLineType = .fraction
                } else if let num = Double(rawVal) {
                    parsedLine = CGFloat(num)
                    parsedLineType = .number
                }
            } else if lower.hasPrefix("position:") {
                let rawVal = String(token.dropFirst(9)).components(separatedBy: ",").first ?? ""
                if rawVal.hasSuffix("%"), let pct = Double(rawVal.dropLast()) {
                    parsedPosition = CGFloat(pct / 100.0)
                }
            }
        }

        return (parsedLine, parsedLineType, parsedPosition)
    }

    private static func parseTimestamp(_ str: String) -> TimeInterval {
        let normalized = str.replacingOccurrences(of: ",", with: ".")
        let parts = normalized.components(separatedBy: ":")

        var hours: Double = 0
        var minutes: Double = 0
        var seconds: Double = 0

        if parts.count == 3 {
            hours = Double(parts[0]) ?? 0
            minutes = Double(parts[1]) ?? 0
            seconds = Double(parts[2]) ?? 0
        } else if parts.count == 2 {
            minutes = Double(parts[0]) ?? 0
            seconds = Double(parts[1]) ?? 0
        }

        return (hours * 3600) + (minutes * 60) + seconds
    }

    private static func cleanText(_ str: String) -> String {
        var cleaned = str
        if let assRegex = try? NSRegularExpression(pattern: #"\{\\[^}]+\}"#) {
            cleaned = assRegex.stringByReplacingMatches(
                in: cleaned,
                range: NSRange(cleaned.startIndex..., in: cleaned),
                withTemplate: ""
            )
        }
        if let htmlRegex = try? NSRegularExpression(pattern: "<[^>]+>") {
            cleaned = htmlRegex.stringByReplacingMatches(
                in: cleaned,
                range: NSRange(cleaned.startIndex..., in: cleaned),
                withTemplate: ""
            )
        }
        return cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func formatAsWebVTT(cues: [SubtitleCue]) -> String {
        guard !cues.isEmpty else {
            return "WEBVTT\nX-TIMESTAMP-MAP=MPEGTS:0,LOCAL:00:00:00.000\n\n"
        }

        var lines: [String] = [
            "WEBVTT",
            "X-TIMESTAMP-MAP=MPEGTS:0,LOCAL:00:00:00.000",
            ""
        ]
        lines.reserveCapacity(cues.count * 3 + 3)

        for cue in cues {
            let start = formatVttTimestamp(max(0, cue.startTime))
            let end = formatVttTimestamp(max(cue.startTime + 0.05, cue.endTime))
            lines.append("\(start) --> \(end)")
            lines.append(cue.text)
            lines.append("")
        }

        return lines.joined(separator: "\n")
    }

    private static func formatVttTimestamp(_ seconds: TimeInterval) -> String {
        let totalMs = Int((seconds * 1000.0).rounded())
        let ms = totalMs % 1000
        let totalSec = totalMs / 1000
        let sec = totalSec % 60
        let min = (totalSec / 60) % 60
        let hr = totalSec / 3600
        return String(format: "%02d:%02d:%02d.%03d", hr, min, sec, ms)
    }
}
