import XCTest
@testable import DebugLog

final class LogLineTests: XCTestCase {
    func testFormatCarriesMillisecondsOffsetAndChannel() throws {
        let tz = try XCTUnwrap(TimeZone(secondsFromGMT: 2 * 3600))
        let d = Date(timeIntervalSince1970: 1_797_454_245.123)   // 2026-12-16T21:04:05.123+02:00 (approx)
        let line = LogLine.format(wall: d, timeZone: tz, monotonic: 812.4567, channel: .bleRx, text: "a\nb")
        XCTAssertTrue(line.hasSuffix(" +812.457 BLE-RX a\\nb"), line)
        XCTAssertTrue(line.contains(".123+02:00"), line)
    }

    func testIsoStampAcrossDstUsesTheOffsetOfThatInstant() throws {
        let tz = try XCTUnwrap(TimeZone(identifier: "Europe/Tallinn"))
        let winter = Date(timeIntervalSince1970: 1_798_000_000)   // Dec 2026, UTC+2
        let summer = Date(timeIntervalSince1970: 1_782_000_000)   // Jun 2026, UTC+3
        XCTAssertTrue(LogLine.isoStamp(winter, timeZone: tz).hasSuffix("+02:00"))
        XCTAssertTrue(LogLine.isoStamp(summer, timeZone: tz).hasSuffix("+03:00"))
        XCTAssertTrue(LogLine.isoStamp(winter, timeZone: try XCTUnwrap(TimeZone(secondsFromGMT: -16200))).hasSuffix("-04:30"))
    }

    func testClassifyStripsLegacyStampAndPicksChannel() {
        XCTAssertEqual(LogLine.classify("[12:34:56] strap: 1465: BLE_CMD").0, .firmware)
        XCTAssertEqual(LogLine.classify("[12:34:56] strap: 1465: BLE_CMD").1, "1465: BLE_CMD")
        XCTAssertEqual(LogLine.classify("[12:34:56] → RUN_HAPTICS payload=0102").0, .bleTx)
        XCTAssertEqual(LogLine.classify("[12:34:56] Command response: X → ok").0, .bleRx)
        XCTAssertEqual(LogLine.classify("[12:34:56] Probe: reboot requested").0, .user)
        XCTAssertEqual(LogLine.classify("[12:34:56] Probe: reboot requested").1, "PROBE reboot requested")
        XCTAssertEqual(LogLine.classify("Disconnected: timeout").0, .state)
        XCTAssertEqual(LogLine.classify("USER MARK #1").0, .user)
        XCTAssertEqual(LogLine.classify("USER MARK #1").1, "MARK #1")
        XCTAssertEqual(LogLine.classify("something else").0, .app)
        XCTAssertEqual(LogLine.classify("[1:2:3] Probe: DOUBLE_TAP received (#1)").0, .app)
        XCTAssertEqual(LogLine.classify("[01:02:03] Probe: DOUBLE_TAP received (#1)").0, .state)
        let fw = LogLine.classify("strap@1797466645.500: 24, 4793859: HAPTICS: Sequence fired.\n")
        XCTAssertEqual(fw.0, .firmware)
        let (t, body) = LogLine.splitStrapTime(fw.1)
        XCTAssertEqual(t, 1797466645.5)
        XCTAssertEqual(body, "24, 4793859: HAPTICS: Sequence fired.\n")
        XCTAssertEqual(LogLine.classify("[ab:cd:ef] x").1, "[ab:cd:ef] x")
    }

    func testCompactHexShortensOnlyLongRuns() {
        XCTAssertEqual(LogLine.compactHex("payload=00112233445566778899 ok"), "payload=<10 bytes hex> ok")
        XCTAssertEqual(LogLine.compactHex("result=0a cmd 29"), "result=0a cmd 29")
    }
}

final class ConsoleReassemblerTests: XCTestCase {
    func testArbitrarySplitsGiveTheSameLines() {
        let whole = "146552119: BLE_CMD: Command Send Historical Data\n 146554630: BLE: History burst ok\n"
        for cut in 1..<whole.count {
            var r = ConsoleReassembler()
            let i = whole.index(whole.startIndex, offsetBy: cut)
            let out = r.feed(String(whole[..<i]), now: 0) + r.feed(String(whole[i...]), now: 0.1)
            XCTAssertEqual(out, ["146552119: BLE_CMD: Command Send Historical Data",
                                 "146554630: BLE: History burst ok"], "cut at \(cut)")
            XCTAssertFalse(r.hasPending)
        }
    }

