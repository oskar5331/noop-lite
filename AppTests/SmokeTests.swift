import XCTest
import WhoopProtocol
@testable import NoopLite

final class SmokeTests: XCTestCase {
    func testProtocolSchemaLoadsInsideTheApp() {
        // Proves the protocol package and its bundled schema resolve in the iOS build.
        XCTAssertFalse(loadSchema().packets.isEmpty)
    }
}
