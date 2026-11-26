import SwiftUI

public struct SearchView: View {
    @StateObject private var viewModel = SearchViewModel()

    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    public init() {}

    public var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Search Input Bar
                HStack {
                    Image(systemName: "magnifyingglass")
                        .foregroundColor(.white.opacity(0.6))

                    TextField(L10n.searchPlaceholder, text: $viewModel.query)
                        .foregroundColor(.white)
                        .autocorrectionDisabled()
                        .onChange(of: viewModel.query) { _, newValue in
                            viewModel.onQueryChanged(newValue)
                        }

                    if !viewModel.query.isEmpty {
                        Button(action: {
                            viewModel.query = ""
                            viewModel.onQueryChanged("")
                        }) {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundColor(.white.opacity(0.6))
                        }
                    }
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.1)))
                .padding(.horizontal)
                .padding(.vertical, 8)

                // Results or Empty State
                if viewModel.isLoading {
                    Spacer()
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle(tint: .yellow))
                    Spacer()
                } else if viewModel.results.isEmpty {
                    Spacer()
                    VStack(spacing: 12) {
                        Image(systemName: viewModel.query.isEmpty ? "film.stack" : "magnifyingglass")
                            .font(.system(size: 48))
                            .foregroundColor(.white.opacity(0.3))

                        Text(viewModel.query.isEmpty ? L10n.searchHint : L10n.noResultsFor(viewModel.query))
                            .font(.subheadline)
                            .foregroundColor(.white.opacity(0.6))
                    }
                    Spacer()
                } else {
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: 16) {
                            ForEach(viewModel.results) { item in
                                NavigationLink(destination: DetailView(slug: item.slug, contentType: item.type)) {
                                    VStack(alignment: .leading, spacing: 6) {
                                        ZStack(alignment: .topLeading) {
                                            MovieCardView(
                                                title: item.title,
                                                posterUrl: item.posterUrl,
                                                rating: item.rating,
                                                year: item.year,
                                                width: 110
                                            )

                                            // Type Badge
                                            Text(item.type == "series" ? L10n.badgeSeries : L10n.badgeFilm)
                                                .font(.system(size: 8, weight: .bold))
                                                .foregroundColor(.black)
                                                .padding(.horizontal, 4)
                                                .padding(.vertical, 2)
                                                .background(
                                                    RoundedRectangle(cornerRadius: 3).fill(item.type == "series" ? Color.cyan : Color.yellow)
                                                )
                                                .padding(4)
                                        }
                                    }
                                }
                            }
                        }
                        .padding()
                    }
                }
            }
            .background(Color(white: 0.05).ignoresSafeArea())
            .navigationTitle(L10n.search)
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
