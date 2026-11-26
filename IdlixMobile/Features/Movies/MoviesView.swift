import SwiftUI

public struct MoviesView: View {
    @StateObject private var viewModel = MoviesViewModel()

    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    public init() {}

    public var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Filter Row (Sort & Genres)
                VStack(spacing: 8) {
                    // Sort Chips
                    HStack(spacing: 8) {
                        SortChip(title: L10n.sortPopular, isSelected: viewModel.selectedSort == "popularity") {
                            Task { await viewModel.setSort("popularity") }
                        }
                        SortChip(title: L10n.sortLatest, isSelected: viewModel.selectedSort == "latest") {
                            Task { await viewModel.setSort("latest") }
                        }
                        SortChip(title: L10n.sortTopRated, isSelected: viewModel.selectedSort == "rating") {
                            Task { await viewModel.setSort("rating") }
                        }
                        Spacer()
                    }
                    .padding(.horizontal)

                    // Genre Pills
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            GenrePill(name: L10n.genreAll, isSelected: viewModel.selectedGenre == nil) {
                                Task { await viewModel.setGenre(nil) }
                            }

                            ForEach(viewModel.genres) { g in
                                GenrePill(name: g.name, isSelected: viewModel.selectedGenre == g.slug) {
                                    Task { await viewModel.setGenre(g.slug) }
                                }
                            }
                        }
                        .padding(.horizontal)
                    }
                }
                .padding(.vertical, 8)
                .background(Color(white: 0.08))

                // Movies Grid
                if viewModel.isLoading && viewModel.movies.isEmpty {
                    Spacer()
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle(tint: .yellow))
                    Spacer()
                } else if viewModel.movies.isEmpty {
                    Spacer()
                    VStack(spacing: 12) {
                        Image(systemName: "film.stack")
                            .font(.system(size: 48))
                            .foregroundColor(.white.opacity(0.3))
                        Text(viewModel.errorMessage ?? L10n.noMoviesFound)
                            .font(.subheadline)
                            .foregroundColor(.white.opacity(0.6))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 32)
                        Button(action: {
                            Task { await viewModel.loadInitial() }
                        }) {
                            HStack {
                                Image(systemName: "arrow.clockwise")
                                Text(L10n.tryAgain)
                            }
                            .font(.subheadline.bold())
                            .foregroundColor(.black)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .background(RoundedRectangle(cornerRadius: 8).fill(Color.yellow))
                        }
                    }
                    Spacer()
                } else {
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: 16) {
                            ForEach(viewModel.movies) { movie in
                                NavigationLink(destination: DetailView(slug: movie.slug, contentType: "movie")) {
                                    MovieCardView(
                                        title: movie.title,
                                        posterUrl: movie.posterUrl,
                                        rating: movie.rating,
                                        year: movie.year,
                                        width: 110
                                    )
                                }
                                .onAppear {
                                    if movie.id == viewModel.movies.last?.id {
                                        Task {
                                            await viewModel.loadNextPage()
                                        }
                                    }
                                }
                            }
                        }
                        .padding()

                        if viewModel.isLoadingNextPage {
                            ProgressView()
                                .progressViewStyle(CircularProgressViewStyle(tint: .yellow))
                                .padding()
                        }
                    }
                    .refreshable {
                        await viewModel.loadInitial()
                    }
                }
            }
            .background(Color(white: 0.05).ignoresSafeArea())
            .navigationTitle(L10n.movies)
            .navigationBarTitleDisplayMode(.inline)
            .task {
                if viewModel.movies.isEmpty {
                    await viewModel.loadInitial()
                }
            }
        }
    }
}

public struct SortChip: View {
    public let title: String
    public let isSelected: Bool
    public let action: () -> Void

    public var body: some View {
        Button(action: action) {
            Text(title)
                .font(.caption.bold())
                .foregroundColor(isSelected ? .black : .white)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(
                    Capsule().fill(isSelected ? Color.yellow : Color.white.opacity(0.12))
                )
        }
    }
}

public struct GenrePill: View {
    public let name: String
    public let isSelected: Bool
    public let action: () -> Void

    public var body: some View {
        Button(action: action) {
            Text(name)
                .font(.caption)
                .foregroundColor(isSelected ? .black : .white.opacity(0.8))
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(
                    Capsule().fill(isSelected ? Color.yellow : Color.white.opacity(0.1))
                )
        }
    }
}
