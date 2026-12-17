import XCTest
import GRDB
import WhoopProtocol
@testable import WhoopStore

final class WorkoutStoreTests: XCTestCase {
    private let device = "my-whoop"

    private func start(_ store: WhoopStore, at ts: Int, activity: String? = "Running") async throws -> Int64 {
        try await store.startWorkout(deviceId: device, activity: activity, placement: "leftWrist",
                                     heavyData: false, startedAt: ts, appVersion: "1.0")
    }

    func test_start_then_end_inserts_one_default_period() async throws {
        let store = try await WhoopStore.inMemory()
        let id = try await start(store, at: 1000)
        let open = try await store.openWorkout()
        XCTAssertEqual(open?.id, id)
        XCTAssertNil(open?.endedAt)
        XCTAssertEqual(open?.activity, "Running")
        XCTAssertEqual(open?.placement, "leftWrist")
        XCTAssertEqual(open?.heavyData, false)
        XCTAssertEqual(open?.reviewed, false)
        XCTAssertEqual(open?.appVersion, "1.0")

        try await store.endWorkout(id: id, endedAt: 4600)
        try await store.endWorkout(id: id, endedAt: 5000)   // already ended: end time and period stay
        let periods = try await store.dbWriter.read { db in
            try Row.fetchAll(db, sql: "SELECT start_ts, end_ts FROM workout_session_period WHERE workout_id = ?",
                             arguments: [id])
        }
        XCTAssertEqual(periods.count, 1)
        XCTAssertEqual(periods.first?["start_ts"] as Int?, 1000)
        XCTAssertEqual(periods.first?["end_ts"] as Int?, 4600)
        let stillOpen = try await store.openWorkout()
        XCTAssertNil(stillOpen)
    }

