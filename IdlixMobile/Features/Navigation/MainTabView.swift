import SwiftUI
#if os(macOS)
import AppKit
#endif

#if os(macOS)
private enum MacSidebarDestination: Hashable {
    case home
    case movies
    case series
    case search
    case library
    case account
    case settings
}
#endif

public struct MainTabView: View {
    #if os(iOS)
    @State private var selectedTab = 0
    #elseif os(macOS)
    @State private var selection: MacSidebarDestination? = .home
    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    @State private var savedColumnVisibility: NavigationSplitViewVisibility = .all
    @State private var isFullScreen = false
    @State private var hostedWindow: NSWindow?
    @ObservedObject private var authStore = AuthSessionStore.shared
    @ObservedObject private var overlayCoordinator = MacPlayerOverlayCoordinator.shared
    #endif

    public init() {}

    public var body: some View {
        #if os(iOS)
        TabView(selection: $selectedTab) {
            HomeView()
                .tabItem {
                    Label(L10n.tabHome, systemImage: "house.fill")
                }
                .tag(0)

            MoviesView()
                .tabItem {
                    Label(L10n.tabMovies, systemImage: "film")
                }
                .tag(1)

            SeriesView()
                .tabItem {
                    Label(L10n.tabSeries, systemImage: "tv")
                }
                .tag(2)

            SearchView()
                .tabItem {
                    Label(L10n.tabSearch, systemImage: "magnifyingglass")
                }
                .tag(3)

            LibraryView()
                .tabItem {
                    Label(L10n.tabLibrary, systemImage: "play.square.stack")
                }
                .tag(4)
        }
        .accentColor(.yellow)
        #elseif os(macOS)
        let shouldHideSidebarToggle = isFullScreen || overlayCoordinator.isPresenting

        MacWindowModalHost {
            NavigationSplitView(columnVisibility: $columnVisibility) {
                List(selection: $selection) {
                    VStack(alignment: .leading, spacing: 6) {
                        Image("idlix_logo")
                            .resizable()
                            .scaledToFit()
                            .frame(height: 28)
                    }
                    .padding(.vertical, 8)
                    .listRowSeparator(.hidden)

                    Section {
                        Label(L10n.tabHome, systemImage: "house.fill")
                            .tag(MacSidebarDestination.home)

                        Label(L10n.tabMovies, systemImage: "film")
                            .tag(MacSidebarDestination.movies)

                        Label(L10n.tabSeries, systemImage: "tv")
                            .tag(MacSidebarDestination.series)

                        Label(L10n.tabSearch, systemImage: "magnifyingglass")
                            .tag(MacSidebarDestination.search)

                        Label(L10n.tabLibrary, systemImage: "play.square.stack")
                            .tag(MacSidebarDestination.library)
                    }

                    Section {
                        HStack {
                            Label(
                                authStore.currentUser?.effectiveName ?? L10n.accountTitle,
                                systemImage: authStore.isAuthenticated ? "person.crop.circle.fill" : "person.crop.circle"
                            )
                            Spacer()
                            if authStore.isAuthenticated {
                                Circle()
                                    .fill(Color.green)
                                    .frame(width: 7, height: 7)
                            }
                        }
                        .tag(MacSidebarDestination.account)

                        Label(L10n.settingsTitle, systemImage: "gearshape")
                            .tag(MacSidebarDestination.settings)
                    }
                }
                .listStyle(.sidebar)
                .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 260)
                .toolbar(removing: shouldHideSidebarToggle ? .sidebarToggle : nil)
            } detail: {
                switch selection ?? .home {
                case .home:
                    HomeView()
                case .movies:
                    MoviesView()
                case .series:
                    SeriesView()
                case .search:
                    SearchView()
                case .library:
                    LibraryView()
                case .account:
                    NavigationStack {
                        AccountView()
                    }
                case .settings:
                    NavigationStack {
                        SettingsView()
                    }
                }
            }
            .accentColor(.yellow)
            .tint(.yellow)
        }
        .background(
            MacWindowObserver(
                onWindowResolved: { window in
                    if hostedWindow !== window {
                        hostedWindow = window
                    }
                    let fullScreen = window.styleMask.contains(.fullScreen)
                    if isFullScreen != fullScreen {
                        isFullScreen = fullScreen
                    }
                    syncMacWindowChrome(
                        for: window,
                        fullScreen: fullScreen,
                        presentingPlayer: overlayCoordinator.isPresenting
                    )
                },
                onFullScreenChange: { window, fullScreen in
                    hostedWindow = window
                    if isFullScreen != fullScreen {
                        isFullScreen = fullScreen
                    }
                    if fullScreen && !overlayCoordinator.isPresenting && columnVisibility == .detailOnly {
                        columnVisibility = .all
                    }
                    syncMacWindowChrome(
                        for: window,
                        fullScreen: fullScreen,
                        presentingPlayer: overlayCoordinator.isPresenting
                    )
                }
            )
        )
        .onChange(of: overlayCoordinator.isPresenting) { _, isPresenting in
            if isPresenting {
                savedColumnVisibility = columnVisibility
                columnVisibility = .detailOnly
            } else {
                columnVisibility = isFullScreen ? .all : savedColumnVisibility
            }
            syncMacWindowChrome(
                for: hostedWindow,
                fullScreen: isFullScreen,
                presentingPlayer: isPresenting
            )
        }
        #endif
    }

    #if os(macOS)
    private func syncMacWindowChrome(
        for window: NSWindow?,
        fullScreen: Bool,
        presentingPlayer: Bool
    ) {
        MacWindowHelper.syncWindowChrome(
            for: window,
            isFullScreen: fullScreen,
            isPlayerPresented: presentingPlayer
        )
        DispatchQueue.main.async {
            MacWindowHelper.syncWindowChrome(
                for: window ?? hostedWindow,
                isFullScreen: isFullScreen,
                isPlayerPresented: overlayCoordinator.isPresenting
            )
        }
    }
    #endif
}
