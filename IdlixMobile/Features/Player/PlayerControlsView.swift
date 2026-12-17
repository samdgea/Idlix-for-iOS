import SwiftUI
import AVFoundation
#if os(iOS)
import UIKit
#endif

public struct PlayerControlsView: View {
    public let title: String
    @Binding public var isPlaying: Bool
    public let currentTime: TimeInterval
    public let duration: TimeInterval
    @Binding public var isFullscreen: Bool
    public let volume: Float
    public let isMuted: Bool
    public let onVolumeChange: ((Float) -> Void)?
    public let onToggleMute: (() -> Void)?
    public let onSeek: (TimeInterval) -> Void
    public let onTogglePlay: () -> Void
    public let onToggleFullscreen: () -> Void
    public let onOpenSubtitlePicker: () -> Void
    public let playbackSpeed: PlaybackSpeed
    public let onSelectSpeed: ((PlaybackSpeed) -> Void)?
    public let onDismiss: () -> Void

    @State private var isShowingControls = true
    @State private var hideTimer: Task<Void, Never>?
    @State private var isDraggingSlider = false
    @State private var sliderValue: Double = 0

    // Gestures HUD feedback
    @State private var seekFeedbackText: String?
    @State private var volumeFeedback: Double?
    @State private var volumeDragStart: Float?
    @State private var brightnessFeedback: Double?

    public init(
        title: String,
        isPlaying: Binding<Bool>,
        currentTime: TimeInterval,
        duration: TimeInterval,
        isFullscreen: Binding<Bool>,
        volume: Float = 1.0,
        isMuted: Bool = false,
        onVolumeChange: ((Float) -> Void)? = nil,
        onToggleMute: (() -> Void)? = nil,
        onSeek: @escaping (TimeInterval) -> Void,
        onTogglePlay: @escaping () -> Void,
        onToggleFullscreen: @escaping () -> Void,
        onOpenSubtitlePicker: @escaping () -> Void,
        playbackSpeed: PlaybackSpeed = .normal,
        onSelectSpeed: ((PlaybackSpeed) -> Void)? = nil,
        onDismiss: @escaping () -> Void
    ) {
        self.title = title
        self._isPlaying = isPlaying
        self.currentTime = currentTime
        self.duration = duration
        self._isFullscreen = isFullscreen
        self.volume = volume
        self.isMuted = isMuted
        self.onVolumeChange = onVolumeChange
        self.onToggleMute = onToggleMute
        self.onSeek = onSeek
        self.onTogglePlay = onTogglePlay
        self.onToggleFullscreen = onToggleFullscreen
        self.onOpenSubtitlePicker = onOpenSubtitlePicker
        self.playbackSpeed = playbackSpeed
        self.onSelectSpeed = onSelectSpeed
        self.onDismiss = onDismiss
    }

    public var body: some View {
        ZStack {
            #if os(iOS)
            // Background tap to toggle HUD & double tap seek
            GeometryReader { geo in
                HStack(spacing: 0) {
                    // Left half (Double tap -10s, vertical drag brightness)
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) {
                            triggerDoubleTapSeek(delta: -10)
                        }
                        .gesture(
                            DragGesture(minimumDistance: 15)
                                .onChanged { value in
                                    handleBrightnessDrag(translationY: value.translation.height)
                                }
                                .onEnded { _ in
                                    withAnimation { brightnessFeedback = nil }
                                }
                        )

                    // Right half (Double tap +10s, vertical drag volume)
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) {
                            triggerDoubleTapSeek(delta: 10)
                        }
                        .gesture(
                            DragGesture(minimumDistance: 15)
                                .onChanged { value in
                                    handleVolumeDrag(translationY: value.translation.height)
                                }
                                .onEnded { _ in
                                    volumeDragStart = nil
                                    withAnimation { volumeFeedback = nil }
                                }
                        )
                }
            }
            .onTapGesture(count: 1) {
                toggleControls()
            }
            #elseif os(macOS)
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture(count: 2) {
                    onToggleFullscreen()
                    revealControlsTemporarily()
                }
                .onTapGesture(count: 1) {
                    onTogglePlay()
                    revealControlsTemporarily()
                }
            #endif

            // Controls Overlay
            if isShowingControls {
                Color.black.opacity(0.4)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)

