import Foundation

private actor BootstrapGuard {
    private var inFlightTask: Task<Void, Never>?
    private var hasCompletedOnce = false
    private var lastCompletedAt: Date?

    func runOnce(force: Bool = false, _ work: @escaping @Sendable () async -> Void) async {
        if hasCompletedOnce && !force {
            return
        }
        if let existing = inFlightTask {
            await existing.value
            return
        }
        let task = Task {
            await work()
        }
        inFlightTask = task
        await task.value
        inFlightTask = nil
        hasCompletedOnce = true
        lastCompletedAt = Date()
    }

    func shouldRunForegroundRefresh(minInterval: TimeInterval) -> Bool {
        guard inFlightTask == nil else { return false }
        guard let lastCompletedAt else { return true }
        return Date().timeIntervalSince(lastCompletedAt) >= minInterval
    }
}

public final class AuthRepository: @unchecked Sendable {
    public static let shared = AuthRepository()

    private let client: ApiClient
    private let sessionStore: AuthSessionStore
    private let cookieStore: PersistentCookieStore
    private let playbackCache: PlaybackResolutionCache
    private let bootstrapGuard = BootstrapGuard()

    public init(
        client: ApiClient = .shared,
        sessionStore: AuthSessionStore = .shared,
        cookieStore: PersistentCookieStore = .shared,
        playbackCache: PlaybackResolutionCache = .shared
    ) {
        self.client = client
        self.sessionStore = sessionStore
        self.cookieStore = cookieStore
        self.playbackCache = playbackCache
    }

    // MARK: - Startup Session Bootstrap
    public func bootstrapSession(force: Bool = false) async {
        await bootstrapGuard.runOnce(force: force) { [weak self] in
            guard let self else { return }
            let origin = self.client.getOrigin()
            guard let meUrl = Endpoints.authMe(origin: origin) else { return }

            let hasCachedUser = await MainActor.run { self.sessionStore.isAuthenticated }
            let hasCookies = self.cookieStore.hasAuthCookies(for: meUrl)
            if !hasCachedUser && !hasCookies {
                return
            }

            do {
                let user = try await self.fetchMe()
                await self.sessionStore.setAuthenticated(user)
            } catch let authErr as AuthServiceError {
                if case .unauthorized = authErr {
                    self.cookieStore.clearAuthCookies(forHost: meUrl.host)
                    await self.sessionStore.setGuest()
                    await self.playbackCache.clearAll()
                }
                // Preserve cached user on transient server/network errors
            } catch {
                // Network error / timeout: preserve cached user
            }
        }
    }

    // MARK: - Foreground Session Refresh
    public func refreshSessionIfNeededOnForeground(minInterval: TimeInterval = 300) async {
        guard await bootstrapGuard.shouldRunForegroundRefresh(minInterval: minInterval) else {
            return
        }
        await bootstrapSession(force: true)
    }

