import SwiftUI
import AVKit

public struct PlayerView: View {
    @StateObject private var viewModel: PlayerViewModel
    @ObservedObject private var appearanceStore = PlayerAppearanceStore.shared
    @ObservedObject private var authStore = AuthSessionStore.shared
    @ObservedObject private var pipManager = PipManager.shared
    @State private var isShowingPositionEditor = false
    @State private var isShowingAccountSheet = false

    public let onDismiss: () -> Void

    public init(
        streamUrl: String,
        title: String,
        contentId: String,
        contentType: String,
        slug: String? = nil,
        posterUrl: String? = nil,
        backdropUrl: String? = nil,
        availableSubtitles: [SubtitleTrack] = [],
        resolvedOrigin: String? = nil,
        onDismiss: @escaping () -> Void
    ) {
        _viewModel = StateObject(wrappedValue: PlayerViewModel(
            streamUrl: streamUrl,
            title: title,
            contentId: contentId,
            contentType: contentType,
            slug: slug,
            posterUrl: posterUrl,
            backdropUrl: backdropUrl,
            availableSubtitles: availableSubtitles,
            resolvedOrigin: resolvedOrigin
        ))
        self.onDismiss = onDismiss
    }

    public var body: some View {
        let playerBgArgb = appearanceStore.appearance.backgroundColor
        let playerBgColor = Color(argb: playerBgArgb)

        ZStack {
            playerBgColor.ignoresSafeArea()

            if let player = viewModel.player {
                VideoPlayerWrapper(player: player, backgroundColorARGB: playerBgArgb)
                    .background(playerBgColor)
                    .ignoresSafeArea(edges: viewModel.isFullscreen ? .all : [])
            }

            // Custom Subtitle Overlay (hidden in PiP since AVFoundation renders native WebVTT subtitles)
            if !pipManager.isPipActive {
                SubtitleOverlayView(currentTime: viewModel.currentTime, cues: viewModel.cues)
            }

            // Buffering Indicator
            if viewModel.isBuffering && viewModel.playbackError == nil {
                ProgressView()
                    .progressViewStyle(CircularProgressViewStyle(tint: .yellow))
                    .scaleEffect(1.6)
            }

            // Error Overlay
            if let error = viewModel.playbackError {
                Color.black.opacity(0.88).ignoresSafeArea()

                VStack(spacing: 16) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 48))
                        .foregroundColor(.yellow)

                    Text(L10n.failedToPlay)
                        .font(.headline)
                        .foregroundColor(.white)

                    Text(error)
                        .font(.subheadline)
                        .foregroundColor(.white.opacity(0.7))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)

                    HStack(spacing: 16) {
                        Button {
                            viewModel.setupPlayer(forceRestartProxy: true)
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "arrow.clockwise")
                                Text(L10n.tryAgain)
                            }
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(.black)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 10)
                            .background(Color.yellow)
                            .cornerRadius(8)
                        }

                        Button {
                            viewModel.cleanup()
                            onDismiss()
                        } label: {
                            Text(L10n.close)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 18)
                                .padding(.vertical, 10)
                                .background(Color(white: 0.2))
                                .cornerRadius(8)
                        }
                    }
                    .padding(.top, 8)

                    if !authStore.isAuthenticated {
                        Button {
                            isShowingAccountSheet = true
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "person.crop.circle.badge.plus")
                                Text(L10n.accountSignInQuickAction)
                            }
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(.green)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 9)
                            .background(Color.green.opacity(0.16))
                            .cornerRadius(8)
                        }
                    }
                }
                .padding()
            }

            // Touch HUD & Gestures (hidden while playback error overlay is shown)
            if viewModel.playbackError == nil {
                PlayerControlsView(
                    title: viewModel.title,
                    isPlaying: $viewModel.isPlaying,
                    currentTime: viewModel.currentTime,
                    duration: viewModel.duration,
                    isFullscreen: $viewModel.isFullscreen,
                    onSeek: { target in
                        viewModel.seek(to: target)
                    },
                    onTogglePlay: {
                        viewModel.togglePlay()
                    },
                    onToggleFullscreen: {
                        withAnimation {
                            viewModel.isFullscreen.toggle()
                        }
                    },
                    onOpenSubtitlePicker: {
                        viewModel.isShowingSubtitlePicker = true
                    },
                    onDismiss: {
                        viewModel.cleanup()
                        onDismiss()
                    }
                )
            }
        }
        .sheet(isPresented: $viewModel.isShowingSubtitlePicker) {
            SubtitlePickerSheet(
                availableSubtitles: viewModel.availableSubtitles,
                selectedSubtitle: viewModel.selectedSubtitle,
                contentTitle: viewModel.title,
                contentType: viewModel.contentType,
                onSelect: { sub in
                    viewModel.selectAndLoadSubtitle(sub)
                },
                onOpenPositionEditor: {
                    viewModel.isShowingSubtitlePicker = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                        isShowingPositionEditor = true
                    }
                }
            )
        }
        .fullScreenCover(isPresented: $isShowingPositionEditor) {
            NavigationStack {
                SubtitlePositionEditorView(restoreOrientationOnDisappear: false)
            }
        }
        .onChange(of: isShowingPositionEditor) { _, showing in
            if !showing {
                AppDelegate.setOrientation(viewModel.isFullscreen ? .landscape : .allButUpsideDown)
            }
        }
        .onChange(of: viewModel.isFullscreen) { _, fullscreen in
            AppDelegate.setOrientation(fullscreen ? .landscape : .portrait)
        }
        .sheet(isPresented: $isShowingAccountSheet) {
            NavigationStack {
                AccountView(presentedInSheet: true)
            }
        }
        .onAppear {
            viewModel.setupPlayer()
        }
        .onDisappear {
            viewModel.cleanup()
            AppDelegate.restoreDefaultOrientation(preferPortrait: true)
        }
    }
}

