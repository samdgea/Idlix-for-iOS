import Foundation

public struct PlayInfoFetchResult: Sendable {
    public let playInfo: PlayInfoResponse
    public let resolvedOrigin: String

    public init(playInfo: PlayInfoResponse, resolvedOrigin: String) {
        self.playInfo = playInfo
        self.resolvedOrigin = resolvedOrigin
    }
}

public enum ClaimSessionResult: Sendable {
    case success(ClaimResponse)
    case httpError(statusCode: Int, error: ApiErrorResponse?, rawBody: String?)
}

public final class IdlixAPIService: @unchecked Sendable {
    public static let shared = IdlixAPIService()

    private let client: ApiClient

    public init(client: ApiClient = .shared) {
        self.client = client
    }

    private func baseUrl() -> String {
        let base = client.getBaseUrl().trimmingCharacters(in: .whitespacesAndNewlines)
        return base.hasSuffix("/") ? base : "\(base)/"
    }

    public func getMovies(page: Int = 1, limit: Int = 20, sort: String? = nil, genre: String? = nil) async throws -> MovieListResponse {
        guard let url = Endpoints.movies(page: page, limit: limit, sort: sort, genre: genre) else {
            throw URLError(.badURL)
        }
        let request = client.createRequest(url: url)
        return try await client.execute(request)
    }

    public func getSeries(page: Int = 1, limit: Int = 20, sort: String? = nil, genre: String? = nil) async throws -> SeriesListResponse {
        guard let url = Endpoints.series(page: page, limit: limit, sort: sort, genre: genre) else {
            throw URLError(.badURL)
        }
        let request = client.createRequest(url: url)
        return try await client.execute(request)
    }

    public func getMovieDetail(slug: String) async throws -> MovieDetail {
        guard let url = Endpoints.movieDetail(slug: slug) else {
            throw URLError(.badURL)
        }
        let request = client.createRequest(url: url)
        return try await client.execute(request)
    }

    public func getSeriesDetail(slug: String) async throws -> SeriesDetail {
        guard let url = Endpoints.seriesDetail(slug: slug) else {
            throw URLError(.badURL)
        }
        let request = client.createRequest(url: url)
        return try await client.execute(request)
    }

    public func getEpisodeDetail(slug: String, season: Int, episode: Int) async throws -> EpisodeResponse {
        guard let url = Endpoints.episodeDetail(slug: slug, season: season, episode: episode) else {
            throw URLError(.badURL)
        }
        let request = client.createRequest(url: url)
        return try await client.execute(request)
    }

    public func getGenres() async throws -> GenreListResponse {
        guard let url = Endpoints.genres() else {
            throw URLError(.badURL)
        }
        let request = client.createRequest(url: url)
        return try await client.execute(request)
    }

    public func search(query: String) async throws -> SearchResponse {
        guard let url = Endpoints.search(query: query) else {
            throw URLError(.badURL)
        }
        let request = client.createRequest(url: url)
        return try await client.execute(request)
    }

    public func getMoviePlayInfo(id: String) async throws -> PlayInfoFetchResult {
        guard let url = URL(string: "\(baseUrl())api/watch/play-info/movie/\(id)") else {
            throw URLError(.badURL)
        }
        return try await fetchPlayInfo(url: url)
    }

    public func getEpisodePlayInfo(id: String) async throws -> PlayInfoFetchResult {
        guard let url = URL(string: "\(baseUrl())api/watch/play-info/episode/\(id)") else {
            throw URLError(.badURL)
        }
        return try await fetchPlayInfo(url: url)
    }

    private func fetchPlayInfo(url: URL) async throws -> PlayInfoFetchResult {
        let request = client.createRequest(url: url)
        let (data, httpResponse) = try await client.executeRaw(request)

        guard (200...299).contains(httpResponse.statusCode) else {
            let apiError = try? JSONDecoder().decode(ApiErrorResponse.self, from: data)
            let message: String
            if let err = apiError?.error, !err.isEmpty {
                message = err
            } else if httpResponse.statusCode == 403 {
                message = "Gagal mengambil info pemutaran (HTTP 403). Permintaan diblokir oleh server/Cloudflare — jika VPN atau proxy sedang aktif di perangkat ini, coba matikan lalu ulangi."
            } else {
                message = "Gagal mengambil info pemutaran (HTTP \(httpResponse.statusCode))"
            }
            throw NSError(
                domain: "IdlixAPIService",
                code: httpResponse.statusCode,
                userInfo: [NSLocalizedDescriptionKey: message]
            )
        }

        let playInfo = try JSONDecoder().decode(PlayInfoResponse.self, from: data)
        let resolvedOrigin = httpResponse.url.flatMap { ApiClient.extractOrigin(from: $0) } ?? client.getOrigin()
        return PlayInfoFetchResult(playInfo: playInfo, resolvedOrigin: resolvedOrigin)
    }

    public func claimSession(
        origin: String,
        gateToken: String,
        verificationToken: String? = nil,
        cookie: String? = nil
    ) async throws -> ClaimSessionResult {
        let cleanOrigin = origin.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix("/")
            ? String(origin.trimmingCharacters(in: .whitespacesAndNewlines).dropLast())
            : origin.trimmingCharacters(in: .whitespacesAndNewlines)

        guard let url = URL(string: "\(cleanOrigin)/api/watch/session/claim") else {
            throw URLError(.badURL)
        }

        // Preserve any explicit `did=` value by upserting into PersistentCookieStore
        // instead of overwriting the Cookie header (which would drop auth session cookies).
        if let cookie, !cookie.isEmpty {
            let trimmed = cookie.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.hasPrefix("did=") {
                let didVal = String(trimmed.dropFirst(4))
                client.syncDidCookie(didVal, forOrigin: cleanOrigin)
            }
        }

        let bodyData = try JSONEncoder().encode(
            ClaimRequest(gateToken: gateToken, verificationToken: verificationToken)
        )
        let request = client.createRequest(
            url: url,
            method: "POST",
            body: bodyData,
            origin: cleanOrigin,
            referer: "\(cleanOrigin)/"
        )

        let (data, httpResponse) = try await client.executeRaw(request)
        if (200...299).contains(httpResponse.statusCode) {
            let claimRes = try JSONDecoder().decode(ClaimResponse.self, from: data)
            return .success(claimRes)
        } else {
            let apiError = try? JSONDecoder().decode(ApiErrorResponse.self, from: data)
            let rawBody = String(data: data.prefix(500), encoding: .utf8)
            return .httpError(statusCode: httpResponse.statusCode, error: apiError, rawBody: rawBody)
        }
    }

    public func resolvePlayback(contentType: String, contentId: String, contentTitle: String?) async throws -> ResolvedPlayback {
        guard let url = Endpoints.resolvePlayback(contentType: contentType, contentId: contentId, contentTitle: contentTitle) else {
            throw URLError(.badURL)
        }
        let request = client.createRequest(url: url)
        return try await client.execute(request)
    }
}
