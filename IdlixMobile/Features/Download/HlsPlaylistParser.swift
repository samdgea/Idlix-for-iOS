import Foundation

public struct HlsMasterSelection: Sendable {
    public let videoPlaylistUrl: String
    public let audioPlaylistUrl: String?
    public let qualityLabel: String
    public let height: Int
    public let bandwidth: Int64

    public init(
        videoPlaylistUrl: String,
        audioPlaylistUrl: String? = nil,
        qualityLabel: String = "HD",
        height: Int = 0,
        bandwidth: Int64 = 0
    ) {
        self.videoPlaylistUrl = videoPlaylistUrl
        self.audioPlaylistUrl = audioPlaylistUrl
        self.qualityLabel = qualityLabel
        self.height = height
        self.bandwidth = bandwidth
    }
}

public struct HlsSegmentTask: Sendable {
    public let index: Int
    public let remoteUrl: String
    public let localRelativePath: String
    public let isInitOrKey: Bool

    public var localFileName: String { localRelativePath }

    public init(
        index: Int,
        remoteUrl: String,
        localRelativePath: String,
        isInitOrKey: Bool = false
    ) {
        self.index = index
        self.remoteUrl = remoteUrl
        self.localRelativePath = localRelativePath
        self.isInitOrKey = isInitOrKey
    }
}

public struct ParsedMediaPlaylist: Sendable {
    public let segments: [HlsSegmentTask]
    public let rewrittenPlaylistContent: String

    public init(segments: [HlsSegmentTask], rewrittenPlaylistContent: String) {
        self.segments = segments
        self.rewrittenPlaylistContent = rewrittenPlaylistContent
    }
}

public enum HlsPlaylistParser {
    public static func extractTokenQuery(url: String) -> String {
        if let components = URLComponents(string: url),
           let query = components.percentEncodedQuery,
           query.contains("t=") {
            return query
        }
        if let qIndex = url.firstIndex(of: "?") {
            let query = String(url[url.index(after: qIndex)...])
            if query.contains("t=") {
                return query
            }
        }
        return ""
    }

    public static func resolveUri(baseUrl: String, targetUri: String) -> String {
        resolveUriWithToken(
            baseUrl: baseUrl,
            targetUri: targetUri,
            tokenQuery: extractTokenQuery(url: baseUrl)
        )
    }

    public static func resolveUriWithToken(baseUrl: String, targetUri: String, tokenQuery: String) -> String {
        let trimmed = targetUri.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return trimmed }

        let resolved: String
        if trimmed.lowercased().hasPrefix("http://") || trimmed.lowercased().hasPrefix("https://") {
            resolved = trimmed
        } else if let base = URL(string: baseUrl),
                  let rel = URL(string: trimmed, relativeTo: base)?.absoluteURL {
            resolved = rel.absoluteString
        } else {
            let baseNoQuery = baseUrl.components(separatedBy: "?").first ?? baseUrl
            if trimmed.hasPrefix("/") {
                if let schemeRange = baseNoQuery.range(of: "://") {
                    let afterScheme = baseNoQuery[schemeRange.upperBound...]
                    if let slashIdx = afterScheme.firstIndex(of: "/") {
                        let origin = String(baseNoQuery[..<slashIdx])
                        resolved = "\(origin)\(trimmed)"
                    } else {
                        resolved = "\(baseNoQuery)\(trimmed)"
                    }
                } else {
                    resolved = trimmed
                }
            } else if let lastSlash = baseNoQuery.lastIndex(of: "/") {
                let parent = String(baseNoQuery[..<lastSlash])
                resolved = "\(parent)/\(trimmed)"
            } else {
                resolved = trimmed
            }
        }

