import XCTest
@testable import IdlixMobile

final class SafeBoundsTests: XCTestCase {
    func testMinYForSizeMatchesContract() {
        XCTAssertEqual(SafeBounds.minYForSize(.small), 0.08, accuracy: 0.0001)
        XCTAssertEqual(SafeBounds.minYForSize(.medium), 0.10, accuracy: 0.0001)
        XCTAssertEqual(SafeBounds.minYForSize(.large), 0.12, accuracy: 0.0001)
        XCTAssertEqual(SafeBounds.minYForSize(.extraLarge), 0.15, accuracy: 0.0001)
    }

    func testClampXBounds() {
        XCTAssertEqual(SafeBounds.clampX(0.01), 0.15, accuracy: 0.0001)
        XCTAssertEqual(SafeBounds.clampX(0.99), 0.85, accuracy: 0.0001)
        XCTAssertEqual(SafeBounds.clampX(0.42), 0.42, accuracy: 0.0001)
    }

    func testClampYPerSize() {
        XCTAssertEqual(SafeBounds.clampY(0.05, for: .small), 0.08, accuracy: 0.0001)
        XCTAssertEqual(SafeBounds.clampY(0.08, for: .small), 0.08, accuracy: 0.0001)
        XCTAssertEqual(SafeBounds.clampY(0.08, for: .medium), 0.10, accuracy: 0.0001)
        XCTAssertEqual(SafeBounds.clampY(0.08, for: .large), 0.12, accuracy: 0.0001)
        XCTAssertEqual(SafeBounds.clampY(0.08, for: .extraLarge), 0.15, accuracy: 0.0001)
        XCTAssertEqual(SafeBounds.clampY(0.99, for: .small), 0.95, accuracy: 0.0001)
    }

    func testSnapXThreshold018() {
        XCTAssertEqual(SafeBounds.snapX(0.518), 0.50, accuracy: 0.0001)
        XCTAssertEqual(SafeBounds.snapX(0.482), 0.50, accuracy: 0.0001)
        XCTAssertEqual(SafeBounds.snapX(0.525), 0.525, accuracy: 0.0001)
        XCTAssertEqual(SafeBounds.snapX(0.475), 0.475, accuracy: 0.0001)
    }
}
