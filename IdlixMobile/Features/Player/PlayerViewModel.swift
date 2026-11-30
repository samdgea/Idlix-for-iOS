import SwiftUI
import AVKit
import AVFoundation
import Combine

@MainActor
public final class PlayerViewModel: ObservableObject {
    public let streamUrl: String
    public let title: String
    public let contentId: String
    public let contentType: String
    public let slug: String?
    public let posterUrl: String?
    public let backdropUrl: String?
    @Published public var availableSubtitles: [SubtitleTrack]
    public let resolvedOrigin: String?

    @Published public var player: AVPlayer?
    @Published public var isPlaying: Bool = true
    @Published public var isBuffering: Bool = true
    @Published public var playbackError: String? = nil
    @Published public var currentTime: TimeInterval = 0
    @Published public var duration: TimeInterval = 0
    @Published public var isFullscreen: Bool = false
    @Published public var isShowingSubtitlePicker: Bool = false
    @Published public var selectedSubtitle: SubtitleTrack?
    @Published public var cues: [SubtitleCue] = []
    @Published public var volume: Float = 1.0
    @Published public var isMuted: Bool = false
    public private(set) var isOfflinePlayback: Bool = false

    private var timeObserverToken: Any?
    private var itemStatusObserver: NSKeyValueObservation?
    private var timeControlStatusObserver: NSKeyValueObservation?
    private var pipActiveCancellable: AnyCancellable?
    private var bufferingDebounceTask: Task<Void, Never>?
    private var subtitleLoadTask: Task<Void, Never>?
    private var cachedLegibleGroup: AVMediaSelectionGroup?
    private var cachedPipSubtitleOption: AVMediaSelectionOption?
    private var userPaused: Bool = false
    private var pendingResumeTime: TimeInterval? = nil
    private var lastSavedTime: TimeInterval = 0

    public init(
        streamUrl: String,
        title: String,
        contentId: String,
        contentType: String,
        slug: String? = nil,
        posterUrl: String? = nil,
        backdropUrl: String? = nil,
        availableSubtitles: [SubtitleTrack] = [],
        resolvedOrigin: String? = nil
    ) {
        self.streamUrl = streamUrl
        self.title = title
        self.contentId = contentId
        self.contentType = contentType
        self.slug = slug
        self.posterUrl = posterUrl
        self.backdropUrl = backdropUrl
        self.availableSubtitles = availableSubtitles
        self.resolvedOrigin = resolvedOrigin
    }

    public func setupPlayer(forceRestartProxy: Bool = false) {
        cleanup()
        playbackError = nil
        isBuffering = true

        if forceRestartProxy {
            _ = LocalHlsServer.shared.restart()
        }

        #if os(iOS)
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback, options: [])
        try? AVAudioSession.sharedInstance().setActive(true)
        #endif

        let playbackUrl: URL?
        let trimmedUrl = streamUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        let isOffline = trimmedUrl.hasPrefix("file://")
            || trimmedUrl.hasPrefix("/")
            || trimmedUrl.contains("/offline/")
        self.isOfflinePlayback = isOffline

        if isOffline {
            playbackUrl = LocalHlsServer.shared.offlineUrl(for: contentId)
        } else if trimmedUrl.contains("127.0.0.1:") {
            playbackUrl = URL(string: trimmedUrl)
        } else if trimmedUrl.hasPrefix("http://") || trimmedUrl.hasPrefix("https://") {
            playbackUrl = LocalHlsServer.shared.proxyUrl(for: trimmedUrl)
        } else {
            playbackUrl = URL(string: trimmedUrl)
        }

        guard let finalUrl = playbackUrl else {
            playbackError = "URL streaming tidak valid"
            isBuffering = false
            return
        }

