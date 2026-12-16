import XCTest
@testable import IdlixMobile

final class OfflineExportAndSettingsTests: XCTestCase {
    func testApiClientHardcodesZ3AndClearsLegacyPreference() {
        let suiteName = "com.idlix.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        defaults.set("https://z2.idlixku.com/", forKey: "custom_backend_url")
        let client = ApiClient(userDefaults: defaults)

        XCTAssertEqual(client.getBaseUrl(), ApiClient.defaultUrl)
        XCTAssertEqual(client.getOrigin(), ApiClient.defaultOrigin)
        XCTAssertNil(defaults.string(forKey: "custom_backend_url"))
    }

    func testPlaybackSpeedValuesAndStepping() {
        XCTAssertEqual(PlaybackSpeed.allCases, [.slow, .normal, .fast])
        XCTAssertEqual(PlaybackSpeed.slow.rawValue, 0.5)
        XCTAssertEqual(PlaybackSpeed.normal.rawValue, 1.0)
        XCTAssertEqual(PlaybackSpeed.fast.rawValue, 2.0)

        XCTAssertEqual(PlaybackSpeed.normal.stepped(by: -1), .slow)
        XCTAssertEqual(PlaybackSpeed.slow.stepped(by: -1), .slow)
        XCTAssertEqual(PlaybackSpeed.normal.stepped(by: 1), .fast)
        XCTAssertEqual(PlaybackSpeed.fast.stepped(by: 1), .fast)
    }

    func testOfflineStorageSanitizationAndNaming() {
        XCTAssertEqual(
            OfflineStorage.sanitizeFileName("Spider-Man: No Way Home / 2021?"),
            "Spider-Man No Way Home 2021"
        )
        XCTAssertEqual(OfflineStorage.sanitizeFileName("..hidden.."), "hidden")

        let movie = OfflineDownloadItem(
            contentId: "m1",
            contentType: "movie",
            slug: "interstellar",
            title: "Interstellar: IMAX",
            year: "2014"
        )
        let (movieFolder, movieBase) = OfflineStorage.exportFolderAndBaseName(for: movie)
        XCTAssertEqual(movieFolder.lastPathComponent, "Interstellar IMAX (2014)")
        XCTAssertEqual(movieFolder.deletingLastPathComponent().lastPathComponent, "Movies")
        XCTAssertEqual(movieBase, "Interstellar IMAX (2014)")

        let episode = OfflineDownloadItem(
            contentId: "e1",
            contentType: "episode",
            slug: "breaking-bad",
            title: "Breaking Bad - S1E2: Cat's in the Bag...",
            seriesTitle: "Breaking Bad",
            episodeTitle: "S1E2: Cat's in the Bag...",
            seasonNumber: 1,
            episodeNumber: 2
        )
        let (epFolder, epBase) = OfflineStorage.exportFolderAndBaseName(for: episode)
        XCTAssertEqual(epFolder.lastPathComponent, "S01E02 - Cat's in the Bag")
        XCTAssertEqual(epFolder.deletingLastPathComponent().lastPathComponent, "Breaking Bad")
        XCTAssertEqual(epFolder.deletingLastPathComponent().deletingLastPathComponent().lastPathComponent, "Series")
        XCTAssertEqual(epBase, "S01E02 - Cat's in the Bag")
    }

    @MainActor
    func testPlayerVolumeBoostClampingAndPresets() {
        XCTAssertEqual(PlayerViewModel.maxVolume, 1.5, accuracy: 0.0001)
        XCTAssertEqual(VolumeBoostPreset.allCases.map(\.percent), [100, 115, 125, 135, 150])

        let vm = PlayerViewModel(
            streamUrl: "https://example.com/master.m3u8",
            title: "Test",
            contentId: "test-1",
            contentType: "movie"
        )
        XCTAssertEqual(vm.volume, 1.0, accuracy: 0.0001)
        XCTAssertFalse(vm.isVolumeBoosted)

        vm.setVolume(1.25)
        XCTAssertEqual(vm.volume, 1.25, accuracy: 0.0001)
        XCTAssertTrue(vm.isVolumeBoosted)

        vm.setVolume(2.0)
        XCTAssertEqual(vm.volume, 1.5, accuracy: 0.0001)

        vm.setVolume(-0.5)
        XCTAssertEqual(vm.volume, 0.0, accuracy: 0.0001)
        XCTAssertFalse(vm.isVolumeBoosted)

        vm.toggleMute()
        XCTAssertTrue(vm.isMuted)
        vm.setVolume(1.35)
        XCTAssertFalse(vm.isMuted)
        XCTAssertEqual(vm.volume, 1.35, accuracy: 0.0001)
    }

