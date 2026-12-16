import Foundation
import WhoopProtocol
import WhoopStore

/// The subset of WhoopStore the Collector needs. A protocol so tests can inject a spy
/// (WhoopStore is `final`). WhoopStore conforms via the extension below.
/// Not @MainActor — the WhoopStore actor's async methods satisfy the async requirements;
/// a @MainActor SpyStore in tests also conforms (async witnesses hop actors).
protocol StoreWriting: AnyObject {
    @discardableResult
    func insert(_ streams: Streams, deviceId: String) async throws
        -> (hr: Int, rr: Int, events: Int, battery: Int,
            spo2: Int, skinTemp: Int, resp: Int, gravity: Int)
}
extension WhoopStore: StoreWriting {}

/// Cadence: flush after this many buffered frames OR this many seconds since the last
/// flush — whichever first. Also flushed explicitly on disconnect/foreground.
struct CollectorPolicy {
    var maxFrames: Int
    var maxInterval: TimeInterval
    /// Defensive cap on the PRE-CLOCK buffer only (see `ingest`). Generous default —
    /// ~4096 frames at ~60 bytes/frame is ~240KB, far beyond the handful seen pre-clock
    /// normally. Custom init keeps `.init(maxFrames:maxInterval:)` call sites compiling.
    var maxPreClockFrames: Int
    init(maxFrames: Int, maxInterval: TimeInterval, maxPreClockFrames: Int = 4096) {
        self.maxFrames = maxFrames
        self.maxInterval = maxInterval
        self.maxPreClockFrames = maxPreClockFrames
    }
    static let `default` = CollectorPolicy(maxFrames: 64, maxInterval: 30, maxPreClockFrames: 4096)
}

/// Buffers complete (reassembled) frames and periodically persists them:
/// parse → extractStreams(clockRef) → store.insert (DECODED FIRST, durable) →
/// store.enqueueRawBatch (raw, transient outbox) → clear buffer.
/// Because decoded is committed before raw is queued, pruning raw never loses a metric.
@MainActor
final class Collector {
    private let store: StoreWriting
    /// Concrete store for prune + stats (the StoreWriting seam covers the hot insert/enqueue path;
    /// prune/stats are infrequent so a direct reference is clearer than widening the protocol).
    private let concreteStore: WhoopStore?
    /// Device id new samples persist under. MUTABLE so a WHOOP↔WHOOP switch (BLEManager.setActiveDeviceId)
    /// re-attributes the next flush/standard-HR persist immediately, rather than freezing the id captured
    /// at construction. Single-WHOOP never switches, so this stays "my-whoop" exactly as a `let` would have.
    var deviceId: String
    private let policy: CollectorPolicy
    private let now: () -> Int
    private let monotonic: () -> TimeInterval

    /// Set once the GET_CLOCK correlation lands (E1). Until then, frames buffer un-persisted.
    var clockRef: ClockRef?
    /// Strap family for the LIVE decode path. WHOOP 4.0 (default) parses the 4.0 envelope; 5/MG
    /// parses the puffin envelope (records sit at +4 offsets). Set by BLEManager.configureCollector‐
    /// Family alongside an identity clockRef — 5/MG live timestamps are already real-unix seconds.
    var family: DeviceFamily = .whoop4
    /// #47: buffer the (raw frame, pre-parsed) pair. The raw bytes are still needed for the raw-capture
    /// outbox; the parse is the one the BLE seam already did, so `flush` doesn't re-decode the batch.
    private var buffer: [(frame: [UInt8], parsed: ParsedFrame)] = []
    /// #1118: strap-log sink for the per-transport R-R census. Optional and defaulted to nil so the
    /// test fakes that construct a Collector are untouched; `BLEManager` wires its own `log`.
    private let log: ((String) -> Void)?
    /// #1635: rows ACCEPTED per stream, handed up so `BLEManager` can tally them per LINK and say which
    /// streams banked when it writes the link epitaph. The counts already exist — `StreamStore.insert`
    /// returns them and the standard-HR path already binds them for its own trace line — so this carries
    /// a measurement that was being discarded, rather than taking a new one.
    private let onBanked: ((BankedCounts) -> Void)?

