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

    private var timeObserverToken: Any?
    private var itemStatusObserver: NSKeyValueObservation?
    private var timeControlStatusObserver: NSKeyValueObservation?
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

        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback, options: [])
        try? AVAudioSession.sharedInstance().setActive(true)

        let playbackUrl: URL?
        let trimmedUrl = streamUrl.trimmingCharacters(in: .whitespacesAndNewlines)

        if trimmedUrl.hasPrefix("file://") || trimmedUrl.hasPrefix("/") {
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

        let asset = AVURLAsset(url: finalUrl, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
        let item = AVPlayerItem(asset: asset)
        let avPlayer = AVPlayer(playerItem: item)
        avPlayer.automaticallyWaitsToMinimizeStalling = true
        self.player = avPlayer

        itemStatusObserver = item.observe(\.status, options: [.new]) { [weak self] currentItem, _ in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                switch currentItem.status {
                case .readyToPlay:
                    self.playbackError = nil
                    self.isBuffering = false
                case .failed:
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
                self.isBuffering = (playerInstance.timeControlStatus == .waitingToPlayAtSpecifiedRate)
                self.isPlaying = (playerInstance.timeControlStatus == .playing)
            }
        }

        let savedHistory = WatchHistoryStore.shared.getItem(contentId: contentId)
        if let hist = savedHistory, hist.positionMs > 5000 {
            let startSec = Double(hist.positionMs) / 1000.0
            avPlayer.seek(to: CMTime(seconds: startSec, preferredTimescale: 600))
        }

        let interval = CMTime(seconds: 0.25, preferredTimescale: 600)
        timeObserverToken = avPlayer.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                let sec = CMTimeGetSeconds(time)
                guard !sec.isNaN else { return }
                self.currentTime = sec

                if let itemDuration = self.player?.currentItem?.duration {
                    let dSec = CMTimeGetSeconds(itemDuration)
                    if !dSec.isNaN && dSec > 0 {
                        self.duration = dSec
                    }
                }

                if abs(sec - self.lastSavedTime) >= 5.0 {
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

        avPlayer.play()
        isPlaying = true
    }

    public func seek(to targetTime: TimeInterval) {
        let cmTime = CMTime(seconds: targetTime, preferredTimescale: 600)
        player?.seek(to: cmTime, toleranceBefore: .zero, toleranceAfter: .zero)
        currentTime = targetTime
        saveHistoryProgress(currentSec: targetTime)
    }

    public func togglePlay() {
        if isPlaying {
            player?.pause()
            isPlaying = false
        } else {
            player?.play()
            isPlaying = true
        }
    }

    public func selectAndLoadSubtitle(_ sub: SubtitleTrack?) {
        if let sub, !availableSubtitles.contains(where: { $0.id == sub.id }) {
            availableSubtitles.append(sub)
        }
        selectedSubtitle = sub
        loadSubtitle(sub)
    }

    public func loadSubtitle(_ sub: SubtitleTrack?) {
        guard let sub = sub, !sub.path.isEmpty else {
            self.cues = []
            return
        }

        Task {
            do {
                let subData: Data
                if sub.path.hasPrefix("http://") || sub.path.hasPrefix("https://") {
                    guard let url = URL(string: sub.path) else { return }
                    var request = URLRequest(url: url)
                    request.setValue("Mozilla/5.0 (iPhone; Idlix-iOS)", forHTTPHeaderField: "User-Agent")
                    let (data, _) = try await ApiClient.shared.session.data(for: request)
                    subData = data
                } else {
                    let cleanPath = sub.path.replacingOccurrences(of: "file://", with: "")
                    subData = try Data(contentsOf: URL(fileURLWithPath: cleanPath))
                }

                if let text = ZipSubtitleExtractor.extractSubtitleText(from: subData) {
                    let parsedCues = SubtitleParser.parse(content: text)
                    await MainActor.run {
                        self.cues = parsedCues
                    }
                }
            } catch {
                print("Failed to load subtitle: \(error)")
            }
        }
    }

    private func saveHistoryProgress(currentSec: TimeInterval) {
        let posMs = Int64(currentSec * 1000)
        let durMs = Int64(duration * 1000)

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
