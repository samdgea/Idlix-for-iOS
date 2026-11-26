import Foundation

public struct SeriesItem: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let slug: String
    public let posterPath: String?
    public let backdropPath: String?
    public let firstAirDate: String?
    @FlexibleString public var voteAverage: String?
    public let viewCount: Int64?
    public let numberOfSeasons: Int?
    public let country: String?
    public let contentType: String?
    public let genres: [Genre]?
    public let hasVideo: Bool?

    public var fullPosterUrl: String {
        guard let p = posterPath, !p.isEmpty else { return "" }
        if p.hasPrefix("http") { return p }
        return "https://image.tmdb.org/t/p/w342\(p)"
    }

    public var fullBackdropUrl: String {
        guard let b = backdropPath, !b.isEmpty else { return "" }
        if b.hasPrefix("http") { return b }
        return "https://image.tmdb.org/t/p/w1280\(b)"
    }

    public var formattedRating: String {
        if let v = voteAverage, let d = Double(v) {
            return String(format: "%.1f", d)
        }
        return voteAverage ?? "N/A"
    }

    public var year: String? {
        guard let r = firstAirDate, r.count >= 4 else { return nil }
        return String(r.prefix(4))
    }

    // Aliases for view compatibility
    public var posterUrl: String? { fullPosterUrl.isEmpty ? nil : fullPosterUrl }
    public var backdropUrl: String? { fullBackdropUrl.isEmpty ? nil : fullBackdropUrl }
    public var rating: String? { formattedRating }
    public var episodeCount: Int? { numberOfSeasons }

    public init(
        id: String,
        title: String,
        slug: String,
        posterPath: String? = nil,
        backdropPath: String? = nil,
        firstAirDate: String? = nil,
        voteAverage: String? = nil,
        viewCount: Int64? = nil,
        numberOfSeasons: Int? = nil,
        country: String? = nil,
        contentType: String? = "tv_series",
        genres: [Genre]? = nil,
        hasVideo: Bool? = true
    ) {
        self.id = id
        self.title = title
        self.slug = slug
        self.posterPath = posterPath
        self.backdropPath = backdropPath
        self.firstAirDate = firstAirDate
        self._voteAverage = FlexibleString(wrappedValue: voteAverage)
        self.viewCount = viewCount
        self.numberOfSeasons = numberOfSeasons
        self.country = country
        self.contentType = contentType
        self.genres = genres
        self.hasVideo = hasVideo
    }
}

public struct SeriesListResponse: Codable, Sendable {
    public let data: [SeriesItem]
    public let pagination: Pagination?

    public init(data: [SeriesItem] = [], pagination: Pagination? = nil) {
        self.data = data
        self.pagination = pagination
    }
}

public struct Season: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let seasonNumber: Int
    public let name: String
    public let overview: String?
    public let posterPath: String?
    public let episodeCount: Int?

    public var fullPosterUrl: String {
        guard let p = posterPath, !p.isEmpty else { return "" }
        if p.hasPrefix("http") { return p }
        return "https://image.tmdb.org/t/p/w342\(p)"
    }

    public init(
        id: String,
        seasonNumber: Int,
        name: String,
        overview: String? = nil,
        posterPath: String? = nil,
        episodeCount: Int? = nil
    ) {
        self.id = id
        self.seasonNumber = seasonNumber
        self.name = name
        self.overview = overview
        self.posterPath = posterPath
        self.episodeCount = episodeCount
    }
}

