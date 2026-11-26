import Foundation

public enum DoHProvider: String, CaseIterable, Identifiable, Sendable {
    case google = "google"
    case cloudflare = "cloudflare"
    case adguard = "adguard"
    case system = "system"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .google: return "Google DNS (Recommended)"
        case .cloudflare: return "Cloudflare 1.1.1.1"
        case .adguard: return "AdGuard DNS"
        case .system: return "System Default"
        }
    }

    public var endpointUrl: String? {
        switch self {
        case .google: return "https://dns.google/resolve"
        case .cloudflare: return "https://cloudflare-dns.com/dns-query"
        case .adguard: return "https://dns.adguard-dns.com/resolve"
        case .system: return nil
        }
    }
}

private struct DoHResponse: Codable {
    struct Answer: Codable {
        let name: String
        let type: Int
        let data: String
    }
    let Answer: [Answer]?
}

public actor DoHResolver {
    public static let shared = DoHResolver()

    private var dnsCache: [String: (ips: [String], expiresAt: Date)] = [:]
    private let cacheTTL: TimeInterval = 600 // 10 minutes

    private var circuitBreakerTrippedUntil: Date?
    private var consecutiveFailures: Int = 0

    private init() {}

    public func resolve(host: String, provider: DoHProvider) async -> [String] {
        if provider == .system || provider.endpointUrl == nil {
            return []
        }

        if let cached = dnsCache[host], cached.expiresAt > Date() {
            return cached.ips
        }

        if let trippedUntil = circuitBreakerTrippedUntil, trippedUntil > Date() {
            return []
        }

        guard let baseUrl = provider.endpointUrl,
              var components = URLComponents(string: baseUrl) else {
            return []
        }

        components.queryItems = [
            URLQueryItem(name: "name", value: host),
            URLQueryItem(name: "type", value: "A")
        ]

        guard let url = components.url else { return [] }

        var request = URLRequest(url: url)
        request.setValue("application/dns-json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 6.0

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                recordFailure()
                return []
            }

            let decoded = try JSONDecoder().decode(DoHResponse.self, from: data)
            let ips = decoded.Answer?
                .filter { $0.type == 1 }
                .map { $0.data } ?? []

            if !ips.isEmpty {
                recordSuccess()
                dnsCache[host] = (ips: ips, expiresAt: Date().addingTimeInterval(cacheTTL))
            }

            return ips
        } catch {
            recordFailure()
            return []
        }
    }

    public func clearCache() {
        dnsCache.removeAll()
        circuitBreakerTrippedUntil = nil
        consecutiveFailures = 0
    }

    private func recordFailure() {
        consecutiveFailures += 1
        if consecutiveFailures >= 3 {
            circuitBreakerTrippedUntil = Date().addingTimeInterval(120)
        }
    }

    private func recordSuccess() {
        consecutiveFailures = 0
        circuitBreakerTrippedUntil = nil
    }
}
