import SwiftUI
import AVKit
import AVFoundation
import Combine
import MediaToolbox
import os

public enum VolumeBoostPreset: Float, CaseIterable, Identifiable, Sendable {
    case normal = 1.0
    case boost115 = 1.15
    case boost125 = 1.25
    case boost135 = 1.35
    case boost150 = 1.5

    public var id: Float { rawValue }

    public var percent: Int {
        Int((rawValue * 100).rounded())
    }

    public var shortLabel: String {
        "\(percent)%"
    }

    public var menuLabel: String {
        switch self {
        case .normal: return L10n.volumeBoostNormal
        case .boost150: return L10n.volumeBoostMax
        default: return "\(percent)%"
        }
    }
}

/// Real-time PCM audio gain booster (100%–150%) using MTAudioProcessingTap with soft-knee limiting.
public final class AudioVolumeBooster {
    private struct TapState {
        var gain: Float = 1.0
        var isFloat32: Bool = true
        var isSignedInt16: Bool = false
    }

    private final class TapStorage {
        let state = OSAllocatedUnfairLock(initialState: TapState())
    }

    private let storage = TapStorage()
    private weak var attachedItem: AVPlayerItem?
    private var attachedTrackID: CMPersistentTrackID?

    public init() {}

    public func setGain(_ gain: Float) {
        let clamped = min(max(gain, 1.0), PlayerViewModel.maxVolume)
        storage.state.withLock { $0.gain = clamped }
    }

    public var currentGain: Float {
        storage.state.withLock { $0.gain }
    }

    public var isAttached: Bool {
        attachedItem != nil && attachedTrackID != nil
    }

    /// Applies linear gain with a soft-knee limiter above 0.85 so peaks never harsh-clip.
    public static func applyGain(_ sample: Float, gain: Float) -> Float {
        guard gain > 1.0001 else { return sample }
        let amplified = sample * gain
        let threshold: Float = 0.85
        let absVal = abs(amplified)
        if absVal <= threshold {
            return amplified
        }
        let headroom: Float = 1.0 - threshold
        let limited = threshold + headroom * tanhf((absVal - threshold) / headroom)
        return amplified >= 0 ? min(limited, 1.0) : max(-limited, -1.0)
    }

