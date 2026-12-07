import SwiftUI
#if os(macOS)
import AppKit
#endif

public struct LibraryView: View {
    @Environment(\.openURL) private var openURL
    @StateObject private var playbackLauncher = DirectPlaybackLauncher()
    @ObservedObject private var historyStore = WatchHistoryStore.shared
    @ObservedObject private var downloadStore = DownloadStore.shared
    @ObservedObject private var authStore = AuthSessionStore.shared

    @State private var selectedTab = 0
    @State private var offlinePlaybackItem: OfflineDownloadItem?

    public init() {}

    public var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Segmented Picker
                Picker(L10n.tabLibrary, selection: $selectedTab) {
                    Text(L10n.watchHistory).tag(0)
                    Text(L10n.offlineDownloads).tag(1)
                }
                .pickerStyle(.segmented)
                .padding()
                .background(Color(white: 0.08))

                if selectedTab == 0 {
                    // Watch History Tab
                    if historyStore.historyItems.isEmpty {
                        EmptyStateView(
                            icon: "clock.arrow.circlepath",
                            title: L10n.noHistoryTitle,
                            subtitle: L10n.noHistoryDesc
                        )
                    } else {
                        List {
                            ForEach(historyStore.historyItems) { item in
                                Button {
                                    playbackLauncher.play(historyItem: item)
                                } label: {
                                    HistoryRow(item: item)
                                }
                                .buttonStyle(.plain)
                                .listRowBackground(Color(white: 0.08))
                                .contextMenu {
                                    Button(role: .destructive) {
                                        historyStore.remove(contentId: item.contentId)
                                    } label: {
                                        Label("Hapus", systemImage: "trash")
                                    }
                                }
                            }
                            .onDelete { indices in
                                for idx in indices {
                                    let item = historyStore.historyItems[idx]
                                    historyStore.remove(contentId: item.contentId)
                                }
                            }
                        }
                        .listStyle(.plain)
                        #if os(macOS)
                        .scrollContentBackground(.hidden)
                        #endif
                    }
                } else {
                    // Offline Downloads Tab
                    if downloadStore.downloads.isEmpty {
                        EmptyStateView(
                            icon: "arrow.down.circle",
                            title: L10n.noDownloadTitle,
                            subtitle: L10n.noDownloadDesc
                        )
                    } else {
                        List {
                            ForEach(downloadStore.downloads) { download in
                                DownloadRow(
                                    download: download,
                                    onPlay: {
                                        offlinePlaybackItem = download
                                    },
                                    onCancel: {
                                        DownloadManager.shared.cancel(contentId: download.contentId)
                                    },
                                    onRedownload: {
                                        redownload(download)
                                    }
                                )
                                .listRowBackground(Color(white: 0.08))
                                .contextMenu {
                                    if let fileURL = download.exportedFileURL {
                                        Button {
                                            revealInFiles(fileURL)
                                        } label: {
                                            Label(L10n.showInFiles, systemImage: "folder")
                                        }
                                    }
                                    if download.isMissingFiles {
                                        Button {
                                            redownload(download)
                                        } label: {
                                            Label(L10n.redownload, systemImage: "arrow.clockwise")
                                        }
                                    }
                                    Button(role: .destructive) {
                                        downloadStore.remove(contentId: download.contentId)
                                    } label: {
                                        Label("Hapus", systemImage: "trash")
                                    }
                                }
                            }
                            .onDelete { indices in
                                for idx in indices {
                                    let item = downloadStore.downloads[idx]
                                    downloadStore.remove(contentId: item.contentId)
                                }
                            }
                        }
                        .listStyle(.plain)
                        #if os(macOS)
                        .scrollContentBackground(.hidden)
                        #endif
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(white: 0.05).ignoresSafeArea())
            .navigationTitle(L10n.myLibrary)
            .inlineNavigationBarTitleDisplayMode()
            .navigationBarToolbarVisibility(playbackLauncher.isResolving ? .hidden : .visible)
            .directPlaybackPresenter(launcher: playbackLauncher)
            .toolbar {
                #if os(iOS)
                ToolbarItem(placement: .navigationBarTrailing) {
                    HStack(spacing: 14) {
                        if (selectedTab == 0 && !historyStore.historyItems.isEmpty) ||
                            (selectedTab == 1 && !downloadStore.downloads.isEmpty) {
                            Button(L10n.clearAll) {
                                if selectedTab == 0 {
                                    historyStore.clearAll()
                                } else {
                                    downloadStore.clearAll()
                                }
                            }
                            .font(.caption)
                            .foregroundColor(.red)
                        }

                        NavigationLink(destination: AccountView()) {
                            Image(systemName: authStore.isAuthenticated ? "person.crop.circle.fill" : "person.crop.circle")
                                .font(.system(size: 19))
                                .foregroundColor(authStore.isAuthenticated ? .green : .white)
                        }
                    }
                }
                #elseif os(macOS)
                ToolbarItem(placement: .primaryAction) {
                    if (selectedTab == 0 && !historyStore.historyItems.isEmpty) ||
                        (selectedTab == 1 && !downloadStore.downloads.isEmpty) {
                        Button(L10n.clearAll, role: .destructive) {
                            if selectedTab == 0 {
                                historyStore.clearAll()
                            } else {
                                downloadStore.clearAll()
                            }
                        }
                        .foregroundColor(.red)
                    }
                }
                #endif
            }
            .playerFullScreenPresentation(item: $offlinePlaybackItem) { item in
                if let offlineUrl = item.preferredOfflinePlaybackUrlString {
                    PlayerView(
                        streamUrl: offlineUrl,
                        title: item.title,
                        contentId: item.contentId,
                        contentType: item.contentType,
                        slug: item.slug,
                        posterUrl: item.posterUrl,
                        backdropUrl: item.backdropUrl,
                        availableSubtitles: item.resolvedSubtitles,
                        onDismiss: {
                            offlinePlaybackItem = nil
                        }
                    )
                }
            }
        }
    }

    private func revealInFiles(_ fileURL: URL) {
        #if os(iOS)
        var components = URLComponents()
        components.scheme = "shareddocuments"
        components.path = fileURL.deletingLastPathComponent().path
        if let filesURL = components.url {
            openURL(filesURL)
        }
        #elseif os(macOS)
        NSWorkspace.shared.activateFileViewerSelecting([fileURL])
        #endif
    }

    private func redownload(_ item: OfflineDownloadItem) {
        downloadStore.remove(contentId: item.contentId)
        DownloadManager.shared.enqueue(
            contentId: item.contentId,
            contentType: item.contentType,
            slug: item.slug,
            title: item.title,
            posterUrl: item.posterUrl,
            backdropUrl: item.backdropUrl,
            seriesTitle: item.seriesTitle,
            episodeTitle: item.episodeTitle,
            seasonNumber: item.seasonNumber,
            episodeNumber: item.episodeNumber,
            overview: item.overview,
            year: item.year,
            rating: item.rating,
            runtimeMin: item.runtimeMin
        )
    }
}

