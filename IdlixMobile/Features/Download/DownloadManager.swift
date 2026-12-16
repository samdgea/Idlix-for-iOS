import Foundation

@MainActor
public final class DownloadManager: ObservableObject {
    public static let shared = DownloadManager()

    private let store = DownloadStore.shared
    private let repository = IdlixRepository.shared
    private let fileManager = FileManager.default

    private var activeTasks: [String: Task<Void, Never>] = [:]
    private var legacyExportTask: Task<Void, Never>?

    private init() {}

    public func enqueue(
        contentId: String,
        contentType: String,
        slug: String,
        title: String,
        posterUrl: String? = nil,
        backdropUrl: String? = nil,
        seriesTitle: String? = nil,
        episodeTitle: String? = nil,
        seasonNumber: Int? = nil,
        episodeNumber: Int? = nil,
        overview: String? = nil,
        year: String? = nil,
        rating: String? = nil,
        runtimeMin: Int? = nil
    ) {
        if activeTasks[contentId] != nil {
            return
        }

        let item = OfflineDownloadItem(
            contentId: contentId,
            contentType: contentType,
            slug: slug,
            title: title,
            seriesTitle: seriesTitle,
            episodeTitle: episodeTitle,
            seasonNumber: seasonNumber,
            episodeNumber: episodeNumber,
            overview: overview,
            year: year,
            rating: rating,
            runtimeMin: runtimeMin,
            posterUrl: posterUrl,
            backdropUrl: backdropUrl,
            status: .queued
        )
        store.upsert(item)

        let task = Task {
            await self.startDownloadProcess(contentId: contentId, contentType: contentType, title: title)
        }

        activeTasks[contentId] = task
    }

