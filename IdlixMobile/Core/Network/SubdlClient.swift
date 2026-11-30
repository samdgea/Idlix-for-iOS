import Foundation
import Combine

public enum SubdlApiKeyMode: String, CaseIterable, Identifiable, Sendable {
    case `default` = "default"
    case custom = "custom"

    public var id: String { rawValue }
}

public final class SubdlSettingsStore: ObservableObject, @unchecked Sendable {
    public static let shared = SubdlSettingsStore()

    private let userDefaults: UserDefaults
    private let secureStorage: SecureStorageBackend
    private let modeKey = "subdl_api_key_mode"
    private let customApiKeyStorageKey = "subdl_custom_api_key"
    private let lock = NSLock()

    @MainActor @Published public private(set) var mode: SubdlApiKeyMode
    @MainActor @Published public private(set) var customApiKey: String

    private var cachedMode: SubdlApiKeyMode
    private var cachedCustomKey: String

    public init(
        userDefaults: UserDefaults = .standard,
        secureStorage: SecureStorageBackend = KeychainHelper.shared
    ) {
        self.userDefaults = userDefaults
        self.secureStorage = secureStorage

        let rawMode = userDefaults.string(forKey: modeKey)
        let loadedMode = SubdlApiKeyMode(rawValue: rawMode ?? "") ?? .default

        let loadedKey: String
        if let data = secureStorage.loadData(forKey: customApiKeyStorageKey),
           let str = String(data: data, encoding: .utf8) {
            loadedKey = str.trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            loadedKey = ""
        }

        self.cachedMode = loadedMode
        self.cachedCustomKey = loadedKey
        self._mode = Published(initialValue: loadedMode)
        self._customApiKey = Published(initialValue: loadedKey)
    }

    public func resolvedApiKey() -> (key: String, isCustom: Bool) {
        lock.lock()
        let activeMode = cachedMode
        let custom = cachedCustomKey
        lock.unlock()

        if activeMode == .custom && !custom.isEmpty {
            return (custom, true)
        }
        return (SubdlClient.defaultApiKey, false)
    }

    @MainActor
    public var hasCustomApiKey: Bool {
        !customApiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    @MainActor
    public var isUsingCustomKey: Bool {
        mode == .custom && hasCustomApiKey
    }

    @MainActor
    public func setMode(_ newMode: SubdlApiKeyMode) {
        lock.lock()
        cachedMode = newMode
        lock.unlock()
        userDefaults.set(newMode.rawValue, forKey: modeKey)
        mode = newMode
    }

    @MainActor
    public func saveCustomApiKey(_ rawKey: String) {
        let trimmed = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)

        if trimmed.isEmpty {
            secureStorage.delete(forKey: customApiKeyStorageKey)
        } else if let data = trimmed.data(using: .utf8) {
            _ = secureStorage.save(data: data, forKey: customApiKeyStorageKey)
        }

        lock.lock()
        cachedCustomKey = trimmed
        lock.unlock()
        customApiKey = trimmed

        if !trimmed.isEmpty {
            setMode(.custom)
        }
    }

    @MainActor
    public func clearCustomApiKey() {
        secureStorage.delete(forKey: customApiKeyStorageKey)
        lock.lock()
        cachedCustomKey = ""
        lock.unlock()
        customApiKey = ""
        setMode(.default)
    }

    public static func maskApiKey(_ key: String) -> String {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > 10 else {
            return trimmed.isEmpty ? "-" : String(repeating: "•", count: trimmed.count)
        }
        let prefix = trimmed.prefix(6)
        let suffix = trimmed.suffix(4)
        return "\(prefix)…\(suffix)"
    }
}

public struct SubdlSubtitle: Codable, Sendable {
    public let releaseName: String?
    public let name: String?
    public let lang: String?
    public let author: String?
    public let url: String?

    enum CodingKeys: String, CodingKey {
        case releaseName = "release_name"
        case name
        case lang = "language"
        case author
        case url
    }

    public var fullDownloadUrl: String {
        guard let url = url?.trimmingCharacters(in: .whitespacesAndNewlines), !url.isEmpty else { return "" }
        let rawFull: String
        if url.hasPrefix("http://") || url.hasPrefix("https://") {
            rawFull = url
        } else {
            let normalized = url.hasPrefix("/") ? url : "/\(url)"
            rawFull = "https://dl.subdl.com\(normalized)"
        }
        // dl.subdl.com enforces a strict shared daily limit (HTTP 429) when `?api_key=` is attached,
        // while direct zip downloads without `api_key` succeed with HTTP 200.
        return SubdlClient.stripApiKey(from: rawFull)
    }

