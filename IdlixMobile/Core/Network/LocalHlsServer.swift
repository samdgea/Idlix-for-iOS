import Foundation
import Network

private final class HlsRedirectDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        let origin = LocalHlsServer.shared.currentOrigin()
        var req = request
        req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36", forHTTPHeaderField: "User-Agent")
        req.setValue("\(origin)/", forHTTPHeaderField: "Referer")
        req.setValue(origin, forHTTPHeaderField: "Origin")
        req.setValue("*/*", forHTTPHeaderField: "Accept")
        req.setValue("did=\(ApiClient.shared.deviceId)", forHTTPHeaderField: "Cookie")
        completionHandler(req)
    }
}

public final class LocalHlsServer: @unchecked Sendable {
    public static let shared = LocalHlsServer()

    private var listener: NWListener?
    private var port: UInt16 = 0
    private var isReady = false
    private let queue = DispatchQueue(label: "com.idlix.localhls", qos: .userInitiated)
    private let lock = NSLock()
    private let urlSession: URLSession
    private var activeOrigin: String?

    public func setPlaybackOrigin(_ origin: String?) {
        let trimmed = origin?.trimmingCharacters(in: .whitespacesAndNewlines)
        let clean = (trimmed?.hasSuffix("/") == true) ? String(trimmed!.dropLast()) : trimmed
        lock.lock()
        activeOrigin = (clean?.isEmpty == false) ? clean : nil
        lock.unlock()
    }

