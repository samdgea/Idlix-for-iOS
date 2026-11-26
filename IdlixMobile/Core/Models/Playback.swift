import Foundation

public struct PlaybackVerification: Codable, Equatable, Sendable {
    public let siteKey: String
    public let action: String

    enum CodingKeys: String, CodingKey {
        case siteKey
        case action
    }

    public init(siteKey: String = "", action: String = "play") {
        self.siteKey = siteKey
        self.action = action
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.siteKey = try container.decodeIfPresent(String.self, forKey: .siteKey) ?? ""
        self.action = try container.decodeIfPresent(String.self, forKey: .action) ?? "play"
    }
}

public struct PrerollInfo: Codable, Equatable, Sendable {
    public let countdownSec: Int?

    public init(countdownSec: Int? = nil) {
        self.countdownSec = countdownSec
    }
}

public struct PlayInfoResponse: Codable, Sendable {
    public let kind: String
    public let gateToken: String
    public let serverNow: Int64
    public let unlockAt: Int64
    public let viewerTier: String?
    public let maxHeight: Int?
    public let preroll: PrerollInfo?
    public let verification: PlaybackVerification?

    enum CodingKeys: String, CodingKey {
        case kind
        case gateToken
        case serverNow
        case unlockAt
        case viewerTier
        case maxHeight
        case preroll
        case verification
    }

    public init(
        kind: String = "",
        gateToken: String = "",
        serverNow: Int64 = 0,
        unlockAt: Int64 = 0,
        viewerTier: String? = "guest",
        maxHeight: Int? = 720,
        preroll: PrerollInfo? = nil,
        verification: PlaybackVerification? = nil
    ) {
        self.kind = kind
        self.gateToken = gateToken
        self.serverNow = serverNow
        self.unlockAt = unlockAt
        self.viewerTier = viewerTier
        self.maxHeight = maxHeight
        self.preroll = preroll
        self.verification = verification
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.kind = try container.decodeIfPresent(String.self, forKey: .kind) ?? ""
        self.gateToken = try container.decodeIfPresent(String.self, forKey: .gateToken) ?? ""
        self.serverNow = try container.decodeIfPresent(Int64.self, forKey: .serverNow) ?? 0
        self.unlockAt = try container.decodeIfPresent(Int64.self, forKey: .unlockAt) ?? 0
        self.viewerTier = try container.decodeIfPresent(String.self, forKey: .viewerTier) ?? "guest"
        self.maxHeight = try container.decodeIfPresent(Int.self, forKey: .maxHeight) ?? 720
        self.preroll = try container.decodeIfPresent(PrerollInfo.self, forKey: .preroll)
        self.verification = try container.decodeIfPresent(PlaybackVerification.self, forKey: .verification)
    }
}

public struct ClaimRequest: Codable, Sendable {
    public let gateToken: String
    public let verificationToken: String?

    public init(gateToken: String, verificationToken: String? = nil) {
        self.gateToken = gateToken
        self.verificationToken = verificationToken
    }
}

public struct ClaimResponse: Codable, Sendable {
    public let kind: String
    public let claim: String
    public let claimExpiresAt: Int64?
    public let redeemUrl: String
    public let videoId: String?
    public let title: String?
    public let durationSec: Int64?
    public let viewerTier: String?
    public let maxHeight: Int?
    public let qualityLadder: [Int]?
    public let serverNow: Int64?
    public let unlockAt: Int64?
    public let remainingMs: Int64?
    public let renewalToken: String?
    public let progressToken: String?
    public let playbackSessionId: String?

    enum CodingKeys: String, CodingKey {
        case kind
        case claim
        case claimExpiresAt
        case redeemUrl
        case videoId
        case title
        case durationSec
        case viewerTier
        case maxHeight
        case qualityLadder
        case serverNow
        case unlockAt
        case remainingMs
        case renewalToken
        case progressToken
        case playbackSessionId
    }

    public init(
        kind: String = "",
        claim: String = "",
        claimExpiresAt: Int64? = nil,
        redeemUrl: String = "",
        videoId: String? = nil,
        title: String? = nil,
        durationSec: Int64? = nil,
        viewerTier: String? = nil,
        maxHeight: Int? = nil,
        qualityLadder: [Int]? = nil,
        serverNow: Int64? = nil,
        unlockAt: Int64? = nil,
        remainingMs: Int64? = nil,
        renewalToken: String? = nil,
        progressToken: String? = nil,
        playbackSessionId: String? = nil
    ) {
        self.kind = kind
        self.claim = claim
        self.claimExpiresAt = claimExpiresAt
        self.redeemUrl = redeemUrl
        self.videoId = videoId
        self.title = title
        self.durationSec = durationSec
        self.viewerTier = viewerTier
        self.maxHeight = maxHeight
        self.qualityLadder = qualityLadder
        self.serverNow = serverNow
        self.unlockAt = unlockAt
        self.remainingMs = remainingMs
        self.renewalToken = renewalToken
        self.progressToken = progressToken
        self.playbackSessionId = playbackSessionId
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.kind = try container.decodeIfPresent(String.self, forKey: .kind) ?? ""
        self.claim = try container.decodeIfPresent(String.self, forKey: .claim) ?? ""
        self.claimExpiresAt = try container.decodeIfPresent(Int64.self, forKey: .claimExpiresAt)
        self.redeemUrl = try container.decodeIfPresent(String.self, forKey: .redeemUrl) ?? ""
        self.videoId = try container.decodeIfPresent(String.self, forKey: .videoId)
        self.title = try container.decodeIfPresent(String.self, forKey: .title)
        self.durationSec = try container.decodeIfPresent(Int64.self, forKey: .durationSec)
        self.viewerTier = try container.decodeIfPresent(String.self, forKey: .viewerTier)
        self.maxHeight = try container.decodeIfPresent(Int.self, forKey: .maxHeight)
        self.qualityLadder = try container.decodeIfPresent([Int].self, forKey: .qualityLadder)
        self.serverNow = try container.decodeIfPresent(Int64.self, forKey: .serverNow)
        self.unlockAt = try container.decodeIfPresent(Int64.self, forKey: .unlockAt)
        self.remainingMs = try container.decodeIfPresent(Int64.self, forKey: .remainingMs)
        self.renewalToken = try container.decodeIfPresent(String.self, forKey: .renewalToken)
        self.progressToken = try container.decodeIfPresent(String.self, forKey: .progressToken)
        self.playbackSessionId = try container.decodeIfPresent(String.self, forKey: .playbackSessionId)
    }
}