    public var displayTitle: String? {
        if let release = releaseName?.trimmingCharacters(in: .whitespacesAndNewlines), !release.isEmpty {
            return release
        }
        if let title = name?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty {
            return title
        }
        return nil
    }
}

public struct SubdlResponse: Codable, Sendable {
    public let status: Bool
    public let subtitles: [SubdlSubtitle]?
    public let error: String?
}

public struct SubdlSearchResult: Sendable {
    public let tracks: [SubtitleTrack]
    public let errorMessage: String?

    public init(tracks: [SubtitleTrack], errorMessage: String? = nil) {
        self.tracks = tracks
        self.errorMessage = errorMessage
    }
}

public final class SubdlClient: @unchecked Sendable {
    public static let shared = SubdlClient()

    // =========================================================================
    // DEFAULT HARDCODED SUBDL API KEY
    // Ganti nilai string di bawah ini dengan API Key SubDL default milikmu.
    // =========================================================================
    public static let defaultApiKey = "subdl__VuGBV3ExlH8tW68l4wVEIsk6Mfnaxq1_FiONFN8Yg0"

    private let baseUrl = "https://api.subdl.com/api/v1/subtitles"
    private let session: URLSession
    private let settingsStore: SubdlSettingsStore

    public init(
        session: URLSession = .shared,
        settingsStore: SubdlSettingsStore = .shared
    ) {
        self.session = session
        self.settingsStore = settingsStore
    }

    public func fetchSubtitle(
        title: String,
        type: String = "movie",
        targetLang: String = "id"
    ) async -> SubtitleTrack? {
        let result = await searchSubtitles(
            query: title,
            type: type,
            languages: [targetLang],
            cleanTitle: true,
            limit: 5
        )
        return result.tracks.first
    }

    public func searchSubtitles(
        query: String,
        type: String? = nil,
        languages: [String] = ["id", "en"],
        cleanTitle: Bool = false,
        limit: Int = 15
    ) async -> SubdlSearchResult {
        let effectiveQuery = cleanTitle ? Self.cleanFilmTitle(query) : query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !effectiveQuery.isEmpty else {
            return SubdlSearchResult(tracks: [], errorMessage: nil)
        }

        let resolved = settingsStore.resolvedApiKey()
        guard !resolved.key.isEmpty else {
            return SubdlSearchResult(tracks: [], errorMessage: "SubDL API key belum dikonfigurasi")
        }

        guard let url = buildSearchUrl(
            apiKey: resolved.key,
            filmName: effectiveQuery,
            type: type,
            languages: languages,
            limit: limit
        ) else {
            return SubdlSearchResult(tracks: [], errorMessage: "URL pencarian SubDL tidak valid")
        }

        var request = URLRequest(url: url)

        #if os(macOS)
            request.setValue("Mozilla/5.0 (Macintosh; Idlix-macOS)", forHTTPHeaderField: "User-Agent")
        #else
            request.setValue("Mozilla/5.0 (iPhone; Idlix-iOS)", forHTTPHeaderField: "User-Agent")
        #endif

        do {
            let (data, response) = try await session.data(for: request)
            let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
            let decoded = try? JSONDecoder().decode(SubdlResponse.self, from: data)

            guard (200...299).contains(statusCode) else {
                let errText = decoded?.error?.isEmpty == false ? decoded!.error! : "HTTP \(statusCode)"
                return SubdlSearchResult(tracks: [], errorMessage: errText)
            }

            guard let decoded else {
                return SubdlSearchResult(tracks: [], errorMessage: "Respons SubDL tidak valid")
            }

            guard decoded.status else {
                return SubdlSearchResult(tracks: [], errorMessage: decoded.error ?? "Pencarian SubDL gagal")
            }

            let rawSubs = decoded.subtitles ?? []
            var seenUrls = Set<String>()
            var tracks: [SubtitleTrack] = []

            for sub in rawSubs {
                let downloadUrl = sub.fullDownloadUrl
                guard !downloadUrl.isEmpty, seenUrls.insert(downloadUrl).inserted else { continue }

                let langCode = (sub.lang?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
                    ? sub.lang!.lowercased()
                    : (languages.first?.lowercased() ?? "en")

                let label: String
                if let title = sub.displayTitle {
                    label = "\(title) (SubDL)"
                } else {
                    label = "\(LocaleHelper.getLanguageLabel(code: langCode)) (SubDL)"
                }

                tracks.append(
                    SubtitleTrack(
                        lang: langCode,
                        label: label,
                        path: downloadUrl
                    )
                )
            }

            return SubdlSearchResult(tracks: tracks, errorMessage: nil)
        } catch {
            return SubdlSearchResult(tracks: [], errorMessage: error.localizedDescription)
        }
    }

    public func testApiKey(_ candidateKey: String? = nil) async -> Result<String, Error> {
        let keyToTest: String
        if let candidateKey {
            keyToTest = candidateKey.trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            keyToTest = settingsStore.resolvedApiKey().key
        }

        guard !keyToTest.isEmpty else {
            return .failure(NSError(domain: "SubdlClient", code: 400, userInfo: [NSLocalizedDescriptionKey: "API Key SubDL masih kosong"]))
        }

        guard let url = buildSearchUrl(
            apiKey: keyToTest,
            filmName: "Inception",
            type: "movie",
            languages: ["en"],
            limit: 1
        ) else {
            return .failure(NSError(domain: "SubdlClient", code: 400, userInfo: [NSLocalizedDescriptionKey: "URL SubDL tidak valid"]))
        }

        var request = URLRequest(url: url)
        request.setValue("Mozilla/5.0 (iPhone; Idlix-iOS)", forHTTPHeaderField: "User-Agent")

        let start = Date()
        do {
            let (data, response) = try await session.data(for: request)
            let latencyMs = Int(Date().timeIntervalSince(start) * 1000)
            let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
            let decoded = try? JSONDecoder().decode(SubdlResponse.self, from: data)

            if (200...299).contains(statusCode), decoded?.status == true {
                return .success("HTTP \(statusCode) • Valid (\(latencyMs) ms)")
            }

            let message = decoded?.error?.isEmpty == false ? decoded!.error! : "HTTP \(statusCode)"
            return .failure(NSError(domain: "SubdlClient", code: statusCode, userInfo: [NSLocalizedDescriptionKey: message]))
        } catch {
            return .failure(error)
        }
    }

    public func buildSearchUrl(
        apiKey: String,
        filmName: String,
        type: String?,
        languages: [String],
        limit: Int
    ) -> URL? {
        guard var components = URLComponents(string: baseUrl) else { return nil }
        var items: [URLQueryItem] = [
            URLQueryItem(name: "api_key", value: apiKey),
            URLQueryItem(name: "film_name", value: filmName)
        ]
        if let type, !type.isEmpty {
            items.append(URLQueryItem(name: "type", value: type))
        }
        let cleanedLangs = languages
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() }
            .filter { !$0.isEmpty }
        if !cleanedLangs.isEmpty {
            items.append(URLQueryItem(name: "languages", value: cleanedLangs.joined(separator: ",")))
        }
        items.append(URLQueryItem(name: "subs_per_page", value: String(max(1, limit))))
        components.queryItems = items
        return components.url
    }