    // MARK: - Login
    public func login(
        identifier: String,
        password: String,
        replaceExistingSessions: Bool? = nil
    ) async throws -> IdlixUser {
        let trimmedIdentifier = identifier.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedIdentifier.isEmpty, !password.isEmpty else {
            throw AuthServiceError.invalidCredentials("Email/username dan password wajib diisi.")
        }

        let origin = client.getOrigin()
        guard let url = Endpoints.authLogin(origin: origin) else {
            throw AuthServiceError.network("URL login tidak valid.")
        }

        let payload = LoginRequest(
            identifier: trimmedIdentifier,
            password: password,
            replaceExistingSessions: replaceExistingSessions
        )
        let bodyData = try JSONEncoder().encode(payload)

        var request = client.createRequest(
            url: url,
            method: "POST",
            body: bodyData,
            origin: origin,
            referer: "\(origin)/",
            includeDidCookie: true
        )
        request.setValue(ApiClient.clientVersion, forHTTPHeaderField: "X-Client-Version")
        request.setValue(
            AuthSessionStore.makeClientFingerprint(deviceId: client.deviceId),
            forHTTPHeaderField: "X-Client-Fp"
        )

        let (data, response): (Data, HTTPURLResponse)
        do {
            (data, response) = try await client.executeRaw(request, allowAuthRefresh: false)
        } catch {
            throw AuthServiceError.network(error.localizedDescription)
        }

        if (200...299).contains(response.statusCode) {
            let parsedUser: IdlixUser
            if let meResp = try? JSONDecoder().decode(AuthMeResponse.self, from: data),
               let u = meResp.user {
                parsedUser = u
            } else if let directUser = try? JSONDecoder().decode(IdlixUser.self, from: data),
                      (directUser.id != nil || directUser.email != nil || directUser.username != nil) {
                parsedUser = directUser
            } else {
                parsedUser = try await fetchMe()
            }

            await sessionStore.setAuthenticated(parsedUser)
            await playbackCache.clearAll()
            return parsedUser
        }

        let apiError = try? JSONDecoder().decode(ApiErrorResponse.self, from: data)
        let code = apiError?.code?.uppercased() ?? ""
        let message = (apiError?.error?.isEmpty == false)
            ? apiError!.error!
            : "Login gagal (HTTP \(response.statusCode))."

        if response.statusCode == 409 && code == "AUTH_DEVICE_LIMIT_REACHED" {
            throw AuthServiceError.deviceLimitReached(
                limit: apiError?.limit ?? 0,
                currentCount: apiError?.currentCount ?? 0,
                message: message
            )
        }

        if response.statusCode == 429 {
            throw AuthServiceError.rateLimited(
                retryAfter: apiError?.retryAfter,
                message: message
            )
        }

        if response.statusCode == 401 || response.statusCode == 403 {
            throw AuthServiceError.invalidCredentials(message)
        }

        throw AuthServiceError.server(statusCode: response.statusCode, message: message)
    }

    // MARK: - Profile (/api/auth/me)
    public func fetchMe() async throws -> IdlixUser {
        let origin = client.getOrigin()
        guard let url = Endpoints.authMe(origin: origin) else {
            throw AuthServiceError.network("URL profil tidak valid.")
        }

        let request = client.createRequest(
            url: url,
            method: "GET",
            origin: origin,
            referer: "\(origin)/",
            includeDidCookie: true
        )

        let (data, response): (Data, HTTPURLResponse)
        do {
            (data, response) = try await client.executeRaw(request, allowAuthRefresh: true)
        } catch {
            throw AuthServiceError.network(error.localizedDescription)
        }

        if (200...299).contains(response.statusCode) {
            if let meResp = try? JSONDecoder().decode(AuthMeResponse.self, from: data),
               let user = meResp.user {
                await sessionStore.setAuthenticated(user)
                return user
            }
            if let directUser = try? JSONDecoder().decode(IdlixUser.self, from: data) {
                await sessionStore.setAuthenticated(directUser)
                return directUser
            }
            throw AuthServiceError.server(statusCode: response.statusCode, message: "Format profil akun tidak valid.")
        }

        let apiError = try? JSONDecoder().decode(ApiErrorResponse.self, from: data)
        let message = (apiError?.error?.isEmpty == false)
            ? apiError!.error!
            : "Sesi tidak valid (HTTP \(response.statusCode))."

        if response.statusCode == 401 {
            throw AuthServiceError.unauthorized(message)
        }

        throw AuthServiceError.server(statusCode: response.statusCode, message: message)
    }

    // MARK: - Sessions Management
    public func fetchSessions() async throws -> AuthSessionsResponse {
        let origin = client.getOrigin()
        guard let url = Endpoints.authSessions(origin: origin) else {
            throw AuthServiceError.network("URL sesi tidak valid.")
        }

        let request = client.createRequest(
            url: url,
            method: "GET",
            origin: origin,
            referer: "\(origin)/",
            includeDidCookie: true
        )

        let (data, response): (Data, HTTPURLResponse)
        do {
            (data, response) = try await client.executeRaw(request, allowAuthRefresh: true)
        } catch {
            throw AuthServiceError.network(error.localizedDescription)
        }

        if (200...299).contains(response.statusCode) {
            return try JSONDecoder().decode(AuthSessionsResponse.self, from: data)
        }

        let apiError = try? JSONDecoder().decode(ApiErrorResponse.self, from: data)
        let message = (apiError?.error?.isEmpty == false)
            ? apiError!.error!
            : "Gagal memuat daftar sesi (HTTP \(response.statusCode))."

        if response.statusCode == 401 {
            throw AuthServiceError.unauthorized(message)
        }

        throw AuthServiceError.server(statusCode: response.statusCode, message: message)
    }

