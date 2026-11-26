import XCTest
@testable import IdlixMobile

private final class MockURLProtocol: URLProtocol {
    static var requestHandler: ((URLRequest) throws -> (HTTPURLResponse, Data))?
    static var recordedRequests: [URLRequest] = []
    private static let lock = NSLock()

    static func reset() {
        lock.lock()
        requestHandler = nil
        recordedRequests = []
        lock.unlock()
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lock.lock()
        Self.recordedRequests.append(request)
        let handler = Self.requestHandler
        Self.lock.unlock()

        guard let handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }

        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

final class Z3PlaybackContractTests: XCTestCase {
    override func tearDown() {
        MockURLProtocol.reset()
        super.tearDown()
    }

    private func makeTestRepository(baseUrl: String = "https://z3.idlixku.com/") -> (IdlixRepository, ApiClient) {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        let session = URLSession(configuration: config)
        let suiteName = "com.idlix.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        let client = ApiClient(session: session, userDefaults: defaults)
        client.setBaseUrl(baseUrl)
        let idlixApi = IdlixAPIService(client: client)
        let majorplayApi = MajorplayAPIService(client: client)
        let cache = PlaybackResolutionCache()
        let repo = IdlixRepository(
            apiClient: client,
            idlixApi: idlixApi,
            majorplayApi: majorplayApi,
            cache: cache,
            sleepNanoseconds: { _ in }
        )
        return (repo, client)
    }

    func testPlayInfoZ3Deserialization() throws {
        let json = """
        {
          "kind": "gate",
          "gateToken": "eyJ2IjoyfQ.sig",
          "serverNow": 1795011369043,
          "unlockAt": 1795011384043,
          "viewerTier": "guest",
          "maxHeight": 720,
          "preroll": { "countdownSec": 7 },
          "verification": {
            "siteKey": "0x4AAAAAAB4OxS-c9fV6wteq",
            "action": "play"
          }
        }
        """.data(using: .utf8)!

        let decoded = try JSONDecoder().decode(PlayInfoResponse.self, from: json)
        XCTAssertEqual(decoded.kind, "gate")
        XCTAssertEqual(decoded.gateToken, "eyJ2IjoyfQ.sig")
        XCTAssertEqual(decoded.serverNow, 1795011369043)
        XCTAssertEqual(decoded.unlockAt, 1795011384043)
        XCTAssertEqual(decoded.preroll?.countdownSec, 7)
        XCTAssertEqual(decoded.verification?.siteKey, "0x4AAAAAAB4OxS-c9fV6wteq")
        XCTAssertEqual(decoded.verification?.action, "play")
    }

    func testClaimRequestOmitsNilVerificationToken() throws {
        let withoutToken = try JSONEncoder().encode(ClaimRequest(gateToken: "gate-123", verificationToken: nil))
        let jsonObj1 = try XCTUnwrap(JSONSerialization.jsonObject(with: withoutToken) as? [String: Any])
        XCTAssertEqual(jsonObj1["gateToken"] as? String, "gate-123")
        XCTAssertNil(jsonObj1["verificationToken"], "verificationToken key must be omitted when nil")

        let withToken = try JSONEncoder().encode(ClaimRequest(gateToken: "gate-123", verificationToken: "cf-token-abc"))
        let jsonObj2 = try XCTUnwrap(JSONSerialization.jsonObject(with: withToken) as? [String: Any])
        XCTAssertEqual(jsonObj2["gateToken"] as? String, "gate-123")
        XCTAssertEqual(jsonObj2["verificationToken"] as? String, "cf-token-abc")
    }