    private func startDownloadProcess(contentId: String, contentType: String, title: String) async {
        self.updateItem(contentId: contentId) { item in
            item.status = .resolving
            item.errorMessage = nil
        }

        do {
            let resolved = try await repository.resolveStream(
                contentType: contentType,
                contentId: contentId,
                contentTitle: title
            )

            try Task.checkCancellation()

            let masterUrlString = resolved.hlsMasterUrl.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !masterUrlString.isEmpty else {
                throw NSError(domain: "DownloadManager", code: 400, userInfo: [NSLocalizedDescriptionKey: "URL HLS kosong"])
            }

            let activeOrigin = resolved.resolvedOrigin.isEmpty
                ? ApiClient.shared.getOrigin()
                : resolved.resolvedOrigin

            let tokenQuery = HlsPlaylistParser.extractTokenQuery(url: masterUrlString)
            let masterText = try await fetchText(urlString: masterUrlString, origin: activeOrigin)
            let selection = HlsPlaylistParser.selectBestVariant(
                masterContent: masterText,
                masterUrl: masterUrlString,
                tokenQuery: tokenQuery
            )

            let videoPlaylistText = try await fetchText(urlString: selection.videoPlaylistUrl, origin: activeOrigin)
            let videoParsed = HlsPlaylistParser.parseMediaPlaylist(
                playlistContent: videoPlaylistText,
                playlistUrl: selection.videoPlaylistUrl,
                tokenQuery: tokenQuery,
                filePrefix: "v"
            )

            guard !videoParsed.segments.isEmpty else {
                throw NSError(domain: "DownloadManager", code: 400, userInfo: [NSLocalizedDescriptionKey: "Tidak ada segmen video"])
            }

            var audioParsed: ParsedMediaPlaylist?
            if let audioUrl = selection.audioPlaylistUrl, !audioUrl.isEmpty {
                let audioPlaylistText = try await fetchText(urlString: audioUrl, origin: activeOrigin)
                let parsedAudio = HlsPlaylistParser.parseMediaPlaylist(
                    playlistContent: audioPlaylistText,
                    playlistUrl: audioUrl,
                    tokenQuery: tokenQuery,
                    filePrefix: "a"
                )
                if !parsedAudio.segments.isEmpty {
                    audioParsed = parsedAudio
                }
            }

            let downloadDir = OfflineStorage.internalDirectory(for: contentId)
            let segmentsDir = downloadDir.appendingPathComponent("segments", isDirectory: true)
            try fileManager.createDirectory(at: segmentsDir, withIntermediateDirectories: true)

            let localMasterPlaylistFile: URL
            if let audio = audioParsed {
                let videoFile = downloadDir.appendingPathComponent("video.m3u8")
                let audioFile = downloadDir.appendingPathComponent("audio.m3u8")
                try videoParsed.rewrittenPlaylistContent.write(to: videoFile, atomically: true, encoding: .utf8)
                try audio.rewrittenPlaylistContent.write(to: audioFile, atomically: true, encoding: .utf8)

                localMasterPlaylistFile = downloadDir.appendingPathComponent("playlist.m3u8")
                let masterContent = HlsPlaylistParser.buildLocalMasterPlaylist(
                    videoPlaylistFileName: "video.m3u8",
                    audioPlaylistFileName: "audio.m3u8",
                    bandwidth: selection.bandwidth,
                    height: selection.height
                )
                try masterContent.write(to: localMasterPlaylistFile, atomically: true, encoding: .utf8)
            } else {
                localMasterPlaylistFile = downloadDir.appendingPathComponent("playlist.m3u8")
                try videoParsed.rewrittenPlaylistContent.write(to: localMasterPlaylistFile, atomically: true, encoding: .utf8)
            }

            let allSegments = videoParsed.segments + (audioParsed?.segments ?? [])
            let totalSegCount = allSegments.count

            self.updateItem(contentId: contentId) { item in
                item.status = .downloading
                item.totalSegments = totalSegCount
                item.localPlaylistPath = localMasterPlaylistFile.path
                item.qualityLabel = selection.qualityLabel
                if resolved.durationSec > 0 {
                    item.durationSec = resolved.durationSec
                }
            }

            var downloadedCount = 0
            var totalBytes: Int64 = 0

            for seg in allSegments {
                try Task.checkCancellation()

                let dest = downloadDir.appendingPathComponent(seg.localRelativePath)
                let parentDir = dest.deletingLastPathComponent()
                if !fileManager.fileExists(atPath: parentDir.path) {
                    try fileManager.createDirectory(at: parentDir, withIntermediateDirectories: true)
                }

                let segData = try await fetchDataWithRetry(urlString: seg.remoteUrl, maxRetries: 3, origin: activeOrigin)
                try segData.write(to: dest, options: .atomic)

                downloadedCount += 1
                totalBytes += Int64(segData.count)

                let percent = Int((Double(downloadedCount) / Double(max(1, totalSegCount))) * 100)

                if downloadedCount % 3 == 0 || downloadedCount == totalSegCount {
                    self.updateItem(contentId: contentId) { item in
                        item.downloadedSegments = downloadedCount
                        item.downloadedBytes = totalBytes
                        item.progressPercent = min(99, percent)
                    }
                }
            }

            var localSubs: [SubtitleTrack] = []
            if !resolved.subtitles.isEmpty {
                let subsDir = downloadDir.appendingPathComponent("subtitles", isDirectory: true)
                try? fileManager.createDirectory(at: subsDir, withIntermediateDirectories: true)

                for (idx, sub) in resolved.subtitles.enumerated() {
                    guard !sub.path.isEmpty else { continue }
                    if let subData = try? await fetchDataWithRetry(urlString: sub.path, maxRetries: 2) {
                        let safeLang = sub.lang.replacingOccurrences(of: "/", with: "_")
                        let subDest = subsDir.appendingPathComponent("sub_\(idx)_\(safeLang).vtt")
                        if (try? subData.write(to: subDest, options: .atomic)) != nil {
                            localSubs.append(SubtitleTrack(lang: sub.lang, label: sub.label, path: subDest.path))
                        }
                    }
                }
            }

            self.updateItem(contentId: contentId) { item in
                item.status = .exporting
                item.downloadedSegments = totalSegCount
                item.downloadedBytes = totalBytes
                item.progressPercent = 100
                item.exportProgressPercent = 0
                item.localPlaylistPath = localMasterPlaylistFile.path
                item.localSubtitles = localSubs
                item.completedAt = Int64(Date().timeIntervalSince1970 * 1000)
            }

            await self.exportItemToFiles(contentId: contentId)
        } catch is CancellationError {
            // Task was cancelled by user
        } catch {
            self.updateItem(contentId: contentId) { item in
                item.status = .failed
                item.errorMessage = error.localizedDescription
            }
        }

        activeTasks.removeValue(forKey: contentId)
    }

