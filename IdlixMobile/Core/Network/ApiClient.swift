import Foundation

public actor AuthRefreshCoordinator {
    private var inFlightTask: Task<Bool, Never>?

    public init() {}

    public func refreshIfNeeded(
        client: ApiClient,
        origin: String,
        cookieStore: PersistentCookieStore,
        sessionStore: AuthSessionStore,
        onTerminalInvalidated: (@Sendable () async -> Void)?
    ) async -> Bool {
        if let existing = inFlightTask {
            return await existing.value
        }

        let task = Task<Bool, Never> {
            let cleanOrigin = origin.trimmingCharacters(in: .whitespacesAndNewlines)
            let normalizedOrigin = cleanOrigin.hasSuffix("/") ? String(cleanOrigin.dropLast()) : cleanOrigin
            guard let refreshUrl = Endpoints.authRefresh(bootstrap: 0, origin: normalizedOrigin) else {
                return false
            }

            let recoveryToken = sessionStore.getOrCreateRefreshRecoveryToken()
            let emptyBody = (try? JSONEncoder().encode(EmptyJSONBody())) ?? Data("{}".utf8)

            var refreshReq = client.createRequest(
                url: refreshUrl,
                method: "POST",
                body: emptyBody,
                origin: normalizedOrigin,
                referer: "\(normalizedOrigin)/",
                includeDidCookie: true
            )
            refreshReq.setValue(ApiClient.clientVersion, forHTTPHeaderField: "X-Client-Version")
            refreshReq.setValue(recoveryToken, forHTTPHeaderField: "X-Refresh-Recovery")

            do {
                let (data, response) = try await client.executeRaw(refreshReq, allowAuthRefresh: false)
                let status = response.statusCode

                if (200...299).contains(status) {
                    return true
                }

                let apiError = try? JSONDecoder().decode(ApiErrorResponse.self, from: data)
                let code = apiError?.code?.uppercased() ?? ""

                if status == 409 && code == "REFRESH_RACE" {
                    try? await Task.sleep(nanoseconds: 150_000_000)
                    guard let meUrl = Endpoints.authMe(origin: normalizedOrigin) else {
                        return false
                    }
                    let meReq = client.createRequest(
                        url: meUrl,
                        method: "GET",
                        origin: normalizedOrigin,
                        referer: "\(normalizedOrigin)/",
                        includeDidCookie: true
                    )
                    let (_, meResp) = try await client.executeRaw(meReq, allowAuthRefresh: false)
                    return meResp.statusCode == 200
                }

                if status == 401 || code == "REFRESH_TERMINAL" {
                    let host = URL(string: normalizedOrigin)?.host
                    cookieStore.clearAuthCookies(forHost: host)
                    await sessionStore.setGuest()
                    await onTerminalInvalidated?()
                    return false
                }

                // 5xx or other transient status: preserve local session
                return false
            } catch {
                // Network error / timeout: preserve local session
                return false
            }
        }

        inFlightTask = task
        let result = await task.value
        inFlightTask = nil
        return result
    }
}

public final class ApiClient: @unchecked Sendable {
    public static let shared = ApiClient()

    private let userDefaults: UserDefaults
    private let prefKeyServerUrl = "custom_backend_url"
    private let prefKeyDeviceId = "device_session_id"
    private let prefKeyDohProvider = "custom_doh_provider"

    public static let defaultUrl = "https://z3.idlixku.com/"
    public static let defaultOrigin = "https://z3.idlixku.com"
    public static let clientVersion = "1.9.0"
    private static let legacyDefaultUrls: Set<String> = [
        "https://z2.idlixku.com",
        "https://z2.idlixku.com/"
    ]
    #if os(macOS)
        public static let userAgent = "IdlixMobile-Client/1.0 (macOS)"
    #else
        public static let userAgent = "IdlixMobile-Client/1.0 (iOS)"
    #endif

    private let queue = DispatchQueue(label: "com.idlix.apiClient.sync")
    private var cachedDeviceId: String?
    private var currentBaseUrl: String?