    func testClaimResponsePendingAndPentosDeserialization() throws {
        let pendingJson = """
        {
          "kind": "pending",
          "serverNow": 1795010748546,
          "unlockAt": 1795010762739,
          "remainingMs": 450
        }
        """.data(using: .utf8)!

        let pending = try JSONDecoder().decode(ClaimResponse.self, from: pendingJson)
        XCTAssertEqual(pending.kind, "pending")
        XCTAssertEqual(pending.remainingMs, 450)
        XCTAssertTrue(pending.claim.isEmpty)

        let pentosJson = """
        {
          "kind": "pentos",
          "claim": "jwt_claim_token",
          "claimExpiresAt": 1792585991,
          "redeemUrl": "/api/watch/session/redeem",
          "videoId": "vkkj-VpTuVxK",
          "title": "Movie Title",
          "durationSec": 7015,
          "viewerTier": "guest",
          "maxHeight": 720,
          "qualityLadder": [720],
          "renewalToken": "ren-1",
          "progressToken": "prog-1",
          "playbackSessionId": "sess-1"
        }
        """.data(using: .utf8)!

        let pentos = try JSONDecoder().decode(ClaimResponse.self, from: pentosJson)
        XCTAssertEqual(pentos.kind, "pentos")
        XCTAssertEqual(pentos.claim, "jwt_claim_token")
        XCTAssertEqual(pentos.redeemUrl, "/api/watch/session/redeem")
        XCTAssertEqual(pentos.renewalToken, "ren-1")
        XCTAssertEqual(pentos.progressToken, "prog-1")
        XCTAssertEqual(pentos.playbackSessionId, "sess-1")
    }

    func testApiErrorResponseDeserialization() throws {
        let json = """
        {
          "error": "Daily limit reached",
          "code": "PLAYBACK_TITLE_LIMIT",
          "scope": "guest",
          "retryAfter": 300,
          "limit": 3,
          "currentCount": 3
        }
        """.data(using: .utf8)!

        let decoded = try JSONDecoder().decode(ApiErrorResponse.self, from: json)
        XCTAssertEqual(decoded.code, "PLAYBACK_TITLE_LIMIT")
        XCTAssertEqual(decoded.scope, "guest")
        XCTAssertEqual(decoded.retryAfter, 300)
        XCTAssertEqual(decoded.limit, 3)
        XCTAssertEqual(decoded.currentCount, 3)
    }

    func testExtractOriginAndRedeemCandidates() {
        XCTAssertEqual(
            ApiClient.extractOrigin(from: URL(string: "https://z3.idlixku.com/api/watch/play-info/movie/1")!),
            "https://z3.idlixku.com"
        )
        XCTAssertEqual(
            ApiClient.extractOrigin(from: URL(string: "https://z3.idlixku.com:443/api/movies")!),
            "https://z3.idlixku.com"
        )
        XCTAssertEqual(
            ApiClient.extractOrigin(from: URL(string: "https://z4.idlixku.com:8443/api/movies")!),
            "https://z4.idlixku.com:8443"
        )

        let (repo, _) = makeTestRepository()
        let candidates = repo.buildRedeemCandidateUrls(
            rawRedeemUrl: "/watch/session/redeem",
            baseUrl: "https://z3.idlixku.com"
        )
        XCTAssertEqual(candidates.first, "https://z3.idlixku.com/api/watch/session/redeem")
        XCTAssertTrue(candidates.contains("https://e2e.majorplay.net/api/play"))
    }

