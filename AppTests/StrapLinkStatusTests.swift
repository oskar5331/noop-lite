import XCTest
#if canImport(UIKit)
import UIKit
#endif
import WhoopProtocol
@testable import NoopLite

final class StrapLinkStatusTests: XCTestCase {
    private func resolve(off: Bool = false, denied: Bool = false, connected: Bool = false, paired: Bool = false,
                         windowOver: Bool = false) -> StrapLinkStatus {
        StrapLinkStatus.resolve(bluetoothOff: off, bluetoothNotAllowed: denied, connected: connected,
                                paired: paired, pairingWindowOver: windowOver)
    }

    func testEachCaseGivesItsStatus() {
        XCTAssertEqual(resolve(connected: true, paired: true), .connected)
        XCTAssertEqual(resolve(connected: true, paired: true, windowOver: true), .connected)
        XCTAssertEqual(resolve(connected: true), .connecting)
        XCTAssertEqual(resolve(connected: true, windowOver: true), .hrOnly)
        XCTAssertEqual(resolve(), .notConnected)
        XCTAssertEqual(resolve(paired: true, windowOver: true), .notConnected)
        XCTAssertEqual(resolve(off: true, connected: true, paired: true), .bluetoothOff)
        XCTAssertEqual(resolve(denied: true), .bluetoothNotAllowed)
    }

    func testWordsDotAndBatteryOfEveryStatus() {
        let expected: [StrapLinkStatus: (String, StrapLinkStatus.Tone, Bool)] = [
            .connected: ("Connected", .good, true),
            .connecting: ("Connecting", .idle, false),
            .hrOnly: ("HR only", .limited, true),
            .notConnected: ("Not connected", .idle, false),
            .bluetoothOff: ("Bluetooth is off", .problem, false),
            .bluetoothNotAllowed: ("Bluetooth not allowed", .problem, false)
        ]
        for status in StrapLinkStatus.allCases {
            XCTAssertEqual(status.text, expected[status]?.0)
            XCTAssertEqual(status.tone, expected[status]?.1)
            XCTAssertEqual(status.showsBattery, expected[status]?.2)
        }
    }

    #if canImport(UIKit)
    /// The cut-off text was the bug (2026-12-29): every status must fit the smallest iPhone iOS 17 runs on.
    /// Settings rows wrap instead of cutting, so only the one-line top line is measured.
    func testEveryStatusFitsTheSmallestIPhone() {
        let screenPt: CGFloat = 375            // iPhone SE (3rd gen) and 13 mini
        let topLineChromePt: CGFloat = 20 + 16 + 44 + 8 + 8 + 8   // paddings, gear, spacer, dot, gap
        func width(_ text: String, _ size: CGFloat) -> CGFloat {
            (text as NSString).size(withAttributes: [.font: UIFont.systemFont(ofSize: size)]).width
        }
        for status in StrapLinkStatus.allCases {
            let line = status.text + (status.showsBattery ? "  ·  100%  ⚡︎" : "")
            XCTAssertLessThan(width(line, ThemeType.callout.size), screenPt - topLineChromePt, status.text)
        }
    }
    #endif

    @MainActor
    func testLiveStateFollowsTheLink() {
        let live = LiveState()
        XCTAssertEqual(live.linkStatus, .notConnected)
        live.connected = true
        XCTAssertEqual(live.linkStatus, .connecting)
        // Open heart rate sets `bonded` without any pairing; it must not read as connected.
        live.bonded = true
        live.pairingWindowOver = true
        XCTAssertEqual(live.linkStatus, .hrOnly)
        live.encryptedBond = true
        XCTAssertEqual(live.linkStatus, .connected)
        live.connected = false
        live.encryptedBond = false
        XCTAssertEqual(live.linkStatus, .notConnected)
        live.connected = true
        XCTAssertEqual(live.linkStatus, .connecting, "a new link gets a fresh pairing window")
        live.connected = false
        XCTAssertNil(live.pairingWindowTask)
    }

    @MainActor
    func testUnpairedLinkBecomesHrOnlyWhenTheWindowEnds() async {
        let live = LiveState()
        live.connected = true
        live.restartPairingWindow(seconds: 0)
        await live.pairingWindowTask?.value
        XCTAssertEqual(live.linkStatus, .hrOnly)
    }

    // MARK: Model name

    func testModelNameFollowsTheStrap() {
        XCTAssertEqual(StrapModelName.name(family: .whoop4, variant: .unknown, remembered: "WHOOP 5.0"), "WHOOP 4.0")
        XCTAssertEqual(StrapModelName.name(family: .whoop5, variant: .fiveZero, remembered: "WHOOP MG"), "WHOOP 5.0")
        XCTAssertEqual(StrapModelName.name(family: .whoop5, variant: .mg, remembered: nil), "WHOOP MG")
        XCTAssertEqual(StrapModelName.name(family: .whoop5, variant: .unknown, remembered: "WHOOP 5.0"), "WHOOP 5.0")
        XCTAssertEqual(StrapModelName.name(family: .whoop5, variant: .unknown, remembered: "WHOOP 4.0"), "WHOOP 5.0 / MG")
        XCTAssertEqual(StrapModelName.name(family: .whoop5, variant: .unknown, remembered: nil), "WHOOP 5.0 / MG")
    }

    @MainActor
    func testModelNameIsRemembered() throws {
        let suite = "StrapLinkStatusTests"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        let live = LiveState()
        let mine = UUID()
        live.noteStrapModel(strapId: mine, family: .whoop5, variant: .fiveZero, defaults: defaults)
        live.noteStrapModel(strapId: mine, family: .whoop5, variant: .unknown, defaults: defaults)
        XCTAssertEqual(live.strapModelName, "WHOOP 5.0")
        XCTAssertEqual(defaults.string(forKey: StrapModelName.storageKey), "WHOOP 5.0")
        live.noteStrapModel(strapId: UUID(), family: .whoop5, variant: .unknown, defaults: defaults)
        XCTAssertEqual(live.strapModelName, "WHOOP 5.0 / MG", "another strap must not inherit the name")
    }
}
