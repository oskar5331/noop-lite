import XCTest
@testable import NoopLite

final class StreamDiagnosticsTests: XCTestCase {

    private func frame(type: UInt8, layout: UInt8 = 0, count: Int = 24, rr: UInt8 = 0) -> [UInt8] {
        var f = [UInt8](repeating: 0, count: count)
        f[8] = type; f[9] = layout
        if count > 17 { f[17] = rr }
        return f
    }

    func testEmptyWindowLogsNothing() {
        XCTAssertNil(StreamDiagnostics().summary(seconds: 30))
    }

    func testSummaryCountsLiveTypesBeatsRejectsAndSkips() {
        var d = StreamDiagnostics()
        for _ in 0..<3 { d.noteLiveFrame(frame(type: 40, rr: 1)) }
        d.noteLiveFrame(frame(type: 50))
        d.noteStandardHR()
        d.noteImuDecoded()
        d.noteRejected([frame(type: 47, layout: 21), frame(type: 47, layout: 21), frame(type: 47, layout: 20)])
        d.noteRateLimitedSkip()
        XCTAssertEqual(d.summary(seconds: 30),
                       "Live stats 30s: hr40=3 rr40=3 imu=1 std2A37=1 live types 40:3 50:1"
                       + " · rejected history 47/20:1 47/21:2 · rate-limited skips 1")
    }

    func testShortFramesAreIgnoredOrBucketed() {
        var d = StreamDiagnostics()
        d.noteLiveFrame([1, 2, 3])
        XCTAssertTrue(d.isEmpty)
        d.noteRejected([[1, 2]])
        XCTAssertEqual(d.summary(seconds: 5), "Live stats 5s: hr40=0 rr40=0 imu=0 std2A37=0 live types none · rejected history short:1")
    }
}