    func testResolveStreamFlowWithRedirectPendingAndTurnstile() async throws {
        let (repo, _) = makeTestRepository(baseUrl: "https://z2.idlixku.com/")
        var claimCallCount = 0
        var countdownValues: [Int] = []
        var receivedChallenge: PlaybackVerificationChallenge?

        MockURLProtocol.requestHandler = { request in
            let url = request.url!
            if url.path.contains("/api/watch/play-info/movie/m1") {
                let finalUrl = URL(string: "https://z3.idlixku.com/api/watch/play-info/movie/m1")!
                let body = """
                {
                  "kind": "gate",
                  "gateToken": "eyJ2IjoyfQ.sig",
                  "serverNow": 1000,
                  "unlockAt": 3000,
                  "verification": {
                    "siteKey": "0x4AAAAAAB4OxS-c9fV6wteq",
                    "action": "play"
                  }
                }
                """.data(using: .utf8)!
                let response = HTTPURLResponse(url: finalUrl, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (response, body)
            }

            if url.absoluteString == "https://z3.idlixku.com/api/watch/session/claim" {
                XCTAssertEqual(request.httpMethod, "POST")
                XCTAssertEqual(request.value(forHTTPHeaderField: "Origin"), "https://z3.idlixku.com")
                XCTAssertEqual(request.value(forHTTPHeaderField: "Referer"), "https://z3.idlixku.com/")

                claimCallCount += 1
                let body: Data
                if claimCallCount == 1 {
                    body = """
                    { "kind": "pending", "remainingMs": 300 }
                    """.data(using: .utf8)!
                } else {
                    body = """
                    {
                      "kind": "pentos",
                      "claim": "jwt-claim-ok",
                      "redeemUrl": "/api/watch/session/redeem",
                      "title": "Test Movie",
                      "durationSec": 5400,
                      "videoId": "vid-1"
                    }
                    """.data(using: .utf8)!
                }
                let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (response, body)
            }

            if url.absoluteString == "https://z3.idlixku.com/api/watch/session/redeem" {
                let body = """
                {
                  "url": "https://cdn.example.com/master.m3u8",
                  "subtitles": []
                }
                """.data(using: .utf8)!
                let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (response, body)
            }

            XCTFail("Unexpected request URL: \(url.absoluteString)")
            return (HTTPURLResponse(url: url, statusCode: 404, httpVersion: nil, headerFields: nil)!, Data())
        }

        let resolved = try await repo.resolveStream(
            contentType: "movie",
            contentId: "m1",
            contentTitle: "Test Movie",
            onCountdown: { sec in
                countdownValues.append(sec)
            },
            onVerificationRequired: { challenge in
                receivedChallenge = challenge
                return "cf-turnstile-token-ok"
            }
        )

        XCTAssertEqual(countdownValues, [2, 1, 0], "Countdown must emit 0 before Turnstile & claim")
        XCTAssertEqual(receivedChallenge?.originUrl, "https://z3.idlixku.com")
        XCTAssertEqual(receivedChallenge?.siteKey, "0x4AAAAAAB4OxS-c9fV6wteq")
        XCTAssertEqual(claimCallCount, 2)
        XCTAssertEqual(resolved.hlsMasterUrl, "https://cdn.example.com/master.m3u8")
        XCTAssertEqual(resolved.resolvedOrigin, "https://z3.idlixku.com")
    }

    func testResolveStreamFailFastOnTitleLimit403() async {
        let (repo, _) = makeTestRepository()
        var claimCallCount = 0

        MockURLProtocol.requestHandler = { request in
            let url = request.url!
            if url.path.contains("/api/watch/play-info/movie/m2") {
                let body = """
                {
                  "kind": "gate",
                  "gateToken": "eyJ2IjoyfQ.sig",
                  "serverNow": 1000,
                  "unlockAt": 1000
                }
                """.data(using: .utf8)!
                return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, body)
            }

            if url.path.contains("/api/watch/session/claim") {
                claimCallCount += 1
                let body = """
                {
                  "error": "Batas harian tercapai",
                  "code": "PLAYBACK_TITLE_LIMIT",
                  "scope": "guest",
                  "retryAfter": 120
                }
                """.data(using: .utf8)!
                return (HTTPURLResponse(url: url, statusCode: 429, httpVersion: nil, headerFields: nil)!, body)
            }

            return (HTTPURLResponse(url: url, statusCode: 404, httpVersion: nil, headerFields: nil)!, Data())
        }

        do {
            _ = try await repo.resolveStream(contentType: "movie", contentId: "m2", contentTitle: "Movie 2")
            XCTFail("Expected PLAYBACK_TITLE_LIMIT error")
        } catch {
            XCTAssertEqual(claimCallCount, 1, "PLAYBACK_TITLE_LIMIT must fail-fast on first attempt")
            XCTAssertTrue(error.localizedDescription.contains("Batas harian tercapai"))
            XCTAssertTrue(error.localizedDescription.contains("2 menit"))
        }
    }