                VStack {
                    // Top Bar
                    HStack {
                        Button(action: onDismiss) {
                            Image(systemName: "chevron.left")
                                .font(.title3.weight(.bold))
                                .foregroundColor(.white)
                                .padding(10)
                                .background(Circle().fill(Color.black.opacity(0.5)))
                        }
                        .macPlainButtonStyle()
                        #if os(macOS)
                        .help("Close Player (Esc)")
                        #endif

                        Text(title)
                            .font(.headline)
                            .foregroundColor(.white)
                            .lineLimit(1)
                            .padding(.leading, 8)

                        Spacer()

                        Button(action: {
                            PipManager.shared.togglePip()
                        }) {
                            Image(systemName: "pip.enter")
                                .font(.title3)
                                .foregroundColor(.white)
                                .padding(10)
                                .background(Circle().fill(Color.black.opacity(0.5)))
                        }
                        .macPlainButtonStyle()
                        #if os(macOS)
                        .help("Picture in Picture (P)")
                        #endif

                        if let onVolumeChange {
                            volumeBoostMenu(onChange: onVolumeChange)
                        }

                        if let onSelectSpeed {
                            speedMenu(onSelect: onSelectSpeed)
                        }

                        Button(action: onOpenSubtitlePicker) {
                            Image(systemName: "captions.bubble.fill")
                                .font(.title3)
                                .foregroundColor(.white)
                                .padding(10)
                                .background(Circle().fill(Color.black.opacity(0.5)))
                        }
                        .macPlainButtonStyle()
                        #if os(macOS)
                        .help("Subtitles & Appearance (C)")
                        #endif
                    }
                    .padding(.horizontal)
                    .padding(.top, isFullscreen ? 16 : 8)

                    Spacer()

                    // Center Seek & Play/Pause Controls
                    HStack(spacing: 48) {
                        Button(action: { onSeek(max(0, currentTime - 10)); resetTimer() }) {
                            VStack(spacing: 4) {
                                Image(systemName: "gobackward.10")
                                    .font(.system(size: 34, weight: .semibold))
                                    .foregroundColor(.white)
                            }
                        }
                        .macPlainButtonStyle()

                        Button(action: { onTogglePlay(); resetTimer() }) {
                            Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 44, weight: .bold))
                                .foregroundColor(.white)
                                .frame(width: 72, height: 72)
                                .background(Circle().fill(Color.yellow.opacity(0.9)))
                        }
                        .macPlainButtonStyle()