    public let session: URLSession
    public let cookieStore: PersistentCookieStore
    public let sessionStore: AuthSessionStore
    private let refreshCoordinator: AuthRefreshCoordinator
    private let onTerminalAuthInvalidated: (@Sendable () async -> Void)?

    public init(
        session: URLSession? = nil,
        userDefaults: UserDefaults = .standard,
        cookieStore: PersistentCookieStore = .shared,
        sessionStore: AuthSessionStore = .shared,
        refreshCoordinator: AuthRefreshCoordinator = AuthRefreshCoordinator(),
        onTerminalAuthInvalidated: (@Sendable () async -> Void)? = {
            await PlaybackResolutionCache.shared.clearAll()
        }
    ) {
        self.userDefaults = userDefaults
        self.cookieStore = cookieStore
        self.sessionStore = sessionStore
        self.refreshCoordinator = refreshCoordinator
        self.onTerminalAuthInvalidated = onTerminalAuthInvalidated

        if let customSession = session {
            self.session = customSession
        } else {
            let configuration = URLSessionConfiguration.default
            configuration.timeoutIntervalForRequest = 20.0
            configuration.timeoutIntervalForResource = 60.0
            configuration.httpCookieAcceptPolicy = .always
            configuration.httpShouldSetCookies = false
            configuration.httpCookieStorage = HTTPCookieStorage.shared
            self.session = URLSession(configuration: configuration)
        }
    }

    // MARK: - Device ID Management
    public var deviceId: String {
        queue.sync {
            if let cached = cachedDeviceId {
                return cached
            }

            if let saved = userDefaults.string(forKey: prefKeyDeviceId)?.trimmingCharacters(in: .whitespacesAndNewlines),
               !saved.isEmpty {
                cachedDeviceId = saved
                return saved
            }

            let generated = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
            cachedDeviceId = generated
            userDefaults.set(generated, forKey: prefKeyDeviceId)
            return generated
        }
    }

    public func setDeviceId(_ newId: String) {
        let trimmed = newId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        queue.sync {
            cachedDeviceId = trimmed
            userDefaults.set(trimmed, forKey: prefKeyDeviceId)
        }
    }

    // MARK: - Server URL & Origin Management
    public func getBaseUrl() -> String {
        queue.sync {
            if let cached = currentBaseUrl {
                return cached
            }

            if let saved = userDefaults.string(forKey: prefKeyServerUrl)?.trimmingCharacters(in: .whitespacesAndNewlines),
               !saved.isEmpty {
                if Self.legacyDefaultUrls.contains(saved.lowercased()) {
                    let migrated = Self.defaultUrl
                    currentBaseUrl = migrated
                    userDefaults.set(migrated, forKey: prefKeyServerUrl)
                    return migrated
                }
                let formatted = saved.hasSuffix("/") ? saved : "\(saved)/"
                currentBaseUrl = formatted
                return formatted
            }

            let formatted = Self.defaultUrl.hasSuffix("/") ? Self.defaultUrl : "\(Self.defaultUrl)/"
            currentBaseUrl = formatted
            return formatted
        }
    }

    public func setBaseUrl(_ newUrl: String) {
        let trimmed = newUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let formatted = trimmed.hasSuffix("/") ? trimmed : "\(trimmed)/"
        queue.sync {
            currentBaseUrl = formatted
            userDefaults.set(formatted, forKey: prefKeyServerUrl)
        }
    }

    public func getOrigin() -> String {
        if let url = URL(string: getBaseUrl()),
           let origin = Self.extractOrigin(from: url) {
            return origin
        }
        return Self.defaultOrigin
    }

    public static func extractOrigin(from url: URL) -> String? {
        guard let scheme = url.scheme?.lowercased(), !scheme.isEmpty,
              let host = url.host, !host.isEmpty else {
            return nil
        }

        if let port = url.port {
            let isDefaultPort = (scheme == "https" && port == 443) || (scheme == "http" && port == 80)
            if !isDefaultPort {
                return "\(scheme)://\(host):\(port)"
            }
        }
        return "\(scheme)://\(host)"
    }