private final class PlayerLayerUIView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }

    var playerLayer: AVPlayerLayer {
        layer as! AVPlayerLayer
    }
}

private struct VideoPlayerWrapper: UIViewRepresentable {
    let player: AVPlayer
    let backgroundColorARGB: UInt32

    func makeUIView(context: Context) -> PlayerLayerUIView {
        let view = PlayerLayerUIView()
        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspect
        applyBackground(to: view)
        PipManager.shared.setup(with: view.playerLayer)
        return view
    }

    func updateUIView(_ uiView: PlayerLayerUIView, context: Context) {
        if uiView.playerLayer.player !== player {
            uiView.playerLayer.player = player
            PipManager.shared.setup(with: uiView.playerLayer)
        }
        applyBackground(to: uiView)
    }

    private func applyBackground(to view: PlayerLayerUIView) {
        let uiColor = UIColor(argb: backgroundColorARGB)
        view.backgroundColor = uiColor
        view.playerLayer.backgroundColor = uiColor.cgColor
    }
}

public struct DirectPlaybackSession: Identifiable {
    public let id = UUID()
    public let streamUrl: String
    public let title: String
    public let contentId: String
    public let contentType: String
    public let slug: String?
    public let posterUrl: String?
    public let backdropUrl: String?
    public let availableSubtitles: [SubtitleTrack]
    public let resolvedOrigin: String?
}

@MainActor
public final class DirectPlaybackLauncher: ObservableObject {
    @Published public var isResolving: Bool = false
    @Published public var resolvingTitle: String = ""
    @Published public var resolvingBackdropUrl: String? = nil
    @Published public var streamPhase: SecureStreamPhase = .connecting
    @Published public var verificationChallenge: PlaybackVerificationChallenge? = nil
    @Published public var errorMessage: String? = nil
    @Published public var activeSession: DirectPlaybackSession? = nil

    private let repository = IdlixRepository.shared
    private var resolveTask: Task<ResolvedPlayback, Error>?
    private var verificationContinuation: CheckedContinuation<String?, Never>?
    private var lastVerificationDismissedAt: Date?
    private var maxObservedCountdown: Int = 15

    public init() {}

    deinit {
        resolveTask?.cancel()
        if let continuation = verificationContinuation {
            verificationContinuation = nil
            continuation.resume(returning: nil)
        }
    }