                        Button(action: { onSeek(min(duration, currentTime + 10)); resetTimer() }) {
                            VStack(spacing: 4) {
                                Image(systemName: "goforward.10")
                                    .font(.system(size: 34, weight: .semibold))
                                    .foregroundColor(.white)
                            }
                        }
                        .macPlainButtonStyle()
                    }

                    Spacer()

                    // Bottom Bar (Progress slider & time labels)
                    VStack(spacing: 4) {
                        Slider(
                            value: Binding(
                                get: { isDraggingSlider ? sliderValue : currentTime },
                                set: { sliderValue = $0 }
                            ),
                            in: 0...max(duration, 1),
                            onEditingChanged: { editing in
                                isDraggingSlider = editing
                                if !editing {
                                    onSeek(sliderValue)
                                    resetTimer()
                                }
                            }
                        )
                        .accentColor(.yellow)

                        HStack {
                            Text(formatTime(currentTime))
                                .font(.caption.monospacedDigit())
                                .foregroundColor(.white)

                            #if os(macOS)
                            if let onVolumeChange {
                                HStack(spacing: 6) {
                                    Button(action: {
                                        onToggleMute?()
                                        resetTimer()
                                    }) {
                                        Image(systemName: volumeIconName)
                                            .font(.subheadline)
                                            .foregroundColor(isVolumeBoosted ? .orange : .white)
                                            .frame(width: 22)
                                    }
                                    .buttonStyle(.plain)
                                    .help("Mute / Unmute (M)")

                                    Slider(
                                        value: Binding(
                                            get: { Double(isMuted ? 0 : volume) },
                                            set: {
                                                onVolumeChange(Float($0))
                                                resetTimer()
                                            }
                                        ),
                                        in: 0...Double(PlayerViewModel.maxVolume)
                                    )
                                    .accentColor(isVolumeBoosted ? .orange : .yellow)
                                    .frame(width: 110)

                                    Text("\(isMuted ? 0 : Int((volume * 100).rounded()))%")
                                        .font(.caption2.weight(isVolumeBoosted ? .bold : .regular).monospacedDigit())
                                        .foregroundColor(isVolumeBoosted ? .orange : .white.opacity(0.85))
                                        .frame(minWidth: 34, alignment: .leading)
                                }
                                .padding(.leading, 14)
                            }
                            #endif

                            Spacer()

                            Text(formatTime(duration))
                                .font(.caption.monospacedDigit())
                                .foregroundColor(.white.opacity(0.8))

                            Button(action: {
                                onToggleFullscreen()
                                resetTimer()
                            }) {
                                Image(systemName: isFullscreen ? "arrow.down.right.and.arrow.up.left" : "viewfinder")
                                    .font(.title3)
                                    .foregroundColor(.white)
                                    .padding(8)
                                    .contentShape(Rectangle())
                            }
                            .macPlainButtonStyle()
                            #if os(macOS)
                            .help(isFullscreen ? "Exit Fullscreen (Esc / F)" : "Toggle Fullscreen (F)")
                            #endif
                            .padding(.leading, 4)
                        }
                    }
                    .padding(.horizontal)
                    .padding(.bottom, isFullscreen ? 24 : 12)
                }
                .transition(.opacity)
            }

            // Seek Feedback Indicator
            if let seekText = seekFeedbackText {
                VStack(spacing: 8) {
                    Image(systemName: seekText.contains("+") ? "forward.fill" : "backward.fill")
                        .font(.title)
                    Text(seekText)
                        .font(.headline.bold())
                }
                .foregroundColor(.white)
                .padding(20)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color.black.opacity(0.75)))
                .transition(.scale)
            }

            // Brightness / Volume HUD
            if let bri = brightnessFeedback {
                FeedbackHUD(icon: "sun.max.fill", value: bri, total: 1.0, label: nil, tint: .yellow)
            }
            if let vol = volumeFeedback {
                let boosted = vol > 1.001
                FeedbackHUD(
                    icon: vol <= 0.01 ? "speaker.slash.fill" : (boosted ? "speaker.plus.fill" : "speaker.wave.3.fill"),
                    value: vol,
                    total: Double(PlayerViewModel.maxVolume),
                    label: "\(Int((vol * 100).rounded()))%",
                    tint: boosted ? .orange : .yellow
                )
            }
        }
        #if os(macOS)
        .onContinuousHover { phase in
            switch phase {
            case .active:
                revealControlsTemporarily()
            case .ended:
                if isPlaying {
                    resetTimer()
                }
            }
        }
        #endif
        .onAppear {
            resetTimer()
        }
        .onChange(of: isPlaying) { _, playing in
            if !playing {
                hideTimer?.cancel()
                withAnimation(.easeInOut(duration: 0.2)) {
                    isShowingControls = true
                }
            } else {
                resetTimer()
            }
        }
    }

    private var isVolumeBoosted: Bool {
        !isMuted && volume > 1.001
    }

    @ViewBuilder
    private func volumeBoostMenu(onChange: @escaping (Float) -> Void) -> some View {
        Menu {
            Section(L10n.volumeBoostTitle) {
                ForEach(VolumeBoostPreset.allCases) { preset in
                    Button {
                        onChange(preset.rawValue)
                        resetTimer()
                    } label: {
                        if !isMuted && abs(volume - preset.rawValue) < 0.025 {
                            Label(preset.menuLabel, systemImage: "checkmark")
                        } else {
                            Text(preset.menuLabel)
                        }
                    }
                }
            }
        } label: {
            Group {
                if isVolumeBoosted {
                    Text("\(Int((volume * 100).rounded()))%")
                        .font(.subheadline.weight(.bold).monospacedDigit())
                        .foregroundColor(.orange)
                        .frame(minWidth: 24, minHeight: 24)
                } else {
                    Image(systemName: "speaker.plus.fill")
                        .font(.title3)
                        .frame(width: 24, height: 24)
                }
            }
            .foregroundColor(.white)
            .padding(10)
            .background(Circle().fill(Color.black.opacity(0.5)))
            .contentShape(Circle())
        }
        .menuIndicator(.hidden)
        .simultaneousGesture(TapGesture().onEnded { hideTimer?.cancel() })
        .accessibilityLabel(L10n.volumeBoostTitle)
        #if os(macOS)
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("\(L10n.volumeBoostTitle) (100%–150%)")
        #endif
    }

    @ViewBuilder
    private func speedMenu(onSelect: @escaping (PlaybackSpeed) -> Void) -> some View {
        Menu {
            ForEach(PlaybackSpeed.allCases) { speed in
                Button {
                    onSelect(speed)
                    resetTimer()
                } label: {
                    if speed == playbackSpeed {
                        Label(speed.menuLabel, systemImage: "checkmark")
                    } else {
                        Text(speed.menuLabel)
                    }
                }
            }
        } label: {
            Group {
                if playbackSpeed == .normal {
                    Image(systemName: "gauge.with.dots.needle.33percent")
                        .font(.title3)
                        .frame(width: 24, height: 24)
                } else {
                    Text(playbackSpeed.shortLabel)
                        .font(.subheadline.weight(.bold).monospacedDigit())
                        .foregroundColor(.yellow)
                        .frame(minWidth: 24, minHeight: 24)
                }
            }
            .foregroundColor(.white)
            .padding(10)
            .background(Circle().fill(Color.black.opacity(0.5)))
            .contentShape(Circle())
        }
        .menuIndicator(.hidden)
        .simultaneousGesture(TapGesture().onEnded { hideTimer?.cancel() })
        .accessibilityLabel(L10n.playbackSpeedTitle)
        #if os(macOS)
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("\(L10n.playbackSpeedTitle) (< / >)")
        #endif
    }

    private var volumeIconName: String {
        if isMuted || volume <= 0.01 {
            return "speaker.slash.fill"
        } else if volume < 0.45 {
            return "speaker.wave.1.fill"
        } else if volume < 0.8 {
            return "speaker.wave.2.fill"
        } else {
            return "speaker.wave.3.fill"
        }
    }

    private func revealControlsTemporarily() {
        if !isShowingControls {
            withAnimation(.easeInOut(duration: 0.2)) {
                isShowingControls = true
            }
        }
        resetTimer()
    }

    private func toggleControls() {
        withAnimation(.easeInOut(duration: 0.2)) {
            isShowingControls.toggle()
        }
        if isShowingControls {
            resetTimer()
        }
    }

    private func resetTimer() {
        hideTimer?.cancel()
        guard isPlaying else { return }
        hideTimer = Task {
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            if !Task.isCancelled {
                await MainActor.run {
                    if self.isPlaying && !self.isDraggingSlider {
                        withAnimation(.easeInOut(duration: 0.25)) {
                            self.isShowingControls = false
                        }
                    }
                }
            }
        }
    }

    private func triggerDoubleTapSeek(delta: TimeInterval) {
        let newTime = min(max(currentTime + delta, 0), duration)
        onSeek(newTime)
        seekFeedbackText = delta > 0 ? "+\(Int(delta))s" : "\(Int(delta))s"

        Task {
            try? await Task.sleep(nanoseconds: 800_000_000)
            await MainActor.run {
                withAnimation { seekFeedbackText = nil }
            }
        }
    }

    #if os(iOS)
    private func handleBrightnessDrag(translationY: CGFloat) {
        guard let screen = (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.screen else { return }
        let currentBri = screen.brightness
        let delta = -translationY / 400.0
        let newBri = min(max(currentBri + delta, 0), 1)
        screen.brightness = newBri
        brightnessFeedback = Double(newBri)
    }

    private func handleVolumeDrag(translationY: CGFloat) {
        let baseVolume = volumeDragStart ?? (isMuted ? 0.0 : volume)
        if volumeDragStart == nil {
            volumeDragStart = baseVolume
        }
        let delta = Float(-translationY / 300.0) * PlayerViewModel.maxVolume
        let newVolume = min(max(baseVolume + delta, 0.0), PlayerViewModel.maxVolume)
        onVolumeChange?(newVolume)
        volumeFeedback = Double(newVolume)
    }
    #endif

    private func formatTime(_ seconds: TimeInterval) -> String {
        guard !seconds.isNaN && seconds >= 0 else { return "00:00" }
        let total = Int(seconds)
        let s = total % 60
        let m = (total / 60) % 60
        let h = total / 3600
        if h > 0 {
            return String(format: "%02d:%02d:%02d", h, m, s)
        } else {
            return String(format: "%02d:%02d", m, s)
        }
    }
}

private struct FeedbackHUD: View {
    let icon: String
    let value: Double
    var total: Double = 1.0
    var label: String? = nil
    var tint: Color = .yellow

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.title)
                .foregroundColor(tint == .orange ? .orange : .white)
            if let label {
                Text(label)
                    .font(.caption.weight(.bold).monospacedDigit())
                    .foregroundColor(tint == .orange ? .orange : .white)
            }
            ProgressView(value: min(max(value, 0), total), total: total)
                .progressViewStyle(LinearProgressViewStyle(tint: tint))
                .frame(width: 100)
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.black.opacity(0.8)))
    }
}
