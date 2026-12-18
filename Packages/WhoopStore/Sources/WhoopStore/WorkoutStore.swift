import Foundation
import GRDB

// Workout recording storage (migration v49-workouts). A workout row is written at start with
// `endedAt` nil and closed at end; the newest open row is how the app resumes after being killed.

/// One recorded workout. `endedAt` is nil while it is still recording; `activity` is nil for Quick start.
public struct WorkoutRecord: Equatable {
    public let id: Int64
    public let deviceId: String
    public let activity: String?
    public let placement: String
    public let heavyData: Bool
    public let startedAt: Int          // unix seconds
    public let endedAt: Int?           // unix seconds, nil = still recording
    public let reviewed: Bool
    public let appVersion: String?

    public init(id: Int64, deviceId: String, activity: String?, placement: String, heavyData: Bool,
                startedAt: Int, endedAt: Int?, reviewed: Bool, appVersion: String?) {
        self.id = id; self.deviceId = deviceId; self.activity = activity; self.placement = placement
        self.heavyData = heavyData; self.startedAt = startedAt; self.endedAt = endedAt
        self.reviewed = reviewed; self.appVersion = appVersion
    }
}

/// One mark on a workout. `tsMs` is phone time; `strapTs` is the strap's own event time (double-tap only).
public struct WorkoutMark: Equatable {
    public let id: Int64
    public let workoutId: Int64
    public let tsMs: Int64             // unix milliseconds, phone clock
    public let source: String          // "button" or "strap"
    public let strapTs: Int?           // unix seconds

    public init(id: Int64, workoutId: Int64, tsMs: Int64, source: String, strapTs: Int?) {
        self.id = id; self.workoutId = workoutId; self.tsMs = tsMs; self.source = source
        self.strapTs = strapTs
    }
}

/// Heart-rate facts over a workout's time range. Nil on the summary when there are no samples.
public struct WorkoutHRStats: Equatable {
    public let avgBpm: Double
    public let maxBpm: Int
    public let minBpm: Int
    public let sampleCount: Int

    public init(avgBpm: Double, maxBpm: Int, minBpm: Int, sampleCount: Int) {
        self.avgBpm = avgBpm; self.maxBpm = maxBpm; self.minBpm = minBpm; self.sampleCount = sampleCount
    }
}

public struct WorkoutSummary: Equatable {
    public let record: WorkoutRecord
    public let markCount: Int
    public let hr: WorkoutHRStats?

    public init(record: WorkoutRecord, markCount: Int, hr: WorkoutHRStats?) {
        self.record = record; self.markCount = markCount; self.hr = hr
    }
}

extension WhoopStore {

    @discardableResult
    public func startWorkout(deviceId: String, activity: String?, placement: String, heavyData: Bool,
                             startedAt: Int, appVersion: String?) async throws -> Int64 {
        try syncWrite { db in
            // Only one workout records at a time: a stale open row (an earlier session the app never
            // ended) is closed at this start, so `openWorkout` can never resurrect it later.
            let stale = try Int64.fetchAll(db, sql: "SELECT id FROM workout_session WHERE ended_at IS NULL")
            for id in stale { try WorkoutStoreSQL.close(db, id: id, endedAt: startedAt) }
            try db.execute(sql: """
                INSERT INTO workout_session (device_id, activity, placement, heavy_data, started_at, app_version)
                VALUES (?, ?, ?, ?, ?, ?)
                """, arguments: [deviceId, activity, placement, heavyData ? 1 : 0, startedAt, appVersion])
            return db.lastInsertedRowID
        }
    }

    /// Closes the workout and, if it has no period yet, inserts one default period covering the session.
    /// A workout that has already ended keeps its first end time (a retry or resume can't move it).
    public func endWorkout(id: Int64, endedAt: Int) async throws {
        try syncWrite { db in try WorkoutStoreSQL.close(db, id: id, endedAt: endedAt) }
    }

    public func addWorkoutMark(workoutId: Int64, tsMs: Int64, source: String, strapTs: Int?) async throws {
        try syncWrite { db in
            try db.execute(sql: """
                INSERT INTO workout_session_mark (workout_id, ts_ms, source, strap_ts) VALUES (?, ?, ?, ?)
                """, arguments: [workoutId, tsMs, source, strapTs])
        }
    }

