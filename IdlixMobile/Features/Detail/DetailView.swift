import SwiftUI

public struct DetailView: View {
    @StateObject private var viewModel: DetailViewModel
    @ObservedObject private var downloadStore = DownloadStore.shared
    @Environment(\.dismiss) private var dismiss

    @State private var isShowingPlayer = false
    @State private var downloadQueuedNotice = false

    public init(slug: String, contentType: String) {
        _viewModel = StateObject(wrappedValue: DetailViewModel(slug: slug, contentType: contentType))
    }

    private var isSeries: Bool {
        viewModel.contentType == "series" || viewModel.contentType == "tv_series" || viewModel.contentType == "episode"
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                // Backdrop with Gradient Overlay
                ZStack(alignment: .bottomLeading) {
                    let backdrop = viewModel.movieDetail?.backdropUrl ?? viewModel.seriesDetail?.backdropUrl ?? viewModel.movieDetail?.posterUrl ?? viewModel.seriesDetail?.posterUrl

                    CachedAsyncImage(url: backdrop) { image in
                        image
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                    } placeholder: {
                        ZStack {
                            Color(white: 0.12)
                            ProgressView()
                                .progressViewStyle(CircularProgressViewStyle(tint: .white.opacity(0.4)))
                        }
                    }
                    #if os(macOS)
                    .frame(maxWidth: .infinity)
                    .frame(height: 400)
                    #else
                    .frame(maxWidth: .infinity)
                    .aspectRatio(16/9, contentMode: .fill)
                    #endif
                    .clipped()

                    LinearGradient(
                        colors: [.clear, Color(white: 0.05).opacity(0.5), Color(white: 0.05)],
                        startPoint: .center,
                        endPoint: .bottom
                    )

                    // Title & Quick Info
                    VStack(alignment: .leading, spacing: 6) {
                        Text(viewModel.movieDetail?.title ?? viewModel.seriesDetail?.title ?? L10n.loading)
                            .font(.title2.bold())
                            .foregroundColor(.white)
                            .shadow(radius: 4)

                        HStack(spacing: 8) {
                            if let rating = viewModel.movieDetail?.rating ?? viewModel.seriesDetail?.rating {
                                HStack(spacing: 3) {
                                    Image(systemName: "star.fill")
                                        .font(.caption)
                                        .foregroundColor(.yellow)
                                    Text(rating)
                                        .font(.caption.bold())
                                        .foregroundColor(.white)
                                }
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                                .background(RoundedRectangle(cornerRadius: 4).fill(Color.yellow.opacity(0.3)))
                            }

                            if let year = viewModel.movieDetail?.year ?? viewModel.seriesDetail?.year {
                                Text(year)
                                    .font(.caption)
                                    .foregroundColor(.white.opacity(0.8))
                            }

                            Text("HD")
                                .font(.caption2.bold())
                                .padding(.horizontal, 4)
                                .padding(.vertical, 2)
                                .background(RoundedRectangle(cornerRadius: 3).fill(Color.white.opacity(0.2)))
                                .foregroundColor(.white)

                            if let duration = viewModel.movieDetail?.duration {
                                Text("\(duration)m")
                                    .font(.caption)
                                    .foregroundColor(.white.opacity(0.8))
                            }
                        }
                    }
                    .padding()
                }

                // Main Content
                VStack(alignment: .leading, spacing: 16) {
                    // Action Buttons (Play & Movie Download)
                    HStack(spacing: 12) {
                        Button(action: {
                            Task {
                                await viewModel.play()
                                presentResolvedPlayerIfReady()
                            }
                        }) {
                            HStack {
                                if viewModel.isResolvingStream {
                                    ProgressView()
                                        .progressViewStyle(CircularProgressViewStyle(tint: .black))
                                    if let countdown = viewModel.countdownSeconds {
                                        Text(L10n.openingSession(countdown))
                                            .font(.headline)
                                    } else {
                                        Text(L10n.processing)
                                            .font(.headline)
                                    }
                                } else {
                                    Image(systemName: "play.fill")
                                    Text(L10n.watchNow)
                                        .font(.headline)
                                }
                            }
                            .foregroundColor(.black)
                            .frame(maxWidth: .infinity)
                            .frame(height: 48)
                            .background(RoundedRectangle(cornerRadius: 10).fill(Color.yellow))
                        }
                        .macPlainButtonStyle()
                        .disabled(viewModel.isResolvingStream)

                        // Top-level download button only for Movies (TV Series downloads are per-episode)
                        if !isSeries {
                            let movieId = viewModel.movieDetail?.id ?? viewModel.slug
                            let movieDl = downloadStore.findPlayableOffline(contentId: movieId, slug: viewModel.slug)
                                ?? downloadStore.getItem(contentId: movieId)

                            if let dl = movieDl, dl.isPlayableOffline {
                                Button(action: {
                                    Task {
                                        await viewModel.play()
                                        presentResolvedPlayerIfReady()
                                    }
                                }) {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.title3)
                                        .foregroundColor(.green)
                                        .frame(width: 48, height: 48)
                                        .background(RoundedRectangle(cornerRadius: 10).fill(Color.green.opacity(0.18)))
                                }
                                .macPlainButtonStyle()
                            } else if let dl = movieDl, dl.isActive {
                                Button(action: {
                                    DownloadManager.shared.cancel(contentId: movieId)
                                }) {
                                    VStack(spacing: 2) {
                                        ProgressView()
                                            .progressViewStyle(CircularProgressViewStyle(tint: .yellow))
                                            .scaleEffect(0.75)
                                        Text("\(dl.progressPercent)%")
                                            .font(.system(size: 9, weight: .bold))
                                            .foregroundColor(.yellow)
                                    }
                                    .frame(width: 48, height: 48)
                                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.15)))
                                }
                                .macPlainButtonStyle()
                            } else {
                                Button(action: {
                                    enqueueMovieDownload()
                                }) {
                                    Image(systemName: "arrow.down.to.line")
                                        .font(.title3)
                                        .foregroundColor(.white)
                                        .frame(width: 48, height: 48)
                                        .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.15)))
                                }
                                .macPlainButtonStyle()
                            }
                        }
                    }
                    .padding(.top, 4)

                    // Error Banner
                    if let errorMessage = viewModel.errorMessage, !errorMessage.isEmpty {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundColor(.orange)
                                .padding(.top, 2)
                            Text(errorMessage)
                                .font(.caption)
                                .foregroundColor(.white.opacity(0.92))
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 4)
                            Button(action: {
                                viewModel.errorMessage = nil
                            }) {
                                Image(systemName: "xmark")
                                    .font(.caption.bold())
                                    .foregroundColor(.white.opacity(0.65))
                            }
                        }
                        .padding(12)
                        .background(
                            RoundedRectangle(cornerRadius: 10)
                                .fill(Color.orange.opacity(0.15))
                                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.orange.opacity(0.35), lineWidth: 1))
                        )
                    }

                    // Download Queued Toast
                    if downloadQueuedNotice {
                        HStack {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundColor(.green)
                            Text(L10n.downloadQueuedNotice)
                                .font(.subheadline)
                                .foregroundColor(.white)
                        }
                        .padding(.vertical, 8)
                        .padding(.horizontal, 12)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.1)))
                        .transition(.opacity)
                    }

                    // Genres Pills
                    if let genres = viewModel.movieDetail?.genres ?? viewModel.seriesDetail?.genres {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(genres, id: \.id) { genre in
                                    Text(genre.name)
                                        .font(.caption)
                                        .foregroundColor(.white.opacity(0.85))
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .background(Capsule().fill(Color.white.opacity(0.12)))
                                }
                            }
                        }
                    }

                    // Synopsis
                    if let synopsis = viewModel.movieDetail?.synopsis ?? viewModel.seriesDetail?.synopsis, !synopsis.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(L10n.overview)
                                .font(.headline)
                                .foregroundColor(.white)

                            Text(synopsis)
                                .font(.subheadline)
                                .foregroundColor(.white.opacity(0.8))
                                .lineSpacing(4)
                        }
                    }

                    // Series Episodes Section
                    if isSeries {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(L10n.episodes)
                                .font(.headline)
                                .foregroundColor(.white)

                            // Seasons Picker
                            if let seasons = viewModel.seriesDetail?.seasons, seasons.count > 1 {
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 8) {
                                        ForEach(seasons) { season in
                                            Button(action: {
                                                Task {
                                                    await viewModel.selectSeason(season.seasonNumber)
                                                }
                                            }) {
                                                Text(season.name.isEmpty ? L10n.seasonNumber(season.seasonNumber) : season.name)
                                                    .font(.caption.bold())
                                                    .foregroundColor(viewModel.selectedSeasonNumber == season.seasonNumber ? .black : .white)
                                                    .padding(.horizontal, 14)
                                                    .padding(.vertical, 8)
                                                    .background(
                                                        Capsule().fill(viewModel.selectedSeasonNumber == season.seasonNumber ? Color.yellow : Color.white.opacity(0.15))
                                                    )
                                            }
                                            .macPlainButtonStyle()
                                        }
                                    }
                                }
                            }

                            // Episode Cards with Per-Episode Download Button
                            ForEach(viewModel.episodes) { ep in
                                let epDownload = downloadStore.getItem(contentId: ep.id)

                                HStack(spacing: 12) {
                                    Button(action: {
                                        Task {
                                            await viewModel.play(
                                                targetType: "episode",
                                                targetId: ep.id,
                                                targetTitle: DetailViewModel.formatEpisodeDisplayTitle(
                                                    seriesTitle: viewModel.seriesDetail?.title,
                                                    episodeNumber: ep.episodeNumber,
                                                    episodeTitle: ep.title
                                                )
                                            )
                                            presentResolvedPlayerIfReady()
                                        }
                                    }) {
                                        HStack(spacing: 12) {
                                            ZStack {
                                                CachedAsyncImage(url: ep.fullThumbnailUrl ?? viewModel.seriesDetail?.backdropUrl ?? viewModel.seriesDetail?.posterUrl) { image in
                                                    image
                                                        .resizable()
                                                        .aspectRatio(16/9, contentMode: .fill)
                                                } placeholder: {
                                                    Rectangle()
                                                        .fill(Color.white.opacity(0.1))
                                                }
                                                .frame(width: 84, height: 50)
                                                .cornerRadius(6)
                                                .clipped()

                                                Color.black.opacity(0.3)
                                                    .frame(width: 84, height: 50)
                                                    .cornerRadius(6)

                                                Image(systemName: "play.circle.fill")
                                                    .font(.title2)
                                                    .foregroundColor(.yellow)
                                            }

                                            VStack(alignment: .leading, spacing: 4) {
                                                Text("\(L10n.episodeBadge(ep.episodeNumber)). \(ep.title)")
                                                    .font(.subheadline.bold())
                                                    .foregroundColor(.white)
                                                    .lineLimit(1)

                                                HStack(spacing: 6) {
                                                    if let dur = ep.duration, !dur.isEmpty {
                                                        Text(dur)
                                                            .font(.caption2)
                                                            .foregroundColor(.white.opacity(0.6))
                                                    }

                                                    if let dl = epDownload {
                                                        if dl.status == .exporting {
                                                            Text(L10n.downloadExporting(dl.exportProgressPercent ?? 0))
                                                                .font(.system(size: 10, weight: .semibold))
                                                                .foregroundColor(.yellow)
                                                        } else if dl.isPlayableOffline {
                                                            Text("\(dl.qualityLabel) • \(dl.formattedSize)")
                                                                .font(.system(size: 10, weight: .semibold))
                                                                .foregroundColor(.green)
                                                        } else if dl.status == .downloading {
                                                            Text("\(dl.progressPercent)% • \(dl.formattedSize)")
                                                                .font(.system(size: 10, weight: .semibold))
                                                                .foregroundColor(.yellow)
                                                        } else if dl.status == .resolving || dl.status == .queued {
                                                            Text(L10n.downloadPreparing)
                                                                .font(.system(size: 10))
                                                                .foregroundColor(.yellow)
                                                        } else if dl.status == .failed {
                                                            Text(L10n.downloadFailed(dl.errorMessage ?? "Error"))
                                                                .font(.system(size: 10))
                                                                .foregroundColor(.red)
                                                                .lineLimit(1)
                                                        }
                                                    }
                                                }
                                            }

                                            Spacer(minLength: 4)
                                        }
                                    }
                                    .buttonStyle(.plain)

                                    // Per-Episode Download Action Button
                                    if let dl = epDownload, dl.isPlayableOffline {
                                        Button(action: {
                                            Task {
                                                await viewModel.play(
                                                    targetType: "episode",
                                                    targetId: ep.id,
                                                    targetTitle: DetailViewModel.formatEpisodeDisplayTitle(
                                                        seriesTitle: viewModel.seriesDetail?.title,
                                                        episodeNumber: ep.episodeNumber,
                                                        episodeTitle: ep.title
                                                    )
                                                )
                                                presentResolvedPlayerIfReady()
                                            }
                                        }) {
                                            Image(systemName: "checkmark.circle.fill")
                                                .font(.title3)
                                                .foregroundColor(.green)
                                                .frame(width: 38, height: 38)
                                                .background(Circle().fill(Color.green.opacity(0.15)))
                                        }
                                        .buttonStyle(.plain)
                                    } else if let dl = epDownload, dl.isActive {
                                        Button(action: {
                                            DownloadManager.shared.cancel(contentId: ep.id)
                                        }) {
                                            ZStack {
                                                Circle()
                                                    .stroke(Color.white.opacity(0.2), lineWidth: 2.5)
                                                    .frame(width: 34, height: 34)

                                                Circle()
                                                    .trim(from: 0, to: CGFloat(max(5, dl.progressPercent)) / 100.0)
                                                    .stroke(Color.yellow, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                                                    .rotationEffect(.degrees(-90))
                                                    .frame(width: 34, height: 34)

                                                Image(systemName: "stop.fill")
                                                    .font(.system(size: 10, weight: .bold))
                                                    .foregroundColor(.yellow)
                                            }
                                            .frame(width: 38, height: 38)
                                        }
                                        .buttonStyle(.plain)
                                    } else {
                                        Button(action: {
                                            enqueueEpisodeDownload(ep)
                                        }) {
                                            Image(systemName: "arrow.down.to.line")
                                                .font(.subheadline.bold())
                                                .foregroundColor(.white)
                                                .frame(width: 38, height: 38)
                                                .background(Circle().fill(Color.white.opacity(0.12)))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(8)
                                .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.05)))
                            }
                        }
                        .padding(.top, 8)
                    }

                    // Cast Members Section
                    if !castList.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(L10n.cast)
                                .font(.headline)
                                .foregroundColor(.white)

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(alignment: .top, spacing: 14) {
                                    ForEach(castList) { member in
                                        CastMemberView(cast: member)
                                    }
                                }
                            }
                        }
                        .padding(.top, 8)
                    }
                }
                .padding()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(white: 0.05).ignoresSafeArea())
        .inlineNavigationBarTitleDisplayMode()
        .navigationBarToolbarVisibility(viewModel.isResolvingStream ? .hidden : .visible)
        .overlay {
            ZStack {
                if viewModel.isResolvingStream {
                    SecureStreamLoadingView(
                        title: viewModel.resolvingTitle,
                        backdropUrl: viewModel.movieDetail?.backdropUrl ?? viewModel.seriesDetail?.backdropUrl ?? viewModel.movieDetail?.posterUrl ?? viewModel.seriesDetail?.posterUrl,
                        phase: viewModel.streamPhase,
                        onCancel: {
                            viewModel.cancelResolving()
                        }
                    )
                    .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.2), value: viewModel.isResolvingStream)
        }
        .sheet(
            item: $viewModel.verificationChallenge,
            onDismiss: {
                viewModel.completeVerification(token: nil)
            }
        ) { challenge in
            TurnstileVerificationSheet(challenge: challenge) { token in
                viewModel.completeVerification(token: token)
            }
            .adaptiveMediumSheet(macWidth: 460, macHeight: 400)
        }
        .playerFullScreenPresentation(isPresented: $isShowingPlayer) {
            if let playback = viewModel.resolvedPlayback {
                PlayerView(
                    streamUrl: playback.hlsMasterUrl,
                    title: playback.title,
                    contentId: viewModel.activeContentId,
                    contentType: viewModel.contentType,
                    slug: viewModel.slug,
                    posterUrl: viewModel.movieDetail?.posterUrl ?? viewModel.seriesDetail?.posterUrl,
                    backdropUrl: viewModel.movieDetail?.backdropUrl ?? viewModel.seriesDetail?.backdropUrl,
                    availableSubtitles: playback.subtitles,
                    resolvedOrigin: playback.resolvedOrigin,
                    onDismiss: {
                        isShowingPlayer = false
                        viewModel.clearResolvingOverlay()
                    }
                )
            }
        }
        .task {
            await viewModel.loadDetail()
        }
        .onDisappear {
            if viewModel.isResolvingStream && viewModel.resolvedPlayback == nil {
                viewModel.cancelResolving()
            }
        }
    }

    private func presentResolvedPlayerIfReady() {
        guard viewModel.resolvedPlayback != nil else { return }
        isShowingPlayer = true
        if viewModel.isResolvingStream {
            Task {
                try? await Task.sleep(nanoseconds: 400_000_000)
                await MainActor.run {
                    viewModel.clearResolvingOverlay()
                }
            }
        }
    }

    private func enqueueMovieDownload() {
        let contentId = viewModel.movieDetail?.id ?? viewModel.slug
        let title = viewModel.movieDetail?.title ?? "Video"
        let poster = viewModel.movieDetail?.posterUrl
        let backdrop = viewModel.movieDetail?.backdropUrl
        let year = viewModel.movieDetail?.year
        let rating = viewModel.movieDetail?.rating
        let overview = viewModel.movieDetail?.synopsis

        DownloadManager.shared.enqueue(
            contentId: contentId,
            contentType: "movie",
            slug: viewModel.slug,
            title: title,
            posterUrl: poster,
            backdropUrl: backdrop,
            overview: overview,
            year: year,
            rating: rating
        )

        showQueuedToast()
    }

    private func enqueueEpisodeDownload(_ ep: Episode) {
        let seriesTitle = viewModel.seriesDetail?.title ?? "Series"
        let epLabel = "S\(viewModel.selectedSeasonNumber)E\(ep.episodeNumber): \(ep.title)"
        let fullTitle = "\(seriesTitle) - \(epLabel)"
        let poster = viewModel.seriesDetail?.posterUrl ?? ep.fullThumbnailUrl
        let backdrop = ep.fullThumbnailUrl ?? viewModel.seriesDetail?.backdropUrl
        let year = viewModel.seriesDetail?.year
        let rating = viewModel.seriesDetail?.rating
        let overview = viewModel.seriesDetail?.synopsis

        DownloadManager.shared.enqueue(
            contentId: ep.id,
            contentType: "episode",
            slug: viewModel.slug,
            title: fullTitle,
            posterUrl: poster,
            backdropUrl: backdrop,
            seriesTitle: seriesTitle,
            episodeTitle: epLabel,
            seasonNumber: viewModel.selectedSeasonNumber,
            episodeNumber: ep.episodeNumber,
            overview: overview,
            year: year,
            rating: rating
        )

        showQueuedToast()
    }

    private func showQueuedToast() {
        withAnimation {
            downloadQueuedNotice = true
        }

        Task {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            await MainActor.run {
                withAnimation { downloadQueuedNotice = false }
            }
        }
    }

    private var castList: [CastMember] {
        (viewModel.movieDetail?.cast ?? viewModel.seriesDetail?.cast ?? []).filter { !$0.name.isEmpty }
    }
}

private struct CastMemberView: View {
    let cast: CastMember

    var body: some View {
        VStack(spacing: 6) {
            CachedAsyncImage(url: cast.fullProfileUrl) { image in
                image
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } placeholder: {
                ZStack {
                    Color.white.opacity(0.1)
                    Image(systemName: "person.fill")
                        .foregroundColor(.white.opacity(0.4))
                        .font(.system(size: 22))
                }
            }
            .frame(width: 56, height: 56)
            .clipShape(Circle())
            .overlay(Circle().stroke(Color.white.opacity(0.15), lineWidth: 1))

            Text(cast.name)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(.white)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(width: 72)
                .multilineTextAlignment(.center)

            if let character = cast.character, !character.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(character)
                    .font(.system(size: 9))
                    .foregroundColor(.white.opacity(0.6))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(width: 72)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(width: 72)
    }
}