    public static func stripApiKey(from urlString: String) -> String {
        guard var components = URLComponents(string: urlString),
              let host = components.host?.lowercased(),
              host.contains("dl.subdl.com"),
              let items = components.queryItems,
              items.contains(where: { $0.name.lowercased() == "api_key" }) else {
            return urlString
        }
        let filtered = items.filter { $0.name.lowercased() != "api_key" }
        components.queryItems = filtered.isEmpty ? nil : filtered
        return components.url?.absoluteString ?? urlString
    }

    public static func cleanFilmTitle(_ title: String) -> String {
        var clean = title.trimmingCharacters(in: .whitespacesAndNewlines)

        // Extract series name from formatted episode titles like "Ep 3. Eleven Minutes (High Potential)" or "E3. Eleven Minutes (High Potential)"
        if let epRegex = try? NSRegularExpression(pattern: #"^(?:ep\.?|e)\s*\d+.*\(([^()]+)\)\s*$"#, options: .caseInsensitive),
           let match = epRegex.firstMatch(in: clean, range: NSRange(clean.startIndex..., in: clean)),
           let groupRange = Range(match.range(at: 1), in: clean) {
            clean = String(clean[groupRange]).trimmingCharacters(in: .whitespacesAndNewlines)
        }

        let patterns = [
            #"\b(19\d\d|20\d\d)\b.*"#,
            #"\b(season\s*\d+|s\d+).*$"#,
            #"\b(complete|sub\s*indo|bluray|web-dl|hdrip|1080p|720p)\b.*"#
        ]

        for pat in patterns {
            if let regex = try? NSRegularExpression(pattern: pat, options: .caseInsensitive) {
                clean = regex.stringByReplacingMatches(
                    in: clean,
                    range: NSRange(clean.startIndex..., in: clean),
                    withTemplate: ""
                )
            }
        }
        return clean.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