    public func revokeSession(handle: String) async throws {
        let origin = client.getOrigin()
        guard let url = Endpoints.authRevokeSession(origin: origin) else {
            throw AuthServiceError.network("URL revoke sesi tidak valid.")
        }

        let bodyData = try JSONEncoder().encode(RevokeSessionRequest(sessionHandle: handle))
        let request = client.createRequest(
            url: url,
            method: "POST",
            body: bodyData,
            origin: origin,
            referer: "\(origin)/",
            includeDidCookie: true
        )

        let (data, response): (Data, HTTPURLResponse)
        do {
            (data, response) = try await client.executeRaw(request, allowAuthRefresh: true)
        } catch {
            throw AuthServiceError.network(error.localizedDescription)
        }

        guard (200...299).contains(response.statusCode) else {
            let apiError = try? JSONDecoder().decode(ApiErrorResponse.self, from: data)
            let message = (apiError?.error?.isEmpty == false)
                ? apiError!.error!
                : "Gagal mengakhiri sesi (HTTP \(response.statusCode))."
            if response.statusCode == 401 {
                throw AuthServiceError.unauthorized(message)
            }
            throw AuthServiceError.server(statusCode: response.statusCode, message: message)
        }
    }

    public func logoutOtherDevices() async throws {
        let origin = client.getOrigin()
        guard let url = Endpoints.authLogoutOthers(origin: origin) else {
            throw AuthServiceError.network("URL logout perangkat lain tidak valid.")
        }

        let bodyData = try JSONEncoder().encode(EmptyJSONBody())
        let request = client.createRequest(
            url: url,
            method: "POST",
            body: bodyData,
            origin: origin,
            referer: "\(origin)/",
            includeDidCookie: true
        )

        let (data, response): (Data, HTTPURLResponse)
        do {
            (data, response) = try await client.executeRaw(request, allowAuthRefresh: true)
        } catch {
            throw AuthServiceError.network(error.localizedDescription)
        }

        guard (200...299).contains(response.statusCode) else {
            let apiError = try? JSONDecoder().decode(ApiErrorResponse.self, from: data)
            let message = (apiError?.error?.isEmpty == false)
                ? apiError!.error!
                : "Gagal mengeluarkan perangkat lain (HTTP \(response.statusCode))."
            if response.statusCode == 401 {
                throw AuthServiceError.unauthorized(message)
            }
            throw AuthServiceError.server(statusCode: response.statusCode, message: message)
        }
    }

    // MARK: - Logout
    public func logout(scope: String = "local") async throws {
        let normalizedScope = (scope == "everywhere") ? "everywhere" : "local"
        let origin = client.getOrigin()
        let host = URL(string: origin)?.host

        guard let url = Endpoints.authLogout(origin: origin) else {
            if normalizedScope == "local" {
                await clearLocalSession(host: host)
                return
            }
            throw AuthServiceError.network("URL logout tidak valid.")
        }

        let bodyData = try JSONEncoder().encode(LogoutRequest(scope: normalizedScope))
        let request = client.createRequest(
            url: url,
            method: "POST",
            body: bodyData,
            origin: origin,
            referer: "\(origin)/",
            includeDidCookie: true
        )

        do {
            let (data, response) = try await client.executeRaw(request, allowAuthRefresh: false)
            if (200...299).contains(response.statusCode) || response.statusCode == 401 {
                await clearLocalSession(host: host)
                return
            }

            if normalizedScope == "local" {
                await clearLocalSession(host: host)
                return
            }

            let apiError = try? JSONDecoder().decode(ApiErrorResponse.self, from: data)
            let message = (apiError?.error?.isEmpty == false)
                ? apiError!.error!
                : "Logout global gagal (HTTP \(response.statusCode))."
            throw AuthServiceError.server(statusCode: response.statusCode, message: message)
        } catch let authErr as AuthServiceError {
            throw authErr
        } catch {
            if normalizedScope == "local" {
                // Always clear local state so user is never trapped on local sign-out
                await clearLocalSession(host: host)
                return
            }
            throw AuthServiceError.network("Gagal terhubung untuk keluar dari semua perangkat: \(error.localizedDescription)")
        }
    }

    private func clearLocalSession(host: String?) async {
        cookieStore.clearAuthCookies(forHost: host)
        await sessionStore.setGuest()
        await playbackCache.clearAll()
    }
}
