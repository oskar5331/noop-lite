import Foundation
import Combine
import WhoopProtocol
import WhoopStore

/// The app's read side: per-night summaries for History and the CSV/JSON export.
///
/// noop-lite replacement for upstream's 3.5k-line `Repository` (which also fed the scoring engine,
/// imports and the dashboard caches). It reads the same `WhoopStore` BLEManager writes to — the store
/// BLEManager opened (`BLEManager.openStore`), so there is one connection per process.
@MainActor
final class Repository: ObservableObject {
    @Published private(set) var nights: [NightSummary] = []
    @Published private(set) var isLoading = false
    @Published private(set) var lastError: String?
    /// Heart-rate coverage since local midnight (continuous sync status in Settings).
    @Published private(set) var todayCoverage: HRCoverage.Summary?
    /// Steps since local midnight from the strap's step counter (Now ring). nil until read.
    @Published private(set) var stepsToday: Int?

    private(set) var store: WhoopStore?
    var deviceId: String

    static let historyNights = 14
    /// Upper bound on rows read per night window (≈ one sample per second for 18 h, plus slack).
    static let perNightLimit = 200_000

    init(deviceId: String) { self.deviceId = deviceId }

    func attach(store: WhoopStore) { self.store = store }

    /// Recompute the last `historyNights` nights. Cheap enough to run after every sync.
    func refresh(now: Date = Date(), calendar: Calendar = .current) async {
        guard let store else { return }
        isLoading = true
        defer { isLoading = false }
        var out: [NightSummary] = []
        for offset in 0..<Self.historyNights {
            guard let day = calendar.date(byAdding: .day, value: -offset, to: now) else { continue }
            let w = NightMetrics.window(forNightEnding: day, calendar: calendar)
            do {
                async let hr = store.hrSamples(deviceId: deviceId, from: w.start, to: w.end - 1, limit: Self.perNightLimit)
                async let rr = store.rrIntervals(deviceId: deviceId, from: w.start, to: w.end - 1, limit: Self.perNightLimit)
                async let sleep = store.sleepStateSamples(deviceId: deviceId, from: w.start, to: w.end - 1, limit: Self.perNightLimit)
                let (h, r, s) = try await (hr, rr, sleep)
                guard !h.isEmpty || !r.isEmpty || !s.isEmpty else { continue }
                out.append(NightMetrics.summarize(day: Self.dayKey(day, calendar: calendar), window: w,
                                                  hr: h, rr: r, sleep: s))
                lastError = nil
            } catch {
                lastError = "Couldn't read night \(Self.dayKey(day, calendar: calendar)): \(error.localizedDescription)"
            }
        }
        nights = out
        await refreshCoverage(now: now, calendar: calendar)
    }

    /// Recompute today's heart-rate coverage and step total (midnight → now).
    func refreshCoverage(now: Date = Date(), calendar: Calendar = .current) async {
        guard let store else { return }
        let from = Int(calendar.startOfDay(for: now).timeIntervalSince1970)
        let to = Int(now.timeIntervalSince1970)
        guard let hr = try? await store.hrSamples(deviceId: deviceId, from: from, to: to - 1,
                                                  limit: Self.perNightLimit) else { return }
        todayCoverage = HRCoverage.summarize(timestamps: hr.map(\.ts), from: from, to: to)
        if let steps = try? await store.stepSamples(deviceId: deviceId, from: from, to: to, limit: Self.perNightLimit) {
            stepsToday = StepTotals.total(steps)
        }
    }

    /// Size of the database files on disk (Settings → storage). nil before the store opens.
    func databaseSizeBytes() async -> Int64? {
        await store?.databaseFileSizeBytes()
    }

