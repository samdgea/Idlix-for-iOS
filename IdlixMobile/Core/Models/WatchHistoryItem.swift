import Foundation

public struct WatchHistoryItem: Identifiable, Codable, Hashable, Sendable {
    public var id: String { contentId }
    public let contentId: String
    public let contentType: String // "movie", "episode", or "tv_series"
    public let title: String
    public let posterUrl: String?
    public let backdropUrl: String?
    public let slug: String?
    public let episodeTitle: String?
    public let seasonNumber: Int?
    public let episodeNumber: Int?
    public let positionMs: Int64
    public let durationMs: Int64
    public let lastWatchedTime: Int64

    public init(
        contentId: String,
        contentType: String = "movie",
        title: String,
        posterUrl: String? = nil,
        backdropUrl: String? = nil,
        slug: String? = nil,
        episodeTitle: String? = nil,
        seasonNumber: Int? = nil,
        episodeNumber: Int? = nil,
        positionMs: Int64 = 0,
        durationMs: Int64 = 0,
        lastWatchedTime: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) {
        self.contentId = contentId
        self.contentType = contentType
        self.title = title
        self.posterUrl = posterUrl
        self.backdropUrl = backdropUrl
        self.slug = slug
        self.episodeTitle = episodeTitle
        self.seasonNumber = seasonNumber
        self.episodeNumber = episodeNumber
        self.positionMs = positionMs
        self.durationMs = durationMs
        self.lastWatchedTime = lastWatchedTime
    }

    public var progressFraction: Double {
        guard durationMs > 0 else { return 0 }
        return min(max(Double(positionMs) / Double(durationMs), 0), 1)
    }

    public var progressPercent: Int {
        Int(progressFraction * 100)
    }

    public var remainingMinutes: Int64 {
        if durationMs > positionMs {
            return max((durationMs - positionMs) / 60000, 1)
        }
        return 0
    }

    public var resolvedThumbnail: String {
        if let backdrop = backdropUrl, !backdrop.isEmpty {
            return backdrop.hasPrefix("http") ? backdrop : "https://image.tmdb.org/t/p/w780\(backdrop)"
        }
        if let poster = posterUrl, !poster.isEmpty {
            return poster.hasPrefix("http") ? poster : "https://image.tmdb.org/t/p/w342\(poster)"
        }
        return ""
    }

    public var isUnfinished: BooleanLiteralType {
        positionMs >= 10_000 && (durationMs <= 0 || Double(positionMs) < (Double(durationMs) * 0.95))
    }

    public var isSeriesContent: Bool {
        let lower = contentType.lowercased()
        return lower == "series" || lower == "tv_series" || lower == "episode"
    }
}
