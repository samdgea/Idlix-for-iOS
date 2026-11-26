import Foundation

public actor PlaybackResolutionCache {
    public static let shared = PlaybackResolutionCache()

    private struct CachedPlayback {
        let playback: ResolvedPlayback
        let expiresAt: Date
    }

    private var cache: [String: CachedPlayback] = [:]
    private var activePrewarms: [String: Task<ResolvedPlayback, Error>] = [:]
    private let defaultTtl: TimeInterval = 300

    public init() {}

    public func get(key: String, now: Date = Date()) -> ResolvedPlayback? {
        guard let entry = cache[key] else { return nil }
        if now < entry.expiresAt {
            return entry.playback
        }
        cache.removeValue(forKey: key)
        return nil
    }

    public func set(key: String, playback: ResolvedPlayback, ttl: TimeInterval? = nil, now: Date = Date()) {
        let effectiveTtl = min(max(ttl ?? defaultTtl, 30), defaultTtl)
        cache[key] = CachedPlayback(playback: playback, expiresAt: now.addingTimeInterval(effectiveTtl))
    }

    public func invalidate(contentId: String) {
        let suffix = ":\(contentId)"
        let matchingKeys = cache.keys.filter { $0.hasSuffix(suffix) }
        for key in matchingKeys {
            cache.removeValue(forKey: key)
        }
    }

    public func pruneExpired(now: Date = Date()) {
        let expiredKeys = cache.compactMap { key, entry in
            now >= entry.expiresAt ? key : nil
        }
        for key in expiredKeys {
            cache.removeValue(forKey: key)
        }
    }

    public func getOngoing(key: String) -> Task<ResolvedPlayback, Error>? {
        activePrewarms[key]
    }

    public func setOngoing(key: String, task: Task<ResolvedPlayback, Error>) {
        activePrewarms[key] = task
    }

    public func removeOngoing(key: String) {
        activePrewarms.removeValue(forKey: key)
    }

    public func clearAll() {
        for (_, task) in activePrewarms {
            task.cancel()
        }
        activePrewarms.removeAll()
        cache.removeAll()
    }
}

public final class IdlixRepository: @unchecked Sendable {
    public static let shared = IdlixRepository()

    private let apiClient: ApiClient
    private let idlixApi: IdlixAPIService
    private let majorplayApi: MajorplayAPIService
    private let subdlClient: SubdlClient
    private let cache: PlaybackResolutionCache
    private let sleepNanoseconds: @Sendable (UInt64) async throws -> Void

    public init(
        apiClient: ApiClient = .shared,
        idlixApi: IdlixAPIService = .shared,
        majorplayApi: MajorplayAPIService = .shared,
        subdlClient: SubdlClient = .shared,
        cache: PlaybackResolutionCache = .shared,
        sleepNanoseconds: @escaping @Sendable (UInt64) async throws -> Void = { try await Task.sleep(nanoseconds: $0) }
    ) {
        self.apiClient = apiClient
        self.idlixApi = idlixApi
        self.majorplayApi = majorplayApi
        self.subdlClient = subdlClient
        self.cache = cache
        self.sleepNanoseconds = sleepNanoseconds
    }

    // MARK: - Cache Management
    public func clearPlaybackCache() async {
        await cache.clearAll()
    }