    static func dayKey(_ d: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    // MARK: - Export

    enum ExportFormat: String, CaseIterable, Identifiable {
        case csv, json
        var id: String { rawValue }
    }

    /// Write the export for the last `days` days into a fresh temp folder and return the file URLs.
    /// CSV: nights.csv, heart_rate.csv, rr_intervals.csv, battery.csv. JSON: one noop-lite-export.json.
    func export(_ format: ExportFormat, days: Int = 30, now: Date = Date()) async throws -> [URL] {
        guard let store else { throw ExportError.storeNotReady }
        let to = Int(now.timeIntervalSince1970)
        let from = to - days * 86_400
        let limit = 5_000_000
        let hr = try await store.hrSamples(deviceId: deviceId, from: from, to: to, limit: limit)
        let rr = try await store.rrIntervals(deviceId: deviceId, from: from, to: to, limit: limit)
        let battery = try await store.batterySamples(deviceId: deviceId, from: from, to: to, limit: limit)
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("noop-lite-export-\(Int(now.timeIntervalSince1970))", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        switch format {
        case .csv:
            let files: [(String, String)] = [
                ("nights.csv", ExportFormatter.nightsCSV(nights)),
                ("heart_rate.csv", ExportFormatter.hrCSV(hr)),
                ("rr_intervals.csv", ExportFormatter.rrCSV(rr)),
                ("battery.csv", ExportFormatter.batteryCSV(battery)),
            ]
            return try files.map { name, body in
                let url = dir.appendingPathComponent(name)
                try Data(body.utf8).write(to: url, options: .atomic)
                return url
            }
        case .json:
            let url = dir.appendingPathComponent("noop-lite-export.json")
            try ExportFormatter.json(deviceId: deviceId, from: from, to: to, nights: nights,
                                     hr: hr, rr: rr, battery: battery).write(to: url, options: .atomic)
            return [url]
        }
    }

    enum ExportError: LocalizedError {
        case storeNotReady
        var errorDescription: String? { "The database isn't open yet — connect the strap once, then try again." }
    }
}

/// Pure export formatting (unit-tested).
enum ExportFormatter {
    static func nightsCSV(_ nights: [NightSummary]) -> String {
        var lines = ["day,sleep_minutes,resting_hr_bpm,hrv_rmssd_ms,hr_samples,rr_intervals"]
        for n in nights {
            lines.append([n.day,
                          n.sleepSeconds.map { String($0 / 60) } ?? "",
                          n.restingHR.map(String.init) ?? "",
                          n.hrvRmssd.map { String(format: "%.1f", $0) } ?? "",
                          String(n.hrSamples), String(n.rrIntervals)].joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    static func hrCSV(_ s: [HRSample]) -> String {
        (["unix_s,bpm"] + s.map { "\($0.ts),\($0.bpm)" }).joined(separator: "\n") + "\n"
    }

    static func rrCSV(_ s: [RRInterval]) -> String {
        (["unix_s,rr_ms"] + s.map { "\($0.ts),\($0.rrMs)" }).joined(separator: "\n") + "\n"
    }

    static func batteryCSV(_ s: [BatterySample]) -> String {
        (["unix_s,soc_pct,mv"] + s.map { "\($0.ts),\($0.soc.map { String($0) } ?? ""),\($0.mv.map(String.init) ?? "")" })
            .joined(separator: "\n") + "\n"
    }

    struct Payload: Codable {
        struct HR: Codable { let ts: Int; let bpm: Int }
        struct RR: Codable { let ts: Int; let rrMs: Int }
        struct Battery: Codable { let ts: Int; let socPct: Double?; let mv: Int? }
        let app: String
        let deviceId: String
        let fromUnix: Int
        let toUnix: Int
        let nights: [NightSummary]
        let heartRate: [HR]
        let rrIntervals: [RR]
        let battery: [Battery]
    }

    static func json(deviceId: String, from: Int, to: Int, nights: [NightSummary],
                     hr: [HRSample], rr: [RRInterval], battery: [BatterySample]) throws -> Data {
        let p = Payload(app: "noop-lite", deviceId: deviceId, fromUnix: from, toUnix: to, nights: nights,
                        heartRate: hr.map { .init(ts: $0.ts, bpm: $0.bpm) },
                        rrIntervals: rr.map { .init(ts: $0.ts, rrMs: $0.rrMs) },
                        battery: battery.map { .init(ts: $0.ts, socPct: $0.soc, mv: $0.mv) })
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try enc.encode(p)
    }
}