        let asset: AVURLAsset
        if isOffline {
            asset = AVURLAsset(url: finalUrl)
        } else {
            let activeOrigin: String
            if let customOrigin = resolvedOrigin?.trimmingCharacters(in: .whitespacesAndNewlines), !customOrigin.isEmpty {
                activeOrigin = customOrigin.hasSuffix("/") ? String(customOrigin.dropLast()) : customOrigin
            } else {
                activeOrigin = ApiClient.shared.getOrigin()
            }
            LocalHlsServer.shared.setPlaybackOrigin(activeOrigin)

            let headers: [String: String] = [
                "User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36",
                "Referer": "\(activeOrigin)/",
                "Origin": activeOrigin
            ]
            asset = AVURLAsset(url: finalUrl, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
        }

        let savedHistory = WatchHistoryStore.shared.getItem(contentId: contentId)
        if let hist = savedHistory {
            if hist.durationMs > 0 {
                self.duration = Double(hist.durationMs) / 1000.0
            }
            if hist.positionMs > 5000 {
                let startSec = Double(hist.positionMs) / 1000.0
                self.pendingResumeTime = startSec
                self.currentTime = startSec
                self.lastSavedTime = startSec
            } else {
                self.pendingResumeTime = nil
            }
        } else {
            self.pendingResumeTime = nil
        }

        if self.duration <= 0,
           let dl = DownloadStore.shared.getItem(contentId: contentId),
           dl.durationSec > 0 {
            self.duration = Double(dl.durationSec)
        }

        let item = AVPlayerItem(asset: asset)
        if isOffline {
            item.preferredForwardBufferDuration = 15.0
        }
        let avPlayer = AVPlayer(playerItem: item)
        avPlayer.automaticallyWaitsToMinimizeStalling = !isOffline
        avPlayer.appliesMediaSelectionCriteriaAutomatically = false
        avPlayer.volume = volume
        avPlayer.isMuted = isMuted
        self.userPaused = false
        self.isPlaying = false
        self.player = avPlayer

        itemStatusObserver = item.observe(\.status, options: [.new]) { [weak self] currentItem, _ in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                switch currentItem.status {
                case .readyToPlay:
                    self.playbackError = nil
                    self.bufferingDebounceTask?.cancel()
                    self.bufferingDebounceTask = nil
                    self.isBuffering = false
                    self.updateDuration(from: currentItem)

                    if let resumeSec = self.pendingResumeTime {
                        self.pendingResumeTime = nil
                        let target = CMTime(seconds: resumeSec, preferredTimescale: 600)
                        self.player?.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
                            Task { @MainActor [weak self] in
                                guard let self, !self.userPaused else { return }
                                self.startPlayback()
                            }
                        }
                    } else if !self.userPaused {
                        self.startPlayback()
                    }
                    await self.loadAndSyncPipSubtitleSelection()
                case .failed:
                    self.bufferingDebounceTask?.cancel()
                    self.bufferingDebounceTask = nil
                    self.isBuffering = false
                    let errMsg = currentItem.error?.localizedDescription ?? "Gagal memuat video"
                    if let errorLog = currentItem.errorLog()?.events.last,
                       let comment = errorLog.errorComment, !comment.isEmpty {
                        print("[PlayerViewModel] AVPlayer errorLog: domain=\(errorLog.errorDomain) code=\(errorLog.errorStatusCode) comment=\(comment)")
                    }
                    print("[PlayerViewModel] item playback failed: \(errMsg)")
                    self.playbackError = errMsg
                    let failedContentId = self.contentId
                    Task {
                        await PlaybackResolutionCache.shared.invalidate(contentId: failedContentId)
                    }
                default:
                    break
                }
            }
        }

        timeControlStatusObserver = avPlayer.observe(\.timeControlStatus, options: [.new]) { [weak self] playerInstance, _ in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                let status = playerInstance.timeControlStatus
                self.isPlaying = (status == .playing)

                if status == .waitingToPlayAtSpecifiedRate {
                    if self.isOfflinePlayback {
                        self.bufferingDebounceTask?.cancel()
                        self.bufferingDebounceTask = Task { @MainActor [weak self] in
                            try? await Task.sleep(nanoseconds: 350_000_000)
                            guard !Task.isCancelled, let self else { return }
                            if self.player?.timeControlStatus == .waitingToPlayAtSpecifiedRate {
                                self.isBuffering = true
                            }
                        }
                    } else {
                        self.isBuffering = true
                    }
                } else {
                    self.bufferingDebounceTask?.cancel()
                    self.bufferingDebounceTask = nil
                    self.isBuffering = false
                }
            }
        }

        PipManager.shared.onWillStartPip = { [weak self] in
            self?.applyPipSubtitleSelectionImmediately(isPipActive: true)
        }
        PipManager.shared.onDidStopPip = { [weak self] in
            self?.applyPipSubtitleSelectionImmediately(isPipActive: false)
        }

        pipActiveCancellable = PipManager.shared.$isPipActive
            .removeDuplicates()
            .sink { [weak self] active in
                Task { @MainActor [weak self] in
                    await self?.syncPipSubtitleSelection(isPipActive: active)
                }
            }

        let interval = CMTime(seconds: 0.25, preferredTimescale: 600)
        timeObserverToken = avPlayer.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                let sec = CMTimeGetSeconds(time)
                guard !sec.isNaN else { return }
                if self.pendingResumeTime == nil {
                    self.currentTime = sec
                }

                if let currentItem = self.player?.currentItem {
                    self.updateDuration(from: currentItem)
                }

                if self.pendingResumeTime == nil && abs(sec - self.lastSavedTime) >= 5.0 {
                    self.lastSavedTime = sec
                    self.saveHistoryProgress(currentSec: sec)
                }
            }
        }

        let prefLang = LocaleHelper.getPreferredLanguage()
        if let prefSub = availableSubtitles.first(where: { $0.lang.lowercased() == prefLang }) ?? availableSubtitles.first {
            selectedSubtitle = prefSub
            loadSubtitle(prefSub)
        }

        if pendingResumeTime == nil {
            avPlayer.play()
        }
    }

    private func startPlayback() {
        guard let player = player else { return }
        if isOfflinePlayback {
            player.playImmediately(atRate: 1.0)
        } else {
            player.play()
        }
    }

    private func updateDuration(from item: AVPlayerItem) {
        let dSec = CMTimeGetSeconds(item.duration)
        if dSec.isFinite && dSec > 0 {
            self.duration = dSec
            return
        }
        if let range = item.seekableTimeRanges.last?.timeRangeValue {
            let endSec = CMTimeGetSeconds(CMTimeRangeGetEnd(range))
            if endSec.isFinite && endSec > 0 {
                self.duration = endSec
            }
        }
    }

    public func seek(to targetTime: TimeInterval) {
        pendingResumeTime = nil
        let cmTime = CMTime(seconds: targetTime, preferredTimescale: 600)
        player?.seek(to: cmTime, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, !self.userPaused else { return }
                if self.player?.timeControlStatus != .playing {
                    self.startPlayback()
                }
            }
        }
        currentTime = targetTime
        lastSavedTime = targetTime
        saveHistoryProgress(currentSec: targetTime)
    }

    public func togglePlay() {
        let actuallyPlaying = (player?.timeControlStatus == .playing) || ((player?.rate ?? 0) > 0 && !userPaused && player?.timeControlStatus != .paused)
        if actuallyPlaying {
            userPaused = true
            player?.pause()
            isPlaying = false
        } else {
            userPaused = false
            startPlayback()
            isPlaying = (player?.timeControlStatus == .playing) || ((player?.rate ?? 0) > 0)
        }
    }

    public func setVolume(_ newVolume: Float) {
        let clamped = min(max(newVolume, 0.0), 1.0)
        volume = clamped
        if clamped > 0 && isMuted {
            isMuted = false
            player?.isMuted = false
        }
        player?.volume = clamped
    }

    public func adjustVolume(delta: Float) {
        setVolume(volume + delta)
    }

    public func toggleMute() {
        isMuted.toggle()
        player?.isMuted = isMuted
    }

    public func selectAndLoadSubtitle(_ sub: SubtitleTrack?) {
        if let sub, !availableSubtitles.contains(where: { $0.id == sub.id }) {
            availableSubtitles.append(sub)
        }
        selectedSubtitle = sub
        loadSubtitle(sub)
    }

    public func loadSubtitle(_ sub: SubtitleTrack?) {
        subtitleLoadTask?.cancel()
        subtitleLoadTask = nil

        guard let sub = sub, !sub.path.isEmpty else {
            self.cues = []
            LocalHlsServer.shared.clearActivePipSubtitle()
            Task { @MainActor [weak self] in
                await self?.syncPipSubtitleSelection(isPipActive: PipManager.shared.isPipActive)
            }
            return
        }

        subtitleLoadTask = Task {
            do {
                let subData: Data
                if sub.path.hasPrefix("http://") || sub.path.hasPrefix("https://") {
                    subData = try await fetchRemoteSubtitleData(urlString: sub.path)
                } else {
                    let cleanPath = sub.path.replacingOccurrences(of: "file://", with: "")
                    subData = try Data(contentsOf: URL(fileURLWithPath: cleanPath))
                }

                guard !Task.isCancelled else { return }

                if let text = ZipSubtitleExtractor.extractSubtitleText(from: subData) {
                    let parsedCues = SubtitleParser.parse(content: text)
                    let vtt = SubtitleParser.formatAsWebVTT(cues: parsedCues)
                    guard !Task.isCancelled else { return }
                    LocalHlsServer.shared.setActivePipSubtitle(vttContent: vtt)
                    await MainActor.run {
                        self.cues = parsedCues
                    }
                    await self.syncPipSubtitleSelection(isPipActive: PipManager.shared.isPipActive)
                }
            } catch is CancellationError {
                // Superseded by newer subtitle selection
            } catch {
                print("Failed to load subtitle: \(error)")
            }
        }
    }

    private func fetchRemoteSubtitleData(urlString: String) async throws -> Data {
        let primaryUrlString = SubdlClient.stripApiKey(from: urlString)
        guard let primaryUrl = URL(string: primaryUrlString) else {
            throw URLError(.badURL)
        }

        var request = URLRequest(url: primaryUrl)

        #if os(macOS)
            let userAgent = "Mozilla/5.0 (Macintosh; Idlix-macOS)"
        #else
            let userAgent = "Mozilla/5.0 (iPhone; Idlix-iOS)"
        #endif

        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        let (data, response) = try await ApiClient.shared.session.data(for: request)

            if primaryUrlString != urlString, let originalUrl = URL(string: urlString) {
                var fallbackReq = URLRequest(url: originalUrl)
                fallbackReq.setValue(subUserAgent, forHTTPHeaderField: "User-Agent")
                let (fallbackData, fallbackResp) = try await ApiClient.shared.session.data(for: fallbackReq)
                if let fbHttp = fallbackResp as? HTTPURLResponse, (200...299).contains(fbHttp.statusCode) {
                    return fallbackData
                }
            }
            throw NSError(
                domain: "PlayerViewModel",
                code: httpResp.statusCode,
                userInfo: [NSLocalizedDescriptionKey: "Gagal mengunduh subtitle (HTTP \(httpResp.statusCode))"]
            )
        }

        return data
    }

    private func loadAndSyncPipSubtitleSelection() async {
        guard let item = player?.currentItem else { return }
        if let group = try? await item.asset.loadMediaSelectionGroup(for: .legible) {
            self.cachedLegibleGroup = group
            self.cachedPipSubtitleOption = group.options.first {
                $0.displayName == LocalHlsServer.pipSubtitleTrackName
            } ?? group.options.first
        }
        await syncPipSubtitleSelection(isPipActive: PipManager.shared.isPipActive)
    }

    private func applyPipSubtitleSelectionImmediately(isPipActive: Bool) {
        guard let item = player?.currentItem else { return }
        if let group = cachedLegibleGroup {
            if isPipActive && !cues.isEmpty, let option = cachedPipSubtitleOption {
                item.textStyleRules = buildPipTextStyleRules()
                item.select(option, in: group)
            } else {
                item.select(nil, in: group)
            }
        } else {
            Task { @MainActor [weak self] in
                await self?.syncPipSubtitleSelection(isPipActive: isPipActive)
            }
        }
    }

    private func syncPipSubtitleSelection(isPipActive: Bool) async {
        guard let item = player?.currentItem else { return }

        if cachedLegibleGroup == nil {
            if let group = try? await item.asset.loadMediaSelectionGroup(for: .legible) {
                self.cachedLegibleGroup = group
                self.cachedPipSubtitleOption = group.options.first {
                    $0.displayName == LocalHlsServer.pipSubtitleTrackName
                } ?? group.options.first
            }
        }

        guard let group = cachedLegibleGroup else { return }

        if isPipActive && !cues.isEmpty, let option = cachedPipSubtitleOption {
            item.textStyleRules = buildPipTextStyleRules()
            item.select(option, in: group)
        } else {
            item.select(nil, in: group)
        }
    }

    private func buildPipTextStyleRules() -> [AVTextStyleRule] {
        let appearance = PlayerAppearanceStore.shared.appearance
        let textArgb = argbComponents(appearance.subtitleTextColor)
        let boxArgb = argbComponents(appearance.subtitleBoxColor)

        let relativeSize: Int
        switch appearance.subtitleSize {
        case .small: relativeSize = 80
        case .medium: relativeSize = 100
        case .large: relativeSize = 125
        case .extraLarge: relativeSize = 150
        }

        var attrs: [String: Any] = [
            kCMTextMarkupAttribute_ForegroundColorARGB as String: textArgb,
            kCMTextMarkupAttribute_RelativeFontSize as String: relativeSize
        ]
        if boxArgb[0] > 0.01 {
            attrs[kCMTextMarkupAttribute_BackgroundColorARGB as String] = boxArgb
        }

        if let rule = AVTextStyleRule(textMarkupAttributes: attrs) {
            return [rule]
        }
        return []
    }

    private func argbComponents(_ argb: UInt32) -> [CGFloat] {
        let a = CGFloat((argb >> 24) & 0xFF) / 255.0
        let r = CGFloat((argb >> 16) & 0xFF) / 255.0
        let g = CGFloat((argb >> 8) & 0xFF) / 255.0
        let b = CGFloat(argb & 0xFF) / 255.0
        return [a, r, g, b]
    }

    private func saveHistoryProgress(currentSec: TimeInterval) {
        let posMs = Int64(currentSec * 1000)
        var durMs = Int64(duration * 1000)

        if durMs <= 0 {
            if let existing = WatchHistoryStore.shared.getItem(contentId: contentId), existing.durationMs > 0 {
                durMs = existing.durationMs
            } else if let dl = DownloadStore.shared.getItem(contentId: contentId), dl.durationSec > 0 {
                durMs = dl.durationSec * 1000
            }
        }

        let item = WatchHistoryItem(
            contentId: contentId,
            contentType: contentType,
            title: title,
            posterUrl: posterUrl,
            backdropUrl: backdropUrl,
            slug: slug,
            positionMs: posMs,
            durationMs: durMs
        )
        WatchHistoryStore.shared.save(item: item)
    }

    public func cleanup() {
        if player != nil && currentTime > 5.0 {
            if let currentItem = player?.currentItem {
                updateDuration(from: currentItem)
            }
            saveHistoryProgress(currentSec: currentTime)
        }

        pendingResumeTime = nil
        bufferingDebounceTask?.cancel()
        bufferingDebounceTask = nil
        subtitleLoadTask?.cancel()
        subtitleLoadTask = nil
        pipActiveCancellable?.cancel()
        pipActiveCancellable = nil
        PipManager.shared.onWillStartPip = nil
        PipManager.shared.onDidStopPip = nil
        cachedLegibleGroup = nil
        cachedPipSubtitleOption = nil
        LocalHlsServer.shared.clearActivePipSubtitle()

        if let token = timeObserverToken {
            player?.removeTimeObserver(token)
            timeObserverToken = nil
        }
        itemStatusObserver?.invalidate()
        itemStatusObserver = nil
        timeControlStatusObserver?.invalidate()
        timeControlStatusObserver = nil

        player?.pause()
        player = nil
    }
}
