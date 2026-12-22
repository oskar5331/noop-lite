import XCTest
import WhoopProtocol
@testable import NoopLite

/// Buzz patterns over the transport seam: each pattern is exactly one haptic write with its own body.
@MainActor
final class BuzzPatternPlayTests: XCTestCase {
    // Frame = 8-byte header + [type, seq, cmd] + payload (+ pad), so the payload starts at byte 11.
    private static let payloadStart = 11

    func testEveryPatternIsOneHapticWriteWithItsBody() async throws {
        let (store, dir) = try await makeTempStore()
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) } // swiftlint:disable:this unexplained_try_optional - reason: temp folder cleanup, the OS removes leftovers
        let ble = BLEManager(state: LiveState(), deviceId: "test-whoop")
        await ble.attachStore(store)
        let strap = FakeStrap(offload: [])
        strap.attach(to: ble)
        let patterns = BuzzPattern.suggested + BuzzPattern.variations

        for pattern in patterns { ble.playCustomHaptic(pattern.steps, plays: pattern.plays) }

        XCTAssertEqual(strap.written.count, patterns.count)
        for (pattern, frame) in zip(patterns, strap.written) {
            let body = MaverickHaptics.customBuzz(steps: pattern.steps, plays: pattern.plays)
            XCTAssertEqual(frame[Self.payloadStart - 1], MaverickHaptics.runHapticPatternCommand, pattern.name)
            XCTAssertEqual(Array(frame[Self.payloadStart..<(Self.payloadStart + body.count)]), body, pattern.name)
        }
    }
}