    /// Consecutive live-persist failures per transport, and when each last reported.
    ///
    /// Kept PER TRANSPORT because the standard 0x2A37 path and the puffin REALTIME_DATA path (#1118) fail
    /// independently — a shared counter would let one path's success reset the other's run and report a
    /// persistent failure as a string of first-failures. @MainActor isolation makes these safe without a
    /// lock; the Kotlin twin uses AtomicInteger because its two flushes can run concurrently on the io
    /// scope, and there the count is the load-bearing distinction between a transient and a run.
    private var stdInsertFailures = 0
    private var realtimeInsertFailures = 0

    /// Standard 0x2A37 HR/RR/contact buffer — the reliable, always-on stream, recorded continuously
    /// (independent of the custom realtime stream or which screen is open).
    private var stdHR: [HRSample] = []
    private var stdRR: [RRInterval] = []
    private var stdContact: [WhoopEvent] = []
    /// Last contact state buffered, so only transitions are recorded. See `shouldRecordContact`.
    private var lastStdContact: StandardHRContact?
    private var batchStartedAt: TimeInterval

    /// The per-stream accepted-row counts `StreamStore.insert` returns, named so the closure that carries
    /// them is readable at both ends.
    typealias BankedCounts = (hr: Int, rr: Int, events: Int, battery: Int,
                              spo2: Int, skinTemp: Int, resp: Int, gravity: Int)

    init(store: StoreWriting, deviceId: String,
         policy: CollectorPolicy = .default,
         log: ((String) -> Void)? = nil,
         onBanked: ((BankedCounts) -> Void)? = nil,
         now: @escaping () -> Int = { Int(Date().timeIntervalSince1970) },
         monotonic: @escaping () -> TimeInterval = { Date().timeIntervalSinceReferenceDate }) {
        self.store = store; self.deviceId = deviceId; self.policy = policy
        self.log = log
        self.onBanked = onBanked
        self.now = now; self.monotonic = monotonic
        self.batchStartedAt = monotonic()
        self.concreteStore = store as? WhoopStore
    }

    /// Max persisted HR sample ts (the biometric "data frontier" for the stuck-strap watchdog).
    /// nil if there's no concrete store or nothing persisted yet. Mirrors storageStats().
    func latestHRSampleTs() async -> Int? {
        guard let s = concreteStore else { return nil }
        return try? await s.latestHRSampleTs(deviceId: deviceId)
    }

    /// Parse-then-buffer shim (#47). Kept for callers/tests that pass raw bytes; the live seam calls
    /// `ingest(frame:parsed:)` with the parse it already did.
    func ingest(_ frame: [UInt8]) {
        ingest(frame: frame, parsed: parseFrame(frame, family: family))
    }

    /// Buffer one complete frame + its pre-parsed decode (synchronous: preserves delegate arrival order).
    /// Auto-flushes via a detached Task when the cadence threshold is hit (flush is async). (#47)
    func ingest(frame: [UInt8], parsed: ParsedFrame) {
        #if DEBUG
        assert(parsed == parseFrame(frame, family: family),
               "Collector.ingest: threaded ParsedFrame != fresh parse (#47 parse-once invariant)")
        #endif
        buffer.append((frame, parsed))
        // Pre-clock only: bound memory if GET_CLOCK never lands while data keeps flowing.
        // Drop OLDEST beyond the cap (keep most recent). Post-clock this branch is skipped —
        // the cadence flush below bounds the buffer instead.
        if clockRef == nil && buffer.count > policy.maxPreClockFrames {
            buffer.removeFirst(buffer.count - policy.maxPreClockFrames)
        }
        guard clockRef != nil else { return }   // can't correlate ts yet → keep buffering
        if buffer.count >= policy.maxFrames || (monotonic() - batchStartedAt) >= policy.maxInterval {
            Task { @MainActor in await self.flush() }
        }
    }