    public func currentOrigin() -> String {
        lock.lock()
        let saved = activeOrigin
        lock.unlock()
        if let saved, !saved.isEmpty {
            return saved
        }
        return ApiClient.shared.getOrigin()
    }

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 25.0
        config.timeoutIntervalForResource = 60.0
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpMaximumConnectionsPerHost = 12
        config.httpCookieAcceptPolicy = .always
        config.httpShouldSetCookies = true
        config.httpCookieStorage = HTTPCookieStorage.shared
        self.urlSession = URLSession(configuration: config, delegate: HlsRedirectDelegate(), delegateQueue: nil)
    }

    // MARK: - Lifecycle
    @discardableResult
    public func start() -> UInt16 {
        lock.lock()
        defer { lock.unlock() }

        if isReady && port > 0 && listener != nil {
            return port
        }

        if let existing = listener, let p = existing.port?.rawValue, p > 0 {
            self.port = p
            self.isReady = true
            return p
        }

        listener?.cancel()
        listener = nil
        port = 0
        isReady = false

        do {
            let parameters = NWParameters.tcp
            parameters.allowLocalEndpointReuse = true
            parameters.requiredLocalEndpoint = .hostPort(
                host: .ipv4(.loopback),
                port: .any
            )

            let newListener = try NWListener(using: parameters)
            self.listener = newListener

            let sema = DispatchSemaphore(value: 0)

            newListener.stateUpdateHandler = { [weak self] state in
                guard let self = self else { return }
                switch state {
                case .ready:
                    if let p = newListener.port?.rawValue {
                        self.port = p
                        self.isReady = true
                    }
                    sema.signal()
                case .waiting(let err):
                    print("[LocalHlsServer] listener waiting: \(err)")
                    self.isReady = false
                case .failed(let err):
                    print("[LocalHlsServer] listener failed: \(err)")
                    self.isReady = false
                    self.port = 0
                    sema.signal()
                case .cancelled:
                    self.isReady = false
                    self.port = 0
                default:
                    break
                }
            }

            newListener.newConnectionHandler = { [weak self] connection in
                self?.handleIncomingConnection(connection)
            }

            newListener.start(queue: queue)
            _ = sema.wait(timeout: .now() + 2.0)
            return port
        } catch {
            print("[LocalHlsServer] failed to create listener: \(error)")
            return 0
        }
    }

    @discardableResult
    public func restart() -> UInt16 {
        stop()
        return start()
    }

    public func stop() {
        lock.lock()
        defer { lock.unlock() }
        listener?.cancel()
        listener = nil
        port = 0
        isReady = false
    }

    // MARK: - URL Generators
    public func proxyUrl(for originalUrl: String) -> URL? {
        let trimmed = originalUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") else {
            return URL(string: trimmed)
        }
        if trimmed.contains("127.0.0.1:") {
            return URL(string: trimmed)
        }
        let currentPort = start()
        guard currentPort > 0 else {
            return URL(string: trimmed)
        }
        let tokenQuery = HlsPlaylistParser.extractTokenQuery(url: trimmed)
        let encodedUrl = encodeUrl(trimmed)
        let encodedToken = encodeUrl(tokenQuery)
        return URL(string: "http://127.0.0.1:\(currentPort)/proxy/master.m3u8?url=\(encodedUrl)&tk=\(encodedToken)&isSub=1")
    }

    public func offlineUrl(for contentId: String) -> URL? {
        let currentPort = start()
        guard currentPort > 0 else { return nil }
        let safeId = contentId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? contentId
        return URL(string: "http://127.0.0.1:\(currentPort)/offline/\(safeId)/playlist.m3u8")
    }

    // MARK: - Connection Handler
    private func handleIncomingConnection(_ connection: NWConnection) {
        connection.start(queue: queue)
        readHttpRequest(connection: connection, accumulated: Data())
    }

    private func readHttpRequest(connection: NWConnection, accumulated: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] content, _, isComplete, error in
            guard let self = self else {
                connection.cancel()
                return
            }
            if error != nil {
                connection.cancel()
                return
            }

            var buffer = accumulated
            if let content = content {
                buffer.append(content)
            }

            if let headerRange = self.findHeaderEnd(in: buffer) {
                let headerData = buffer.subdata(in: 0..<headerRange.upperBound)
                if let headerString = String(data: headerData, encoding: .utf8) {
                    Task {
                        await self.processRequest(headerString: headerString, connection: connection)
                    }
                } else {
                    connection.cancel()
                }
            } else if isComplete {
                connection.cancel()
            } else {
                self.readHttpRequest(connection: connection, accumulated: buffer)
            }
        }
    }

    private func findHeaderEnd(in data: Data) -> Range<Int>? {
        let doubleCrLf = Data([0x0D, 0x0A, 0x0D, 0x0A])
        if let range = data.range(of: doubleCrLf) {
            return range
        }
        let doubleLf = Data([0x0A, 0x0A])
        return data.range(of: doubleLf)
    }

    private func processRequest(headerString: String, connection: NWConnection) async {
        let lines = headerString.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard let firstLine = lines.first, !firstLine.isEmpty else {
            sendError(connection: connection, statusCode: 400, message: "Bad Request")
            return
        }

        let parts = firstLine.components(separatedBy: " ")
        guard parts.count >= 2 else {
            sendError(connection: connection, statusCode: 400, message: "Invalid Request Line")
            return
        }

        let method = parts[0].uppercased()
        let uri = parts[1]

        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = String(line[..<colon]).trimmingCharacters(in: .whitespaces).lowercased()
            let value = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            headers[key] = value
        }

        guard let components = URLComponents(string: uri) else {
            sendError(connection: connection, statusCode: 400, message: "Invalid URI")
            return
        }

        // Route 1: Offline Local HLS Static File Server (/offline/<contentId>/...)
        if components.path.hasPrefix("/offline/") {
            handleOfflineRequest(
                path: components.path,
                method: method,
                clientHeaders: headers,
                connection: connection
            )
            return
        }

        // Route 2: Online Proxy (/proxy/... or legacy /master.m3u8, /playlist.m3u8, /segment.ts)
        guard let encodedUrl = components.queryItems?.first(where: { $0.name == "url" })?.value,
              let decodedUrlString = decodeBase64String(encodedUrl),
              decodedUrlString.hasPrefix("http") else {
            sendError(connection: connection, statusCode: 400, message: "Missing or invalid target url")
            return
        }

        let inheritedToken: String = {
            if let tkParam = components.queryItems?.first(where: { $0.name == "tk" })?.value,
               let decodedTk = decodeBase64String(tkParam) {
                return decodedTk
            }
            return ""
        }()

        let finalUrlString = HlsPlaylistParser.resolveUriWithToken(
            baseUrl: decodedUrlString,
            targetUri: decodedUrlString,
            tokenQuery: inheritedToken
        )

        guard let targetUrl = URL(string: finalUrlString) else {
            sendError(connection: connection, statusCode: 400, message: "Malformed target URL")
            return
        }

        let isSubFlag = components.queryItems?.first(where: { $0.name == "isSub" })?.value == "1"
        let isPlaylistHint = isSubFlag
            || components.path.lowercased().hasSuffix(".m3u8")
            || targetUrl.pathExtension.lowercased() == "m3u8"

        await handleProxyRequest(
            targetUrl: targetUrl,
            inheritedToken: inheritedToken,
            isPlaylistHint: isPlaylistHint,
            requestPath: components.path,
            method: method,
            clientHeaders: headers,
            connection: connection
        )
    }

    // MARK: - Offline Local File Serving
    private func handleOfflineRequest(
        path: String,
        method: String,
        clientHeaders: [String: String],
        connection: NWConnection
    ) {
        let prefix = "/offline/"
        guard path.hasPrefix(prefix) else {
            sendError(connection: connection, statusCode: 404, message: "Not Found")
            return
        }

        let remainder = String(path.dropFirst(prefix.count))
        let parts = remainder.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: true)
        guard parts.count == 2 else {
            sendError(connection: connection, statusCode: 404, message: "Invalid Offline Path")
            return
        }

        let contentId = String(parts[0]).removingPercentEncoding ?? String(parts[0])
        let relativeFilePath = String(parts[1]).removingPercentEncoding ?? String(parts[1])

        guard !relativeFilePath.contains("..") else {
            sendError(connection: connection, statusCode: 403, message: "Forbidden")
            return
        }

        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let downloadDir = docs.appendingPathComponent("Downloads/\(contentId)", isDirectory: true)
        let targetFile = downloadDir.appendingPathComponent(relativeFilePath)

        guard FileManager.default.fileExists(atPath: targetFile.path),
              var fileData = try? Data(contentsOf: targetFile) else {
            sendError(connection: connection, statusCode: 404, message: "Offline File Not Found: \(relativeFilePath)")
            return
        }

        let ext = targetFile.pathExtension.lowercased()

        // Ensure local media playlists always end with #EXT-X-ENDLIST so AVPlayer treats them as VOD
        if ext == "m3u8", let text = String(data: fileData, encoding: .utf8) {
            if text.contains("#EXTINF") && !text.uppercased().contains("#EXT-X-ENDLIST") {
                let fixedText = text.trimmingCharacters(in: .whitespacesAndNewlines) + "\n#EXT-X-ENDLIST\n"
                fileData = Data(fixedText.utf8)
            }
        }

        let contentType = mimeType(forExtension: ext)
        let totalLength = fileData.count

        if let rangeHeader = clientHeaders["range"],
           let byteRange = parseRangeHeader(rangeHeader, totalLength: totalLength) {
            let sliced = fileData.subdata(in: byteRange.start..<(byteRange.end + 1))
            let headers: [String: String] = [
                "Content-Type": contentType,
                "Content-Length": "\(sliced.count)",
                "Content-Range": "bytes \(byteRange.start)-\(byteRange.end)/\(totalLength)",
                "Accept-Ranges": "bytes",
                "Access-Control-Allow-Origin": "*",
                "Connection": "close"
            ]
            sendResponse(
                connection: connection,
                statusCode: 206,
                statusText: "Partial Content",
                headers: headers,
                body: (method == "HEAD") ? nil : sliced
            )
        } else {
            let headers: [String: String] = [
                "Content-Type": contentType,
                "Content-Length": "\(totalLength)",
                "Accept-Ranges": "bytes",
                "Access-Control-Allow-Origin": "*",
                "Connection": "close"
            ]
            sendResponse(
                connection: connection,
                statusCode: 200,
                statusText: "OK",
                headers: headers,
                body: (method == "HEAD") ? nil : fileData
            )
        }
    }

    private func parseRangeHeader(_ rangeHeader: String, totalLength: Int) -> (start: Int, end: Int)? {
        guard totalLength > 0 else { return nil }
        let trimmed = rangeHeader.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard trimmed.hasPrefix("bytes=") else { return nil }
        let spec = String(trimmed.dropFirst("bytes=".count))
        let parts = spec.components(separatedBy: "-")
        guard parts.count == 2 else { return nil }

        let startStr = parts[0].trimmingCharacters(in: .whitespaces)
        let endStr = parts[1].trimmingCharacters(in: .whitespaces)

        if startStr.isEmpty {
            if let suffixLen = Int(endStr), suffixLen > 0 {
                let start = max(0, totalLength - suffixLen)
                return (start, totalLength - 1)
            }
            return nil
        }

        guard let start = Int(startStr), start >= 0, start < totalLength else {
            return nil
        }

        let end: Int
        if endStr.isEmpty {
            end = totalLength - 1
        } else if let parsedEnd = Int(endStr) {
            end = min(totalLength - 1, parsedEnd)
        } else {
            end = totalLength - 1
        }

        guard start <= end else { return nil }
        return (start, end)
    }

    // MARK: - Online Proxy Request Handling
    private func handleProxyRequest(
        targetUrl: URL,
        inheritedToken: String,
        isPlaylistHint: Bool,
        requestPath: String,
        method: String,
        clientHeaders: [String: String],
        connection: NWConnection
    ) async {
        let origin = currentOrigin()
        var request = ApiClient.shared.createRequest(url: targetUrl, origin: origin, referer: "\(origin)/")
        // Always fetch playlists with GET so we can rewrite and compute exact Content-Length
        request.httpMethod = isPlaylistHint ? "GET" : method
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36", forHTTPHeaderField: "User-Agent")
        request.setValue("\(origin)/", forHTTPHeaderField: "Referer")
        request.setValue(origin, forHTTPHeaderField: "Origin")
        request.setValue("*/*", forHTTPHeaderField: "Accept")
        request.setValue("did=\(ApiClient.shared.deviceId)", forHTTPHeaderField: "Cookie")

        if !isPlaylistHint, let range = clientHeaders["range"] {
            request.setValue(range, forHTTPHeaderField: "Range")
        }

        do {
            let (data, response) = try await urlSession.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse else {
                sendError(connection: connection, statusCode: 502, message: "Invalid Upstream Response")
                return
            }

            guard (200...299).contains(httpResponse.statusCode) else {
                let code = (httpResponse.statusCode == 401 || httpResponse.statusCode == 403) ? 502 : httpResponse.statusCode
                print("[LocalHlsServer] upstream HTTP \(httpResponse.statusCode) for \(targetUrl.absoluteString)")
                sendError(connection: connection, statusCode: code, message: "Upstream Error: \(httpResponse.statusCode)")
                return
            }

            let upstreamContentType = (httpResponse.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
            let startsWithExtM3u: Bool = {
                guard data.count >= 7,
                      let prefixStr = String(data: data.prefix(64), encoding: .utf8) else {
                    return false
                }
                return prefixStr.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("#EXTM3U")
            }()

            let isPlaylist = isPlaylistHint
                || upstreamContentType.contains("mpegurl")
                || startsWithExtM3u

            if isPlaylist, let playlistText = String(data: data, encoding: .utf8) {
                let finalBaseUrl = httpResponse.url ?? targetUrl
                let baseToken = HlsPlaylistParser.extractTokenQuery(url: finalBaseUrl.absoluteString)
                let targetToken = HlsPlaylistParser.extractTokenQuery(url: targetUrl.absoluteString)
                let effectiveToken = !baseToken.isEmpty ? baseToken : (!targetToken.isEmpty ? targetToken : inheritedToken)

                let rewritten = rewritePlaylist(
                    content: playlistText,
                    baseUrl: finalBaseUrl,
                    tokenQuery: effectiveToken,
                    port: self.port
                )

                let responseData = Data(rewritten.utf8)
                sendResponse(
                    connection: connection,
                    statusCode: 200,
                    statusText: "OK",
                    headers: [
                        "Content-Type": "application/vnd.apple.mpegurl",
                        "Content-Length": "\(responseData.count)",
                        "Access-Control-Allow-Origin": "*",
                        "Cache-Control": "no-cache",
                        "Connection": "close"
                    ],
                    body: (method == "HEAD") ? nil : responseData
                )
                return
            }

            // Media / Init / Key Segment Response
            let pathExt = (requestPath as NSString).pathExtension.lowercased()
            let targetExt = targetUrl.pathExtension.lowercased()
            let effectiveExt = !pathExt.isEmpty ? pathExt : targetExt

            let resolvedContentType: String
            if effectiveExt == "mp4" {
                resolvedContentType = "video/mp4"
            } else if effectiveExt == "m4s" {
                resolvedContentType = "video/iso.segment"
            } else if effectiveExt == "aac" {
                resolvedContentType = "audio/aac"
            } else if effectiveExt == "ts" {
                resolvedContentType = "video/mp2t"
            } else if !upstreamContentType.isEmpty && !upstreamContentType.contains("text/plain") {
                resolvedContentType = httpResponse.value(forHTTPHeaderField: "Content-Type") ?? "application/octet-stream"
            } else {
                resolvedContentType = mimeType(forExtension: effectiveExt)
            }

            var respHeaders: [String: String] = [
                "Content-Type": resolvedContentType,
                "Content-Length": "\(data.count)",
                "Accept-Ranges": "bytes",
                "Access-Control-Allow-Origin": "*",
                "Connection": "close"
            ]

            if let contentRange = httpResponse.value(forHTTPHeaderField: "Content-Range") {
                respHeaders["Content-Range"] = contentRange
            }

            let statusText = (httpResponse.statusCode == 206) ? "Partial Content" : "OK"
            sendResponse(
                connection: connection,
                statusCode: httpResponse.statusCode,
                statusText: statusText,
                headers: respHeaders,
                body: (method == "HEAD") ? nil : data
            )
        } catch {
            print("[LocalHlsServer] proxy request failed: \(error.localizedDescription)")
            sendError(connection: connection, statusCode: 502, message: error.localizedDescription)
        }
    }

    // MARK: - Playlist Rewriting
    private func rewritePlaylist(
        content: String,
        baseUrl: URL,
        tokenQuery: String,
        port: UInt16
    ) -> String {
        let lines = content.components(separatedBy: .newlines)
        var output: [String] = []
        output.reserveCapacity(lines.count)

        let baseUrlString = baseUrl.absoluteString
        let encodedToken = encodeUrl(tokenQuery)
        var expectStreamInfUri = false

        for rawLine in lines {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty {
                continue
            }

            let upper = line.uppercased()

            if line.hasPrefix("#") {
                if upper.hasPrefix("#EXT-X-STREAM-INF") {
                    expectStreamInfUri = true
                }

                if line.contains("URI=\"") {
                    let rewrittenLine = rewriteTagUri(
                        line: line,
                        baseUrlString: baseUrlString,
                        tokenQuery: tokenQuery,
                        encodedToken: encodedToken,
                        port: port
                    )
                    output.append(rewrittenLine)
                } else {
                    output.append(line)
                }
            } else {
                let resolvedString = HlsPlaylistParser.resolveUriWithToken(
                    baseUrl: baseUrlString,
                    targetUri: line,
                    tokenQuery: tokenQuery
                )

                let pathPart = (resolvedString.components(separatedBy: "?").first ?? resolvedString).lowercased()
                let isSub = expectStreamInfUri || pathPart.hasSuffix(".m3u8") || line.lowercased().contains(".m3u8")
                expectStreamInfUri = false

                let proxyFileName = proxyFileNameForUrl(pathPart: pathPart, isSubPlaylist: isSub)
                let subParam = isSub ? "&isSub=1" : ""
                let proxied = "http://127.0.0.1:\(port)/proxy/\(proxyFileName)?url=\(encodeUrl(resolvedString))&tk=\(encodedToken)\(subParam)"
                output.append(proxied)
            }
        }

        return output.joined(separator: "\n") + "\n"
    }

    private func rewriteTagUri(
        line: String,
        baseUrlString: String,
        tokenQuery: String,
        encodedToken: String,
        port: UInt16
    ) -> String {
        guard let startRange = line.range(of: "URI=\"") else { return line }
        let uriStart = startRange.upperBound
        guard let endRange = line[uriStart...].range(of: "\"") else { return line }
        let rawUri = String(line[uriStart..<endRange.lowerBound])

        let resolvedString = HlsPlaylistParser.resolveUriWithToken(
            baseUrl: baseUrlString,
            targetUri: rawUri,
            tokenQuery: tokenQuery
        )

        let upper = line.uppercased()
        let pathPart = (resolvedString.components(separatedBy: "?").first ?? resolvedString).lowercased()
        let isSub = upper.hasPrefix("#EXT-X-MEDIA:")
            || upper.hasPrefix("#EXT-X-I-FRAME-STREAM-INF:")
            || pathPart.hasSuffix(".m3u8")
            || rawUri.lowercased().contains(".m3u8")

        let proxyFileName: String
        if isSub {
            proxyFileName = "playlist.m3u8"
        } else if upper.hasPrefix("#EXT-X-MAP:") {
            proxyFileName = pathPart.hasSuffix(".mp4") ? "init.mp4" : proxyFileNameForUrl(pathPart: pathPart, isSubPlaylist: false, defaultExt: "mp4")
        } else if upper.hasPrefix("#EXT-X-KEY:") {
            proxyFileName = "key.bin"
        } else {
            proxyFileName = proxyFileNameForUrl(pathPart: pathPart, isSubPlaylist: false)
        }

        let subParam = isSub ? "&isSub=1" : ""
        let proxied = "http://127.0.0.1:\(port)/proxy/\(proxyFileName)?url=\(encodeUrl(resolvedString))&tk=\(encodedToken)\(subParam)"
        return line.replacingOccurrences(of: "URI=\"\(rawUri)\"", with: "URI=\"\(proxied)\"")
    }

    private func proxyFileNameForUrl(pathPart: String, isSubPlaylist: Bool, defaultExt: String = "ts") -> String {
        if isSubPlaylist {
            return "playlist.m3u8"
        }
        if pathPart.hasSuffix(".m4s") {
            return "segment.m4s"
        }
        if pathPart.hasSuffix(".mp4") {
            return "segment.mp4"
        }
        if pathPart.hasSuffix(".aac") {
            return "segment.aac"
        }
        if pathPart.hasSuffix(".ts") {
            return "segment.ts"
        }
        if pathPart.hasSuffix(".key") || pathPart.hasSuffix(".bin") {
            return "key.bin"
        }
        return "segment.\(defaultExt)"
    }

    private func mimeType(forExtension ext: String) -> String {
        switch ext.lowercased() {
        case "m3u8":
            return "application/vnd.apple.mpegurl"
        case "mp4":
            return "video/mp4"
        case "m4s":
            return "video/iso.segment"
        case "ts":
            return "video/mp2t"
        case "aac":
            return "audio/aac"
        case "vtt":
            return "text/vtt"
        default:
            return "application/octet-stream"
        }
    }

    // MARK: - HTTP Socket Response Helpers
    private func sendError(connection: NWConnection, statusCode: Int, message: String) {
        let body = Data(message.utf8)
        sendResponse(
            connection: connection,
            statusCode: statusCode,
            statusText: (statusCode == 404) ? "Not Found" : (statusCode == 400 ? "Bad Request" : "Internal Error"),
            headers: [
                "Content-Type": "text/plain; charset=utf-8",
                "Content-Length": "\(body.count)",
                "Connection": "close"
            ],
            body: body
        )
    }

    private func sendResponse(
        connection: NWConnection,
        statusCode: Int,
        statusText: String,
        headers: [String: String],
        body: Data?
    ) {
        var headerString = "HTTP/1.1 \(statusCode) \(statusText)\r\n"
        for (key, val) in headers {
            headerString += "\(key): \(val)\r\n"
        }
        headerString += "\r\n"

        var fullData = Data(headerString.utf8)
        if let body = body {
            fullData.append(body)
        }

        connection.send(
            content: fullData,
            contentContext: .finalMessage,
            isComplete: true,
            completion: .contentProcessed({ [weak connection] _ in
                guard let connection = connection else { return }
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 1.0) {
                    connection.cancel()
                }
            })
        )
    }

    private func encodeUrl(_ string: String) -> String {
        Data(string.utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .trimmingCharacters(in: CharacterSet(charactersIn: "="))
    }

    private func decodeBase64String(_ encoded: String) -> String? {
        guard !encoded.isEmpty else { return "" }
        var base64 = encoded
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let mod = base64.count % 4
        if mod != 0 {
            base64.append(String(repeating: "=", count: 4 - mod))
        }
        if let data = Data(base64Encoded: base64), let str = String(data: data, encoding: .utf8) {
            return str
        }
        if let unescaped = encoded.removingPercentEncoding {
            return unescaped
        }
        return nil
    }
}