public struct EpisodeItem: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let seasonId: String?
    public let tvSeriesId: String?
    public let episodeNumber: Int
    public let name: String
    public let overview: String?
    public let stillPath: String?
    public let airDate: String?
    public let runtime: Int?
    @FlexibleString public var voteAverage: String?
    public let hasVideo: Bool?

    public var fullStillUrl: String {
        guard let s = stillPath, !s.isEmpty else { return "" }
        if s.hasPrefix("http") { return s }
        return "https://image.tmdb.org/t/p/w500\(s)"
    }

    // Aliases for view compatibility
    public var fullThumbnailUrl: String? { fullStillUrl.isEmpty ? nil : fullStillUrl }
    public var title: String { name }
    public var duration: String? { runtime != nil ? "\(runtime!)m" : nil }
    public var streamUrl: String? { nil }
    public var seasonNumber: Int? { nil }

    public init(
        id: String,
        seasonId: String? = nil,
        tvSeriesId: String? = nil,
        episodeNumber: Int,
        name: String,
        overview: String? = nil,
        stillPath: String? = nil,
        airDate: String? = nil,
        runtime: Int? = nil,
        voteAverage: String? = nil,
        hasVideo: Bool? = true
    ) {
        self.id = id
        self.seasonId = seasonId
        self.tvSeriesId = tvSeriesId
        self.episodeNumber = episodeNumber
        self.name = name
        self.overview = overview
        self.stillPath = stillPath
        self.airDate = airDate
        self.runtime = runtime
        self._voteAverage = FlexibleString(wrappedValue: voteAverage)
        self.hasVideo = hasVideo
    }
}

// Typealias for backward compatibility with views
public typealias Episode = EpisodeItem

public struct SeasonDetail: Identifiable, Codable, Hashable, Sendable {
    public var id: String { "\(seasonNumber)" }
    public let seasonNumber: Int
    public let name: String
    public let overview: String?
    public let posterPath: String?
    public let episodes: [EpisodeItem]

    public init(
        seasonNumber: Int,
        name: String,
        overview: String? = nil,
        posterPath: String? = nil,
        episodes: [EpisodeItem] = []
    ) {
        self.seasonNumber = seasonNumber
        self.name = name
        self.overview = overview
        self.posterPath = posterPath
        self.episodes = episodes
    }
}

public struct SeriesDetail: Identifiable, Codable, Sendable {
    public let id: String
    public let tmdbId: Int64?
    public let imdbId: String?
    public let title: String
    public let slug: String
    public let originalTitle: String?
    public let overview: String?
    public let tagline: String?
    public let posterPath: String?
    public let backdropPath: String?
    public let firstAirDate: String?
    public let numberOfSeasons: Int?
    public let numberOfEpisodes: Int?
    @FlexibleString public var voteAverage: String?
    public let country: String?
    public let status: String?
    public let genres: [Genre]?
    public let seasons: [Season]?
    public let cast: [CastMember]?
    public let defaultSeason: SeasonDetail?

    public var fullPosterUrl: String {
        guard let p = posterPath, !p.isEmpty else { return "" }
        if p.hasPrefix("http") { return p }
        return "https://image.tmdb.org/t/p/w342\(p)"
    }

    public var fullBackdropUrl: String {
        guard let b = backdropPath, !b.isEmpty else { return "" }
        if b.hasPrefix("http") { return b }
        return "https://image.tmdb.org/t/p/w1280\(b)"
    }

    public var formattedRating: String {
        if let v = voteAverage, let d = Double(v) {
            return String(format: "%.1f", d)
        }
        return voteAverage ?? "N/A"
    }

    public var year: String? {
        guard let r = firstAirDate, r.count >= 4 else { return nil }
        return String(r.prefix(4))
    }

    // Aliases for view compatibility
    public var posterUrl: String? { fullPosterUrl.isEmpty ? nil : fullPosterUrl }
    public var backdropUrl: String? { fullBackdropUrl.isEmpty ? nil : fullBackdropUrl }
    public var rating: String? { formattedRating }
    public var synopsis: String? { overview }
    public var episodes: [EpisodeItem] { defaultSeason?.episodes ?? [] }