    public func syncDidCookie(_ did: String, forOrigin origin: String) {
        let trimmed = did.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let originUrl = URL(string: origin) else {
            return
        }
        cookieStore.upsertCookie(url: originUrl, name: "did", value: trimmed)
    }

    private func shouldAttachIdlixCookies(for url: URL) -> Bool {
        let host = url.host?.lowercased() ?? ""
        let configuredHost = URL(string: getOrigin())?.host?.lowercased() ?? ""
        if host.contains("idlix") { return true }
        if !configuredHost.isEmpty && host == configuredHost { return true }
        if url.path.contains("/api/auth/") || url.path.contains("/api/watch/") || url.path.contains("/api/playback/") {
            return true
        }
        return false
    }

    // MARK: - DoH Provider
    public func getDnsProvider() -> DoHProvider {
        if let saved = userDefaults.string(forKey: prefKeyDohProvider),
           let provider = DoHProvider(rawValue: saved) {
            return provider
        }
        return .google
    }

    public func setDnsProvider(_ provider: DoHProvider) {
        userDefaults.set(provider.rawValue, forKey: prefKeyDohProvider)
        Task {
            await DoHResolver.shared.clearCache()
        }
    }

    // MARK: - Request Builder
    public func createRequest(
        url: URL,
        method: String = "GET",
        body: Data? = nil,
        origin: String? = nil,
        referer: String? = nil,
        includeDidCookie: Bool = true
    ) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.httpBody = body
        request.httpShouldHandleCookies = false

        let hostOrigin = origin ?? Self.extractOrigin(from: url) ?? getOrigin()
        let resolvedReferer = referer ?? "\(hostOrigin)/"

        request.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(resolvedReferer, forHTTPHeaderField: "Referer")
        request.setValue(hostOrigin, forHTTPHeaderField: "Origin")

        if url.path.hasPrefix("/api/auth/") {
            request.setValue(Self.clientVersion, forHTTPHeaderField: "X-Client-Version")
        }

        if method == "POST" {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }

        if includeDidCookie && shouldAttachIdlixCookies(for: url) {
            cookieStore.ensureCookieIfMissing(url: url, name: "did", value: deviceId)
            if let mergedCookie = cookieStore.cookieHeader(for: url) {
                request.setValue(mergedCookie, forHTTPHeaderField: "Cookie")
            }
        }

