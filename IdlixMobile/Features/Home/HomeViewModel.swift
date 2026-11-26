import SwiftUI
import Combine

@MainActor
public final class HomeViewModel: ObservableObject {
    @Published public var heroBanners: [MovieItem] = []
    @Published public var trendingMovies: [MovieItem] = []
    @Published public var popularMovies: [MovieItem] = []
    @Published public var popularSeries: [SeriesItem] = []
    @Published public var actionMovies: [MovieItem] = []
    @Published public var animationMovies: [MovieItem] = []
    @Published public var isLoading: Bool = false
    @Published public var errorMessage: String? = nil

    private let repository = IdlixRepository.shared

    public init() {}

    public func loadData() async {
        isLoading = true
        errorMessage = nil

        async let trending = repository.getTrendingMovies()
        async let popular = repository.getPopularMovies()
        async let series = repository.getPopularSeries()
        async let action = repository.getMoviesByGenre(genreSlug: "action")
        async let animation = repository.getMoviesByGenre(genreSlug: "animation")

        let (t, p, s, act, anim) = await (trending, popular, series, action, animation)

        self.trendingMovies = t
        self.popularMovies = p
        self.popularSeries = s
        self.actionMovies = act
        self.animationMovies = anim
        self.heroBanners = Array(t.prefix(5))

        if t.isEmpty && p.isEmpty && s.isEmpty {
            self.errorMessage = "Tidak dapat memuat film dari server. Periksa koneksi internet atau pengaturan URL."
        }

        self.isLoading = false
    }
}