    /// Persist + queue everything buffered. No-op when empty or before a clock ref exists.
    /// Buffer is snapshotted and cleared SYNCHRONOUSLY before the first await so that any
    /// concurrent ingest() calls during persistence accumulate into the NEXT batch cleanly.
    func flush() async {
        guard let ref = clockRef, !buffer.isEmpty else { return }
        // SNAPSHOT + CLEAR before any await: decoded-before-raw ordering AND the
        // buffer-snapshot-before-await invariant are both satisfied here.
        let batch = buffer
        buffer.removeAll(keepingCapacity: true)

        let parsed = batch.map(\.parsed)        // #47: the seam already decoded these — don't re-parse
        let streams = extractStreams(parsed, deviceClockRef: ref.device, wallClockRef: ref.wall,
                                     family: family)
        // #1118: the SECOND live transport. `flushStandardHR` stamps a beat at the second it arrived over
        // 0x2A37; this one stamps it from the strap's own record clock. The same beat reaching both lands
        // on two different seconds, which no same-second de-dup can collapse — the signature every
        // affected night prints as `crossSecondOverCount`.
        do {
            let inserted = try await store.insert(streams, deviceId: deviceId)   // DECODED FIRST (durable)
            realtimeInsertFailures = 0
            onBanked?(inserted)
        } catch {
            // Re-buffer at the front so these frames (and their parses) are retried on the next cadence.
            buffer.insert(contentsOf: batch, at: 0)
            // Swallowing this made the census above read like success: a store rejecting everything still
            // reported what was OFFERED, with nothing to say none of it landed.
            realtimeInsertFailures += 1
            log?("live-realtime insert failed: \(error.localizedDescription) consecutive=\(realtimeInsertFailures)")
            return
        }
        // Reset only after a successful insert so the interval trigger keeps firing if
        // inserts fail (batchStartedAt must NOT advance on a failed drain).
        batchStartedAt = monotonic()
    }

    // MARK: - Standard 0x2A37 HR/RR (continuous recording)

    /// Buffer one standard Heart-Rate-Measurement reading. No clock correlation needed —
    /// these carry a wall-clock `ts` directly. Auto-flushes ~every 30 readings (~30s).
    func ingestStandardHR(hr: Int, rr: [Int], contact: StandardHRContact? = nil,
                          family: DeviceFamily? = nil, at ts: Int) {
        let acceptedHR = (30...220).contains(hr) ? 1 : 0
        let acceptedRR = rr.filter { (250...3000).contains($0) }
        if acceptedHR == 1 { stdHR.append(HRSample(ts: ts, bpm: hr)) }
        let source: RRSourceChannel? = family == .whoop5 ? .whoop5Standard
            : (family == .whoop4 ? .whoop4Standard : nil)
        stdRR.append(contentsOf: acceptedRR.map { RRInterval(ts: ts, rrMs: $0, srcChannel: source) })
        // Only the CHANGES. Advanced here rather than at flush because the event travels in the buffer
        // until it persists: a failed insert re-inserts it at the front, so nothing has to be unwound.
        if let contact, StandardHRMapping.shouldRecordContact(previous: lastStdContact, current: contact) {
            lastStdContact = contact
            stdContact.append(contentsOf: StandardHRMapping.samples(
                fromHR: hr, rr: [], contact: contact, at: ts
            ).events)
        }
        if stdHR.count + stdRR.count + stdContact.count >= 30 {
            Task { @MainActor in await self.flushStandardHR(reason: .cadence) }
        }
    }

    /// Persist the buffered standard HR/RR/contact. Re-buffers on failure so nothing is lost.
    func flushStandardHR(reason: StandardHRFlushReason = .explicit) async {
        guard !stdHR.isEmpty || !stdRR.isEmpty || !stdContact.isEmpty else { return }
        let hr = stdHR, rr = stdRR, contact = stdContact
        stdHR.removeAll(keepingCapacity: true)
        stdRR.removeAll(keepingCapacity: true)
        stdContact.removeAll(keepingCapacity: true)
        // #1118: census this batch BEFORE it is stored, exactly as the historical path does, so a strap
        // log carries one `ratioRep` per transport. If each transport reports ~1.0 while the stored night
        // reads 2.77, the over-count is the UNION of the transports and no single decoder is at fault —
        // which is the question this instrumentation exists to settle.
        do {
            let inserted = try await store.insert(Streams(hr: hr, rr: rr, events: contact), deviceId: deviceId)
            stdInsertFailures = 0
            onBanked?(inserted)
        } catch {
            stdHR.insert(contentsOf: hr, at: 0)
            stdRR.insert(contentsOf: rr, at: 0)
            stdContact.insert(contentsOf: contact, at: 0)
            stdInsertFailures += 1
            log?("live-standard insert failed: \(error.localizedDescription) consecutive=\(stdInsertFailures)")
        }
    }

}

/// Why buffered standard-HR (0x2A37) rows are flushed. Upstream: StrandAnalytics.LivePersistTrace.
enum StandardHRFlushReason: String {
    case cadence, disconnect, background, termination, explicit
}
