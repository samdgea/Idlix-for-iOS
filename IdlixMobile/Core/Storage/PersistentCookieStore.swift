import Foundation

public struct StoredCookieRecord: Codable, Equatable, Sendable {
    public let name: String
    public let value: String
    public let domain: String
    public let path: String
    public let expiresDate: Date?
    public let isSecure: Bool
    public let isHTTPOnly: Bool

    public var uniqueKey: String {
        "\(domain.lowercased())|\(path)|\(name)"
    }

    public func isExpired(at now: Date = Date()) -> Bool {
        guard let expiresDate else { return false }
        return expiresDate <= now
    }

    public func matches(url: URL, now: Date = Date()) -> Bool {
        guard !isExpired(at: now),
              let host = url.host?.lowercased(), !host.isEmpty else {
            return false
        }

        if isSecure && url.scheme?.lowercased() != "https" {
            return false
        }

        let normalizedDomain = domain.lowercased()
        let domainMatches: Bool
        if normalizedDomain.hasPrefix(".") {
            let suffix = String(normalizedDomain.dropFirst())
            domainMatches = host == suffix || host.hasSuffix(".\(suffix)")
        } else {
            domainMatches = host == normalizedDomain || host.hasSuffix(".\(normalizedDomain)")
        }

        guard domainMatches else { return false }

        let urlPath = url.path.isEmpty ? "/" : url.path
        if path == "/" {
            return true
        }
        return urlPath == path || urlPath.hasPrefix(path.hasSuffix("/") ? path : "\(path)/")
    }

    public func toHTTPCookie() -> HTTPCookie? {
        var props: [HTTPCookiePropertyKey: Any] = [
            .name: name,
            .value: value,
            .domain: domain,
            .path: path
        ]
        if let expiresDate {
            props[.expires] = expiresDate
        }
        if isSecure {
            props[.secure] = "TRUE"
        }
        return HTTPCookie(properties: props)
    }

    public static func from(_ cookie: HTTPCookie) -> StoredCookieRecord {
        StoredCookieRecord(
            name: cookie.name,
            value: cookie.value,
            domain: cookie.domain,
            path: cookie.path.isEmpty ? "/" : cookie.path,
            expiresDate: cookie.expiresDate,
            isSecure: cookie.isSecure,
            isHTTPOnly: cookie.isHTTPOnly
        )
    }
}

public final class PersistentCookieStore: @unchecked Sendable {
    public static let shared = PersistentCookieStore()

    private static let preservedAuthClearNames: Set<String> = [
        "did",
        "cf_clearance",
        "__cf_bm"
    ]

    private let queue = DispatchQueue(label: "com.idlix.persistentCookieStore.sync")
    private let storage: SecureStorageBackend
    private let storageKey: String
    private let syncToSystemStorage: Bool
    private var records: [String: StoredCookieRecord] = [:]

    public init(
        storage: SecureStorageBackend = KeychainHelper.shared,
        storageKey: String = "idlix_persistent_cookies_v1",
        syncToSystemStorage: Bool = true
    ) {
        self.storage = storage
        self.storageKey = storageKey
        self.syncToSystemStorage = syncToSystemStorage
        loadFromDisk()
    }

    private func loadFromDisk() {
        guard let data = storage.loadData(forKey: storageKey),
              let decoded = try? JSONDecoder().decode([StoredCookieRecord].self, from: data) else {
            return
        }

        let now = Date()
        var loaded: [String: StoredCookieRecord] = [:]
        for record in decoded where !record.isExpired(at: now) {
            loaded[record.uniqueKey] = record
            if syncToSystemStorage, let httpCookie = record.toHTTPCookie() {
                HTTPCookieStorage.shared.setCookie(httpCookie)
            }
        }
        records = loaded
    }

    private func persistLocked() {
        let array = Array(records.values)
        if let data = try? JSONEncoder().encode(array) {
            _ = storage.save(data: data, forKey: storageKey)
        }
    }

    public func saveCookies(from response: HTTPURLResponse, for url: URL) {
        var stringHeaders: [String: String] = [:]
        for (key, value) in response.allHeaderFields {
            if let k = key as? String, let v = value as? String {
                stringHeaders[k] = v
            }
        }

        let parsed = HTTPCookie.cookies(withResponseHeaderFields: stringHeaders, for: url)
        guard !parsed.isEmpty else { return }

        queue.sync {
            let now = Date()
            for cookie in parsed {
                let record = StoredCookieRecord.from(cookie)
                if record.isExpired(at: now) || record.value.isEmpty {
                    records.removeValue(forKey: record.uniqueKey)
                    if syncToSystemStorage {
                        deleteMatchingFromSystemStorage(name: record.name, domain: record.domain, path: record.path)
                    }
                } else {
                    records[record.uniqueKey] = record
                    if syncToSystemStorage {
                        HTTPCookieStorage.shared.setCookie(cookie)
                    }
                }
            }
            persistLocked()
        }
    }

    public func ensureCookieIfMissing(url: URL, name: String, value: String) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let host = url.host?.lowercased(), !host.isEmpty else { return }

