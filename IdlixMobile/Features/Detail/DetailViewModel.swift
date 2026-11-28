import SwiftUI
import Combine

@MainActor
public final class DetailViewModel: ObservableObject {
    public let slug: String
    public let contentType: String // "movie" or "series"

    @Published public var movieDetail: MovieDetail?
    @Published public var seriesDetail: SeriesDetail?
    @Published public var isLoading: Bool = false
    @Published public var errorMessage: String?

    // Stream resolution states
    @Published public var isResolvingStream: Bool = false
    @Published public var countdownSeconds: Int?
    @Published public var streamPhase: SecureStreamPhase = .connecting
    @Published public var resolvingTitle: String = ""
    @Published public var resolvedPlayback: ResolvedPlayback?
    @Published public var activeContentId: String = ""
    @Published public var verificationChallenge: PlaybackVerificationChallenge?

    // For Series
    @Published public var selectedSeasonNumber: Int = 1
    @Published public var episodes: [Episode] = []

    private let repository = IdlixRepository.shared
    private var resolveTask: Task<ResolvedPlayback, Error>?
    private var verificationContinuation: CheckedContinuation<String?, Never>?
    private var lastVerificationDismissedAt: Date?
    private var maxObservedCountdown: Int = 15

    public static func formatEpisodeDisplayTitle(
        seriesTitle: String?,
        episodeNumber: Int,
        episodeTitle: String
    ) -> String {
        let epBadge = L10n.episodeBadge(episodeNumber)
        let trimmedEpTitle = episodeTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let epPart = trimmedEpTitle.isEmpty ? epBadge : "\(epBadge). \(trimmedEpTitle)"
        let trimmedSeries = seriesTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmedSeries.isEmpty ? epPart : "\(epPart) (\(trimmedSeries))"
    }

    public init(slug: String, contentType: String) {
        self.slug = slug
        self.contentType = contentType
        self.activeContentId = slug
    }

    deinit {
        resolveTask?.cancel()
        if let continuation = verificationContinuation {
            verificationContinuation = nil
            continuation.resume(returning: nil)
        }
    }

    private var isSeriesType: Bool {
        contentType == "series" || contentType == "tv_series" || contentType == "episode"
    }

    public func loadDetail() async {
        isLoading = true
        errorMessage = nil

        if isSeriesType {
            if let series = await repository.getSeriesDetail(slug: slug) {
                self.seriesDetail = series
                self.selectedSeasonNumber = series.seasons?.first?.seasonNumber ?? 1
                self.episodes = series.defaultSeason?.episodes ?? []
                if let firstEp = self.episodes.first {
                    self.activeContentId = firstEp.id
                }
            } else {
                let offlineItems = DownloadStore.shared.playableItems(forSlug: slug)
                if let first = offlineItems.first {
                    let sorted = offlineItems.sorted { a, b in
                        if (a.seasonNumber ?? 1) != (b.seasonNumber ?? 1) {
                            return (a.seasonNumber ?? 1) < (b.seasonNumber ?? 1)
                        }
                        return (a.episodeNumber ?? 1) < (b.episodeNumber ?? 1)
                    }
                    let offlineEpisodes = sorted.map { dl in
                        Episode(
                            id: dl.contentId,
                            episodeNumber: dl.episodeNumber ?? 1,
                            name: dl.episodeTitle ?? dl.title,
                            overview: dl.overview,
                            stillPath: dl.backdropUrl ?? dl.posterUrl,
                            runtime: dl.runtimeMin ?? (dl.durationSec > 0 ? Int(dl.durationSec / 60) : nil),
                            hasVideo: true
                        )
                    }
                    let seasonNum = sorted.first?.seasonNumber ?? 1
                    self.seriesDetail = SeriesDetail(
                        id: first.slug,
                        title: first.seriesTitle ?? first.title,
                        slug: first.slug,
                        overview: first.overview,
                        posterPath: first.posterUrl,
                        backdropPath: first.backdropUrl,
                        firstAirDate: first.year,
                        voteAverage: first.rating
                    )
                    self.selectedSeasonNumber = seasonNum
                    self.episodes = offlineEpisodes
                    if let firstEp = offlineEpisodes.first {
                        self.activeContentId = firstEp.id
                    }
                } else {
                    errorMessage = "Gagal memuat detail serial"
                }
            }
        } else {
            if let movie = await repository.getMovieDetail(slug: slug) {
                self.movieDetail = movie
                self.activeContentId = movie.id
                repository.prewarmStream(
                    contentType: "movie",
                    contentId: movie.id,
                    contentTitle: movie.title,
                    userId: AuthSessionStore.shared.currentUserId
                )
            } else if let offline = DownloadStore.shared.findPlayableOffline(contentId: slug, slug: slug) {
                self.movieDetail = MovieDetail(
                    id: offline.contentId,
                    title: offline.title,
                    slug: offline.slug,
                    overview: offline.overview,
                    posterPath: offline.posterUrl,
                    backdropPath: offline.backdropUrl,
                    releaseDate: offline.year,
                    duration: offline.runtimeMin ?? (offline.durationSec > 0 ? Int(offline.durationSec / 60) : nil),
                    runtime: offline.runtimeMin,
                    voteAverage: offline.rating,
                    quality: offline.qualityLabel
                )
                self.activeContentId = offline.contentId
            } else {
                errorMessage = "Gagal memuat detail film"
            }
        }

        isLoading = false
    }

