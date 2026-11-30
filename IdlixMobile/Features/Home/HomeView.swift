import SwiftUI

public struct HomeView: View {
    @StateObject private var viewModel = HomeViewModel()
    @StateObject private var playbackLauncher = DirectPlaybackLauncher()
    @ObservedObject private var historyStore = WatchHistoryStore.shared
    @ObservedObject private var authStore = AuthSessionStore.shared

    @State private var bannerIndex = 0

    public init() {}

    private var hasCatalogContent: Bool {
        !viewModel.heroBanners.isEmpty
            || !viewModel.trendingMovies.isEmpty
            || !viewModel.popularMovies.isEmpty
            || !viewModel.popularSeries.isEmpty
            || !viewModel.actionMovies.isEmpty
            || !viewModel.animationMovies.isEmpty
    }

    public var body: some View {
        NavigationStack {
            ZStack {
                Color(white: 0.05).ignoresSafeArea()

                if viewModel.isLoading && !hasCatalogContent {
                    VStack(spacing: 16) {
                        ProgressView()
                            .progressViewStyle(CircularProgressViewStyle(tint: .yellow))
                            .scaleEffect(1.25)
                        Text(L10n.loadingMovies)
                            .font(.subheadline)
                            .foregroundColor(.white.opacity(0.65))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if !viewModel.isLoading && !hasCatalogContent {
                    VStack(spacing: 16) {
                        Image(systemName: "wifi.exclamationmark")
                            .font(.system(size: 48))
                            .foregroundColor(.yellow)
                        Text(L10n.failedLoadMovies)
                            .font(.headline)
                            .foregroundColor(.white)
                        Text(viewModel.errorMessage ?? L10n.checkConnectionHint)
                            .font(.caption)
                            .foregroundColor(.white.opacity(0.6))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 32)

                        HStack(spacing: 12) {
                            Button(action: {
                                Task { await viewModel.loadData() }
                            }) {
                                HStack {
                                    Image(systemName: "arrow.clockwise")
                                    Text(L10n.tryAgain)
                                }
                                .font(.subheadline.bold())
                                .foregroundColor(.black)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)
                                .background(RoundedRectangle(cornerRadius: 8).fill(Color.yellow))
                            }
                            .macPlainButtonStyle()

                            NavigationLink(destination: SettingsView()) {
                                HStack {
                                    Image(systemName: "gearshape")
                                    Text(L10n.settings)
                                }
                                .font(.subheadline.bold())
                                .foregroundColor(.white)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)
                                .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.15)))
                            }
                            .macPlainButtonStyle()
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        VStack(spacing: 20) {
                            // Hero Banner Carousel
                            if !viewModel.heroBanners.isEmpty {
                                #if os(iOS)
                                TabView(selection: $bannerIndex) {
                                    ForEach(0..<viewModel.heroBanners.count, id: \.self) { idx in
                                        let movie = viewModel.heroBanners[idx]
                                        HeroBannerItem(movie: movie, bannerHeight: 400)
                                            .tag(idx)
                                    }
                                }
                                .tabViewStyle(.page(indexDisplayMode: .automatic))
                                .frame(height: 400)
                                #elseif os(macOS)
                                let safeIdx = min(max(bannerIndex, 0), viewModel.heroBanners.count - 1)
                                ZStack {
                                    HeroBannerItem(movie: viewModel.heroBanners[safeIdx], bannerHeight: 460)
                                        .id(viewModel.heroBanners[safeIdx].id)
                                        .transition(.opacity)

                                    if viewModel.heroBanners.count > 1 {
                                        HStack {
                                            Button {
                                                withAnimation(.easeInOut(duration: 0.25)) {
                                                    bannerIndex = (safeIdx - 1 + viewModel.heroBanners.count) % viewModel.heroBanners.count
                                                }
                                            } label: {
                                                Image(systemName: "chevron.left")
                                                    .font(.title3.bold())
                                                    .foregroundColor(.white)
                                                    .frame(width: 40, height: 40)
                                                    .background(Circle().fill(Color.black.opacity(0.55)))
                                            }
                                            .buttonStyle(.plain)

                                            Spacer()

                                            Button {
                                                withAnimation(.easeInOut(duration: 0.25)) {
                                                    bannerIndex = (safeIdx + 1) % viewModel.heroBanners.count
                                                }
                                            } label: {
                                                Image(systemName: "chevron.right")
                                                    .font(.title3.bold())
                                                    .foregroundColor(.white)
                                                    .frame(width: 40, height: 40)
                                                    .background(Circle().fill(Color.black.opacity(0.55)))
                                            }
                                            .buttonStyle(.plain)
                                        }
                                        .padding(.horizontal, 20)

                                        VStack {
                                            Spacer()
                                            HStack(spacing: 6) {
                                                ForEach(0..<viewModel.heroBanners.count, id: \.self) { idx in
                                                    Button {
                                                        withAnimation(.easeInOut(duration: 0.25)) {
                                                            bannerIndex = idx
                                                        }
                                                    } label: {
                                                        Capsule()
                                                            .fill(idx == safeIdx ? Color.yellow : Color.white.opacity(0.35))
                                                            .frame(width: idx == safeIdx ? 20 : 7, height: 7)
                                                    }
                                                    .buttonStyle(.plain)
                                                }
                                            }
                                            .padding(.bottom, 12)
                                        }
                                    }
                                }
                                .frame(height: 460)
                                #endif
                            }

                            // Continue Watching Section
                            if !historyStore.unfinishedItems.isEmpty {
                                VStack(alignment: .leading, spacing: 10) {
                                    Text(L10n.continueWatching)
                                        .font(.headline)
                                        .foregroundColor(.white)
                                        .padding(.horizontal)

                                    ScrollView(.horizontal, showsIndicators: false) {
                                        HStack(spacing: 12) {
                                            ForEach(historyStore.unfinishedItems) { item in
                                                Button {
                                                    playbackLauncher.play(historyItem: item)
                                                } label: {
                                                    ContinueWatchingCard(item: item)
                                                }
                                                .buttonStyle(.plain)
                                            }
                                        }
                                        .padding(.horizontal)
                                    }
                                }
                            }

                            // Swimlane: Trending Movies
                            if !viewModel.trendingMovies.isEmpty {
                                SwimlaneRow(title: L10n.trendingNow, items: viewModel.trendingMovies, contentType: "movie")
                            }

                            // Swimlane: Popular Movies
                            if !viewModel.popularMovies.isEmpty {
                                SwimlaneRow(title: L10n.popularMovies, items: viewModel.popularMovies, contentType: "movie")
                            }

                            // Swimlane: Popular TV Series
                            if !viewModel.popularSeries.isEmpty {
                                SeriesSwimlaneRow(title: L10n.popularSeries, items: viewModel.popularSeries)
                            }

                            // Swimlane: Action Movies
                            if !viewModel.actionMovies.isEmpty {
                                SwimlaneRow(title: L10n.actionAdventure, items: viewModel.actionMovies, contentType: "movie")
                            }

                            // Swimlane: Animation
                            if !viewModel.animationMovies.isEmpty {
                                SwimlaneRow(title: L10n.animationAnime, items: viewModel.animationMovies, contentType: "movie")
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.bottom, 24)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .refreshable {
                        await viewModel.loadData()
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .inlineNavigationBarTitleDisplayMode()
            .navigationBarToolbarVisibility(playbackLauncher.isResolving ? .hidden : .visible)
            .directPlaybackPresenter(launcher: playbackLauncher)
            .toolbar {
                #if os(iOS)
                ToolbarItem(placement: .navigationBarLeading) {
                    Image("idlix_logo")
                        .resizable()
                        .scaledToFit()
                        .frame(height: 26)
                }

                ToolbarItem(placement: .navigationBarTrailing) {
                    HStack(spacing: 14) {
                        NavigationLink(destination: AccountView()) {
                            Image(systemName: authStore.isAuthenticated ? "person.crop.circle.fill" : "person.crop.circle")
                                .font(.system(size: 19))
                                .foregroundColor(authStore.isAuthenticated ? .green : .white)
                        }

                        NavigationLink(destination: SettingsView()) {
                            Image(systemName: "gearshape")
                                .font(.system(size: 18))
                                .foregroundColor(.white)
                        }
                    }
                }
                #elseif os(macOS)
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        Task { await viewModel.loadData() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .help("Refresh")
                    .keyboardShortcut("r", modifiers: .command)
                }
                #endif
            }
            .task {
                if viewModel.trendingMovies.isEmpty {
                    await viewModel.loadData()
                }
            }
        }
    }
}

private struct HeroBannerItem: View {
    let movie: MovieItem
    let bannerHeight: CGFloat

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let height = proxy.size.height
            let img = movie.backdropUrl ?? movie.posterUrl

            ZStack(alignment: .bottom) {
                // Background Backdrop
                CachedAsyncImage(url: img) { image in
                    image
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: width, height: height)
                        .clipped()
                } placeholder: {
                    Rectangle()
                        .fill(Color(white: 0.12))
                        .frame(width: width, height: height)
                }
                .frame(width: width, height: height)
                .clipped()

                // Top subtle gradient
                VStack {
                    LinearGradient(
                        colors: [Color.black.opacity(0.7), Color.clear],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: 80)
                    Spacer()
                }

                // Bottom heavy dark gradient overlay
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.0),
                        .init(color: .clear, location: 0.45),
                        .init(color: Color(white: 0.05).opacity(0.85), location: 0.75),
                        .init(color: Color(white: 0.05), location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(width: width, height: height)

                // Movie Info & Actions (Centered matching Android Mobile)
                VStack(spacing: 8) {
                    Text(movie.title)
                        .font(.title2.bold())
                        .foregroundColor(.white)
                        .lineLimit(1)
                        .multilineTextAlignment(.center)
                        .shadow(radius: 4)

                    // Rating & Year & Genres
                    HStack(spacing: 8) {
                        if let rating = movie.rating, !rating.isEmpty, rating != "N/A" {
                            HStack(spacing: 2) {
                                Image(systemName: "star.fill")
                                    .font(.system(size: 10))
                                    .foregroundColor(.yellow)
                                Text(rating)
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundColor(.white)
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(RoundedRectangle(cornerRadius: 4).fill(Color.black.opacity(0.6)))
                        }

                        if let year = movie.year {
                            Text(year)
                                .font(.caption)
                                .foregroundColor(.white.opacity(0.85))
                        }

                        if let genres = movie.genres, !genres.isEmpty {
                            let genreNames = genres.prefix(2).map { $0.name }.joined(separator: " • ")
                            Text(genreNames)
                                .font(.caption2)
                                .foregroundColor(.white.opacity(0.75))
                                .lineLimit(1)
                        }
                    }

                    // Action Buttons: Putar & Detail
                    HStack(spacing: 12) {
                        NavigationLink(destination: DetailView(slug: movie.slug, contentType: "movie")) {
                            HStack(spacing: 6) {
                                Image(systemName: "play.fill")
                                    .font(.system(size: 13))
                                Text(L10n.play)
                                    .font(.subheadline.bold())
                            }
                            .foregroundColor(.white)
                            .padding(.horizontal, 22)
                            .padding(.vertical, 9)
                            .background(RoundedRectangle(cornerRadius: 8).fill(Color(red: 229/255, green: 9/255, blue: 20/255)))
                        }
                        .macPlainButtonStyle()

                        NavigationLink(destination: DetailView(slug: movie.slug, contentType: "movie")) {
                            HStack(spacing: 6) {
                                Image(systemName: "info.circle")
                                    .font(.system(size: 13))
                                Text(L10n.detail)
                                    .font(.subheadline.bold())
                            }
                            .foregroundColor(.white)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 9)
                            .background(
                                RoundedRectangle(cornerRadius: 8)
                                    .fill(Color.white.opacity(0.18))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8)
                                            .stroke(Color.white.opacity(0.35), lineWidth: 1)
                                    )
                            )
                        }
                        .macPlainButtonStyle()
                    }
                    .padding(.top, 4)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 38)
                .frame(width: width)
            }
            .frame(width: width, height: height)
            .clipped()
        }
        .frame(height: bannerHeight)
    }
}