    @MainActor
    public func attachIfNeeded(to item: AVPlayerItem) async {
        let candidateTrack: AVAssetTrack?
        if let itemTrack = item.tracks.compactMap(\.assetTrack).first(where: { $0.mediaType == .audio }) {
            candidateTrack = itemTrack
        } else {
            candidateTrack = try? await item.asset.loadTracks(withMediaType: .audio).first
        }

        guard let audioTrack = candidateTrack else { return }
        if attachedItem === item && attachedTrackID == audioTrack.trackID && item.audioMix != nil {
            return
        }

        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: Unmanaged.passRetained(storage).toOpaque(),
            init: { _, clientInfo, tapStorageOut in
                tapStorageOut.pointee = clientInfo
            },
            finalize: { tap in
                let rawStorage = MTAudioProcessingTapGetStorage(tap)
                Unmanaged<TapStorage>.fromOpaque(rawStorage).release()
            },
            prepare: { tap, _, processingFormat in
                let rawStorage = MTAudioProcessingTapGetStorage(tap)
                let box = Unmanaged<TapStorage>.fromOpaque(rawStorage).takeUnretainedValue()
                let asbd = processingFormat.pointee
                let isLinearPCM = asbd.mFormatID == kAudioFormatLinearPCM
                let isFloat = isLinearPCM && (asbd.mFormatFlags & kAudioFormatFlagIsFloat) != 0 && asbd.mBitsPerChannel == 32
                let isInt16 = isLinearPCM && (asbd.mFormatFlags & kAudioFormatFlagIsSignedInteger) != 0 && asbd.mBitsPerChannel == 16
                box.state.withLock {
                    $0.isFloat32 = isFloat
                    $0.isSignedInt16 = isInt16
                }
            },
            unprepare: { _ in },
            process: { tap, numberFrames, _, bufferListInOut, numberFramesOut, flagsOut in
                let status = MTAudioProcessingTapGetSourceAudio(
                    tap,
                    numberFrames,
                    bufferListInOut,
                    flagsOut,
                    nil,
                    numberFramesOut
                )
                guard status == noErr else { return }

                let rawStorage = MTAudioProcessingTapGetStorage(tap)
                let box = Unmanaged<TapStorage>.fromOpaque(rawStorage).takeUnretainedValue()
                let snapshot = box.state.withLock { $0 }
                guard snapshot.gain > 1.0001 else { return }

                let buffers = UnsafeMutableAudioBufferListPointer(bufferListInOut)
                if snapshot.isFloat32 {
                    for buffer in buffers {
                        guard let data = buffer.mData else { continue }
                        let count = Int(buffer.mDataByteSize) / MemoryLayout<Float>.size
                        let samples = data.bindMemory(to: Float.self, capacity: count)
                        for i in 0..<count {
                            samples[i] = AudioVolumeBooster.applyGain(samples[i], gain: snapshot.gain)
                        }
                    }
                } else if snapshot.isSignedInt16 {
                    let scale = Float(Int16.max)
                    for buffer in buffers {
                        guard let data = buffer.mData else { continue }
                        let count = Int(buffer.mDataByteSize) / MemoryLayout<Int16>.size
                        let samples = data.bindMemory(to: Int16.self, capacity: count)
                        for i in 0..<count {
                            let normalized = Float(samples[i]) / scale
                            let boosted = AudioVolumeBooster.applyGain(normalized, gain: snapshot.gain)
                            let clampedInt = max(Float(Int16.min), min(Float(Int16.max), (boosted * scale).rounded()))
                            samples[i] = Int16(clampedInt)
                        }
                    }
                }
            }
        )

        var tapOut: MTAudioProcessingTap?
        let status = MTAudioProcessingTapCreate(
            kCFAllocatorDefault,
            &callbacks,
            kMTAudioProcessingTapCreationFlag_PreEffects,
            &tapOut
        )

        guard status == noErr, let tap = tapOut else {
            return
        }

        let inputParams = AVMutableAudioMixInputParameters(track: audioTrack)
        inputParams.audioTapProcessor = tap
        let audioMix = AVMutableAudioMix()
        audioMix.inputParameters = [inputParams]

        item.audioMix = audioMix
        attachedItem = item
        attachedTrackID = audioTrack.trackID
    }

    @MainActor
    public func detach() {
        attachedItem?.audioMix = nil
        attachedItem = nil
        attachedTrackID = nil
        setGain(1.0)
    }
}

public enum PlaybackSpeed: Float, CaseIterable, Identifiable, Sendable {
    case slow = 0.5
    case normal = 1.0
    case fast = 2.0

    public var id: Float { rawValue }

    public var shortLabel: String {
        switch self {
        case .slow: return "0.5x"
        case .normal: return "1x"
        case .fast: return "2x"
        }
    }

    public var menuLabel: String {
        switch self {
        case .slow: return L10n.playbackSpeedSlow
        case .normal: return L10n.playbackSpeedNormal
        case .fast: return L10n.playbackSpeedFast
        }
    }

