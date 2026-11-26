import Foundation

public enum Endpoints {
    private static func baseURL() -> String {
        let base = ApiClient.shared.getBaseUrl().trimmingCharacters(in: .whitespacesAndNewlines)
        return base.hasSuffix("/") ? base : "\(base)/"
    }

    public static func movies(page: Int = 1, limit: Int = 20, sort: String? = nil, genre: String? = nil) -> URL? {
        let base = baseURL()
        var components = URLComponents(string: "\(base)api/movies")
        var queryItems: [URLQueryItem] = [
            URLQueryItem(name: "page", value: "\(page)"),
            URLQueryItem(name: "limit", value: "\(limit)")
        ]
        if let sort = sort, !sort.isEmpty {
            queryItems.append(URLQueryItem(name: "sort", value: sort))
        }
        if let genre = genre, !genre.isEmpty {
            queryItems.append(URLQueryItem(name: "genre", value: genre))
        }
        components?.queryItems = queryItems
        return components?.url
    }

    public static func series(page: Int = 1, limit: Int = 20, sort: String? = nil, genre: String? = nil) -> URL? {
        let base = baseURL()
        var components = URLComponents(string: "\(base)api/series")
        var queryItems: [URLQueryItem] = [
            URLQueryItem(name: "page", value: "\(page)"),
            URLQueryItem(name: "limit", value: "\(limit)")
        ]
        if let sort = sort, !sort.isEmpty {
            queryItems.append(URLQueryItem(name: "sort", value: sort))
        }
        if let genre = genre, !genre.isEmpty {
            queryItems.append(URLQueryItem(name: "genre", value: genre))
        }
        components?.queryItems = queryItems
        return components?.url
    }

    public static func movieDetail(slug: String) -> URL? {
        let base = baseURL()
        return URL(string: "\(base)api/movies/\(slug)")
    }

    public static func seriesDetail(slug: String) -> URL? {
        let base = baseURL()
        return URL(string: "\(base)api/series/\(slug)")
    }

    public static func episodeDetail(slug: String, season: Int, episode: Int) -> URL? {
        let base = baseURL()
        return URL(string: "\(base)api/series/\(slug)/season/\(season)/episode/\(episode)")
    }

    public static func genres() -> URL? {
        let base = baseURL()
        return URL(string: "\(base)api/genres")
    }

    public static func search(query: String) -> URL? {
        let base = baseURL()
        var components = URLComponents(string: "\(base)api/search")
        components?.queryItems = [
            URLQueryItem(name: "q", value: query)
        ]
        return components?.url
    }

    public static func moviePlayInfo(id: String) -> URL? {
        let base = baseURL()
        return URL(string: "\(base)api/watch/play-info/movie/\(id)")
    }

    public static func episodePlayInfo(id: String) -> URL? {
        let base = baseURL()
        return URL(string: "\(base)api/watch/play-info/episode/\(id)")
    }

    public static func claimSession() -> URL? {
        let base = baseURL()
        return URL(string: "\(base)api/watch/session/claim")
    }

    public static func resolvePlayback(contentType: String, contentId: String, contentTitle: String?) -> URL? {
        let base = baseURL()
        var components = URLComponents(string: "\(base)api/playback/resolve")
        var queryItems: [URLQueryItem] = [
            URLQueryItem(name: "contentType", value: contentType),
            URLQueryItem(name: "contentId", value: contentId)
        ]
        if let title = contentTitle, !title.isEmpty {
            queryItems.append(URLQueryItem(name: "contentTitle", value: title))
        }
        components?.queryItems = queryItems
        return components?.url
    }

    // MARK: - Auth Endpoints
    public static func authLogin(origin: String? = nil) -> URL? {
        let base = normalizedOrigin(origin)
        return URL(string: "\(base)api/auth/login")
    }

    public static func authMe(origin: String? = nil) -> URL? {
        let base = normalizedOrigin(origin)
        return URL(string: "\(base)api/auth/me")
    }

    public static func authRefresh(bootstrap: Int = 0, origin: String? = nil) -> URL? {
        let base = normalizedOrigin(origin)
        var components = URLComponents(string: "\(base)api/auth/refresh")
        components?.queryItems = [URLQueryItem(name: "bootstrap", value: "\(bootstrap)")]
        return components?.url
    }

    public static func authLogout(origin: String? = nil) -> URL? {
        let base = normalizedOrigin(origin)
        return URL(string: "\(base)api/auth/logout")
    }

    public static func authSessions(origin: String? = nil) -> URL? {
        let base = normalizedOrigin(origin)
        return URL(string: "\(base)api/auth/sessions")
    }

    public static func authRevokeSession(origin: String? = nil) -> URL? {
        let base = normalizedOrigin(origin)
        return URL(string: "\(base)api/auth/sessions/revoke")
    }

    public static func authLogoutOthers(origin: String? = nil) -> URL? {
        let base = normalizedOrigin(origin)
        return URL(string: "\(base)api/auth/sessions/logout-others")
    }

    private static func normalizedOrigin(_ origin: String?) -> String {
        let raw = (origin?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            ? origin!.trimmingCharacters(in: .whitespacesAndNewlines)
            : baseURL()
        return raw.hasSuffix("/") ? raw : "\(raw)/"
    }
}
