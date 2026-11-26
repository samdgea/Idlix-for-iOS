import XCTest
@testable import IdlixMobile

@MainActor
final class PlayerAppearanceStoreTests: XCTestCase {
    private func makeIsolatedDefaults() -> UserDefaults {
        let suite = "com.idlix.tests.appearance.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    func testUpdatePersistsAcrossReInitAndPreservesSmallMinY08() {
        let defaults = makeIsolatedDefaults()
        let store1 = PlayerAppearanceStore(userDefaults: defaults)

        store1.update { app in
            app.backgroundColor = 0xFF0B192C
            app.subtitleTextColor = 0xFFFFEB3B
            app.subtitleBoxColor = 0x80000000
            app.subtitleSize = .small
            app.subtitlePosX = 0.35
            app.subtitlePosY = 0.08
        }

        let store2 = PlayerAppearanceStore(userDefaults: defaults)
        XCTAssertEqual(store2.appearance.backgroundColor, 0xFF0B192C)
        XCTAssertEqual(store2.appearance.subtitleTextColor, 0xFFFFEB3B)
        XCTAssertEqual(store2.appearance.subtitleBoxColor, 0x80000000)
        XCTAssertEqual(store2.appearance.subtitleSize, .small)
        XCTAssertEqual(store2.appearance.subtitlePosX, 0.35, accuracy: 0.0001)
        XCTAssertEqual(store2.appearance.subtitlePosY, 0.08, accuracy: 0.0001)
    }

    func testSizeUpgradeClampsMinY() {
        let defaults = makeIsolatedDefaults()
        let store = PlayerAppearanceStore(userDefaults: defaults)

        store.update { app in
            app.subtitleSize = .small
            app.subtitlePosY = 0.08
        }
        XCTAssertEqual(store.appearance.subtitlePosY, 0.08, accuracy: 0.0001)

        store.update { app in
            app.subtitleSize = .extraLarge
        }
        XCTAssertEqual(store.appearance.subtitlePosY, 0.15, accuracy: 0.0001)
    }

    func testRecentCustomColorsMax6AndDeduplication() {
        let defaults = makeIsolatedDefaults()
        let store = PlayerAppearanceStore(userDefaults: defaults)

        let colors: [UInt32] = [
            0xFF111111, 0xFF222222, 0xFF333333,
            0xFF444444, 0xFF555555, 0xFF666666, 0xFF777777
        ]
        for c in colors {
            store.addRecentCustomColor(c, forceOpaque: true)
        }

        XCTAssertEqual(store.recentCustomColors.count, 6)
        XCTAssertEqual(store.recentCustomColors.first, 0xFF777777)
        XCTAssertFalse(store.recentCustomColors.contains(0xFF111111))

        // Re-adding existing color moves it to front without duplicating
        store.addRecentCustomColor(0x00333333, forceOpaque: true)
        XCTAssertEqual(store.recentCustomColors.count, 6)
        XCTAssertEqual(store.recentCustomColors.first, 0xFF333333)
    }

    func testResetPositionAndResetAll() {
        let defaults = makeIsolatedDefaults()
        let store = PlayerAppearanceStore(userDefaults: defaults)

        store.update { app in
            app.backgroundColor = 0xFF1D1128
            app.subtitlePosX = 0.25
            app.subtitlePosY = 0.40
        }

        store.resetPosition()
        XCTAssertEqual(store.appearance.backgroundColor, 0xFF1D1128)
        XCTAssertEqual(store.appearance.subtitlePosX, PlayerAppearance.defaultPosX, accuracy: 0.0001)
        XCTAssertEqual(store.appearance.subtitlePosY, PlayerAppearance.defaultPosY, accuracy: 0.0001)

        store.resetAll()
        XCTAssertEqual(store.appearance, PlayerAppearance())
    }

    func testSubtitleFontSizeConsistentAcrossPortraitAndLandscape() {
        let portrait = CGSize(width: 393, height: 852)
        let landscape = CGSize(width: 852, height: 393)

        for size in SubtitleSize.allCases {
            XCTAssertEqual(
                size.fontSize(for: portrait),
                size.fontSize(for: landscape),
                accuracy: 0.001,
                "Subtitle size \(size.rawValue) must not blow up in portrait orientation"
            )
        }

        XCTAssertLessThan(SubtitleSize.small.fontSize(for: portrait), 18)
        XCTAssertLessThan(SubtitleSize.medium.fontSize(for: portrait), 23)
    }
}