    func testResolveStreamPreservesEpisodeDisplayTitleOverFilename() async throws {
        let (repo, _) = makeTestRepository()

        MockURLProtocol.requestHandler = { request in
            let url = request.url!
            if url.path.contains("/api/watch/play-info/episode/ep3") {
                let body = """
                {
                  "kind": "gate",
                  "gateToken": "eyJ2IjoyfQ.sig",
                  "serverNow": 1000,
                  "unlockAt": 1000
                }
                """.data(using: .utf8)!
                return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, body)
            }

            if url.path.contains("/api/watch/session/claim") {
                let body = """
                {
                  "kind": "pentos",
                  "claim": "jwt-claim-ep3",
                  "redeemUrl": "/api/watch/session/redeem",
                  "title": "High.Potential.S02E03.1080p.WEB.h264-ETHEL[EZTVx.to].mkv",
                  "durationSec": 2600,
                  "videoId": "vid-ep3"
                }
                """.data(using: .utf8)!
                return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, body)
            }

            if url.path.contains("/api/watch/session/redeem") {
                let body = """
                {
                  "url": "https://cdn.example.com/ep3/master.m3u8",
                  "subtitles": []
                }
                """.data(using: .utf8)!
                return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, body)
            }

            return (HTTPURLResponse(url: url, statusCode: 404, httpVersion: nil, headerFields: nil)!, Data())
        }

        let displayTitle = "Ep 3. Eleven Minutes (High Potential)"
        let resolved = try await repo.resolveStream(
            contentType: "episode",
            contentId: "ep3",
            contentTitle: displayTitle
        )

        XCTAssertEqual(resolved.title, displayTitle)
        XCTAssertEqual(SubdlClient.cleanFilmTitle(displayTitle), "High Potential")
    }

    func testResolveStreamRetriesOnceWithFreshGateOnStaleClaim403() async throws {
        let (repo, _) = makeTestRepository()
        var playInfoCalls = 0
        var claimCalls = 0

        MockURLProtocol.requestHandler = { request in
            let url = request.url!
            if url.path.contains("/api/watch/play-info/movie/m3") {
                playInfoCalls += 1
                let token = playInfoCalls == 1 ? "stale.token" : "fresh.token"
                let body = """
                {
                  "kind": "gate",
                  "gateToken": "\(token)",
                  "serverNow": 1000,
                  "unlockAt": 1000
                }
                """.data(using: .utf8)!
                return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, body)
            }

            if url.path.contains("/api/watch/session/claim") {
                claimCalls += 1
                if claimCalls == 1 {
                    let body = """
                    { "error": "Invalid or expired gate token", "code": "GATE_TOKEN_EXPIRED" }
                    """.data(using: .utf8)!
                    return (HTTPURLResponse(url: url, statusCode: 403, httpVersion: nil, headerFields: nil)!, body)
                }
                let body = """
                {
                  "kind": "pentos",
                  "claim": "jwt-claim-fresh",
                  "redeemUrl": "/api/watch/session/redeem",
                  "title": "Movie 3",
                  "durationSec": 5000,
                  "videoId": "vid-m3"
                }
                """.data(using: .utf8)!
                return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, body)
            }

            if url.path.contains("/api/watch/session/redeem") {
                let body = """
                {
                  "url": "https://cdn.example.com/m3/master.m3u8",
                  "subtitles": []
                }
                """.data(using: .utf8)!
                return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, body)
            }

            return (HTTPURLResponse(url: url, statusCode: 404, httpVersion: nil, headerFields: nil)!, Data())
        }

        let resolved = try await repo.resolveStream(
            contentType: "movie",
            contentId: "m3",
            contentTitle: "Movie 3"
        )

        XCTAssertEqual(playInfoCalls, 2, "Must request a fresh gate token when claim fails with stale 403")
        XCTAssertEqual(claimCalls, 2)
        XCTAssertEqual(resolved.hlsMasterUrl, "https://cdn.example.com/m3/master.m3u8")
    }
}
