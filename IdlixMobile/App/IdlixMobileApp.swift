import SwiftUI
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

@main
struct IdlixMobileApp: App {
    #if os(iOS)
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    #elseif os(macOS)
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    #endif

    @Environment(\.scenePhase) private var scenePhase
    @State private var didEnterBackground = false

    init() {
        #if os(iOS)
        // Configure dark navigation bar and tab bar appearance
        let navBarAppearance = UINavigationBarAppearance()
        navBarAppearance.configureWithOpaqueBackground()
        navBarAppearance.backgroundColor = UIColor(white: 0.05, alpha: 1.0)
        navBarAppearance.titleTextAttributes = [.foregroundColor: UIColor.white]
        navBarAppearance.largeTitleTextAttributes = [.foregroundColor: UIColor.white]

        UINavigationBar.appearance().standardAppearance = navBarAppearance
        UINavigationBar.appearance().scrollEdgeAppearance = navBarAppearance
        UINavigationBar.appearance().compactAppearance = navBarAppearance

        let tabBarAppearance = UITabBarAppearance()
        tabBarAppearance.configureWithOpaqueBackground()
        tabBarAppearance.backgroundColor = UIColor(white: 0.05, alpha: 1.0)

        UITabBar.appearance().standardAppearance = tabBarAppearance
        UITabBar.appearance().scrollEdgeAppearance = tabBarAppearance
        #endif

        // Pre-warm local HLS reverse proxy server
        _ = LocalHlsServer.shared.start()
    }

    var body: some Scene {
        WindowGroup {
            MainTabView()
                .preferredColorScheme(.dark)
                #if os(macOS)
                .frame(minWidth: 960, minHeight: 620)
                #endif
                .task {
                    DownloadManager.shared.exportPendingLegacyDownloads()
                    await AuthRepository.shared.bootstrapSession()
                }
                .onChange(of: scenePhase) { _, newPhase in
                    switch newPhase {
                    case .background:
                        didEnterBackground = true
                    case .active:
                        if didEnterBackground {
                            didEnterBackground = false
                            _ = LocalHlsServer.shared.restart()
                            Task {
                                await PlaybackResolutionCache.shared.pruneExpired()
                                await AuthRepository.shared.refreshSessionIfNeededOnForeground()
                            }
                        }
                    default:
                        break
                    }
                }
        }
        #if os(macOS)
        .defaultSize(width: 1240, height: 800)
        .windowToolbarStyle(.unified)
        #endif

        #if os(macOS)
        Settings {
            NavigationStack {
                SettingsView()
            }
            .preferredColorScheme(.dark)
            .frame(minWidth: 620, idealWidth: 680, minHeight: 640, idealHeight: 740)
        }
        #endif
    }
}