    func testStaleAndOversizeFragmentsAreTaggedPartial() {
        var r = ConsoleReassembler(maxAge: 0.5, maxBytes: 16)
        XCTAssertEqual(r.feed("half a li", now: 0), [])
        XCTAssertEqual(r.flushIfStale(now: 0.4), [])
        XCTAssertEqual(r.flushIfStale(now: 0.6), ["half a li [partial]"])
        XCTAssertEqual(r.feed("0123456789abcdefXYZ", now: 1), ["0123456789abcdefXYZ [partial]"])
        XCTAssertEqual(r.feed("tail", now: 2), [])
        XCTAssertEqual(r.flushAll(), ["tail [partial]"])
    }

    func testLinesKeepTheTagOfTheFragmentTheyStartedIn() {
        var r = ConsoleReassembler()
        let a = r.feedTagged("one\ntw", now: 0, tag: "A")
        let b = r.feedTagged("o\nthree\n", now: 1, tag: "B")
        XCTAssertEqual(a.map(\.line), ["one"]); XCTAssertEqual(a.map(\.tag), ["A"])
        XCTAssertEqual(b.map(\.line), ["two", "three"]); XCTAssertEqual(b.map(\.tag), ["A", "B"])
    }

    func testMultibyteTextSurvivesSplitting() {
        var r = ConsoleReassembler()
        XCTAssertEqual(r.feed("temp 36,5 °", now: 0) + r.feed("C ✓\n", now: 0.1), ["temp 36,5 °C ✓"])
    }
}

final class RetentionTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 2_000_000_000)
    func f(_ name: String, _ s: String, _ mb: Int, daysAgo: Double) -> LogFileInfo {
        LogFileInfo(name: name, sessionId: s, bytes: mb * 1_000_000, modified: now.addingTimeInterval(-daysAgo * 86400))
    }

    func testOldFilesGoFirstAndCurrentSessionIsKept() {
        let files = [f("a", "s1", 1, daysAgo: 40), f("b", "s2", 1, daysAgo: 2), f("c", "cur", 1, daysAgo: 50)]
        XCTAssertEqual(Retention.filesToDelete(files, currentSession: "cur", now: now).map(\.name), ["a"])
    }

    func testOverTotalDeletesOldestUntilItFits() {
        let files = [f("a", "s1", 40, daysAgo: 3), f("b", "s2", 40, daysAgo: 2), f("c", "s3", 40, daysAgo: 1),
                     f("d", "cur", 10, daysAgo: 0)]
        XCTAssertEqual(Retention.filesToDelete(files, currentSession: "cur", now: now, maxTotal: 100_000_000)
                        .map(\.name), ["a"])
    }

    func testOversizeCurrentSessionIsNeverDeleted() {
        let files = [f("a", "s1", 5, daysAgo: 1), f("d", "cur", 200, daysAgo: 0)]
        XCTAssertEqual(Retention.filesToDelete(files, currentSession: "cur", now: now, maxTotal: 100_000_000)
                        .map(\.name), ["a"])
    }

    func testFutureDatedFilesFromClockSkewAreNotTreatedAsOld() {
        let files = [f("a", "s1", 1, daysAgo: -3)]
        XCTAssertTrue(Retention.filesToDelete(files, currentSession: "cur", now: now).isEmpty)
    }

    func testExportPlanPutsCurrentFirstThenNewestThatFit() {
        let plan = Retention.exportPlan(sessions: [
            (id: "old", bytes: 3, modified: now.addingTimeInterval(-300)),
            (id: "cur", bytes: 8, modified: now),
            (id: "mid", bytes: 2, modified: now.addingTimeInterval(-100)),
        ], currentSession: "cur", cap: 10)
        XCTAssertEqual(plan.included, ["cur", "mid"])
        XCTAssertEqual(plan.omitted, ["old"])
    }

    func testTailKeepsNewestLinesWithinCap() {
        let t = Retention.tail(["aaaa", "bbbb", "cccc"], cap: 10)
        XCTAssertEqual(t.lines, ["bbbb", "cccc"])
        XCTAssertEqual(t.cut, 1)
    }
}

final class BuildLabelTests: XCTestCase {
    func testCiBuildShowsRunAndShortCommit() {
        XCTAssertEqual(BuildLabel.make(version: "0.1.0", build: "1", run: "42", commit: "74947d5abc"),
                       "0.1.0 (1) · run 42 · 74947d5")
    }

    func testUnsetSettingsReadAsDev() {
        XCTAssertEqual(BuildLabel.make(version: "0.1.0", build: "1", run: "$(NOOP_BUILD_RUN)", commit: ""),
                       "0.1.0 (1) · dev")
        XCTAssertEqual(BuildLabel.make(version: nil, build: nil, run: nil, commit: nil), "? · dev")
    }
}
