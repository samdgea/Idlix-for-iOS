#if os(iOS)
import UIKit

public final class AppDelegate: NSObject, UIApplicationDelegate {
    public static var orientationLock = UIInterfaceOrientationMask.allButUpsideDown
    private static var pendingUnlockWorkItem: DispatchWorkItem?

    public func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        return Self.orientationLock
    }

    @MainActor
    public static func setOrientation(_ mask: UIInterfaceOrientationMask) {
        pendingUnlockWorkItem?.cancel()
        pendingUnlockWorkItem = nil
        orientationLock = mask

        guard let scene = activeWindowScene() else { return }
        notifyOrientationUpdate(in: scene)
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { error in
            print("[AppDelegate] requestGeometryUpdate(\(mask.rawValue)) error: \(error.localizedDescription)")
        }
    }

    @MainActor
    public static func restoreDefaultOrientation(preferPortrait: Bool = false) {
        pendingUnlockWorkItem?.cancel()
        pendingUnlockWorkItem = nil

        guard let scene = activeWindowScene() else {
            orientationLock = .allButUpsideDown
            return
        }

        if preferPortrait && scene.effectiveGeometry.interfaceOrientation.isLandscape {
            setOrientation(.portrait)
            let workItem = DispatchWorkItem {
                Task { @MainActor in
                    guard orientationLock == .portrait else { return }
                    orientationLock = .allButUpsideDown
                    notifyOrientationUpdate(in: scene)
                }
            }
            pendingUnlockWorkItem = workItem
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: workItem)
        } else {
            setOrientation(.allButUpsideDown)
        }
    }

    @MainActor
    private static func activeWindowScene() -> UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
    }

    @MainActor
    private static func notifyOrientationUpdate(in scene: UIWindowScene) {
        for window in scene.windows {
            var controller = window.rootViewController
            while let current = controller {
                current.setNeedsUpdateOfSupportedInterfaceOrientations()
                controller = current.presentedViewController
            }
        }
    }
}
#elseif os(macOS)
import AppKit

public final class AppDelegate: NSObject, NSApplicationDelegate {
    public func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.appearance = NSAppearance(named: .darkAqua)
    }

    public func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}
#endif