    /// The newest workout that has not ended, for resuming after the app was killed.
    public func openWorkout() async throws -> WorkoutRecord? {
        try syncRead { db in
            try Row.fetchOne(db, sql: """
                SELECT \(WorkoutStoreSQL.recordColumns) FROM workout_session
                WHERE ended_at IS NULL ORDER BY started_at DESC, id DESC LIMIT 1
                """).map(WorkoutStoreSQL.record)
        }
    }

    public func workoutMarks(workoutId: Int64) async throws -> [WorkoutMark] {
        try syncRead { db in
            try Row.fetchAll(db, sql: """
                SELECT id, workout_id, ts_ms, source, strap_ts FROM workout_session_mark
                WHERE workout_id = ? ORDER BY ts_ms ASC, id ASC
                """, arguments: [workoutId]).map {
                WorkoutMark(id: $0["id"], workoutId: $0["workout_id"], tsMs: $0["ts_ms"],
                            source: $0["source"], strapTs: $0["strap_ts"])
            }
        }
    }

    /// Newest first. An open workout is measured up to `now`, so the list can show it live.
    public func workoutSummaries(limit: Int, now: Int) async throws -> [WorkoutSummary] {
        try syncRead { db in
            let rows = try Row.fetchAll(db, sql: """
                SELECT \(WorkoutStoreSQL.recordColumns) FROM workout_session
                ORDER BY started_at DESC, id DESC LIMIT ?
                """, arguments: [limit])
            return try rows.map { row in
                let record = WorkoutStoreSQL.record(row)
                let marks = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM workout_session_mark WHERE workout_id = ?",
                                             arguments: [record.id]) ?? 0
                let end = record.endedAt ?? now
                let stats = try Row.fetchOne(db, sql: """
                    SELECT AVG(bpm) AS avg, MAX(bpm) AS hi, MIN(bpm) AS lo, COUNT(*) AS n FROM hrSample
                    WHERE deviceId = ? AND ts >= ? AND ts <= ?
                    """, arguments: [record.deviceId, record.startedAt, end])
                let count: Int = stats?["n"] ?? 0
                var hr: WorkoutHRStats?
                if count > 0, let avg: Double = stats?["avg"], let hi: Int = stats?["hi"],
                   let lo: Int = stats?["lo"] {
                    hr = WorkoutHRStats(avgBpm: avg, maxBpm: hi, minBpm: lo, sampleCount: count)
                }
                return WorkoutSummary(record: record, markCount: marks, hr: hr)
            }
        }
    }
}

private enum WorkoutStoreSQL {
    /// Sets `ended_at` only on a still-open workout, then adds the default whole-session period.
    static func close(_ db: Database, id: Int64, endedAt: Int) throws {
        try db.execute(sql: "UPDATE workout_session SET ended_at = ? WHERE id = ? AND ended_at IS NULL",
                       arguments: [endedAt, id])
        guard db.changesCount > 0,
              let startedAt = try Int.fetchOne(db, sql: "SELECT started_at FROM workout_session WHERE id = ?",
                                               arguments: [id]) else { return }
        let periods = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM workout_session_period WHERE workout_id = ?",
                                       arguments: [id]) ?? 0
        if periods == 0 {
            try db.execute(sql: "INSERT INTO workout_session_period (workout_id, start_ts, end_ts) VALUES (?, ?, ?)",
                           arguments: [id, startedAt, endedAt])
        }
    }

    static let recordColumns = """
        id, device_id, activity, placement, heavy_data, started_at, ended_at, reviewed, app_version
        """

    static func record(_ row: Row) -> WorkoutRecord {
        WorkoutRecord(id: row["id"], deviceId: row["device_id"], activity: row["activity"],
                      placement: row["placement"], heavyData: (row["heavy_data"] as Int) != 0,
                      startedAt: row["started_at"], endedAt: row["ended_at"],
                      reviewed: (row["reviewed"] as Int) != 0, appVersion: row["app_version"])
    }
}