public struct ApiErrorResponse: Codable, Equatable, Sendable {
    public let error: String?
    public let code: String?
    public let scope: String?
    public let retryAfter: Int64?
    public let siteKey: String?
    public let limit: Int?
    public let currentCount: Int?

    public init(
        error: String? = nil,
        code: String? = nil,
        scope: String? = nil,
        retryAfter: Int64? = nil,
        siteKey: String? = nil,
        limit: Int? = nil,
        currentCount: Int? = nil
    ) {
        self.error = error
        self.code = code
        self.scope = scope
        self.retryAfter = retryAfter
        self.siteKey = siteKey
        self.limit = limit
        self.currentCount = currentCount
    }
}

public struct PlaybackVerificationChallenge: Equatable, Identifiable, Sendable {
    public let id: UUID
    public let siteKey: String
    public let action: String
    public let originUrl: String

    public init(
        id: UUID = UUID(),
        siteKey: String,
        action: String = "play",
        originUrl: String
    ) {
        self.id = id
        self.siteKey = siteKey
        self.action = action
        self.originUrl = originUrl
    }
}

public struct RedeemRequest: Codable, Sendable {
    public let claim: String
    public let mode: String

    public init(claim: String, mode: String = "browser") {
        self.claim = claim
        self.mode = mode
    }
}

public struct RedeemResponse: Codable, Sendable {
    public let code: String?
    public let url: String
    public let expiresAt: Int64?
    public let mode: String?
    public let ttlSeconds: Int64?
    public let subtitles: [SubtitleTrack]
    public let videoId: String?

    enum CodingKeys: String, CodingKey {
        case code
        case url
        case expiresAt
        case mode
        case ttlSeconds
        case subtitles
        case videoId
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.code = try container.decodeIfPresent(String.self, forKey: .code)
        self.url = try container.decodeIfPresent(String.self, forKey: .url) ?? ""
        self.expiresAt = try container.decodeIfPresent(Int64.self, forKey: .expiresAt)
        self.mode = try container.decodeIfPresent(String.self, forKey: .mode)
        self.ttlSeconds = try container.decodeIfPresent(Int64.self, forKey: .ttlSeconds)
        self.subtitles = try container.decodeIfPresent([SubtitleTrack].self, forKey: .subtitles) ?? []
        self.videoId = try container.decodeIfPresent(String.self, forKey: .videoId)
    }
}

public struct ResolvedPlayback: Codable, Sendable {
    public let title: String
    public let hlsMasterUrl: String
    public let subtitles: [SubtitleTrack]
    public let durationSec: Int64
    public let videoId: String
    public let resolvedOrigin: String
    public let viewerTier: String?
    public let maxHeight: Int?

    enum CodingKeys: String, CodingKey {
        case title
        case hlsMasterUrl
        case subtitles
        case durationSec
        case videoId
        case resolvedOrigin
        case viewerTier
        case maxHeight
    }

    public init(
        title: String = "",
        hlsMasterUrl: String = "",
        subtitles: [SubtitleTrack] = [],
        durationSec: Int64 = 0,
        videoId: String = "",
        resolvedOrigin: String = "",
        viewerTier: String? = nil,
        maxHeight: Int? = nil
    ) {
        self.title = title
        self.hlsMasterUrl = hlsMasterUrl
        self.subtitles = subtitles
        self.durationSec = durationSec
        self.videoId = videoId
        self.resolvedOrigin = resolvedOrigin
        self.viewerTier = viewerTier
        self.maxHeight = maxHeight
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        self.hlsMasterUrl = try container.decodeIfPresent(String.self, forKey: .hlsMasterUrl) ?? ""
        self.subtitles = try container.decodeIfPresent([SubtitleTrack].self, forKey: .subtitles) ?? []
        self.durationSec = try container.decodeIfPresent(Int64.self, forKey: .durationSec) ?? 0
        self.videoId = try container.decodeIfPresent(String.self, forKey: .videoId) ?? ""
        self.resolvedOrigin = try container.decodeIfPresent(String.self, forKey: .resolvedOrigin) ?? ""
        self.viewerTier = try container.decodeIfPresent(String.self, forKey: .viewerTier)
        self.maxHeight = try container.decodeIfPresent(Int.self, forKey: .maxHeight)
    }
}