    func test_end_keeps_existing_period() async throws {
        let store = try await WhoopStore.inMemory()
        let id = try await start(store, at: 1000)
        try await store.dbWriter.write { db in
            try db.execute(sql: "INSERT INTO workout_session_period (workout_id, start_ts, end_ts) VALUES (?, 1000, 1500)",
                           arguments: [id])
        }
        try await store.endWorkout(id: id, endedAt: 2000)
        let count = try await store.dbWriter.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM workout_session_period") ?? -1
        }
        XCTAssertEqual(count, 1)
    }

    func test_marks_round_trip_in_time_order() async throws {
        let store = try await WhoopStore.inMemory()
        let id = try await start(store, at: 1000, activity: nil)
        try await store.addWorkoutMark(workoutId: id, tsMs: 2_000_500, source: "strap", strapTs: 2000)
        try await store.addWorkoutMark(workoutId: id, tsMs: 1_500_000, source: "button", strapTs: nil)
        let marks = try await store.workoutMarks(workoutId: id)
        XCTAssertEqual(marks.map(\.tsMs), [1_500_000, 2_000_500])
        XCTAssertEqual(marks.map(\.source), ["button", "strap"])
        XCTAssertEqual(marks.last?.strapTs, 2000)
        XCTAssertNil(marks.first?.strapTs)
    }

    func test_start_closes_a_stale_open_workout() async throws {
        let store = try await WhoopStore.inMemory()
        let first = try await start(store, at: 1000)
        let second = try await start(store, at: 2000)
        let newest = try await store.openWorkout()
        XCTAssertEqual(newest?.id, second)
        let firstEnd = try await store.dbWriter.read { db in
            try Int.fetchOne(db, sql: "SELECT ended_at FROM workout_session WHERE id = ?", arguments: [first])
        }
        XCTAssertEqual(firstEnd, 2000)
        try await store.endWorkout(id: second, endedAt: 2500)
        let afterEnd = try await store.openWorkout()
        XCTAssertNil(afterEnd)
    }

    func test_summaries_newest_first_with_hr_stats_and_marks() async throws {
        let store = try await WhoopStore.inMemory()
        try await store.upsertDevice(id: device, mac: nil, name: nil)
        let hr = [100, 110, 120, 130].enumerated().map { HRSample(ts: 1000 + $0.offset * 10, bpm: $0.element) }
        _ = try await store.insert(Streams(hr: hr + [HRSample(ts: 5000, bpm: 60)]), deviceId: device)
        let ended = try await start(store, at: 1000)
        try await store.endWorkout(id: ended, endedAt: 1030)
        try await store.addWorkoutMark(workoutId: ended, tsMs: 1_010_000, source: "button", strapTs: nil)
        let quick = try await start(store, at: 4000, activity: nil)

        let summaries = try await store.workoutSummaries(limit: 10, now: 4500)
        XCTAssertEqual(summaries.map(\.record.id), [quick, ended])
        XCTAssertNil(summaries[0].hr, "no samples in 4000...4500")
        XCTAssertEqual(summaries[0].markCount, 0)
        XCTAssertEqual(summaries[1].markCount, 1)
        XCTAssertEqual(summaries[1].hr, WorkoutHRStats(avgBpm: 115, maxBpm: 130, minBpm: 100, sampleCount: 4))

        // An open workout is measured up to `now`.
        let later = try await store.workoutSummaries(limit: 10, now: 5000)
        XCTAssertEqual(later[0].hr?.sampleCount, 1)
        XCTAssertEqual(later[0].hr?.maxBpm, 60)
        let limited = try await store.workoutSummaries(limit: 1, now: 5000)
        XCTAssertEqual(limited.count, 1)
    }

    func test_migration_from_v48_creates_workout_tables() async throws {
        let dbQueue = try DatabaseQueue()
        try WhoopStore.makeMigrator().migrate(dbQueue, upTo: "v48-ecg-waveform")
        let before = try await dbQueue.read { db in try db.tableExists("workout_session") }
        XCTAssertFalse(before)
        try WhoopStore.makeMigrator().migrate(dbQueue)
        try await dbQueue.read { db in
            for table in ["workout_session", "workout_session_period", "workout_session_mark"] {
                XCTAssertTrue(try db.tableExists(table), table)
            }
            let cols = try db.columns(in: "workout_session").map(\.name)
            XCTAssertEqual(cols, ["id", "device_id", "activity", "placement", "heavy_data", "started_at",
                                  "ended_at", "reviewed", "app_version"])
        }
    }

    func test_deleteAllData_clears_workouts_of_that_device_only() async throws {
        let store = try await WhoopStore.inMemory()
        let mine = try await start(store, at: 1000)
        try await store.addWorkoutMark(workoutId: mine, tsMs: 1, source: "button", strapTs: nil)
        try await store.endWorkout(id: mine, endedAt: 2000)
        _ = try await store.startWorkout(deviceId: "other", activity: nil, placement: "leftWrist",
                                         heavyData: false, startedAt: 3000, appVersion: nil)
        try await store.deleteAllData(deviceId: device)
        let remaining = try await store.workoutSummaries(limit: 10, now: 4000)
        XCTAssertEqual(remaining.map(\.record.deviceId), ["other"])
        let orphans = try await store.dbWriter.read { db in
            try Int.fetchOne(db, sql: "SELECT (SELECT COUNT(*) FROM workout_session_mark) + (SELECT COUNT(*) FROM workout_session_period)") ?? -1
        }
        XCTAssertEqual(orphans, 0)
    }

    func test_deleting_workout_cascades() async throws {
        let store = try await WhoopStore.inMemory()
        let id = try await start(store, at: 1000)
        try await store.addWorkoutMark(workoutId: id, tsMs: 1, source: "button", strapTs: nil)
        try await store.endWorkout(id: id, endedAt: 2000)
        let left = try await store.dbWriter.write { db -> Int in
            try db.execute(sql: "DELETE FROM workout_session WHERE id = ?", arguments: [id])
            return try Int.fetchOne(db, sql: "SELECT (SELECT COUNT(*) FROM workout_session_mark) + (SELECT COUNT(*) FROM workout_session_period)") ?? -1
        }
        XCTAssertEqual(left, 0)
    }
}