    private func fetchText(urlString: String, origin: String = ApiClient.shared.getOrigin()) async throws -> String {
        let data = try await fetchDataWithRetry(urlString: urlString, maxRetries: 3, origin: origin)
        guard let text = String(data: data, encoding: .utf8) else {
            throw NSError(domain: "DownloadManager", code: 400, userInfo: [NSLocalizedDescriptionKey: "Format playlist tidak valid"])
        }
        return text
    }

    private func fetchDataWithRetry(urlString: String, maxRetries: Int, origin: String = ApiClient.shared.getOrigin()) async throws -> Data {
        guard let url = URL(string: urlString) else {
            throw NSError(domain: "DownloadManager", code: 400, userInfo: [NSLocalizedDescriptionKey: "URL tidak valid: \(urlString)"])
        }

        let cleanOrigin = origin.hasSuffix("/") ? String(origin.dropLast()) : origin
        var lastError: Error?
        for attempt in 1...maxRetries {
            try Task.checkCancellation()
            var req = ApiClient.shared.createRequest(url: url, origin: cleanOrigin, referer: "\(cleanOrigin)/")
            req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36", forHTTPHeaderField: "User-Agent")
            req.setValue("\(cleanOrigin)/", forHTTPHeaderField: "Referer")
            req.setValue(cleanOrigin, forHTTPHeaderField: "Origin")
            req.setValue("*/*", forHTTPHeaderField: "Accept")
            req.setValue("did=\(ApiClient.shared.deviceId)", forHTTPHeaderField: "Cookie")

            do {
                let (data, resp) = try await ApiClient.shared.session.data(for: req)
                if let httpResp = resp as? HTTPURLResponse {
                    if (200...299).contains(httpResp.statusCode) && !data.isEmpty {
                        return data
                    }
                    lastError = NSError(
                        domain: "DownloadManager",
                        code: httpResp.statusCode,
                        userInfo: [NSLocalizedDescriptionKey: "HTTP \(httpResp.statusCode)"]
                    )
                } else if !data.isEmpty {
                    return data
                }
            } catch {
                lastError = error
            }

            if attempt < maxRetries {
                try? await Task.sleep(nanoseconds: UInt64(attempt) * 400_000_000)
            }
        }

        throw lastError ?? NSError(domain: "DownloadManager", code: 500, userInfo: [NSLocalizedDescriptionKey: "Gagal mengunduh segmen"])
    }

    public func exportPendingLegacyDownloads() {
        guard legacyExportTask == nil else { return }
        let candidates = store.downloads.filter { item in
            (item.status == .completed || item.status == .exporting)
                && item.exportedFileURL == nil
                && item.hasHlsFiles
                && activeTasks[item.contentId] == nil
        }
        guard !candidates.isEmpty else { return }

        legacyExportTask = Task {
            for candidate in candidates {
                guard !Task.isCancelled else { break }
                if self.activeTasks[candidate.contentId] != nil { continue }
                await self.exportItemToFiles(contentId: candidate.contentId)
            }
            self.legacyExportTask = nil
        }
    }

