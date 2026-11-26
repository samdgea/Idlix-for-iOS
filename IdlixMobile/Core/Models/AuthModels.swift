import Foundation

public struct LoginRequest: Encodable, Sendable {
    public let identifier: String
    public let password: String
    public let replaceExistingSessions: Bool?

    public init(identifier: String, password: String, replaceExistingSessions: Bool? = nil) {
        self.identifier = identifier
        self.password = password
        self.replaceExistingSessions = replaceExistingSessions
    }
}

public struct LogoutRequest: Encodable, Sendable {
    public let scope: String // "local" or "everywhere"

    public init(scope: String) {
        self.scope = scope
    }
}

public struct RevokeSessionRequest: Encodable, Sendable {
    public let sessionHandle: String

    public init(sessionHandle: String) {
        self.sessionHandle = sessionHandle
    }
}

public struct EmptyJSONBody: Encodable, Sendable {
    public init() {}
}

public struct UserPlan: Codable, Equatable, Sendable {
    public let id: String?
    public let name: String?
    public let slug: String?
    public let type: String?
    public let quality: String?
    public let maxStreams: Int?

    public init(
        id: String? = nil,
        name: String? = nil,
        slug: String? = nil,
        type: String? = nil,
        quality: String? = nil,
        maxStreams: Int? = nil
    ) {
        self.id = id
        self.name = name
        self.slug = slug
        self.type = type
        self.quality = quality
        self.maxStreams = maxStreams
    }
}

public struct UserSubscription: Codable, Equatable, Sendable {
    public let tier: String?
    public let status: String?
    public let planName: String?
    public let expiresAt: String?

    public init(
        tier: String? = nil,
        status: String? = nil,
        planName: String? = nil,
        expiresAt: String? = nil
    ) {
        self.tier = tier
        self.status = status
        self.planName = planName
        self.expiresAt = expiresAt
    }
}

public struct IdlixUser: Codable, Equatable, Sendable {
    public let id: String?
    public let username: String?
    public let email: String?
    public let displayName: String?
    public let avatar: String?
    public let role: String?
    public let emailVerified: Bool?
    public let isPremium: Bool?
    public let tier: String?
    public let planId: String?
    public let planExpiresAt: String?
    public let plan: UserPlan?
    public let subscription: UserSubscription?

    public init(
        id: String? = nil,
        username: String? = nil,
        email: String? = nil,
        displayName: String? = nil,
        avatar: String? = nil,
        role: String? = nil,
        emailVerified: Bool? = nil,
        isPremium: Bool? = nil,
        tier: String? = nil,
        planId: String? = nil,
        planExpiresAt: String? = nil,
        plan: UserPlan? = nil,
        subscription: UserSubscription? = nil
    ) {
        self.id = id
        self.username = username
        self.email = email
        self.displayName = displayName
        self.avatar = avatar
        self.role = role
        self.emailVerified = emailVerified
        self.isPremium = isPremium
        self.tier = tier
        self.planId = planId
        self.planExpiresAt = planExpiresAt
        self.plan = plan
        self.subscription = subscription
    }

    public var effectiveName: String {
        if let d = displayName?.trimmingCharacters(in: .whitespacesAndNewlines), !d.isEmpty {
            return d
        }
        if let u = username?.trimmingCharacters(in: .whitespacesAndNewlines), !u.isEmpty {
            return u
        }
        if let e = email?.split(separator: "@").first, !e.isEmpty {
            return String(e)
        }
        return "IDLIX User"
    }

    public var initials: String {
        let parts = effectiveName
            .split(whereSeparator: { $0.isWhitespace })
            .prefix(2)
            .compactMap { $0.first.map(String.init) }
        if parts.isEmpty {
            return "IU"
        }
        return parts.joined().uppercased()
    }

    public var isSubscriberOrPremium: Bool {
        if isPremium == true { return true }
        if let r = role?.lowercased(), r == "admin" || r == "moderator" { return true }
        if subscription?.status?.lowercased() == "active" { return true }
        if let planType = plan?.type, !planType.isEmpty, planType.lowercased() != "free" { return true }
        if let t = tier?.lowercased(), ["premium", "plus", "subscriber"].contains(t) { return true }
        return false
    }

