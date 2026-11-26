import Foundation
import Combine

public struct DeviceLimitPrompt: Equatable, Identifiable {
    public let id = UUID()
    public let currentCount: Int
    public let limit: Int
    public let message: String
}

@MainActor
public final class AccountViewModel: ObservableObject {
    @Published public var identifier: String = ""
    @Published public var password: String = ""
    @Published public var isPasswordVisible: Bool = false

    @Published public var isLoading: Bool = false
    @Published public var isRefreshingProfile: Bool = false
    @Published public var isLoadingSessions: Bool = false
    @Published public var isLoggingOut: Bool = false
    @Published public var revokingSessionHandle: String? = nil

    @Published public var errorMessage: String? = nil
    @Published public var infoMessage: String? = nil
    @Published public var deviceLimitPrompt: DeviceLimitPrompt? = nil

    @Published public var activeSessions: [AuthSessionItem] = []
    @Published public var maxActiveSessions: Int? = nil

    private let authRepo: AuthRepository
    private let sessionStore: AuthSessionStore

    public init(
        authRepo: AuthRepository = .shared,
        sessionStore: AuthSessionStore = .shared
    ) {
        self.authRepo = authRepo
        self.sessionStore = sessionStore
    }

    public var isAuthenticated: Bool {
        sessionStore.isAuthenticated
    }

    public var currentUser: IdlixUser? {
        sessionStore.currentUser
    }

    public var otherActiveSessionsCount: Int {
        activeSessions.filter { $0.isCurrent != true }.count
    }

    public func onAppear() async {
        if sessionStore.isAuthenticated {
            await loadSessions()
        }
    }

    public func signIn(replaceExistingSessions: Bool = false) async {
        let trimmedId = identifier.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedId.isEmpty else {
            errorMessage = "Masukkan email atau username terlebih dahulu."
            return
        }
        guard !password.isEmpty else {
            errorMessage = "Masukkan password terlebih dahulu."
            return
        }

        isLoading = true
        errorMessage = nil
        infoMessage = nil

        do {
            _ = try await authRepo.login(
                identifier: trimmedId,
                password: password,
                replaceExistingSessions: replaceExistingSessions ? true : nil
            )
            password = ""
            deviceLimitPrompt = nil
            await loadSessions()
        } catch let authErr as AuthServiceError {
            switch authErr {
            case .deviceLimitReached(let limit, let currentCount, let msg):
                deviceLimitPrompt = DeviceLimitPrompt(
                    currentCount: currentCount,
                    limit: limit,
                    message: msg
                )
            default:
                errorMessage = authErr.localizedDescription
            }
        } catch {
            errorMessage = error.localizedDescription
        }

        isLoading = false
    }

    public func confirmReplaceExistingSessions() async {
        deviceLimitPrompt = nil
        await signIn(replaceExistingSessions: true)
    }

    public func refreshAccount() async {
        isRefreshingProfile = true
        errorMessage = nil
        infoMessage = nil

        do {
            _ = try await authRepo.fetchMe()
            await loadSessions()
            infoMessage = "Profil akun diperbarui."
        } catch {
            errorMessage = error.localizedDescription
        }

        isRefreshingProfile = false
    }

    public func loadSessions() async {
        isLoadingSessions = true
        do {
            let resp = try await authRepo.fetchSessions()
            let active = (resp.sessions ?? []).filter { $0.isActive }
            activeSessions = active.sorted { ($0.isCurrent == true ? 0 : 1) < ($1.isCurrent == true ? 0 : 1) }
            maxActiveSessions = resp.maxActiveSessions
        } catch {
            if errorMessage == nil {
                errorMessage = error.localizedDescription
            }
        }
        isLoadingSessions = false
    }

    public func revokeSession(_ item: AuthSessionItem) async {
        guard item.isCurrent != true else { return }
        revokingSessionHandle = item.sessionHandle
        errorMessage = nil
        infoMessage = nil

        do {
            try await authRepo.revokeSession(handle: item.sessionHandle)
            activeSessions.removeAll { $0.sessionHandle == item.sessionHandle }
            infoMessage = "Sesi perangkat telah diakhiri."
        } catch {
            errorMessage = error.localizedDescription
        }

        revokingSessionHandle = nil
    }

    public func logoutOtherDevices() async {
        isLoadingSessions = true
        errorMessage = nil
        infoMessage = nil

        do {
            try await authRepo.logoutOtherDevices()
            await loadSessions()
            infoMessage = "Semua sesi perangkat lain telah dikeluarkan."
        } catch {
            errorMessage = error.localizedDescription
        }

        isLoadingSessions = false
    }

    public func signOut(scope: String) async {
        isLoggingOut = true
        errorMessage = nil
        infoMessage = nil

        do {
            try await authRepo.logout(scope: scope)
            activeSessions = []
            maxActiveSessions = nil
        } catch {
            errorMessage = error.localizedDescription
        }

        isLoggingOut = false
    }
}
