import XCTest
import WhoopProtocol
import WhoopStore
@testable import NoopLite

/// Export through the real `Repository` over a temp on-disk `WhoopStore`, with a fixed `now`.
@MainActor
final class RepositoryTests: XCTestCase {
    private let deviceId = "test-whoop"
    private let nowSeconds = 1_781_049_600                       // 2026-06-10 00:00 UTC
    private var now: Date { Date(timeIntervalSince1970: TimeInterval(nowSeconds)) }

    private func makeRepository() async throws -> Repository {
        let (store, dir) = try await makeTempStore()
        removeAfterTest(dir)
        try await store.insert(Streams(hr: [HRSample(ts: nowSeconds - 120, bpm: 52),
                                            HRSample(ts: nowSeconds - 60, bpm: 55)],
                                       rr: [RRInterval(ts: nowSeconds - 120, rrMs: 800),
                                            RRInterval(ts: nowSeconds - 60, rrMs: 812)],
                                       battery: [BatterySample(ts: nowSeconds - 30, soc: 87.5, mv: 4_050)]),
                               deviceId: deviceId)
        let repo = Repository(deviceId: deviceId)
        repo.attach(store: store)
        return repo
    }

    private func removeAfterTest(_ dir: URL) {
        addTeardownBlock {
            // swiftlint:disable:next unexplained_try_optional - reason: best-effort temp cleanup; a leftover temp dir must not fail a test
            try? FileManager.default.removeItem(at: dir)
        }
    }

    private func lines(_ url: URL) throws -> [String] {
        try String(contentsOf: url, encoding: .utf8).split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
    }

    private func csvFile(_ name: String, in urls: [URL]) throws -> URL {
        try XCTUnwrap(urls.first { $0.lastPathComponent == name }, "missing \(name)")
    }

    func testExportWithoutStoreThrowsStoreNotReady() async {
        let repo = Repository(deviceId: deviceId)
        do {
            _ = try await repo.export(.csv, now: now)
            XCTFail("expected storeNotReady")
        } catch {
            XCTAssertTrue(error is Repository.ExportError)
        }
    }

    func testCSVExportWritesFourFiles() async throws {
        let urls = try await makeRepository().export(.csv, now: now)
        removeAfterTest(urls[0].deletingLastPathComponent())
        XCTAssertEqual(urls.map(\.lastPathComponent), ["nights.csv", "heart_rate.csv", "rr_intervals.csv", "battery.csv"])
    }

    func testCSVHeartRateHasHeaderAndRowsInOrder() async throws {
        let urls = try await makeRepository().export(.csv, now: now)
        removeAfterTest(urls[0].deletingLastPathComponent())
        XCTAssertEqual(try lines(csvFile("heart_rate.csv", in: urls)),
                       ["unix_s,bpm", "\(nowSeconds - 120),52", "\(nowSeconds - 60),55"])
    }

    func testCSVRRIntervalsHaveHeaderAndRows() async throws {
        let urls = try await makeRepository().export(.csv, now: now)
        removeAfterTest(urls[0].deletingLastPathComponent())
        XCTAssertEqual(try lines(csvFile("rr_intervals.csv", in: urls)),
                       ["unix_s,rr_ms", "\(nowSeconds - 120),800", "\(nowSeconds - 60),812"])
    }

    func testCSVBatteryHasHeaderAndRow() async throws {
        let urls = try await makeRepository().export(.csv, now: now)
        removeAfterTest(urls[0].deletingLastPathComponent())
        let rows = try lines(csvFile("battery.csv", in: urls))
        XCTAssertEqual(rows.first, "unix_s,soc_pct,mv")
        XCTAssertEqual(rows.count, 2)
        XCTAssertTrue(rows[1].hasPrefix("\(nowSeconds - 30),"), rows[1])
        XCTAssertTrue(rows[1].hasSuffix(",4050"), rows[1])
    }

    func testCSVNightsIsHeaderOnlyBeforeRefresh() async throws {
        let urls = try await makeRepository().export(.csv, now: now)
        removeAfterTest(urls[0].deletingLastPathComponent())
        XCTAssertEqual(try lines(csvFile("nights.csv", in: urls)),
                       ["day,sleep_minutes,resting_hr_bpm,hrv_rmssd_ms,hr_samples,rr_intervals"])
    }

    func testCSVExportExcludesRowsOlderThanTheWindow() async throws {
        let urls = try await makeRepository().export(.csv, days: 0, now: now)
        removeAfterTest(urls[0].deletingLastPathComponent())
        XCTAssertEqual(try lines(csvFile("heart_rate.csv", in: urls)), ["unix_s,bpm"])
    }

    func testJSONExportDecodesBackToTheStoredRows() async throws {
        let urls = try await makeRepository().export(.json, days: 1, now: now)
        removeAfterTest(urls[0].deletingLastPathComponent())
        XCTAssertEqual(urls.map(\.lastPathComponent), ["noop-lite-export.json"])
        let p = try JSONDecoder().decode(ExportFormatter.Payload.self, from: Data(contentsOf: urls[0]))
        XCTAssertEqual(p.app, "noop-lite")
        XCTAssertEqual(p.deviceId, deviceId)
        XCTAssertEqual(p.toUnix, nowSeconds)
        XCTAssertEqual(p.fromUnix, nowSeconds - 86_400)
        XCTAssertEqual(p.heartRate.map(\.bpm), [52, 55])
        XCTAssertEqual(p.rrIntervals.map(\.rrMs), [800, 812])
        XCTAssertEqual(p.battery.count, 1)
        XCTAssertEqual(p.battery.first?.mv, 4_050)
        XCTAssertEqual(p.battery.first?.socPct, 87.5)
    }
}