private struct ContinueWatchingCard: View {
    let item: WatchHistoryItem

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .bottom) {
                CachedAsyncImage(url: item.resolvedThumbnail) { image in
                    image
                        .resizable()
                        .aspectRatio(16/9, contentMode: .fill)
                } placeholder: {
                    Rectangle().fill(Color(white: 0.15))
                }
                .frame(width: 180, height: 100)
                .cornerRadius(8)
                .clipped()

                // Progress Bar
                ProgressView(value: item.progressFraction, total: 1.0)
                    .progressViewStyle(LinearProgressViewStyle(tint: .yellow))
                    .frame(width: 180)
            }

            Text(item.title)
                .font(.caption.weight(.medium))
                .foregroundColor(.white)
                .lineLimit(1)
                .frame(width: 180, alignment: .leading)

            Text(L10n.remainingMinutes(item.remainingMinutes))
                .font(.system(size: 10))
                .foregroundColor(.white.opacity(0.6))
        }
    }
}

private struct SwimlaneRow: View {
    let title: String
    let items: [MovieItem]
    let contentType: String

    #if os(macOS)
    private let cardWidth: CGFloat = 148
    #else
    private let cardWidth: CGFloat = 120
    #endif

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.headline)
                .foregroundColor(.white)
                .padding(.horizontal)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(items) { item in
                        NavigationLink(destination: DetailView(slug: item.slug, contentType: contentType)) {
                            MovieCardView(
                                title: item.title,
                                posterUrl: item.posterUrl,
                                rating: item.rating,
                                year: item.year,
                                width: cardWidth
                            )
                        }
                        .macPlainButtonStyle()
                    }
                }
                .padding(.horizontal)
            }
        }
    }
}

private struct SeriesSwimlaneRow: View {
    let title: String
    let items: [SeriesItem]
    #if os(macOS)
    private let cardWidth: CGFloat = 148
    #else
    private let cardWidth: CGFloat = 120
    #endif

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.headline)
                .foregroundColor(.white)
                .padding(.horizontal)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(items) { item in
                        NavigationLink(destination: DetailView(slug: item.slug, contentType: "series")) {
                            MovieCardView(
                                title: item.title,
                                posterUrl: item.posterUrl,
                                rating: item.rating,
                                year: item.year,
                                width: cardWidth
                            )
                        }
                        .macPlainButtonStyle()
                    }
                }
                .padding(.horizontal)
            }
        }
    }
}