private struct HistoryRow: View {
    let item: WatchHistoryItem

    var body: some View {
        HStack(spacing: 12) {
            ZStack(alignment: .bottom) {
                CachedAsyncImage(url: item.resolvedThumbnail) { image in
                    image
                        .resizable()
                        .aspectRatio(16/9, contentMode: .fill)
                } placeholder: {
                    Rectangle().fill(Color(white: 0.15))
                }
                .frame(width: 120, height: 68)
                .cornerRadius(6)
                .clipped()

                ProgressView(value: item.progressFraction, total: 1.0)
                    .progressViewStyle(LinearProgressViewStyle(tint: .yellow))
                    .frame(width: 120)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(item.title)
                    .font(.subheadline.bold())
                    .foregroundColor(.white)
                    .lineLimit(2)

                HStack {
                    Text(item.isSeriesContent ? L10n.tabSeries : L10n.tabMovies)
                        .font(.caption2)
                        .foregroundColor(.yellow)

                    if item.isUnfinished {
                        Text(L10n.historyRemaining(item.remainingMinutes))
                            .font(.caption2)
                            .foregroundColor(.white.opacity(0.6))
                    } else {
                        Text(L10n.historyCompleted)
                            .font(.caption2)
                            .foregroundColor(.green)
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }
}

private struct DownloadRow: View {
    let download: OfflineDownloadItem
    let onPlay: () -> Void
    let onCancel: () -> Void
    let onRedownload: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            CachedAsyncImage(url: download.posterUrl ?? download.backdropUrl) { image in
                image
                    .resizable()
                    .aspectRatio(2/3, contentMode: .fill)
            } placeholder: {
                Rectangle().fill(Color(white: 0.15))
            }
            .frame(width: 50, height: 75)
            .cornerRadius(6)
            .clipped()

            VStack(alignment: .leading, spacing: 4) {
                Text(download.seriesTitle ?? download.title)
                    .font(.subheadline.bold())
                    .foregroundColor(.white)
                    .lineLimit(1)

                if let epTitle = download.episodeTitle, !epTitle.isEmpty {
                    Text(epTitle)
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.8))
                        .lineLimit(1)
                }

                HStack(spacing: 6) {
                    Text(download.qualityLabel)
                        .font(.system(size: 9, weight: .bold))
                        .padding(.horizontal, 4)
                        .padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 3).fill(Color.yellow.opacity(0.3)))
                        .foregroundColor(.yellow)

                    Text(download.formattedSize)
                        .font(.caption2)
                        .foregroundColor(.white.opacity(0.6))
                }

                if download.status == .downloading {
                    VStack(alignment: .leading, spacing: 2) {
                        ProgressView(value: Double(download.progressPercent), total: 100.0)
                            .progressViewStyle(LinearProgressViewStyle(tint: .yellow))

                        Text(L10n.downloadProgress(download.downloadedSegments, download.totalSegments, download.progressPercent))
                            .font(.system(size: 9))
                            .foregroundColor(.white.opacity(0.7))
                    }
                } else if download.status == .exporting {
                    let pct = download.exportProgressPercent ?? 0
                    VStack(alignment: .leading, spacing: 2) {
                        ProgressView(value: Double(pct), total: 100.0)
                            .progressViewStyle(LinearProgressViewStyle(tint: .yellow))

                        Text(L10n.downloadExporting(pct))
                            .font(.system(size: 9))
                            .foregroundColor(.yellow)
                    }
                } else if download.status == .resolving {
                    Text(L10n.downloadPreparing)
                        .font(.caption2)
                        .foregroundColor(.yellow)
                } else if download.isMissingFiles {
                    Text(L10n.downloadMissingFile)
                        .font(.caption2)
                        .foregroundColor(.orange)
                } else if download.status == .failed {
                    Text(L10n.downloadFailed(download.errorMessage ?? "Error"))
                        .font(.caption2)
                        .foregroundColor(.red)
                }
            }

            Spacer()

            if download.isPlayableOffline {
                Button(action: onPlay) {
                    Image(systemName: "play.circle.fill")
                        .font(.title2)
                        .foregroundColor(.yellow)
                }
                .buttonStyle(.plain)
            } else if download.isActive {
                Button(action: onCancel) {
                    Image(systemName: "stop.circle.fill")
                        .font(.title2)
                        .foregroundColor(.red)
                }
                .buttonStyle(.plain)
            } else if download.isMissingFiles {
                Button(action: onRedownload) {
                    Image(systemName: "arrow.clockwise.circle.fill")
                        .font(.title2)
                        .foregroundColor(.orange)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .onTapGesture {
            if download.isPlayableOffline {
                onPlay()
            }
        }
    }
}

private struct EmptyStateView: View {
    let icon: String
    let title: String
    let subtitle: String

    var body: some View {
        Spacer()
        VStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 50))
                .foregroundColor(.white.opacity(0.25))

            Text(title)
                .font(.headline)
                .foregroundColor(.white)

            Text(subtitle)
                .font(.subheadline)
                .foregroundColor(.white.opacity(0.6))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
        }
        Spacer()
    }
}
