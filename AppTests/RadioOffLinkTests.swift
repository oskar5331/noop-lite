import XCTest
@testable import NoopLite

final class RadioOffLinkTests: XCTestCase {
    func testEndsTheLinkOnlyWhenTheRadioGoesOffWhileLinked() {
        XCTAssertTrue(RadioOffLink.mustEndLink(radioOff: true, connected: true, peripheralKnown: true))
        XCTAssertFalse(RadioOffLink.mustEndLink(radioOff: true, connected: false, peripheralKnown: true))
        XCTAssertFalse(RadioOffLink.mustEndLink(radioOff: true, connected: true, peripheralKnown: false))
        XCTAssertFalse(RadioOffLink.mustEndLink(radioOff: false, connected: true, peripheralKnown: true))
    }
}