    public init(
        id: String,
        tmdbId: Int64? = nil,
        imdbId: String? = nil,
        title: String,
        slug: String,
        originalTitle: String? = nil,
        overview: String? = nil,
        tagline: String? = nil,
        posterPath: String? = nil,
        backdropPath: String? = nil,
        firstAirDate: String? = nil,
        numberOfSeasons: Int? = nil,
        numberOfEpisodes: Int? = nil,
        voteAverage: String? = nil,
        country: String? = nil,
        status: String? = nil,
        genres: [Genre]? = nil,
        seasons: [Season]? = nil,
        cast: [CastMember]? = nil,
        defaultSeason: SeasonDetail? = nil
    ) {
        self.id = id
        self.tmdbId = tmdbId
        self.imdbId = imdbId
        self.title = title
        self.slug = slug
        self.originalTitle = originalTitle
        self.overview = overview
        self.tagline = tagline
        self.posterPath = posterPath
        self.backdropPath = backdropPath
        self.firstAirDate = firstAirDate
        self.numberOfSeasons = numberOfSeasons
        self.numberOfEpisodes = numberOfEpisodes
        self._voteAverage = FlexibleString(wrappedValue: voteAverage)
        self.country = country
        self.status = status
        self.genres = genres
        self.seasons = seasons
        self.cast = cast
        self.defaultSeason = defaultSeason
    }
}

public struct EpisodeResponse: Codable, Sendable {
    public let series: SeriesDetail?
    public let season: SeasonDetail?
    public let episode: EpisodeItem?
    public let allSeasons: [Season]?

    public init(
        series: SeriesDetail? = nil,
        season: SeasonDetail? = nil,
        episode: EpisodeItem? = nil,
        allSeasons: [Season]? = nil
    ) {
        self.series = series
        self.season = season
        self.episode = episode
        self.allSeasons = allSeasons
    }
}

public struct SearchResultItem: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let contentType: String?
    public let title: String
    public let originalTitle: String?
    public let overview: String?
    public let genres: [String]?
    public let releaseDate: String?
    public let firstAirDate: String?
    public let originalLanguage: String?
    @FlexibleString public var voteAverage: String?
    public let posterPath: String?
    public let backdropPath: String?
    public let quality: String?
    public let slug: String
    public let numberOfSeasons: Int?

    public var fullPosterUrl: String {
        guard let p = posterPath, !p.isEmpty else { return "" }
        if p.hasPrefix("http") { return p }
        return "https://image.tmdb.org/t/p/w342\(p)"
    }

    public var formattedRating: String {
        if let v = voteAverage, let d = Double(v) {
            return String(format: "%.1f", d)
        }
        return voteAverage ?? "N/A"
    }

    public var year: String? {
        let date = releaseDate ?? firstAirDate
        guard let d = date, d.count >= 4 else { return nil }
        return String(d.prefix(4))
    }

    public var type: String {
        if let ct = contentType?.lowercased(), ct.contains("tv") || ct.contains("series") {
            return "series"
        }
        return "movie"
    }

    // Aliases for view compatibility
    public var posterUrl: String? { fullPosterUrl.isEmpty ? nil : fullPosterUrl }
    public var rating: String? { formattedRating }

    public init(
        id: String,
        contentType: String? = "movie",
        title: String,
        originalTitle: String? = nil,
        overview: String? = nil,
        genres: [String]? = nil,
        releaseDate: String? = nil,
        firstAirDate: String? = nil,
        originalLanguage: String? = nil,
        voteAverage: String? = nil,
        posterPath: String? = nil,
        backdropPath: String? = nil,
        quality: String? = nil,
        slug: String,
        numberOfSeasons: Int? = nil
    ) {
        self.id = id
        self.contentType = contentType
        self.title = title
        self.originalTitle = originalTitle
        self.overview = overview
        self.genres = genres
        self.releaseDate = releaseDate
        self.firstAirDate = firstAirDate
        self.originalLanguage = originalLanguage
        self._voteAverage = FlexibleString(wrappedValue: voteAverage)
        self.posterPath = posterPath
        self.backdropPath = backdropPath
        self.quality = quality
        self.slug = slug
        self.numberOfSeasons = numberOfSeasons
    }
}

public struct SearchResponse: Codable, Sendable {
    public let results: [SearchResultItem]

    public init(results: [SearchResultItem] = []) {
        self.results = results
    }
}