    private func exportItemToFiles(contentId: String) async {
        guard let snapshot = store.getItem(contentId: contentId),
              snapshot.hasHlsFiles else {
            return
        }

        let downloadDir = snapshot.resolvedDownloadDir
        let destination = OfflineStorage.exportDestination(for: snapshot)

        updateItem(contentId: contentId) { item in
            item.status = .exporting
            item.exportProgressPercent = 0
        }

        do {
            try await Task.detached(priority: .utility) {
                try await OfflineMediaExporter.export(
                    downloadDir: downloadDir,
                    destination: destination,
                    progress: { fraction in
                        let pct = min(99, max(0, Int((fraction * 100).rounded())))
                        Task { @MainActor in
                            guard let current = DownloadStore.shared.getItem(contentId: contentId),
                                  current.status == .exporting,
                                  current.exportProgressPercent != pct else { return }
                            var updated = current
                            updated.exportProgressPercent = pct
                            DownloadStore.shared.upsert(updated)
                        }
                    }
                )
            }.value

            // Copy sidecar subtitles next to the exported MP4 before deleting the HLS folder.
            let (exportedSubTracks, exportedSubRelPaths) = copySidecarSubtitles(
                for: snapshot,
                alongside: destination
            )

            let mp4Size = (try? fileManager.attributesOfItem(atPath: destination.path)[.size] as? NSNumber)?.int64Value
            let relPath = OfflineStorage.relativeDocumentsPath(for: destination)

            updateItem(contentId: contentId) { item in
                item.status = .completed
                item.exportProgressPercent = 100
                item.exportedRelativePath = relPath
                item.exportedSubtitleRelativePaths = exportedSubRelPaths.isEmpty ? nil : exportedSubRelPaths
                if !exportedSubTracks.isEmpty {
                    item.localSubtitles = exportedSubTracks
                }
                if let mp4Size, mp4Size > 0 {
                    item.downloadedBytes = mp4Size
                }
                item.localPlaylistPath = nil
                item.errorMessage = nil
                if item.completedAt == nil {
                    item.completedAt = Int64(Date().timeIntervalSince1970 * 1000)
                }
            }

            // Remove the raw HLS segments now that the validated MP4 is in place.
            try? fileManager.removeItem(at: downloadDir)
        } catch is CancellationError {
            try? fileManager.removeItem(at: destination)
        } catch {
            print("[DownloadManager] MP4 export failed for \(contentId): \(error.localizedDescription)")
            try? fileManager.removeItem(at: destination)
            // Keep HLS files intact so offline playback inside the app still works.
            updateItem(contentId: contentId) { item in
                item.status = .completed
                item.exportProgressPercent = nil
            }
        }
    }

    private func copySidecarSubtitles(
        for item: OfflineDownloadItem,
        alongside mp4URL: URL
    ) -> ([SubtitleTrack], [String]) {
        let folder = mp4URL.deletingLastPathComponent()
        let baseName = mp4URL.deletingPathExtension().lastPathComponent
        var usedNames: Set<String> = []
        var updatedTracks: [SubtitleTrack] = []
        var relativePaths: [String] = []

        for (index, sub) in item.resolvedSubtitles.enumerated() {
            let sourceURL = URL(fileURLWithPath: sub.path)
            guard fileManager.fileExists(atPath: sourceURL.path) else { continue }

            let rawLang = OfflineStorage.sanitizeFileName(sub.lang.lowercased())
            let langTag = rawLang.isEmpty ? "sub\(index + 1)" : rawLang
            var candidateName = "\(baseName).\(langTag).vtt"
            if usedNames.contains(candidateName) {
                candidateName = "\(baseName).\(langTag)_\(index + 1).vtt"
            }
            usedNames.insert(candidateName)

            let destURL = folder.appendingPathComponent(candidateName)
            try? fileManager.removeItem(at: destURL)
            if (try? fileManager.copyItem(at: sourceURL, to: destURL)) != nil,
               let rel = OfflineStorage.relativeDocumentsPath(for: destURL) {
                updatedTracks.append(SubtitleTrack(lang: sub.lang, label: sub.label, path: rel))
                relativePaths.append(rel)
            }
        }

        return (updatedTracks, relativePaths)
    }

    public func cancel(contentId: String) {
        activeTasks[contentId]?.cancel()
        activeTasks.removeValue(forKey: contentId)
        store.remove(contentId: contentId)
    }

    public func cancelAll() {
        for task in activeTasks.values {
            task.cancel()
        }
        activeTasks.removeAll()
        legacyExportTask?.cancel()
        legacyExportTask = nil
        store.clearAll()
    }

    private func updateItem(contentId: String, mutate: (inout OfflineDownloadItem) -> Void) {
        if var item = store.getItem(contentId: contentId) {
            mutate(&item)
            store.upsert(item)
        }
    }
}
