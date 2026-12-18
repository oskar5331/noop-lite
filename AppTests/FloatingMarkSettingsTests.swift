import XCTest
@testable import NoopLite

@MainActor
final class FloatingMarkSettingsTests: XCTestCase {
    private func freshDefaults() throws -> UserDefaults {
        try XCTUnwrap(UserDefaults(suiteName: "fm-\(UUID().uuidString)"))
    }

    func testOffByDefault() throws {
        let settings = FloatingMarkSettings(defaults: try freshDefaults())
        XCTAssertFalse(settings.enabled)
        XCTAssertFalse(settings.isVisible)
    }

    func testSwitchPersistsAcrossLaunchButHideDoesNot() throws {
        let defaults = try freshDefaults()
        let first = FloatingMarkSettings(defaults: defaults)
        first.enabled = true
        first.hiddenThisLaunch = true
        XCTAssertFalse(first.isVisible)
        let next = FloatingMarkSettings(defaults: defaults)
        XCTAssertTrue(next.enabled)
        XCTAssertTrue(next.isVisible)
    }

    func testDropSnapsToNearerEdgeAndClampsHeight() throws {
        let defaults = try freshDefaults()
        let settings = FloatingMarkSettings(defaults: defaults)
        XCTAssertTrue(settings.onRight)
        settings.dropped(at: CGPoint(x: 80, y: 10), in: CGSize(width: 390, height: 844))
        XCTAssertFalse(settings.onRight)
        XCTAssertEqual(settings.heightFraction, FloatingMarkSettings.heightRange.lowerBound)
        let next = FloatingMarkSettings(defaults: defaults)
        XCTAssertFalse(next.onRight)
        XCTAssertEqual(next.heightFraction, FloatingMarkSettings.heightRange.lowerBound)
    }
}
