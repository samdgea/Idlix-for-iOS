import Foundation

public struct Genre: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let slug: String

    public init(id: String = "", name: String = "", slug: String = "") {
        self.id = id
        self.name = name
        self.slug = slug
    }
}

public struct CastMember: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let character: String?
    public let profilePath: String?

    public var fullProfileUrl: String {
        guard let p = profilePath, !p.isEmpty else { return "" }
        if p.hasPrefix("http") { return p }
        return "https://image.tmdb.org/t/p/w342\(p)"
    }

    public init(id: String = UUID().uuidString, name: String = "", character: String? = nil, profilePath: String? = nil) {
        self.id = id
        self.name = name
        self.character = character
        self.profilePath = profilePath
    }

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case character
        case profilePath
        case profile_path
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.name = (try? container.decode(String.self, forKey: .name)) ?? ""
        self.character = try? container.decode(String.self, forKey: .character)

        let path = (try? container.decode(String.self, forKey: .profilePath))
            ?? (try? container.decode(String.self, forKey: .profile_path))
        self.profilePath = path

        if let strId = try? container.decode(String.self, forKey: .id) {
            self.id = strId
        } else if let intId = try? container.decode(Int.self, forKey: .id) {
            self.id = String(intId)
        } else if let int64Id = try? container.decode(Int64.self, forKey: .id) {
            self.id = String(int64Id)
        } else {
            self.id = UUID().uuidString
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encodeIfPresent(character, forKey: .character)
        try container.encodeIfPresent(profilePath, forKey: .profilePath)
    }
}

public struct Pagination: Codable, Sendable {
    public let page: Int?
    public let limit: Int?
    public let totalPages: Int?

    public init(page: Int? = 1, limit: Int? = 20, totalPages: Int? = 1) {
        self.page = page
        self.limit = limit
        self.totalPages = totalPages
    }
}

public struct MovieItem: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let slug: String
    public let posterPath: String?
    public let backdropPath: String?
    public let releaseDate: String?
    @FlexibleString public var voteAverage: String?
    public let viewCount: Int64?
    public let quality: String?
    public let country: String?
    public let runtime: Int?
    public let originalLanguage: String?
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
        guard let r = releaseDate, r.count >= 4 else { return nil }
        return String(r.prefix(4))
    }

    // Aliases for view compatibility
    public var posterUrl: String? { fullPosterUrl }
    public var backdropUrl: String? { fullBackdropUrl }
    public var rating: String? { formattedRating }
    public var duration: String? { runtime != nil ? "\(runtime!)m" : nil }

    public init(
        id: String,
        title: String,
        slug: String,
        posterPath: String? = nil,
        backdropPath: String? = nil,
        releaseDate: String? = nil,
        voteAverage: String? = nil,
        viewCount: Int64? = nil,
        quality: String? = nil,
        country: String? = nil,
        runtime: Int? = nil,
        originalLanguage: String? = nil,
        contentType: String? = "movie",
        genres: [Genre]? = nil,
        hasVideo: Bool? = true
    ) {
        self.id = id
        self.title = title
        self.slug = slug
        self.posterPath = posterPath
        self.backdropPath = backdropPath
        self.releaseDate = releaseDate
        self._voteAverage = FlexibleString(wrappedValue: voteAverage)
        self.viewCount = viewCount
        self.quality = quality
        self.country = country
        self.runtime = runtime
        self.originalLanguage = originalLanguage
        self.contentType = contentType
        self.genres = genres
        self.hasVideo = hasVideo
    }
}

public struct MovieListResponse: Codable, Sendable {
    public let data: [MovieItem]
    public let pagination: Pagination?

    public init(data: [MovieItem] = [], pagination: Pagination? = nil) {
        self.data = data
        self.pagination = pagination
    }
}

public struct MovieDetail: Identifiable, Codable, Sendable {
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
    public let releaseDate: String?
    public let duration: Int?
    public let runtime: Int?
    @FlexibleString public var voteAverage: String?
    public let viewCount: Int64?
    public let quality: String?
    public let country: String?
    public let genres: [Genre]?
    public let cast: [CastMember]?
    public let trailerUrl: String?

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
        guard let r = releaseDate, r.count >= 4 else { return nil }
        return String(r.prefix(4))
    }

    // Aliases for view compatibility
    public var synopsis: String? { overview }
    public var posterUrl: String? { fullPosterUrl.isEmpty ? nil : fullPosterUrl }
    public var backdropUrl: String? { fullBackdropUrl.isEmpty ? nil : fullBackdropUrl }
    public var rating: String? { formattedRating }
    public var streamUrl: String? { nil }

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
        releaseDate: String? = nil,
        duration: Int? = nil,
        runtime: Int? = nil,
        voteAverage: String? = nil,
        viewCount: Int64? = nil,
        quality: String? = nil,
        country: String? = nil,
        genres: [Genre]? = nil,
        cast: [CastMember]? = nil,
        trailerUrl: String? = nil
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
        self.releaseDate = releaseDate
        self.duration = duration
        self.runtime = runtime
        self._voteAverage = FlexibleString(wrappedValue: voteAverage)
        self.viewCount = viewCount
        self.quality = quality
        self.country = country
        self.genres = genres
        self.cast = cast
        self.trailerUrl = trailerUrl
    }
}

public struct GenreListResponse: Codable, Sendable {
    public let data: [Genre]

    public init(data: [Genre] = []) {
        self.data = data
    }
}
