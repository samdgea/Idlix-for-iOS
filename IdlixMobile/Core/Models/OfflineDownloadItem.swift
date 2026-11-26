import Foundation

public enum DownloadStatus: String, Codable, Sendable {
    case queued = "QUEUED"
    case resolving = "RESOLVING"
    case downloading = "DOWNLOADING"
    case paused = "PAUSED"
    case completed = "COMPLETED"
    case failed = "FAILED"
}

public struct OfflineDownloadItem: Identifiable, Codable, Hashable, Sendable {
    public var id: String { contentId }
    public let contentId: String
    public let contentType: String
    public let slug: String
    public let title: String
    public let seriesTitle: String?
    public let episodeTitle: String?
    public let seasonNumber: Int?
    public let episodeNumber: Int?
    public let overview: String?
    public let year: String?
    public let rating: String?
    public let runtimeMin: Int?
    public let posterUrl: String?
    public let backdropUrl: String?
    public var localPosterPath: String?
    public var localPlaylistPath: String?
    public var localSubtitles: [SubtitleTrack]
    public var qualityLabel: String
    public var durationSec: Int64
    public var status: DownloadStatus
    public var progressPercent: Int
    public var downloadedSegments: Int
    public var totalSegments: Int
    public var downloadedBytes: Int64
    public var errorMessage: String?
    public let createdAt: Int64
    public var completedAt: Int64?

    public init(
        contentId: String,
        contentType: String,
        slug: String,
        title: String,
        seriesTitle: String? = nil,
        episodeTitle: String? = nil,
        seasonNumber: Int? = nil,
        episodeNumber: Int? = nil,
        overview: String? = nil,
        year: String? = nil,
        rating: String? = nil,
        runtimeMin: Int? = nil,
        posterUrl: String? = nil,
        backdropUrl: String? = nil,
        localPosterPath: String? = nil,
        localPlaylistPath: String? = nil,
        localSubtitles: [SubtitleTrack] = [],
        qualityLabel: String = "HD",
        durationSec: Int64 = 0,
        status: DownloadStatus = .queued,
        progressPercent: Int = 0,
        downloadedSegments: Int = 0,
        totalSegments: Int = 0,
        downloadedBytes: Int64 = 0,
        errorMessage: String? = nil,
        createdAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000),
        completedAt: Int64? = nil
    ) {
        self.contentId = contentId
        self.contentType = contentType
        self.slug = slug
        self.title = title
        self.seriesTitle = seriesTitle
        self.episodeTitle = episodeTitle
        self.seasonNumber = seasonNumber
        self.episodeNumber = episodeNumber
        self.overview = overview
        self.year = year
        self.rating = rating
        self.runtimeMin = runtimeMin
        self.posterUrl = posterUrl
        self.backdropUrl = backdropUrl
        self.localPosterPath = localPosterPath
        self.localPlaylistPath = localPlaylistPath
        self.localSubtitles = localSubtitles
        self.qualityLabel = qualityLabel
        self.durationSec = durationSec
        self.status = status
        self.progressPercent = progressPercent
        self.downloadedSegments = downloadedSegments
        self.totalSegments = totalSegments
        self.downloadedBytes = downloadedBytes
        self.errorMessage = errorMessage
        self.createdAt = createdAt
        self.completedAt = completedAt
    }

    public var isActive: Bool {
        status == .queued || status == .resolving || status == .downloading
    }

    public var resolvedDownloadDir: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs.appendingPathComponent("Downloads/\(contentId)", isDirectory: true)
    }

    public var resolvedPlaylistPath: String? {
        let standardPlaylist = resolvedDownloadDir.appendingPathComponent("playlist.m3u8").path
        if FileManager.default.fileExists(atPath: standardPlaylist) {
            return standardPlaylist
        }
        if let stored = localPlaylistPath, !stored.isEmpty, FileManager.default.fileExists(atPath: stored) {
            return stored
        }
        return nil
    }

    public var resolvedSubtitles: [SubtitleTrack] {
        localSubtitles.map { sub in
            if FileManager.default.fileExists(atPath: sub.path) {
                return sub
            }
            let fileName = URL(fileURLWithPath: sub.path).lastPathComponent
            let candidate1 = resolvedDownloadDir.appendingPathComponent("subtitles").appendingPathComponent(fileName).path
            if FileManager.default.fileExists(atPath: candidate1) {
                return SubtitleTrack(lang: sub.lang, label: sub.label, path: candidate1)
            }
            let candidate2 = resolvedDownloadDir.appendingPathComponent(fileName).path
            if FileManager.default.fileExists(atPath: candidate2) {
                return SubtitleTrack(lang: sub.lang, label: sub.label, path: candidate2)
            }
            return sub
        }
    }

    public var isPlayableOffline: Bool {
        guard status == .completed, let path = resolvedPlaylistPath else { return false }
        return FileManager.default.fileExists(atPath: path)
    }

    public var formattedSize: String {
        Self.formatBytes(downloadedBytes)
    }

    public static func formatBytes(_ bytes: Int64) -> String {
        guard bytes > 0 else { return "0 MB" }
        let mb = Double(bytes) / (1024.0 * 1024.0)
        if mb >= 1024.0 {
            return String(format: "%.2f GB", mb / 1024.0)
        } else if mb >= 10.0 {
            return String(format: "%.0f MB", mb)
        } else {
            return String(format: "%.1f MB", mb)
        }
    }
}