    public func stepped(by delta: Int) -> PlaybackSpeed {
        let all = Self.allCases
        guard let idx = all.firstIndex(of: self) else { return self }
        let next = min(max(idx + delta, 0), all.count - 1)
        return all[next]
    }
}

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
    public nonisolated static let maxVolume: Float = 1.5

    @Published public var volume: Float = 1.0
    @Published public var isMuted: Bool = false
    @Published public private(set) var playbackSpeed: PlaybackSpeed = .normal
    public private(set) var isOfflinePlayback: Bool = false

    public var isVolumeBoosted: Bool {
        volume > 1.001
    }

    private var timeObserverToken: Any?
    private var itemStatusObserver: NSKeyValueObservation?
    private var itemTracksObserver: NSKeyValueObservation?
    private var timeControlStatusObserver: NSKeyValueObservation?
    private var pipActiveCancellable: AnyCancellable?
    private var bufferingDebounceTask: Task<Void, Never>?
    private var subtitleLoadTask: Task<Void, Never>?
    private var audioBoostAttachTask: Task<Void, Never>?
    private let audioBooster = AudioVolumeBooster()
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
            if trimmedUrl.hasPrefix("file://"), let fileUrl = URL(string: trimmedUrl), FileManager.default.fileExists(atPath: fileUrl.path) {
                playbackUrl = fileUrl
            } else if trimmedUrl.hasPrefix("/"), FileManager.default.fileExists(atPath: trimmedUrl) {
                playbackUrl = URL(fileURLWithPath: trimmedUrl)
            } else if let exportedUrl = DownloadStore.shared.getItem(contentId: contentId)?.exportedFileURL {
                playbackUrl = exportedUrl
            } else {
                playbackUrl = LocalHlsServer.shared.offlineUrl(for: contentId)
            }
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
        item.audioTimePitchAlgorithm = .timeDomain
        if isOffline {
            item.preferredForwardBufferDuration = 15.0
        }
        let avPlayer = AVPlayer(playerItem: item)
        avPlayer.defaultRate = playbackSpeed.rawValue
        avPlayer.automaticallyWaitsToMinimizeStalling = !isOffline
        avPlayer.appliesMediaSelectionCriteriaAutomatically = false
        avPlayer.volume = min(volume, 1.0)
        avPlayer.isMuted = isMuted
        audioBooster.setGain(volume > 1.0 ? volume : 1.0)
        self.userPaused = false
        self.isPlaying = false
        self.player = avPlayer

        itemTracksObserver = item.observe(\.tracks, options: [.new]) { [weak self] currentItem, _ in
            Task { @MainActor [weak self] in
                guard let self, self.volume > 1.001 else { return }
                await self.audioBooster.attachIfNeeded(to: currentItem)
            }
        }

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
                    if self.volume > 1.001 {
                        await self.audioBooster.attachIfNeeded(to: currentItem)
                    }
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
            player.playImmediately(atRate: playbackSpeed.rawValue)
        } else {
            player.play()
        }
    }

    public func setPlaybackSpeed(_ speed: PlaybackSpeed) {
        playbackSpeed = speed
        guard let player else { return }
        player.defaultRate = speed.rawValue
        if player.rate != 0 {
            player.rate = speed.rawValue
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
        let clamped = min(max(newVolume, 0.0), Self.maxVolume)
        volume = clamped
        if clamped > 0 && isMuted {
            isMuted = false
            player?.isMuted = false
        }
        player?.volume = min(clamped, 1.0)
        audioBooster.setGain(clamped > 1.0 ? clamped : 1.0)

        if clamped > 1.001, let item = player?.currentItem, !audioBooster.isAttached {
            audioBoostAttachTask?.cancel()
            audioBoostAttachTask = Task { @MainActor [weak self] in
                guard let self else { return }
                await self.audioBooster.attachIfNeeded(to: item)
            }
        }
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

        if let httpResp = response as? HTTPURLResponse, !(200...299).contains(httpResp.statusCode) {
            if primaryUrlString != urlString, let originalUrl = URL(string: urlString) {
                var fallbackReq = URLRequest(url: originalUrl)
                fallbackReq.setValue(userAgent, forHTTPHeaderField: "User-Agent")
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
        audioBoostAttachTask?.cancel()
        audioBoostAttachTask = nil
        audioBooster.detach()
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
        itemTracksObserver?.invalidate()
        itemTracksObserver = nil
        timeControlStatusObserver?.invalidate()
        timeControlStatusObserver = nil

        player?.pause()
        player = nil
    }
}
