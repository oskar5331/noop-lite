import XCTest
import DebugLog
@testable import NoopLite

/// The on-disk debug log: survives a new launch, tags channels, joins firmware text, clears only itself.
final class DebugLoggerTests: XCTestCase {
    private var dir: URL!
    private var defaults: UserDefaults!

    override func setUp() {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("dbg-\(UUID().uuidString)")
        defaults = UserDefaults(suiteName: "dbg-\(UUID().uuidString)")!
    }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    private func text(_ url: URL) throws -> String { try String(contentsOf: url, encoding: .utf8) }

    func testLinesSurviveANewLaunchAndExportHasBothSessions() throws {
        let first = DebugLogger(directory: dir, defaults: defaults)
        first.record("[10:00:00] → RUN_HAPTICS payload=0201000000")
        first.mark()
        first.flush()
        // A second launch without any clean shutdown of the first.
        let second = DebugLogger(directory: dir, defaults: defaults)
        second.record(.state, "link up")
        let export = try text(second.exportFile(summary: ["state: test"]))
        XCTAssertTrue(export.contains("===== session \(first.sessionId) ====="))
        XCTAssertTrue(export.contains("===== session \(second.sessionId) ====="))
        XCTAssertLessThan(export.range(of: second.sessionId)!.lowerBound, export.range(of: "===== session \(first.sessionId)")!.lowerBound)
        XCTAssertTrue(export.contains(" BLE-TX → RUN_HAPTICS"))
        XCTAssertTrue(export.contains(" USER MARK #1"))
        XCTAssertTrue(export.contains("# noop-lite debug log"))
        XCTAssertTrue(export.contains("build: \(BuildLabel.current)\n"))
        XCTAssertTrue(export.contains("app: \(BuildLabel.current)"))
        XCTAssertTrue(second.clipboardText().hasPrefix("noop-lite debug log (clipboard) build \(BuildLabel.current), session"))
    }

    func testFirmwareConsoleFragmentsAreJoined() throws {
        let log = DebugLogger(directory: dir, defaults: defaults)
        log.record("strap: 146552119: BLE_CMD: Command Se")
        log.record("strap: nd Historical Data\n 146554630: ok\n")
        let out = try text(log.exportFile(summary: []))
        XCTAssertTrue(out.contains("FW-CONSOLE 146552119: BLE_CMD: Command Send Historical Data"), out)
        XCTAssertTrue(out.contains("FW-CONSOLE 146554630: ok"))
    }

    func testNormalLevelShortensHexAndVerboseKeepsIt() throws {
        let log = DebugLogger(directory: dir, defaults: defaults)
        log.record("[10:00:00] → GET_ALARM payload=00112233445566778899")
        log.verbose = true
        log.record("[10:00:01] → GET_ALARM payload=aabbccddeeff00112233")
        let out = try text(log.exportFile(summary: []))
        XCTAssertTrue(out.contains("payload=<10 bytes hex>"))
        XCTAssertTrue(out.contains("payload=aabbccddeeff00112233"))
        XCTAssertTrue(out.contains("STATE verbosity verbose"))
    }

    func testTestStepsPairUpAndClipboardTakesTheOpenTest() {
        let log = DebugLogger(directory: dir, defaults: defaults)
        log.record("[10:00:00] before the test")
        log.startTest("Buzz")
        log.record("[10:00:01] during the test")
        let clip = log.clipboardText()
        XCTAssertTrue(clip.contains("test Buzz"))
        XCTAssertTrue(clip.contains("TEST-START Buzz"))
        XCTAssertTrue(clip.contains("during the test"))
        log.startTest("Alarm wake")    // auto-ends the open one
        log.endTest(result: "ok")
        let all = log.clipboardText()
        XCTAssertTrue(all.contains("TEST-END Buzz result=unsure"))
        XCTAssertTrue(all.contains("TEST-END Alarm wake result=ok"))
    }

    func testClipboardReachesBackIntoTheSessionBeforeARelaunch() {
        let first = DebugLogger(directory: dir, defaults: defaults)
        first.note("before the relaunch")
        first.flush()
        let second = DebugLogger(directory: dir, defaults: defaults)
        second.mark()
        let clip = second.clipboardText()
        XCTAssertTrue(clip.contains("USER NOTE before the relaunch"), clip)
        XCTAssertTrue(clip.contains("--- session \(first.sessionId) ---"))
        XCTAssertLessThan(clip.range(of: "NOTE before")!.lowerBound, clip.range(of: "MARK #1")!.lowerBound)
    }

    func testClearDeletesOnlyLogFilesAndRestartsTheSession() throws {
        let other = dir.appendingPathComponent("keep.sqlite")
        let first = DebugLogger(directory: dir, defaults: defaults)
        first.record("[10:00:00] old line"); first.flush()
        try Data("db".utf8).write(to: other)
        let log = DebugLogger(directory: dir, defaults: defaults)
        XCTAssertEqual(log.stats().sessions, 2)
        log.clearAll()
        XCTAssertEqual(log.stats().sessions, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: other.path))
        let out = try text(log.exportFile(summary: []))
        XCTAssertFalse(out.contains("old line"))
        XCTAssertTrue(out.contains("STATE logs-cleared"))
    }

    func testHashedIdIsStableAndHidesTheSerial() {
        let log = DebugLogger(directory: dir, defaults: defaults)
        let a = log.hashedId("whoop-4A1234567"), b = log.hashedId("whoop-4A1234567")
        XCTAssertEqual(a, b)
        XCTAssertEqual(a.count, 12)
        XCTAssertFalse(a.contains("4A1234567"))
    }
    func testMarkAndItsNoteShareTheNumberAndLogTheOffset() throws {
        var wall = Date(timeIntervalSince1970: 1_797_600_000)
        let log = DebugLogger(directory: dir, defaults: defaults, clock: { (wall, 100) })
        log.mark()
        let second = log.mark()
        XCTAssertEqual(second, DebugLogger.MarkStamp(number: 2, at: wall))
        wall = wall.addingTimeInterval(15)
        log.note("Strap buzzed twice", for: second)
        log.note("   ", for: second)   // Skip / blank writes nothing
        let export = try text(log.exportFile(summary: []))
        XCTAssertTrue(export.contains(" USER MARK #2"))
        XCTAssertTrue(export.contains(" USER NOTE #2 (+15 s): Strap buzzed twice"))
        XCTAssertEqual(export.components(separatedBy: "NOTE #2").count, 2)
        XCTAssertEqual(log.glanceLines(1).last?.hasSuffix("NOTE #2 (+15 s): Strap buzzed twice"), true)
    }
}