        queue.sync {
            let now = Date()
            let alreadyExists = records.values.contains {
                $0.name.lowercased() == name.lowercased() && $0.matches(url: url, now: now)
            }
            guard !alreadyExists else { return }

            let record = StoredCookieRecord(
                name: name,
                value: trimmed,
                domain: host,
                path: "/",
                expiresDate: Date().addingTimeInterval(60 * 60 * 24 * 30),
                isSecure: url.scheme?.lowercased() == "https",
                isHTTPOnly: false
            )
            records[record.uniqueKey] = record
            if syncToSystemStorage, let httpCookie = record.toHTTPCookie() {
                HTTPCookieStorage.shared.setCookie(httpCookie)
            }
            persistLocked()
        }
    }

    public func upsertCookie(url: URL, name: String, value: String, path: String = "/") {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let host = url.host?.lowercased(), !host.isEmpty else { return }

        queue.sync {
            let record = StoredCookieRecord(
                name: name,
                value: trimmed,
                domain: host,
                path: path,
                expiresDate: Date().addingTimeInterval(60 * 60 * 24 * 30),
                isSecure: url.scheme?.lowercased() == "https",
                isHTTPOnly: false
            )
            // Remove older variants with same name for this host/path
            let matchingKeys = records.keys.filter { key in
                guard let existing = records[key] else { return false }
                return existing.name.lowercased() == name.lowercased() &&
                    existing.matches(url: url)
            }
            for key in matchingKeys {
                records.removeValue(forKey: key)
            }

            records[record.uniqueKey] = record
            if syncToSystemStorage, let httpCookie = record.toHTTPCookie() {
                HTTPCookieStorage.shared.setCookie(httpCookie)
            }
            persistLocked()
        }
    }

    public func cookieHeader(for url: URL, now: Date = Date()) -> String? {
        queue.sync {
            var expiredKeys: [String] = []
            var matched: [StoredCookieRecord] = []

            for (key, record) in records {
                if record.isExpired(at: now) {
                    expiredKeys.append(key)
                } else if record.matches(url: url, now: now) {
                    matched.append(record)
                }
            }

            if !expiredKeys.isEmpty {
                for key in expiredKeys {
                    records.removeValue(forKey: key)
                }
                persistLocked()
            }

            guard !matched.isEmpty else { return nil }

            // More specific paths first, deduplicated by cookie name
            matched.sort { $0.path.count > $1.path.count }
            var seenNames = Set<String>()
            var pairs: [String] = []
            for record in matched {
                let lowerName = record.name.lowercased()
                if seenNames.insert(lowerName).inserted {
                    pairs.append("\(record.name)=\(record.value)")
                }
            }

            return pairs.isEmpty ? nil : pairs.joined(separator: "; ")
        }
    }

    public func hasAuthCookies(for url: URL, now: Date = Date()) -> Bool {
        queue.sync {
            records.values.contains { record in
                guard record.matches(url: url, now: now) else { return false }
                let lower = record.name.lowercased()
                return !Self.preservedAuthClearNames.contains(lower)
            }
        }
    }

    public func clearAuthCookies(forHost host: String? = nil) {
        let normalizedHost = host?.lowercased()

        queue.sync {
            let keysToRemove = records.compactMap { key, record -> String? in
                let lowerName = record.name.lowercased()
                if Self.preservedAuthClearNames.contains(lowerName) {
                    return nil
                }

                if let normalizedHost, !normalizedHost.isEmpty {
                    let dom = record.domain.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
                    let hostMatches = normalizedHost == dom || normalizedHost.hasSuffix(".\(dom)") || dom.hasSuffix(".\(normalizedHost)")
                    if !hostMatches {
                        return nil
                    }
                }
                return key
            }

            for key in keysToRemove {
                if let removed = records.removeValue(forKey: key), syncToSystemStorage {
                    deleteMatchingFromSystemStorage(name: removed.name, domain: removed.domain, path: removed.path)
                }
            }

            if syncToSystemStorage, let systemCookies = HTTPCookieStorage.shared.cookies {
                for cookie in systemCookies {
                    let lowerName = cookie.name.lowercased()
                    if Self.preservedAuthClearNames.contains(lowerName) { continue }
                    if let normalizedHost, !normalizedHost.isEmpty {
                        let dom = cookie.domain.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
                        let hostMatches = normalizedHost == dom || normalizedHost.hasSuffix(".\(dom)") || dom.hasSuffix(".\(normalizedHost)")
                        if !hostMatches { continue }
                    }
                    HTTPCookieStorage.shared.deleteCookie(cookie)
                }
            }

            persistLocked()
        }
    }

    public func allRecords() -> [StoredCookieRecord] {
        queue.sync { Array(records.values) }
    }

    private func deleteMatchingFromSystemStorage(name: String, domain: String, path: String) {
        guard let cookies = HTTPCookieStorage.shared.cookies else { return }
        for cookie in cookies {
            if cookie.name.lowercased() == name.lowercased() &&
                cookie.domain.lowercased() == domain.lowercased() &&
                cookie.path == path {
                HTTPCookieStorage.shared.deleteCookie(cookie)
            }
        }
    }
}
