import SwiftUI
import AVKit

public struct PlayerView: View {
    @StateObject private var viewModel: PlayerViewModel
    @ObservedObject private var appearanceStore = PlayerAppearanceStore.shared
    @ObservedObject private var authStore = AuthSessionStore.shared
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

            // Custom Subtitle Overlay
            SubtitleOverlayView(currentTime: viewModel.currentTime, cues: viewModel.cues)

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

            // Touch HUD & Gestures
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

private struct VideoPlayerWrapper: UIViewControllerRepresentable {
    let player: AVPlayer
    let backgroundColorARGB: UInt32

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = player
        controller.showsPlaybackControls = false
        controller.videoGravity = .resizeAspect
        applyBackground(to: controller)

        if let layer = findPlayerLayer(in: controller.view.layer) {
            PipManager.shared.setup(with: layer)
        }

        return controller
    }

    func updateUIViewController(_ uiViewController: AVPlayerViewController, context: Context) {
        uiViewController.player = player
        applyBackground(to: uiViewController)
    }

    private func applyBackground(to controller: AVPlayerViewController) {
        let uiColor = UIColor(argb: backgroundColorARGB)
        controller.view.backgroundColor = uiColor
        controller.contentOverlayView?.backgroundColor = .clear
        if let layer = findPlayerLayer(in: controller.view.layer) {
            layer.backgroundColor = uiColor.cgColor
        }
    }

    private func findPlayerLayer(in layer: CALayer) -> AVPlayerLayer? {
        if let playerLayer = layer as? AVPlayerLayer {
            return playerLayer
        }
        for sublayer in layer.sublayers ?? [] {
            if let found = findPlayerLayer(in: sublayer) {
                return found
            }
        }
        return nil
    }
}
