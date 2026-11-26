import SwiftUI
import Combine

@MainActor
public final class SeriesViewModel: ObservableObject {
    @Published public var seriesList: [SeriesItem] = []
    @Published public var genres: [Genre] = []
    @Published public var selectedSort: String = "popularity"
    @Published public var selectedGenre: String? = nil
    @Published public var isLoading: Bool = false
    @Published public var isLoadingNextPage: Bool = false
    @Published public var currentPage: Int = 1
    @Published public var canLoadMore: Bool = true
    @Published public var errorMessage: String? = nil

    private let repository = IdlixRepository.shared

    public init() {}

    public func loadInitial() async {
        currentPage = 1
        canLoadMore = true
        isLoading = true
        errorMessage = nil

        async let genresTask = repository.getGenres()
        async let seriesTask = repository.getSeries(page: 1, limit: 20, sort: selectedSort, genre: selectedGenre)

        do {
            let (g, sRes) = try await (genresTask, seriesTask)
            self.genres = g
            self.seriesList = sRes.data
            self.canLoadMore = sRes.data.count >= 20
        } catch {
            print("[SeriesViewModel] Error loading series: \(error)")
            self.errorMessage = error.localizedDescription
            self.seriesList = []
        }

        self.isLoading = false
    }

    public func loadNextPage() async {
        guard !isLoadingNextPage && canLoadMore else { return }
        isLoadingNextPage = true

        let nextPage = currentPage + 1
        if let res = try? await repository.getSeries(page: nextPage, limit: 20, sort: selectedSort, genre: selectedGenre) {
            let newItems = res.data
            if newItems.isEmpty {
                canLoadMore = false
            } else {
                seriesList.append(contentsOf: newItems)
                currentPage = nextPage
                canLoadMore = newItems.count >= 20
            }
        }
        isLoadingNextPage = false
    }

    public func setSort(_ sort: String) async {
        guard selectedSort != sort else { return }
        selectedSort = sort
        await loadInitial()
    }

    public func setGenre(_ genreSlug: String?) async {
        guard selectedGenre != genreSlug else { return }
        selectedGenre = genreSlug
        await loadInitial()
    }
}
