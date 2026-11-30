import AVKit
import Combine

@MainActor
public final class PipManager: NSObject, ObservableObject, AVPictureInPictureControllerDelegate {
    public static let shared = PipManager()

    @Published public var isPipPossible: Bool = false
    @Published public var isPipActive: Bool = false
    public var onWillStartPip: (() -> Void)?
    public var onDidStopPip: (() -> Void)?

    private var pipController: AVPictureInPictureController?
    private var possibleObservation: NSKeyValueObservation?

    public override init() {
        super.init()
        setupAudioSession()
    }

    private func setupAudioSession() {
        #if os(iOS)
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {
            print("Failed to set audio session for PiP: \(error)")
        }
        #endif
    }

    public func setup(with playerLayer: AVPlayerLayer) {
        guard AVPictureInPictureController.isPictureInPictureSupported() else {
            isPipPossible = false
            return
        }

        possibleObservation?.invalidate()
        possibleObservation = nil

        let controller = AVPictureInPictureController(playerLayer: playerLayer)
        controller?.delegate = self
        #if os(iOS)
        controller?.canStartPictureInPictureAutomaticallyFromInline = true
        #endif
        pipController = controller
        isPipPossible = controller?.isPictureInPicturePossible ?? false

        possibleObservation = controller?.observe(\.isPictureInPicturePossible, options: [.new]) { [weak self] ctrl, _ in
            let possible = ctrl.isPictureInPicturePossible
            Task { @MainActor [weak self] in
                self?.isPipPossible = possible
            }
        }
    }

    public func togglePip() {
        guard let controller = pipController else { return }
        if controller.isPictureInPictureActive {
            controller.stopPictureInPicture()
        } else {
            controller.startPictureInPicture()
        }
    }

    // MARK: - Delegate
    nonisolated public func pictureInPictureControllerWillStartPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                self.isPipActive = true
                self.onWillStartPip?()
            }
        } else {
            Task { @MainActor in
                self.isPipActive = true
                self.onWillStartPip?()
            }
        }
    }

    nonisolated public func pictureInPictureControllerDidStopPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                self.isPipActive = false
                self.onDidStopPip?()
            }
        } else {
            Task { @MainActor in
                self.isPipActive = false
                self.onDidStopPip?()
            }
        }
    }

    nonisolated public func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController, failedToStartPictureInPictureWithError error: Error) {
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                self.isPipActive = false
                self.onDidStopPip?()
            }
        } else {
            Task { @MainActor in
                self.isPipActive = false
                self.onDidStopPip?()
            }
        }
    }
}