    public func play(historyItem item: WatchHistoryItem) {
        cancel()
        errorMessage = nil

        let isSeries = item.isSeriesContent
        let fallbackSlug = isSeries ? nil : item.slug

        if let offline = DownloadStore.shared.findPlayableOffline(contentId: item.contentId, slug: fallbackSlug),
           let offlineUrl = LocalHlsServer.shared.offlineUrl(for: offline.contentId)?.absoluteString {
            activeSession = DirectPlaybackSession(
                streamUrl: offlineUrl,
                title: offline.title,
                contentId: offline.contentId,
                contentType: item.contentType,
                slug: item.slug ?? offline.slug,
                posterUrl: item.posterUrl ?? offline.posterUrl,
                backdropUrl: item.backdropUrl ?? offline.backdropUrl,
                availableSubtitles: offline.resolvedSubtitles,
                resolvedOrigin: nil
            )
            return
        }

        let resolveType = isSeries ? "episode" : "movie"
        resolvingTitle = item.title
        resolvingBackdropUrl = item.backdropUrl ?? item.posterUrl
        isResolving = true
        maxObservedCountdown = 15
        streamPhase = .connecting

        let currentUserId = AuthSessionStore.shared.currentUserId
        let task = Task<ResolvedPlayback, Error> { [repository] in
            try await repository.resolveStream(
                contentType: resolveType,
                contentId: item.contentId,
                contentTitle: item.title,
                userId: currentUserId,
                onCountdown: { [weak self] seconds in
                    Task { @MainActor [weak self] in
                        guard let self, self.isResolving else { return }
                        if seconds > 0 {
                            if seconds > self.maxObservedCountdown {
                                self.maxObservedCountdown = max(seconds, 1)
                            }
                            self.streamPhase = .countdown(remaining: seconds, total: self.maxObservedCountdown)
                        } else if self.streamPhase != .verifying {
                            self.streamPhase = .claiming
                        }
                    }
                },
                onVerificationRequired: { [weak self] challenge in
                    guard let self else { return nil }
                    return await self.requestVerification(challenge)
                }
            )
        }
        resolveTask = task

        Task {
            do {
                let playback = try await task.value
                self.resolveTask = nil

                if let dismissedAt = self.lastVerificationDismissedAt {
                    let elapsed = Date().timeIntervalSince(dismissedAt)
                    if elapsed < 0.40 {
                        let waitNs = UInt64((0.40 - elapsed) * 1_000_000_000)
                        try? await Task.sleep(nanoseconds: waitNs)
                    }
                    self.lastVerificationDismissedAt = nil
                }

                self.activeSession = DirectPlaybackSession(
                    streamUrl: playback.hlsMasterUrl,
                    title: playback.title.isEmpty ? item.title : playback.title,
                    contentId: item.contentId,
                    contentType: item.contentType,
                    slug: item.slug,
                    posterUrl: item.posterUrl,
                    backdropUrl: item.backdropUrl,
                    availableSubtitles: playback.subtitles,
                    resolvedOrigin: playback.resolvedOrigin
                )
                try? await Task.sleep(nanoseconds: 350_000_000)
                self.clearResolvingOverlay()
            } catch is CancellationError {
                self.resolveTask = nil
                self.clearResolvingOverlay()
            } catch {
                self.resolveTask = nil
                self.clearResolvingOverlay()
                self.errorMessage = error.localizedDescription
            }
        }
    }

    public func completeVerification(token: String?) {
        if verificationChallenge != nil {
            lastVerificationDismissedAt = Date()
        }
        verificationChallenge = nil
        if let continuation = verificationContinuation {
            verificationContinuation = nil
            continuation.resume(returning: token)
        }
        if token != nil && isResolving {
            streamPhase = .claiming
        }
    }

    public func cancel() {
        resolveTask?.cancel()
        resolveTask = nil
        completeVerification(token: nil)
        clearResolvingOverlay()
    }

    public func clearResolvingOverlay() {
        var tx = Transaction()
        tx.disablesAnimations = true
        withTransaction(tx) {
            isResolving = false
            streamPhase = .connecting
        }
    }

    private func requestVerification(_ challenge: PlaybackVerificationChallenge) async -> String? {
        if let previous = verificationContinuation {
            verificationContinuation = nil
            previous.resume(returning: nil)
        }
        streamPhase = .verifying
        return await withCheckedContinuation { continuation in
            self.verificationContinuation = continuation
            self.verificationChallenge = challenge
        }
    }
}

public struct DirectPlaybackPresenterModifier: ViewModifier {
    @ObservedObject var launcher: DirectPlaybackLauncher

    public func body(content: Content) -> some View {
        content
            .overlay {
                ZStack {
                    if launcher.isResolving {
                        SecureStreamLoadingView(
                            title: launcher.resolvingTitle,
                            backdropUrl: launcher.resolvingBackdropUrl,
                            phase: launcher.streamPhase,
                            onCancel: {
                                launcher.cancel()
                            }
                        )
                        .transition(.opacity)
                    }
                }
                .animation(.easeInOut(duration: 0.2), value: launcher.isResolving)
            }
            .sheet(
                item: $launcher.verificationChallenge,
                onDismiss: {
                    launcher.completeVerification(token: nil)
                }
            ) { challenge in
                TurnstileVerificationSheet(challenge: challenge) { token in
                    launcher.completeVerification(token: token)
                }
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
            }
            .fullScreenCover(item: $launcher.activeSession) { session in
                PlayerView(
                    streamUrl: session.streamUrl,
                    title: session.title,
                    contentId: session.contentId,
                    contentType: session.contentType,
                    slug: session.slug,
                    posterUrl: session.posterUrl,
                    backdropUrl: session.backdropUrl,
                    availableSubtitles: session.availableSubtitles,
                    resolvedOrigin: session.resolvedOrigin,
                    onDismiss: {
                        launcher.activeSession = nil
                        launcher.clearResolvingOverlay()
                    }
                )
            }
            .alert(
                L10n.failedToPlay,
                isPresented: Binding(
                    get: { launcher.errorMessage != nil },
                    set: { if !$0 { launcher.errorMessage = nil } }
                )
            ) {
                Button(L10n.close, role: .cancel) {
                    launcher.errorMessage = nil
                }
            } message: {
                Text(launcher.errorMessage ?? "")
            }
    }
}

public extension View {
    func directPlaybackPresenter(launcher: DirectPlaybackLauncher) -> some View {
        modifier(DirectPlaybackPresenterModifier(launcher: launcher))
    }
}
