import Foundation
import CoreBluetooth
import WhoopProtocol
import WhoopStore
@testable import NoopLite

/// One recorded notification, in the capture format `whoop-decode` reads: `{"hex","char","ts_ms"}`.
struct CapturedFrame: Decodable {
    let hex: String
    let char: String?
    let ts_ms: Int?

    var bytes: [UInt8] {
        var out = [UInt8](); out.reserveCapacity(hex.count / 2)
        var i = hex.startIndex
        while i < hex.endIndex {
            let j = hex.index(i, offsetBy: 2)
            guard let byte = UInt8(hex[i..<j], radix: 16) else {
                preconditionFailure("CapturedFrame.hex is not valid hex: \(hex)")
            }
            out.append(byte)
            i = j
        }
        return out
    }

    static func load(_ name: String) throws -> [CapturedFrame] {
        guard let url = Bundle(for: FakeStrap.self).url(forResource: name, withExtension: "json") else {
            throw NSError(domain: "FakeStrap", code: 1, userInfo: [NSLocalizedDescriptionKey: "missing fixture \(name).json"])
        }
        return try JSONDecoder().decode([CapturedFrame].self, from: Data(contentsOf: url))
    }
}

/// A WHOOP 5.0 stand-in behind the `StrapTransport` seam. It replays a recorded history offload and
/// answers the commands `BLEManager` writes the way the strap does:
///   - SEND_HISTORICAL_DATA → HISTORY_START, then the first chunk not yet acked (records + HISTORY_END);
///   - HISTORICAL_DATA_RESULT (the trim ack) → the strap frees that chunk and sends the next one, or
///     HISTORY_COMPLETE when none is left.
/// `dropDuringChunk` simulates the link dying part-way through a chunk (records sent, END never sent).
@MainActor
final class FakeStrap: StrapTransport {
    struct Chunk { let records: [CapturedFrame]; let end: CapturedFrame }

    private weak var ble: BLEManager?
    private let start: CapturedFrame?
    private let complete: CapturedFrame?
    private let chunks: [Chunk]
    /// Chunks the strap has freed (acked). A real strap resumes after the last acked trim.
    private(set) var ackedChunks = 0
    private(set) var written: [[UInt8]] = []
    private(set) var commandNames: [String] = []
    /// Write type of each entry in `written`.
    private(set) var writtenWithResponse: [Bool] = []
    /// When set, the session that reaches this chunk index sends only its records, then goes silent.
    var dropDuringChunk: Int?
    /// Called once the strap went silent mid-chunk (the test then detaches, like a lost link).
    var onDropped: (() -> Void)?

    init(offload frames: [CapturedFrame]) {
        var start: CapturedFrame?, complete: CapturedFrame?
        var chunks: [Chunk] = [], pending: [CapturedFrame] = []
        for f in frames {
            switch classifyHistoricalMeta(parseFrame(f.bytes, family: .whoop5)) {
            case .start: start = f
            case .complete: complete = f
            case .end: chunks.append(Chunk(records: pending, end: f)); pending = []
            case .other: pending.append(f)
            }
        }
        self.start = start; self.complete = complete; self.chunks = chunks
    }

    var chunkCount: Int { chunks.count }

    func attach(to ble: BLEManager) {
        self.ble = ble
        ble.attachTransportForTesting(self, model: .whoop5mg)
    }

    // MARK: StrapTransport

    func writeCommand(_ frame: [UInt8], withResponse: Bool) {
        written.append(frame)
        writtenWithResponse.append(withResponse)
        let name = parseFrame(frame, family: .whoop5).cmdName ?? "?"
        commandNames.append(name)
        // Answer on a later main-queue turn, like a notification arriving after the write.
        if name.hasPrefix("SEND_HISTORICAL_DATA") {
            DispatchQueue.main.async { [weak self] in self?.sendSession() }
        } else if name.hasPrefix("HISTORICAL_DATA_RESULT") {
            ackedChunks += 1
            DispatchQueue.main.async { [weak self] in self?.sendChunkOrComplete() }
        }
    }

    // MARK: Replay

    private func sendSession() {
        if let start { deliver(start) }
        sendChunkOrComplete()
    }

    private func sendChunkOrComplete() {
        guard ackedChunks < chunks.count else {
            if let complete { deliver(complete) }
            return
        }
        let chunk = chunks[ackedChunks]
        chunk.records.forEach(deliver)
        if dropDuringChunk == ackedChunks {
            dropDuringChunk = nil
            onDropped?()
            return
        }
        deliver(chunk.end)
    }

    func deliver(_ f: CapturedFrame) {
        let uuid = CBUUID(string: f.char ?? "fd4b0005-cce1-4033-93ce-002d5875f58a")
        ble?.ingestNotification(f.bytes, from: uuid, peripheralId: nil)
    }
}

/// Fresh on-disk store in a temp folder (WhoopStore needs a file path; it is deleted with the folder).
func makeTempStore() async throws -> (WhoopStore, URL) {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("nooplite-test-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let store = try await WhoopStore(path: dir.appendingPathComponent("whoop.sqlite").path)
    return (store, dir)
}

/// Poll the main actor until `condition` holds or `timeout` passes.
@MainActor
func waitUntil(timeout: TimeInterval = 10, _ condition: @MainActor () async -> Bool) async -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
        if await condition() { return true }
        try? await Task.sleep(nanoseconds: 20_000_000)
    }
    return await condition()
}