        let effectiveToken = tokenQuery.isEmpty ? extractTokenQuery(url: baseUrl) : tokenQuery
        if !effectiveToken.isEmpty && !resolved.contains("t=") {
            let delimiter = resolved.contains("?") ? "&" : "?"
            return "\(resolved)\(delimiter)\(effectiveToken)"
        }
        return resolved
    }

    public static func selectBestVariant(
        masterContent: String,
        masterUrl: String,
        tokenQuery: String? = nil
    ) -> HlsMasterSelection {
        let effectiveToken = tokenQuery ?? extractTokenQuery(url: masterUrl)
        let lines = masterContent
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }

        guard lines.contains(where: { $0.uppercased().hasPrefix("#EXT-X-STREAM-INF") }) else {
            return HlsMasterSelection(
                videoPlaylistUrl: masterUrl,
                audioPlaylistUrl: nil,
                qualityLabel: "HD"
            )
        }

        struct AudioTrackInfo {
            let groupId: String
            let uri: String
            let isDefault: Bool
        }

        struct VariantCandidate {
            let uri: String
            let bandwidth: Int64
            let height: Int
            let audioGroup: String?
        }

        var audioTracks: [AudioTrackInfo] = []
        var variants: [VariantCandidate] = []

        var i = 0
        while i < lines.count {
            let line = lines[i]
            let upper = line.uppercased()

            if upper.hasPrefix("#EXT-X-MEDIA:") && upper.contains("TYPE=AUDIO") {
                let groupId = firstMatch(pattern: #"GROUP-ID="([^"]+)""#, in: line)
                let rawUri = firstMatch(pattern: #"URI="([^"]+)""#, in: line)
                let isDefault = upper.contains("DEFAULT=YES")

                if let groupId = groupId, !groupId.isEmpty,
                   let rawUri = rawUri, !rawUri.isEmpty {
                    let resolvedUri = resolveUriWithToken(
                        baseUrl: masterUrl,
                        targetUri: rawUri,
                        tokenQuery: effectiveToken
                    )
                    audioTracks.append(
                        AudioTrackInfo(groupId: groupId, uri: resolvedUri, isDefault: isDefault)
                    )
                }
            } else if upper.hasPrefix("#EXT-X-STREAM-INF:") {
                let bwStr = firstMatch(pattern: #"BANDWIDTH=(\d+)"#, in: line)
                let bandwidth = Int64(bwStr ?? "") ?? 0
                let heightStr = firstMatch(pattern: #"RESOLUTION=\d+x(\d+)"#, in: line)
                let height = Int(heightStr ?? "") ?? 0
                let audioGroup = firstMatch(pattern: #"AUDIO="([^"]+)""#, in: line)

                var nextIdx = i + 1
                while nextIdx < lines.count && (lines[nextIdx].isEmpty || lines[nextIdx].hasPrefix("#")) {
                    nextIdx += 1
                }

                if nextIdx < lines.count {
                    let variantUri = resolveUriWithToken(
                        baseUrl: masterUrl,
                        targetUri: lines[nextIdx],
                        tokenQuery: effectiveToken
                    )
                    variants.append(
                        VariantCandidate(
                            uri: variantUri,
                            bandwidth: bandwidth,
                            height: height,
                            audioGroup: audioGroup
                        )
                    )
                    i = nextIdx
                }
            }
            i += 1
        }

        guard !variants.isEmpty else {
            return HlsMasterSelection(
                videoPlaylistUrl: masterUrl,
                audioPlaylistUrl: nil,
                qualityLabel: "HD"
            )
        }

        let sorted = variants.sorted { a, b in
            if a.height != b.height {
                return a.height > b.height
            }
            return a.bandwidth > b.bandwidth
        }

        let best = sorted.first(where: { $0.height <= 1080 && $0.height > 0 }) ?? sorted[0]

        var matchedAudio: String?
        if let group = best.audioGroup {
            let groupTracks = audioTracks.filter { $0.groupId == group }
            matchedAudio = (groupTracks.first(where: { $0.isDefault }) ?? groupTracks.first)?.uri
        }

        let label: String
        if best.height >= 1080 {
            label = "1080p"
        } else if best.height >= 720 {
            label = "720p"
        } else if best.height >= 480 {
            label = "480p"
        } else if best.height > 0 {
            label = "\(best.height)p"
        } else {
            label = "HD"
        }

        return HlsMasterSelection(
            videoPlaylistUrl: best.uri,
            audioPlaylistUrl: matchedAudio,
            qualityLabel: label,
            height: best.height,
            bandwidth: best.bandwidth
        )
    }

    public static func parseMediaPlaylist(
        content: String,
        playlistUrl: String
    ) -> ParsedMediaPlaylist {
        parseMediaPlaylist(
            playlistContent: content,
            playlistUrl: playlistUrl,
            tokenQuery: extractTokenQuery(url: playlistUrl),
            filePrefix: "seg"
        )
    }

    public static func parseMediaPlaylist(
        playlistContent: String,
        playlistUrl: String,
        tokenQuery: String? = nil,
        filePrefix: String = "seg"
    ) -> ParsedMediaPlaylist {
        let effectiveToken = tokenQuery ?? extractTokenQuery(url: playlistUrl)
        let lines = playlistContent.components(separatedBy: .newlines)

        var segments: [HlsSegmentTask] = []
        var outputLines: [String] = []

        var taskCounter = 0
        var initCounter = 0
        var keyCounter = 0
        var mediaCounter = 0
        var hasEndList = false

        for rawLine in lines {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty { continue }

            let upper = line.uppercased()

            if upper.hasPrefix("#EXT-X-MAP:") {
                if let rawUri = firstMatch(pattern: #"URI="([^"]+)""#, in: line) {
                    let remoteUrl = resolveUriWithToken(
                        baseUrl: playlistUrl,
                        targetUri: rawUri,
                        tokenQuery: effectiveToken
                    )
                    let localRel = "segments/\(filePrefix)_init_\(initCounter).mp4"
                    initCounter += 1
                    segments.append(
                        HlsSegmentTask(
                            index: taskCounter,
                            remoteUrl: remoteUrl,
                            localRelativePath: localRel,
                            isInitOrKey: true
                        )
                    )
                    taskCounter += 1
                    outputLines.append(line.replacingOccurrences(of: "URI=\"\(rawUri)\"", with: "URI=\"\(localRel)\""))
                } else {
                    outputLines.append(line)
                }
            } else if upper.hasPrefix("#EXT-X-KEY:") {
                if let rawUri = firstMatch(pattern: #"URI="([^"]+)""#, in: line) {
                    let remoteUrl = resolveUriWithToken(
                        baseUrl: playlistUrl,
                        targetUri: rawUri,
                        tokenQuery: effectiveToken
                    )
                    let localRel = "segments/\(filePrefix)_key_\(keyCounter).bin"
                    keyCounter += 1
                    segments.append(
                        HlsSegmentTask(
                            index: taskCounter,
                            remoteUrl: remoteUrl,
                            localRelativePath: localRel,
                            isInitOrKey: true
                        )
                    )
                    taskCounter += 1
                    outputLines.append(line.replacingOccurrences(of: "URI=\"\(rawUri)\"", with: "URI=\"\(localRel)\""))
                } else {
                    outputLines.append(line)
                }
            } else if upper.hasPrefix("#EXT-X-ENDLIST") {
                hasEndList = true
                outputLines.append(line)
            } else if line.hasPrefix("#") {
                outputLines.append(line)
            } else {
                let remoteUrl = resolveUriWithToken(
                    baseUrl: playlistUrl,
                    targetUri: line,
                    tokenQuery: effectiveToken
                )
                let pathPart = (remoteUrl.components(separatedBy: "?").first ?? remoteUrl).lowercased()
                let ext: String
                if pathPart.hasSuffix(".m4s") {
                    ext = ".m4s"
                } else if pathPart.hasSuffix(".mp4") {
                    ext = ".mp4"
                } else if pathPart.hasSuffix(".aac") {
                    ext = ".aac"
                } else {
                    ext = ".ts"
                }

                let localRel = String(format: "segments/%@_%05d%@", filePrefix, mediaCounter, ext)
                mediaCounter += 1
                segments.append(
                    HlsSegmentTask(
                        index: taskCounter,
                        remoteUrl: remoteUrl,
                        localRelativePath: localRel,
                        isInitOrKey: false
                    )
                )
                taskCounter += 1
                outputLines.append(localRel)
            }
        }

        if !hasEndList && !segments.isEmpty {
            outputLines.append("#EXT-X-ENDLIST")
        }

        return ParsedMediaPlaylist(
            segments: segments,
            rewrittenPlaylistContent: outputLines.joined(separator: "\n") + "\n"
        )
    }

    public static func buildLocalMasterPlaylist(
        videoPlaylistFileName: String,
        audioPlaylistFileName: String,
        bandwidth: Int64,
        height: Int
    ) -> String {
        let bw = bandwidth > 0 ? bandwidth : 2_500_000
        let resAttr = height > 0 ? ",RESOLUTION=\((height * 16) / 9)x\(height)" : ""
        return [
            "#EXTM3U",
            "#EXT-X-VERSION:3",
            "#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID=\"audio\",NAME=\"Default\",DEFAULT=YES,AUTOSELECT=YES,URI=\"\(audioPlaylistFileName)\"",
            "#EXT-X-STREAM-INF:BANDWIDTH=\(bw)\(resAttr),AUDIO=\"audio\"",
            videoPlaylistFileName,
            ""
        ].joined(separator: "\n")
    }

    private static func firstMatch(pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return nil
        }
        let nsRange = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, options: [], range: nsRange),
              match.numberOfRanges > 1,
              let range = Range(match.range(at: 1), in: text) else {
            return nil
        }
        return String(text[range])
    }
}
