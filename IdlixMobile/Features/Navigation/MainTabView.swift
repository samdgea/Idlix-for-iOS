import SwiftUI

public struct MainTabView: View {
    @State private var selectedTab = 0

    public init() {}

    public var body: some View {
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
    }
}