        return request
    }

    // MARK: - Execute & Synchronize Cookies + Single-Flight 401 Refresh
    public func executeRaw(
        _ request: URLRequest,
        allowAuthRefresh: Bool = true
    ) async throws -> (data: Data, response: HTTPURLResponse) {
        let (data, response) = try await session.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw NSError(
                domain: "ApiClient",
                code: -1,
                userInfo: [NSLocalizedDescriptionKey: "Invalid HTTP response"]
            )
        }

        let responseUrl = httpResponse.url ?? request.url
        if let responseUrl {
            cookieStore.saveCookies(from: httpResponse, for: responseUrl)
        }

        for (key, value) in httpResponse.allHeaderFields {
            if let keyStr = key as? String, keyStr.lowercased() == "set-cookie",
               let setCookie = value as? String {
                extractAndSaveDid(from: setCookie)
            }
        }

        if httpResponse.statusCode == 401,
           allowAuthRefresh,
           let url = request.url,
           await shouldAttemptAutoRefresh(for: url) {
            let targetOrigin = Self.extractOrigin(from: url) ?? getOrigin()
            let refreshed = await refreshCoordinator.refreshIfNeeded(
                client: self,
                origin: targetOrigin,
                cookieStore: cookieStore,
                sessionStore: sessionStore,
                onTerminalInvalidated: onTerminalAuthInvalidated
            )

            if refreshed {
                var retryRequest = request
                retryRequest.httpShouldHandleCookies = false
                if let updatedCookie = cookieStore.cookieHeader(for: url) {
                    retryRequest.setValue(updatedCookie, forHTTPHeaderField: "Cookie")
                }
                return try await executeRaw(retryRequest, allowAuthRefresh: false)
            }
        }

        return (data, httpResponse)
    }

    public func refreshAuthSessionIfNeeded(forOrigin origin: String? = nil) async -> Bool {
        let targetOrigin = origin ?? getOrigin()
        guard let originUrl = URL(string: targetOrigin) else { return false }
        let isAuthed = await MainActor.run { sessionStore.isAuthenticated }
        guard isAuthed || cookieStore.hasAuthCookies(for: originUrl) else { return false }
        return await refreshCoordinator.refreshIfNeeded(
            client: self,
            origin: targetOrigin,
            cookieStore: cookieStore,
            sessionStore: sessionStore,
            onTerminalInvalidated: onTerminalAuthInvalidated
        )
    }

    private func shouldAttemptAutoRefresh(for url: URL) async -> Bool {
        let path = url.path.lowercased()
        if path.hasPrefix("/api/auth/login") ||
            path.hasPrefix("/api/auth/register") ||
            path.hasPrefix("/api/auth/refresh") ||
            path.hasPrefix("/api/auth/logout") {
            return false
        }

        let isAuthed = await MainActor.run { sessionStore.isAuthenticated }
        if !isAuthed && !cookieStore.hasAuthCookies(for: url) {
            return false
        }
        return true
    }

    public func execute<T: Decodable>(_ request: URLRequest) async throws -> T {
        let (data, httpResponse) = try await executeRaw(request)

        guard (200...299).contains(httpResponse.statusCode) else {
            if let apiError = try? JSONDecoder().decode(ApiErrorResponse.self, from: data),
               let msg = apiError.error, !msg.isEmpty {
                throw NSError(
                    domain: "ApiClient",
                    code: httpResponse.statusCode,
                    userInfo: [NSLocalizedDescriptionKey: msg]
                )
            }
            throw NSError(
                domain: "ApiClient",
                code: httpResponse.statusCode,
                userInfo: [NSLocalizedDescriptionKey: "HTTP \(httpResponse.statusCode)"]
            )
        }

        let decoder = JSONDecoder()
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            let snippet = String(data: data.prefix(300), encoding: .utf8) ?? ""
            print("[ApiClient] Decoding error for \(T.self): \(error). Data snippet: \(snippet)")
            throw error
        }
    }

    private func extractAndSaveDid(from header: String) {
        let pattern = "did=([a-fA-F0-9]{20,64})"
        if let regex = try? NSRegularExpression(pattern: pattern),
           let match = regex.firstMatch(in: header, range: NSRange(header.startIndex..., in: header)),
           let range = Range(match.range(at: 1), in: header) {
            let serverDid = String(header[range])
            if !serverDid.isEmpty {
                setDeviceId(serverDid)
            }
        }
    }

    // MARK: - Backend Connection Test
    public func testBackendConnection(targetUrl: String) async -> Result<String, Error> {
        let trimmed = targetUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .failure(NSError(domain: "ApiClient", code: 400, userInfo: [NSLocalizedDescriptionKey: "URL tidak boleh kosong"]))
        }

        let formatted = trimmed.hasSuffix("/") ? trimmed : "\(trimmed)/"
        guard let url = URL(string: "\(formatted)api/movies?page=1&limit=1") else {
            return .failure(NSError(domain: "ApiClient", code: 400, userInfo: [NSLocalizedDescriptionKey: "Format URL tidak valid"]))
        }

        let start = Date()
        let req = createRequest(url: url)

        do {
            let (data, httpResponse) = try await executeRaw(req, allowAuthRefresh: false)
            let duration = Int(Date().timeIntervalSince(start) * 1000)

            guard (200...299).contains(httpResponse.statusCode) else {
                return .failure(NSError(domain: "ApiClient", code: httpResponse.statusCode, userInfo: [NSLocalizedDescriptionKey: "HTTP error: \(httpResponse.statusCode)"]))
            }

            let parsed = try? JSONDecoder().decode(MovieListResponse.self, from: data)
            let count = parsed?.data.count ?? 0
            return .success("Terhubung sukses (\(duration)ms, \(count) item)")
        } catch {
            return .failure(error)
        }
    }
}