    private func makeCacheKey(userId: String?, contentType: String, contentId: String) -> String {
        let scope = (userId?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            ? userId!.trimmingCharacters(in: .whitespacesAndNewlines)
            : "guest"
        return "\(scope):\(contentType):\(contentId)"
    }

    // MARK: - Movies & Series Fetching
    public func getMovies(page: Int = 1, limit: Int = 20, sort: String? = nil, genre: String? = nil) async throws -> MovieListResponse {
        try await idlixApi.getMovies(page: page, limit: limit, sort: sort, genre: genre)
    }

    public func getSeries(page: Int = 1, limit: Int = 20, sort: String? = nil, genre: String? = nil) async throws -> SeriesListResponse {
        try await idlixApi.getSeries(page: page, limit: limit, sort: sort, genre: genre)
    }

    public func getTrendingMovies() async -> [MovieItem] {
        do {
            let res = try await idlixApi.getMovies(page: 1, limit: 20, sort: "popularity")
            return res.data
        } catch {
            print("[IdlixRepository] getTrendingMovies error: \(error)")
            return []
        }
    }

    public func getPopularMovies() async -> [MovieItem] {
        do {
            let res = try await idlixApi.getMovies(page: 1, limit: 20)
            return res.data
        } catch {
            print("[IdlixRepository] getPopularMovies error: \(error)")
            return []
        }
    }

    public func getMoviesBySort(sort: String) async -> [MovieItem] {
        do {
            let res = try await idlixApi.getMovies(page: 1, limit: 20, sort: sort)
            return res.data
        } catch {
            print("[IdlixRepository] getMoviesBySort error: \(error)")
            return []
        }
    }

    public func getMoviesByGenre(genreSlug: String) async -> [MovieItem] {
        do {
            let res = try await idlixApi.getMovies(page: 1, limit: 20, genre: genreSlug)
            return res.data
        } catch {
            print("[IdlixRepository] getMoviesByGenre error: \(error)")
            return []
        }
    }

    public func getPopularSeries() async -> [SeriesItem] {
        do {
            let res = try await idlixApi.getSeries(page: 1, limit: 20, sort: "popularity")
            return res.data
        } catch {
            print("[IdlixRepository] getPopularSeries error: \(error)")
            return []
        }
    }

    public func getMovieDetail(slug: String) async -> MovieDetail? {
        try? await idlixApi.getMovieDetail(slug: slug)
    }

    public func getSeriesDetail(slug: String) async -> SeriesDetail? {
        try? await idlixApi.getSeriesDetail(slug: slug)
    }

    public func getEpisodeDetail(slug: String, season: Int, episode: Int) async -> EpisodeResponse? {
        try? await idlixApi.getEpisodeDetail(slug: slug, season: season, episode: episode)
    }

    public func getGenres() async -> [Genre] {
        do {
            let res = try await idlixApi.getGenres()
            return res.data
        } catch {
            return []
        }
    }

    public func search(query: String) async -> [SearchResultItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        do {
            let res = try await idlixApi.search(query: trimmed)
            return res.results
        } catch {
            print("[IdlixRepository] search error for '\(trimmed)': \(error)")
            return []
        }
    }

    // MARK: - Stream Pre-warming
    public func prewarmStream(contentType: String, contentId: String, contentTitle: String, userId: String? = nil) {
        let cacheKey = makeCacheKey(userId: userId, contentType: contentType, contentId: contentId)

        Task {
            if (await cache.get(key: cacheKey)) != nil {
                return
            }
            if (await cache.getOngoing(key: cacheKey)) != nil {
                return
            }

            let task = Task { () throws -> ResolvedPlayback in
                defer {
                    Task { await self.cache.removeOngoing(key: cacheKey) }
                }
                let (resolved, cacheTtl) = try await self.resolveStreamInternal(
                    contentType: contentType,
                    contentId: contentId,
                    contentTitle: contentTitle,
                    onCountdown: nil,
                    onVerificationRequired: nil,
                    allowFreshGateRetry: false
                )
                await self.cache.set(key: cacheKey, playback: resolved, ttl: cacheTtl)
                return resolved
            }

            await cache.setOngoing(key: cacheKey, task: task)
        }
    }

    // MARK: - Stream Gate & Playback Resolution
    public func resolveStream(
        contentType: String,
        contentId: String,
        contentTitle: String,
        userId: String? = nil,
        onCountdown: (@Sendable (Int) -> Void)? = nil,
        onVerificationRequired: (@Sendable (PlaybackVerificationChallenge) async -> String?)? = nil
    ) async throws -> ResolvedPlayback {
        let cacheKey = makeCacheKey(userId: userId, contentType: contentType, contentId: contentId)

        if let cached = await cache.get(key: cacheKey) {
            onCountdown?(0)
            return cached
        }

        if let ongoing = await cache.getOngoing(key: cacheKey) {
            do {
                let res = try await ongoing.value
                onCountdown?(0)
                return res
            } catch {
                // Prewarm may fail when Turnstile verification is required; continue with interactive flow below.
            }
        }

        let (res, cacheTtl) = try await resolveStreamInternal(
            contentType: contentType,
            contentId: contentId,
            contentTitle: contentTitle,
            onCountdown: onCountdown,
            onVerificationRequired: onVerificationRequired,
            allowFreshGateRetry: true
        )

        await cache.set(key: cacheKey, playback: res, ttl: cacheTtl)
        return res
    }

    private func resolveStreamInternal(
        contentType: String,
        contentId: String,
        contentTitle: String,
        onCountdown: (@Sendable (Int) -> Void)? = nil,
        onVerificationRequired: (@Sendable (PlaybackVerificationChallenge) async -> String?)? = nil,
        allowFreshGateRetry: Bool = true
    ) async throws -> (playback: ResolvedPlayback, cacheTtl: TimeInterval?) {
        var targetType = contentType
        var targetId = contentId

        // If TV series ID is passed instead of episode ID, fetch episode 1 of season 1
        if contentType == "tv_series" {
            guard let series = await getSeriesDetail(slug: contentId) else {
                throw NSError(domain: "IdlixRepository", code: 404, userInfo: [NSLocalizedDescriptionKey: "Serial tidak ditemukan"])
            }
            if let firstEp = series.defaultSeason?.episodes.first {
                targetType = "episode"
                targetId = firstEp.id
            } else if let firstSeason = series.seasons?.first,
                      let epDetail = await getEpisodeDetail(slug: series.slug, season: firstSeason.seasonNumber, episode: 1),
                      let ep = epDetail.episode {
                targetType = "episode"
                targetId = ep.id
            } else {
                throw NSError(domain: "IdlixRepository", code: 404, userInfo: [NSLocalizedDescriptionKey: "Tidak ada episode untuk serial ini"])
            }
        }

        try Task.checkCancellation()

        // 1. Fetch play-info & extract dynamic resolvedOrigin
        let fetchResult: PlayInfoFetchResult
        if targetType == "episode" {
            fetchResult = try await idlixApi.getEpisodePlayInfo(id: targetId)
        } else {
            fetchResult = try await idlixApi.getMoviePlayInfo(id: targetId)
        }

        let playInfo = fetchResult.playInfo
        let resolvedOrigin = fetchResult.resolvedOrigin

        guard !playInfo.gateToken.isEmpty else {
            throw NSError(domain: "IdlixRepository", code: 400, userInfo: [NSLocalizedDescriptionKey: "Gagal memperoleh token pemutaran"])
        }

        // Sync device session ID (`did`) cookie for resolvedOrigin
        let activeDid = extractDid(fromGateToken: playInfo.gateToken) ?? apiClient.deviceId
        if activeDid != apiClient.deviceId {
            apiClient.setDeviceId(activeDid)
        }
        apiClient.syncDidCookie(activeDid, forOrigin: resolvedOrigin)

        // 2. Server-synchronized countdown
        let diffMs: Int64 = (playInfo.serverNow > 0 && playInfo.unlockAt > playInfo.serverNow)
            ? (playInfo.unlockAt - playInfo.serverNow)
            : 15_000

        var secondsLeft = Int(diffMs / 1000)
        while secondsLeft > 0 {
            try Task.checkCancellation()
            onCountdown?(secondsLeft)
            try await sleepNanoseconds(1_000_000_000)
            secondsLeft -= 1
        }
        // Always reset countdown to 0 before Turnstile verification / claim
        onCountdown?(0)

        try Task.checkCancellation()

        // 3. Check Cloudflare Turnstile verification requirement before claim
        var verificationToken: String? = nil
        var verificationPrompts = 0

        if let verification = playInfo.verification, !verification.siteKey.isEmpty {
            guard let promptHandler = onVerificationRequired else {
                throw NSError(
                    domain: "IdlixRepository",
                    code: 403,
                    userInfo: [NSLocalizedDescriptionKey: "Verifikasi keamanan diperlukan untuk memutar video ini."]
                )
            }

            let challenge = PlaybackVerificationChallenge(
                siteKey: verification.siteKey,
                action: verification.action.isEmpty ? "play" : verification.action,
                originUrl: resolvedOrigin
            )
            verificationPrompts += 1
            let token = await promptHandler(challenge)?.trimmingCharacters(in: .whitespacesAndNewlines)
            try Task.checkCancellation()

            guard let token, !token.isEmpty else {
                throw NSError(
                    domain: "IdlixRepository",
                    code: 499,
                    userInfo: [NSLocalizedDescriptionKey: "Verifikasi keamanan dibatalkan."]
                )
            }
            verificationToken = token
        }

        // 4. Poll POST "\(resolvedOrigin)/api/watch/session/claim" (max 12 attempts)
        var validClaim: ClaimResponse?
        var consecutiveTransientFailures = 0
        let maxAttempts = 12
        let maxConsecutiveTransientFailures = 4

        for attempt in 1...maxAttempts {
            try Task.checkCancellation()

            do {
                let claimResult = try await idlixApi.claimSession(
                    origin: resolvedOrigin,
                    gateToken: playInfo.gateToken,
                    verificationToken: verificationToken
                )

                switch claimResult {
                case .success(let res):
                    consecutiveTransientFailures = 0
                    if res.kind == "pentos", !res.claim.isEmpty {
                        validClaim = res
                        break
                    } else if res.kind == "pending" {
                        let rawWaitMs = (res.remainingMs ?? 500) + 125
                        let clampedWaitMs = min(max(rawWaitMs, 250), 5000)
                        try await sleepNanoseconds(UInt64(clampedWaitMs) * 1_000_000)
                        continue
                    } else if !res.claim.isEmpty {
                        validClaim = res
                        break
                    } else {
                        try await sleepNanoseconds(600_000_000)
                        continue
                    }

                case .httpError(let statusCode, let apiError, _):
                    let code = apiError?.code?.uppercased() ?? ""

                    if code == "VERIFICATION_REQUIRED" {
                        verificationToken = nil
                        let fallbackSiteKey = (apiError?.siteKey?.isEmpty == false)
                            ? apiError!.siteKey!
                            : (playInfo.verification?.siteKey ?? "")
                        let action = (playInfo.verification?.action.isEmpty == false)
                            ? playInfo.verification!.action
                            : "play"

                        if !fallbackSiteKey.isEmpty,
                           verificationPrompts < 2,
                           let promptHandler = onVerificationRequired {
                            verificationPrompts += 1
                            let challenge = PlaybackVerificationChallenge(
                                siteKey: fallbackSiteKey,
                                action: action,
                                originUrl: resolvedOrigin
                            )
                            let token = await promptHandler(challenge)?.trimmingCharacters(in: .whitespacesAndNewlines)
                            try Task.checkCancellation()

                            guard let token, !token.isEmpty else {
                                throw NSError(
                                    domain: "IdlixRepository",
                                    code: 499,
                                    userInfo: [NSLocalizedDescriptionKey: "Verifikasi keamanan dibatalkan."]
                                )
                            }
                            verificationToken = token
                            continue
                        }

                        let msg = apiError?.error?.isEmpty == false
                            ? apiError!.error!
                            : "Verifikasi keamanan diperlukan. Silakan coba lagi."
                        throw NSError(domain: "IdlixRepository", code: statusCode, userInfo: [NSLocalizedDescriptionKey: msg])
                    }

                    if code == "VERIFICATION_UNAVAILABLE" {
                        throw NSError(
                            domain: "IdlixRepository",
                            code: statusCode,
                            userInfo: [NSLocalizedDescriptionKey: "Verifikasi pemutaran sedang tidak tersedia. Silakan coba lagi."]
                        )
                    }

                    if code == "PLAYBACK_TITLE_LIMIT" {
                        let msg = formatTitleLimitError(apiError)
                        throw NSError(domain: "IdlixRepository", code: statusCode, userInfo: [NSLocalizedDescriptionKey: msg])
                    }

                    // Stale/invalid gate token or expired auth session (400/401/403):
                    // attempt a single recovery by refreshing auth (if applicable) and re-fetching a fresh gate token.
                    if (statusCode == 400 || statusCode == 401 || statusCode == 403) && allowFreshGateRetry {
                        _ = await apiClient.refreshAuthSessionIfNeeded(forOrigin: resolvedOrigin)
                        await cache.invalidate(contentId: targetId)
                        return try await resolveStreamInternal(
                            contentType: targetType,
                            contentId: targetId,
                            contentTitle: contentTitle,
                            onCountdown: onCountdown,
                            onVerificationRequired: onVerificationRequired,
                            allowFreshGateRetry: false
                        )
                    }

                    // Permanent 4xx (except 429) -> fail-fast immediately
                    if (400...499).contains(statusCode) && statusCode != 429 {
                        let msg = apiError?.error?.isEmpty == false
                            ? apiError!.error!
                            : "Gagal mengklaim sesi pemutaran (HTTP \(statusCode))."
                        throw NSError(domain: "IdlixRepository", code: statusCode, userInfo: [NSLocalizedDescriptionKey: msg])
                    }

                    // Transient 429 / 5xx -> retry with backoff up to limit
                    consecutiveTransientFailures += 1
                    if consecutiveTransientFailures >= maxConsecutiveTransientFailures || attempt == maxAttempts {
                        let msg = apiError?.error?.isEmpty == false
                            ? apiError!.error!
                            : "Server sibuk (HTTP \(statusCode)). Silakan coba lagi."
                        throw NSError(domain: "IdlixRepository", code: statusCode, userInfo: [NSLocalizedDescriptionKey: msg])
                    }
                    try await sleepNanoseconds(600_000_000)
                }

                if validClaim != nil {
                    break
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch let nsErr as NSError where nsErr.domain == "IdlixRepository" {
                throw nsErr
            } catch {
                consecutiveTransientFailures += 1
                if consecutiveTransientFailures >= maxConsecutiveTransientFailures || attempt == maxAttempts {
                    throw error
                }
                try await sleepNanoseconds(600_000_000)
            }
        }

        guard let claimRes = validClaim, !claimRes.claim.isEmpty else {
            throw NSError(domain: "IdlixRepository", code: 408, userInfo: [NSLocalizedDescriptionKey: "Gagal mengklaim sesi pemutaran. Silakan coba lagi."])
        }

        // 5. Redeem final HLS playback URL relative to resolvedOrigin
        let candidates = buildRedeemCandidateUrls(rawRedeemUrl: claimRes.redeemUrl, baseUrl: resolvedOrigin)
        var validRedeem: RedeemResponse?
        var lastRedeemError: Error?

        for candidateUrl in candidates {
            try Task.checkCancellation()
            do {
                let res = try await majorplayApi.redeemPlay(
                    url: candidateUrl,
                    referer: "\(resolvedOrigin)/",
                    origin: resolvedOrigin,
                    request: RedeemRequest(claim: claimRes.claim, mode: "browser")
                )
                if !res.url.isEmpty {
                    validRedeem = res
                    break
                }
            } catch {
                lastRedeemError = error
            }
        }

        guard let redeemRes = validRedeem, !redeemRes.url.isEmpty else {
            let reason = lastRedeemError?.localizedDescription
            let message = (reason?.isEmpty == false)
                ? "Gagal mengambil master playlist HLS (\(reason!))"
                : "Gagal mengambil master playlist HLS"
            throw NSError(domain: "IdlixRepository", code: 500, userInfo: [NSLocalizedDescriptionKey: message])
        }

        var finalSubtitles = redeemRes.subtitles
        let prefLang = LocaleHelper.getPreferredLanguage()
        let hasPrefSub = finalSubtitles.contains { $0.lang.lowercased() == prefLang }

        if !hasPrefSub {
            if let subdlSub = await subdlClient.fetchSubtitle(
                title: contentTitle,
                type: targetType == "episode" ? "tv" : "movie",
                targetLang: prefLang
            ) {
                finalSubtitles.append(subdlSub)
            }
        }

        let resolvedTitle: String = {
            let trimmedContentTitle = contentTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedContentTitle.isEmpty {
                return trimmedContentTitle
            }
            return claimRes.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        }()

        let resolvedCacheTtl: TimeInterval? = {
            if let ttlSec = redeemRes.ttlSeconds, ttlSec > 0 {
                return max(30, TimeInterval(ttlSec) - 30)
            }
            if let expiresAt = redeemRes.expiresAt, expiresAt > 0 {
                let expirySeconds: TimeInterval = expiresAt > 1_000_000_000_000
                    ? TimeInterval(expiresAt) / 1000.0
                    : TimeInterval(expiresAt)
                let remaining = expirySeconds - Date().timeIntervalSince1970 - 30
                if remaining > 0 {
                    return max(30, remaining)
                }
            }
            return nil
        }()

        let playback = ResolvedPlayback(
            title: resolvedTitle,
            hlsMasterUrl: redeemRes.url,
            subtitles: finalSubtitles,
            durationSec: claimRes.durationSec ?? 0,
            videoId: claimRes.videoId ?? "",
            resolvedOrigin: resolvedOrigin,
            viewerTier: claimRes.viewerTier ?? playInfo.viewerTier,
            maxHeight: claimRes.maxHeight ?? playInfo.maxHeight
        )
        return (playback: playback, cacheTtl: resolvedCacheTtl)
    }

    private func extractDid(fromGateToken gateToken: String) -> String? {
        guard let rawP0 = gateToken.components(separatedBy: ".").first, !rawP0.isEmpty else {
            return nil
        }
        var b64 = rawP0.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        let mod = b64.count % 4
        if mod > 0 { b64.append(String(repeating: "=", count: 4 - mod)) }
        guard let data = Data(base64Encoded: b64),
              let p0 = String(data: data, encoding: .utf8),
              let match = p0.range(of: #""owner"\s*:\s*"d:([^"]+)""#, options: .regularExpression) else {
            return nil
        }
        let matched = String(p0[match])
        let comps = matched.components(separatedBy: ":")
        if comps.count >= 2 {
            let extracted = comps.last?.trimmingCharacters(in: CharacterSet(charactersIn: "\"")) ?? ""
            if !extracted.isEmpty {
                return extracted
            }
        }
        return nil
    }

    private func formatTitleLimitError(_ apiError: ApiErrorResponse?) -> String {
        var base = apiError?.error?.isEmpty == false
            ? apiError!.error!
            : "Batas pemutaran judul tercapai."

        var details: [String] = []
        if let scope = apiError?.scope, !scope.isEmpty {
            details.append("scope: \(scope)")
        }
        if let retryAfter = apiError?.retryAfter, retryAfter > 0 {
            if retryAfter >= 60 {
                let mins = (retryAfter + 59) / 60
                details.append("coba lagi dalam \(mins) menit")
            } else {
                details.append("coba lagi dalam \(retryAfter) detik")
            }
        }
        if !details.isEmpty {
            base += " (\(details.joined(separator: ", ")))"
        }
        return base
    }

    internal func buildRedeemCandidateUrls(rawRedeemUrl: String, baseUrl: String? = nil) -> [String] {
        let resolvedBase = (baseUrl ?? apiClient.getOrigin()).trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanBase = resolvedBase.hasSuffix("/") ? String(resolvedBase.dropLast()) : resolvedBase
        let trimmed = rawRedeemUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        var candidates: [String] = []

        if !trimmed.isEmpty {
            if trimmed.lowercased().hasPrefix("http://") || trimmed.lowercased().hasPrefix("https://") {
                if trimmed.contains("idlix") && trimmed.contains("/watch/") && !trimmed.contains("/api/watch/") {
                    candidates.append(trimmed.replacingOccurrences(of: "/watch/", with: "/api/watch/"))
                }
                candidates.append(trimmed)
            } else if trimmed.hasPrefix("/api/") {
                candidates.append("\(cleanBase)\(trimmed)")
            } else if trimmed.hasPrefix("api/") {
                candidates.append("\(cleanBase)/\(trimmed)")
            } else if trimmed.hasPrefix("/") {
                candidates.append("\(cleanBase)/api\(trimmed)")
                candidates.append("\(cleanBase)\(trimmed)")
            } else {
                candidates.append("\(cleanBase)/api/\(trimmed)")
                candidates.append("\(cleanBase)/\(trimmed)")
            }
        }

        candidates.append("\(cleanBase)/api/watch/session/redeem")
        candidates.append("https://e2e.majorplay.net/api/play")

        var seen = Set<String>()
        return candidates.filter { seen.insert($0).inserted }
    }
}
