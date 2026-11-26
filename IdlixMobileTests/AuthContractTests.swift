import XCTest
@testable import IdlixMobile

final class AuthContractTests: XCTestCase {
    func testIdlixUserDeserializationAndPlanLabel() throws {
        let json = """
        {
          "user": {
            "id": "usr_123",
            "username": "abdi",
            "email": "abdi@example.com",
            "displayName": "Abdi Dev",
            "role": "user",
            "isPremium": false,
            "plan": {
              "id": "plan_free",
              "name": "Regular",
              "type": "free",
              "quality": "1080p",
              "maxStreams": 2
            }
          }
        }
        """.data(using: .utf8)!

        let decoded = try JSONDecoder().decode(AuthMeResponse.self, from: json)
        let user = try XCTUnwrap(decoded.user)
        XCTAssertEqual(user.effectiveName, "Abdi Dev")
        XCTAssertEqual(user.planDisplayLabel, "Regular • 1080p")
        XCTAssertFalse(user.isSubscriberOrPremium)
    }

    func testPersistentCookieStorePreservesDidOnClearAuthCookies() throws {
        let storage = InMemorySecureStorage()
        let cookieStore = PersistentCookieStore(storage: storage, syncToSystemStorage: false)
        let url = try XCTUnwrap(URL(string: "https://z3.idlixku.com/api/auth/login"))

        cookieStore.upsertCookie(url: url, name: "did", value: "device1234567890abcdef")

        let response = try XCTUnwrap(HTTPURLResponse(
            url: url,
            statusCode: 200,
            httpVersion: "HTTP/1.1",
            headerFields: [
                "Set-Cookie": "access_token=secret123; Path=/api; HttpOnly; Secure, has_session=1; Path=/"
            ]
        ))
        cookieStore.saveCookies(from: response, for: url)

        let headerBefore = try XCTUnwrap(cookieStore.cookieHeader(for: url))
        XCTAssertTrue(headerBefore.contains("did=device1234567890abcdef"))
        XCTAssertTrue(headerBefore.contains("access_token=secret123"))
        XCTAssertTrue(cookieStore.hasAuthCookies(for: url))

        cookieStore.clearAuthCookies(forHost: url.host)

        let headerAfter = try XCTUnwrap(cookieStore.cookieHeader(for: url))
        XCTAssertTrue(headerAfter.contains("did=device1234567890abcdef"))
        XCTAssertFalse(headerAfter.contains("access_token"))
        XCTAssertFalse(cookieStore.hasAuthCookies(for: url))
    }

    func testLoginRequestOmitsNilReplaceExistingSessions() throws {
        let data = try JSONEncoder().encode(LoginRequest(identifier: "a@b.com", password: "secret", replaceExistingSessions: nil))
        let dict = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(dict["identifier"] as? String, "a@b.com")
        XCTAssertNil(dict["replaceExistingSessions"])
    }

    func testClientFingerprintIs64HexChars() {
        let fp = AuthSessionStore.makeClientFingerprint(
            deviceId: "dev123",
            deviceModel: "iPhone12,1",
            systemVersion: "18.0"
        )
        XCTAssertEqual(fp.count, 64)
    }
}
