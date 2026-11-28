import SwiftUI

public struct HomeView: View {
    @StateObject private var viewModel = HomeViewModel()
    @StateObject private var playbackLauncher = DirectPlaybackLauncher()
    @ObservedObject private var historyStore = WatchHistoryStore.shared
    @ObservedObject private var authStore = AuthSessionStore.shared

    @State private var bannerIndex = 0

    public init() {}

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    // Hero Banner Carousel
                    if !viewModel.heroBanners.isEmpty {
                        TabView(selection: $bannerIndex) {
                            ForEach(0..<viewModel.heroBanners.count, id: \.self) { idx in
                                let movie = viewModel.heroBanners[idx]
                                HeroBannerItem(movie: movie)
                                    .tag(idx)
                            }
                        }
                        .tabViewStyle(.page(indexDisplayMode: .automatic))
                        .frame(height: 400)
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

                    // Empty / Loading State
                    if viewModel.isLoading && viewModel.trendingMovies.isEmpty {
                        VStack(spacing: 16) {
                            Spacer(minLength: 120)
                            ProgressView()
                                .progressViewStyle(CircularProgressViewStyle(tint: .yellow))
                                .scaleEffect(1.2)
                            Text(L10n.loadingMovies)
                                .font(.subheadline)
                                .foregroundColor(.white.opacity(0.6))
                            Spacer(minLength: 120)
                        }
                    } else if !viewModel.isLoading && viewModel.trendingMovies.isEmpty && viewModel.popularMovies.isEmpty {
                        VStack(spacing: 16) {
                            Spacer(minLength: 100)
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
                            }
                            Spacer(minLength: 100)
                        }
                    }
                }
                .padding(.bottom, 24)
            }
            .background(Color(white: 0.05).ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(playbackLauncher.isResolving ? .hidden : .visible, for: .navigationBar)
            .directPlaybackPresenter(launcher: playbackLauncher)
            .toolbar {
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
            }
            .refreshable {
                await viewModel.loadData()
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
        .frame(height: 400)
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
                                width: 120
                            )
                        }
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
                                width: 120
                            )
                        }
                    }
                }
                .padding(.horizontal)
            }
        }
    }
}