    public func selectSeason(_ seasonNum: Int) async {
        selectedSeasonNumber = seasonNum
        if let epResponse = await repository.getEpisodeDetail(slug: slug, season: seasonNum, episode: 1) {
            if let seasonDetail = epResponse.season {
                self.episodes = seasonDetail.episodes
            } else if let ep = epResponse.episode {
                self.episodes = [ep]
            }
        }
    }

    public func completeVerification(token: String?) {
        if verificationChallenge != nil {
            lastVerificationDismissedAt = Date()
        }
        verificationChallenge = nil
        if let continuation = verificationContinuation {
            verificationContinuation = nil
            continuation.resume(returning: token)
        }
        if token != nil && isResolvingStream {
            streamPhase = .claiming
        }
    }

    public func clearResolvingOverlay() {
        var tx = Transaction()
        tx.disablesAnimations = true
        withTransaction(tx) {
            isResolvingStream = false
            countdownSeconds = nil
            streamPhase = .connecting
        }
    }

    public func cancelResolving() {
        resolveTask?.cancel()
        resolveTask = nil
        completeVerification(token: nil)
        isResolvingStream = false
        countdownSeconds = nil
        streamPhase = .connecting
    }

    private func requestVerification(_ challenge: PlaybackVerificationChallenge) async -> String? {
        if let previous = verificationContinuation {
            verificationContinuation = nil
            previous.resume(returning: nil)
        }

        streamPhase = .verifying
        return await withCheckedContinuation { continuation in
            self.verificationContinuation = continuation
            self.verificationChallenge = challenge
        }
    }

    public func play(targetType: String? = nil, targetId: String? = nil, targetTitle: String? = nil) async {
        cancelResolving()

        let isSeries = isSeriesType
        let type: String
        let id: String
        let title: String

        if let targetType = targetType, let targetId = targetId {
            type = targetType
            id = targetId
            title = targetTitle ?? (movieDetail?.title ?? seriesDetail?.title ?? "Video")
        } else if isSeries, let firstEp = episodes.first {
            type = "episode"
            id = firstEp.id
            title = targetTitle ?? Self.formatEpisodeDisplayTitle(
                seriesTitle: seriesDetail?.title,
                episodeNumber: firstEp.episodeNumber,
                episodeTitle: firstEp.title
            )
        } else {
            type = isSeries ? "tv_series" : "movie"
            id = movieDetail?.id ?? slug
            title = targetTitle ?? (movieDetail?.title ?? seriesDetail?.title ?? "Video")
        }

        self.activeContentId = id
        self.resolvedPlayback = nil
        self.errorMessage = nil

        // Check if already downloaded offline (only fallback to slug for movies, never mix series episodes)
        let fallbackSlug = (!isSeries && targetId == nil) ? slug : nil
        if let offlineItem = DownloadStore.shared.findPlayableOffline(contentId: id, slug: fallbackSlug),
           let offlineUrl = LocalHlsServer.shared.offlineUrl(for: offlineItem.contentId)?.absoluteString {
            self.activeContentId = offlineItem.contentId
            self.resolvedPlayback = ResolvedPlayback(
                title: offlineItem.title,
                hlsMasterUrl: offlineUrl,
                subtitles: offlineItem.resolvedSubtitles,
                durationSec: offlineItem.durationSec,
                videoId: offlineItem.contentId
            )
            return
        }

        self.resolvingTitle = title
        self.isResolvingStream = true
        self.countdownSeconds = nil
        self.maxObservedCountdown = 15
        self.streamPhase = .connecting

        let currentUserId = AuthSessionStore.shared.currentUserId
        let task = Task<ResolvedPlayback, Error> { [repository] in
            try await repository.resolveStream(
                contentType: type,
                contentId: id,
                contentTitle: title,
                userId: currentUserId,
                onCountdown: { [weak self] seconds in
                    Task { @MainActor [weak self] in
                        guard let self, self.isResolvingStream else { return }
                        if seconds > 0 {
                            if self.countdownSeconds == nil || seconds > self.maxObservedCountdown {
                                self.maxObservedCountdown = max(seconds, 1)
                            }
                            self.countdownSeconds = seconds
                            self.streamPhase = .countdown(remaining: seconds, total: self.maxObservedCountdown)
                        } else {
                            self.countdownSeconds = nil
                            if self.streamPhase != .verifying {
                                self.streamPhase = .claiming
                            }
                        }
                    }
                },
                onVerificationRequired: { [weak self] challenge in
                    guard let self else { return nil }
                    return await self.requestVerification(challenge)
                }
            )
        }
        self.resolveTask = task

        do {
            let playback = try await task.value
            self.resolveTask = nil

            // If Turnstile verification sheet was just dismissed, let UIKit finish its
            // dismissal transition before presenting fullScreenCover to prevent modal bounce.
            if let dismissedAt = self.lastVerificationDismissedAt {
                let elapsed = Date().timeIntervalSince(dismissedAt)
                if elapsed < 0.40 {
                    let waitNs = UInt64((0.40 - elapsed) * 1_000_000_000)
                    try? await Task.sleep(nanoseconds: waitNs)
                }
                self.lastVerificationDismissedAt = nil
            }

            self.resolvedPlayback = playback
            self.countdownSeconds = nil
        } catch is CancellationError {
            self.resolveTask = nil
            self.isResolvingStream = false
            self.countdownSeconds = nil
            self.streamPhase = .connecting
        } catch {
            self.resolveTask = nil
            self.isResolvingStream = false
            self.countdownSeconds = nil
            self.streamPhase = .connecting
            self.errorMessage = error.localizedDescription
        }
    }
}
