import Foundation
import Combine
import CryptoKit

@MainActor
public final class AuthSessionStore: ObservableObject {
    public static let shared = AuthSessionStore()

    private let storage: SecureStorageBackend
    private let userKey = "idlix_auth_cached_user_v1"
    private let recoveryTokenKey = "idlix_auth_refresh_recovery_v1"

    @Published public private(set) var authState: AuthState = .guest

    public var isAuthenticated: Bool {
        authState.isAuthenticated
    }

    public var currentUser: IdlixUser? {
        authState.user
    }

    public var currentUserId: String? {
        authState.user?.id
    }

    public init(storage: SecureStorageBackend = KeychainHelper.shared) {
        self.storage = storage
        if let data = storage.loadData(forKey: userKey),
           let cachedUser = try? JSONDecoder().decode(IdlixUser.self, from: data) {
            self.authState = .authenticated(cachedUser)
        } else {
            self.authState = .guest
        }
    }

    public func setAuthenticated(_ user: IdlixUser) {
        authState = .authenticated(user)
        if let data = try? JSONEncoder().encode(user) {
            _ = storage.save(data: data, forKey: userKey)
        }
    }

    public func setGuest() {
        authState = .guest
        storage.delete(forKey: userKey)
    }

    public nonisolated func getOrCreateRefreshRecoveryToken() -> String {
        if let data = storage.loadData(forKey: recoveryTokenKey),
           let saved = String(data: data, encoding: .utf8),
           saved.count >= 32 {
            return saved
        }

        let part1 = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        let part2 = UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(16).lowercased()
        let generated = "\(part1)\(part2)" // 48 alphanumeric hex chars
        if let data = generated.data(using: .utf8) {
            _ = storage.save(data: data, forKey: recoveryTokenKey)
        }
        return generated
    }

    public nonisolated static func makeClientFingerprint(
        deviceId: String,
        deviceModel: String = AuthSessionStore.hardwareModelIdentifier(),
        systemVersion: String = ProcessInfo.processInfo.operatingSystemVersionString
    ) -> String {
        let raw = "\(deviceId)|Apple|\(deviceModel)|\(systemVersion)"
        let digest = SHA256.hash(data: Data(raw.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    public nonisolated static func hardwareModelIdentifier() -> String {
        var systemInfo = utsname()
        uname(&systemInfo)
        let mirror = Mirror(reflecting: systemInfo.machine)
        let identifier = mirror.children.reduce(into: "") { acc, element in
            guard let value = element.value as? Int8, value != 0 else { return }
            acc.append(String(UnicodeScalar(UInt8(value))))
        }
        #if os(macOS)
        return identifier.isEmpty ? "Mac" : identifier
        #else
        return identifier.isEmpty ? "iPhone" : identifier
        #endif
    }
}
