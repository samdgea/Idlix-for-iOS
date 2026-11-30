import SwiftUI

public struct SeriesView: View {
    @StateObject private var viewModel = SeriesViewModel()

    #if os(macOS)
    private let columns = [
        GridItem(.adaptive(minimum: 150, maximum: 180), spacing: 18)
    ]
    private let cardWidth: CGFloat = 150
    #else
    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]
    private let cardWidth: CGFloat = 110
    #endif

    public init() {}

    public var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Filter Row (Sort & Genres)
                VStack(spacing: 8) {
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

                // Grid
                if viewModel.isLoading && viewModel.seriesList.isEmpty {
                    Spacer()
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle(tint: .yellow))
                    Spacer()
                } else if viewModel.seriesList.isEmpty {
                    Spacer()
                    VStack(spacing: 12) {
                        Image(systemName: "tv")
                            .font(.system(size: 48))
                            .foregroundColor(.white.opacity(0.3))
                        Text(viewModel.errorMessage ?? L10n.noSeriesFound)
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
                        .macPlainButtonStyle()
                    }
                    Spacer()
                } else {
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: 16) {
                            ForEach(viewModel.seriesList) { series in
                                NavigationLink(destination: DetailView(slug: series.slug, contentType: "series")) {
                                    MovieCardView(
                                        title: series.title,
                                        posterUrl: series.posterUrl,
                                        rating: series.rating,
                                        year: series.year,
                                        width: cardWidth
                                    )
                                }
                                .macPlainButtonStyle()
                                .onAppear {
                                    if series.id == viewModel.seriesList.last?.id {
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
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(white: 0.05).ignoresSafeArea())
            .navigationTitle(L10n.series)
            .inlineNavigationBarTitleDisplayMode()
            #if os(macOS)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        Task { await viewModel.loadInitial() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .help("Refresh")
                    .keyboardShortcut("r", modifiers: .command)
                }
            }
            #endif
            .task {
                if viewModel.seriesList.isEmpty {
                    await viewModel.loadInitial()
                }
            }
        }
    }
}