    func testAudioVolumeBoosterGainAndSoftLimiter() {
        // Unity gain is exact pass-through
        XCTAssertEqual(AudioVolumeBooster.applyGain(0.42, gain: 1.0), 0.42, accuracy: 0.0001)

        // Quiet/dialogue sample gets exact linear 1.5x boost
        XCTAssertEqual(AudioVolumeBooster.applyGain(0.2, gain: 1.5), 0.3, accuracy: 0.0001)
        XCTAssertEqual(AudioVolumeBooster.applyGain(-0.2, gain: 1.5), -0.3, accuracy: 0.0001)

        // Loud peak is soft-limited within [-1.0, 1.0] without clipping overflow
        let boostedPeak = AudioVolumeBooster.applyGain(0.95, gain: 1.5)
        XCTAssertGreaterThan(boostedPeak, 0.85)
        XCTAssertLessThanOrEqual(boostedPeak, 1.0)

        let boostedNegPeak = AudioVolumeBooster.applyGain(-0.95, gain: 1.5)
        XCTAssertLessThan(boostedNegPeak, -0.85)
        XCTAssertGreaterThanOrEqual(boostedNegPeak, -1.0)
    }

    func testClearAllDownloadsConfirmationMessageSelection() {
        let movie = OfflineDownloadItem(
            contentId: "m1",
            contentType: "movie",
            slug: "inception",
            title: "Inception"
        )
        let episode = OfflineDownloadItem(
            contentId: "e1",
            contentType: "episode",
            slug: "dark",
            title: "Dark - S1E1: Secrets",
            seriesTitle: "Dark",
            episodeTitle: "S1E1: Secrets",
            seasonNumber: 1,
            episodeNumber: 1
        )

        XCTAssertEqual(
            LibraryView.clearAllDownloadsMessage(for: [movie]),
            L10n.clearAllDownloadsMessageMovies
        )
        XCTAssertEqual(
            LibraryView.clearAllDownloadsMessage(for: [episode]),
            L10n.clearAllDownloadsMessageSeries
        )
        XCTAssertEqual(
            LibraryView.clearAllDownloadsMessage(for: [movie, episode]),
            L10n.clearAllDownloadsMessageBoth
        )
        XCTAssertEqual(
            LibraryView.clearAllDownloadsMessage(for: []),
            L10n.clearAllDownloadsMessageBoth
        )
    }

    func testDeleteConfirmationDisplayTitleFallbacks() {
        let movie = OfflineDownloadItem(
            contentId: "m1",
            contentType: "movie",
            slug: "inception",
            title: "Inception"
        )
        XCTAssertEqual(LibraryView.deleteConfirmationDisplayTitle(for: movie), "Inception")

        let untitledEpisode = OfflineDownloadItem(
            contentId: "e1",
            contentType: "episode",
            slug: "dark",
            title: "   ",
            seriesTitle: "Dark",
            episodeTitle: "S1E1: Secrets"
        )
        XCTAssertEqual(
            LibraryView.deleteConfirmationDisplayTitle(for: untitledEpisode),
            "Dark - S1E1: Secrets"
        )

        let idOnly = OfflineDownloadItem(
            contentId: "fallback-id",
            contentType: "movie",
            slug: "unknown",
            title: ""
        )
        XCTAssertEqual(LibraryView.deleteConfirmationDisplayTitle(for: idOnly), "fallback-id")
    }
}
