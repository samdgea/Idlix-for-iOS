import XCTest
@testable import IdlixMobile

final class CueRepositionerTests: XCTestCase {
    func testEmptyCuesReturnsEmpty() {
        let result = CueRepositioner.reposition(cues: [], appearance: PlayerAppearance())
        XCTAssertTrue(result.isEmpty)
    }

    func testDefaultCuesMergeWithNewlineAtUserPosition() {
        let cues = [
            SubtitleCue(startTime: 0, endTime: 2, text: "Baris pertama"),
            SubtitleCue(startTime: 0, endTime: 2, text: "Baris kedua")
        ]
        let appearance = PlayerAppearance(subtitleSize: .small, subtitlePosX: 0.40, subtitlePosY: 0.08)
        let result = CueRepositioner.reposition(cues: cues, appearance: appearance)

        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result[0].text, "Baris pertama\nBaris kedua")
        XCTAssertEqual(result[0].posX, 0.40, accuracy: 0.0001)
        XCTAssertEqual(result[0].posY, 0.08, accuracy: 0.0001)
    }

    func testLineTypeNumberNegativeOneMovesWithUserDelta() {
        let cue = SubtitleCue(
            startTime: 0,
            endTime: 2,
            text: "VTT line -1",
            line: -1,
            lineType: .number,
            position: nil
        )
        let appearance = PlayerAppearance(subtitleSize: .medium, subtitlePosX: 0.30, subtitlePosY: 0.80)
        let result = CueRepositioner.reposition(cues: [cue], appearance: appearance)

        XCTAssertEqual(result.count, 1)
        // position == nil should use clampedX directly (0.30), NOT double-delta!
        XCTAssertEqual(result[0].posX, 0.30, accuracy: 0.0001)
        // line:-1 starts at 0.92; deltaY = 0.80 - 0.92 = -0.12 => 0.80
        XCTAssertEqual(result[0].posY, 0.80, accuracy: 0.0001)
    }

    func testFractionCueAppliesDeltaWithoutDoubleDelta() {
        let cue = SubtitleCue(
            startTime: 0,
            endTime: 2,
            text: "Explicit fraction",
            line: 0.50,
            lineType: .fraction,
            position: 0.60
        )
        let appearance = PlayerAppearance(subtitleSize: .medium, subtitlePosX: 0.60, subtitlePosY: 0.82)
        let result = CueRepositioner.reposition(cues: [cue], appearance: appearance)

        XCTAssertEqual(result.count, 1)
        // deltaX = +0.10 => 0.60 + 0.10 = 0.70
        XCTAssertEqual(result[0].posX, 0.70, accuracy: 0.0001)
        // deltaY = -0.10 => 0.50 - 0.10 = 0.40
        XCTAssertEqual(result[0].posY, 0.40, accuracy: 0.0001)
    }
}