    public var planDisplayLabel: String? {
        if let planName = plan?.name?.trimmingCharacters(in: .whitespacesAndNewlines), !planName.isEmpty {
            if let quality = plan?.quality?.trimmingCharacters(in: .whitespacesAndNewlines), !quality.isEmpty {
                return "\(planName) • \(quality)"
            }
            return planName
        }
        if let subPlan = subscription?.planName?.trimmingCharacters(in: .whitespacesAndNewlines), !subPlan.isEmpty {
            return subPlan
        }
        return nil
    }
}

public struct AuthMeResponse: Codable, Sendable {
    public let user: IdlixUser?

    public init(user: IdlixUser? = nil) {
        self.user = user
    }
}

public struct AuthSessionClient: Codable, Equatable, Sendable {
    public let os: String?
    public let browser: String?
    public let surface: String?
    public let osVersion: String?
    public let appVersion: String?
    public let appVersionCode: String?
    public let browserVersion: String?

    public init(
        os: String? = nil,
        browser: String? = nil,
        surface: String? = nil,
        osVersion: String? = nil,
        appVersion: String? = nil,
        appVersionCode: String? = nil,
        browserVersion: String? = nil
    ) {
        self.os = os
        self.browser = browser
        self.surface = surface
        self.osVersion = osVersion
        self.appVersion = appVersion
        self.appVersionCode = appVersionCode
        self.browserVersion = browserVersion
    }
}

public struct AuthSessionItem: Codable, Equatable, Identifiable, Sendable {
    public let sessionHandle: String
    public let client: AuthSessionClient?
    public let status: String?
    public let isCurrent: Bool?
    public let firstSeenAt: String?
    public let lastRefreshedAt: String?
    public let expiresAt: String?
    public let endedAt: String?

    public var id: String { sessionHandle }

    public var isActive: Bool {
        (status ?? "active").lowercased() == "active"
    }

    public var displayLabel: String {
        var parts: [String] = []
        if let surface = client?.surface, !surface.isEmpty {
            parts.append(surface.prefix(1).uppercased() + surface.dropFirst())
        }
        if let os = client?.os, !os.isEmpty { parts.append(os) }
        if let browser = client?.browser, !browser.isEmpty { parts.append(browser) }
        if let appVersion = client?.appVersion, !appVersion.isEmpty { parts.append("v\(appVersion)") }
        return parts.isEmpty ? "Device Session" : parts.joined(separator: " • ")
    }

    public init(
        sessionHandle: String,
        client: AuthSessionClient? = nil,
        status: String? = "active",
        isCurrent: Bool? = false,
        firstSeenAt: String? = nil,
        lastRefreshedAt: String? = nil,
        expiresAt: String? = nil,
        endedAt: String? = nil
    ) {
        self.sessionHandle = sessionHandle
        self.client = client
        self.status = status
        self.isCurrent = isCurrent
        self.firstSeenAt = firstSeenAt
        self.lastRefreshedAt = lastRefreshedAt
        self.expiresAt = expiresAt
        self.endedAt = endedAt
    }
}

public struct AuthSessionsResponse: Codable, Sendable {
    public let sessions: [AuthSessionItem]?
    public let activeCount: Int?
    public let maxActiveSessions: Int?

    public init(
        sessions: [AuthSessionItem]? = nil,
        activeCount: Int? = nil,
        maxActiveSessions: Int? = nil
    ) {
        self.sessions = sessions
        self.activeCount = activeCount
        self.maxActiveSessions = maxActiveSessions
    }
}

public enum AuthState: Equatable, Sendable {
    case guest
    case authenticated(IdlixUser)

    public var isAuthenticated: Bool {
        if case .authenticated = self { return true }
        return false
    }

    public var user: IdlixUser? {
        if case .authenticated(let user) = self { return user }
        return nil
    }
}

public enum AuthServiceError: LocalizedError, Equatable, Sendable {
    case invalidCredentials(String)
    case deviceLimitReached(limit: Int, currentCount: Int, message: String)
    case rateLimited(retryAfter: Int64?, message: String)
    case unauthorized(String)
    case network(String)
    case server(statusCode: Int, message: String)

    public var errorDescription: String? {
        switch self {
        case .invalidCredentials(let msg):
            return msg
        case .deviceLimitReached(_, _, let msg):
            return msg
        case .rateLimited(let retryAfter, let msg):
            if let retryAfter, retryAfter > 0 {
                return "\(msg) (\(retryAfter)s)"
            }
            return msg
        case .unauthorized(let msg):
            return msg
        case .network(let msg):
            return msg
        case .server(_, let msg):
            return msg
        }
    }
}
