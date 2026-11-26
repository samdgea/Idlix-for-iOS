import Foundation

public final class MajorplayAPIService: @unchecked Sendable {
    public static let shared = MajorplayAPIService()

    private let client: ApiClient

    public init(client: ApiClient = .shared) {
        self.client = client
    }

    public func redeemPlay(
        url: String,
        cookie: String? = nil,
        referer: String? = nil,
        origin: String? = nil,
        request: RedeemRequest
    ) async throws -> RedeemResponse {
        guard let requestUrl = URL(string: url) else {
            throw URLError(.badURL)
        }

        let resolvedOrigin = (origin?.isEmpty == false ? origin! : client.getOrigin())
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanOrigin = resolvedOrigin.hasSuffix("/") ? String(resolvedOrigin.dropLast()) : resolvedOrigin
        let resolvedReferer = (referer?.isEmpty == false ? referer! : "\(cleanOrigin)/")

        let originHost = URL(string: cleanOrigin)?.host?.lowercased()
        let targetHost = requestUrl.host?.lowercased()
        let isIdlixOrSameOrigin = (originHost != nil && targetHost != nil && originHost == targetHost)
            || (targetHost?.contains("idlix") == true)

        if isIdlixOrSameOrigin, let cookie, !cookie.isEmpty {
            let trimmed = cookie.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.hasPrefix("did=") {
                let didVal = String(trimmed.dropFirst(4))
                client.syncDidCookie(didVal, forOrigin: cleanOrigin)
            }
        }

        let bodyData = try JSONEncoder().encode(request)
        var urlRequest = client.createRequest(
            url: requestUrl,
            method: "POST",
            body: bodyData,
            origin: cleanOrigin,
            referer: resolvedReferer,
            includeDidCookie: isIdlixOrSameOrigin
        )

        urlRequest.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36", forHTTPHeaderField: "User-Agent")
        urlRequest.setValue(resolvedReferer, forHTTPHeaderField: "Referer")
        urlRequest.setValue(cleanOrigin, forHTTPHeaderField: "Origin")

        if !isIdlixOrSameOrigin {
            urlRequest.setValue(nil, forHTTPHeaderField: "Cookie")
        }

        return try await client.execute(urlRequest)
    }
}
