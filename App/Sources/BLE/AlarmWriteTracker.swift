import Foundation

/// How one alarm burst ended.
enum AlarmWriteOutcome: Equatable {
    /// Shared with `AlarmWriteConfirmation.notRetryableReasons`, so a reworded reason can't bring back the
    /// rewrite-every-sync loop.
    static let notPairedReason = "strap not fully paired"
    static let noSlotsReason = "strap has no alarm slots"
    /// Every write of the batch was acknowledged.
    case confirmed(batch: UUID, count: Int)
    /// A write errored, the link dropped, or the burst could not be sent acknowledged.
    case failed(batch: UUID, reason: String)
}

/// Matches ATT write acknowledgements to alarm bursts. noop-lite addition.
///
/// A completion carries no id, but ATT allows one outstanding request, so completions arrive in write order.
/// Every acknowledged write on the command characteristic must therefore be queued, alarm or not.
struct AlarmWriteTracker {
    private struct Batch {
        let expected: Int
        var unacknowledged: Int
    }

    /// Writes awaiting completion, oldest first; nil is a write that belongs to no batch.
    private var queue: [UUID?] = []
    /// Batches without an outcome yet. A second rewrite can start before the first one is acknowledged.
    private var open: [UUID: Batch] = [:]

    mutating func beginBatch(expected: Int) -> UUID {
        let id = UUID()
        open[id] = Batch(expected: expected, unacknowledged: expected)
        return id
    }

    mutating func didSend(batch: UUID?) {
        queue.append(batch)
    }

    /// Takes the oldest write off the queue; non-nil when that settles its batch.
    mutating func didComplete(error: String?) -> AlarmWriteOutcome? {
        guard !queue.isEmpty, let id = queue.removeFirst(), var batch = open[id] else { return nil }
        if let error { return fail(id, reason: error) }
        batch.unacknowledged -= 1
        guard batch.unacknowledged == 0 else {
            open[id] = batch
            return nil
        }
        open[id] = nil
        return .confirmed(batch: id, count: batch.expected)
    }

    /// Settles an open batch as failed; nil if it already has an outcome. Its queued writes stay, because
    /// their completions still arrive and must not be counted against a later write.
    mutating func fail(_ id: UUID, reason: String) -> AlarmWriteOutcome? {
        guard open.removeValue(forKey: id) != nil else { return nil }
        return .failed(batch: id, reason: reason)
    }

    /// The link dropped: fails every open batch and forgets the queued writes.
    mutating func reset(reason: String) -> [AlarmWriteOutcome] {
        let outcomes = open.keys.map { AlarmWriteOutcome.failed(batch: $0, reason: reason) }
        open = [:]
        queue = []
        return outcomes
    }
}
