import Foundation
import WhoopProtocol

/// Decides whether to ask the strap for history, from what it said about its history lock. Only a clear
/// "locked" stops the requests; no answer means syncing as before, so an unclear reply never costs data.
struct HistoryLicenseGate: Equatable {
    /// How often the strap is asked again on a link that stays up: a lock can start or end meanwhile.
    static let recheckSeconds: TimeInterval = 3600
    /// The question goes out while the reply channel is still being switched on, so an answer can get lost.
    static let unansweredRecheckSeconds: TimeInterval = 300
    /// A strap that stopped answering is not held to an old "locked".
    static let lockedAnswerMaxAgeSeconds: TimeInterval = 24 * 3600

    private var lockedAt: Date?
    private var askedAt: Date?
    private var awaitingAnswer = false

    mutating func asked(at now: Date) {
        askedAt = now
        awaitingAnswer = true
    }

    /// Returns true when this answer unlocked a strap that was locked before.
    mutating func answered(_ license: HistoryLicense, at now: Date) -> Bool {
        let wasLocked = lockedAt != nil
        awaitingAnswer = false
        lockedAt = license.state == .locked ? now : nil
        return wasLocked && license.state == .valid
    }

    func allowsHistory(now: Date) -> Bool {
        guard let lockedAt else { return true }
        // A phone clock set back must not stretch the lock.
        return now < lockedAt || now.timeIntervalSince(lockedAt) >= Self.lockedAnswerMaxAgeSeconds
    }

    func shouldAskAgain(now: Date) -> Bool {
        guard let askedAt else { return true }
        let wait = awaitingAnswer ? Self.unansweredRecheckSeconds : Self.recheckSeconds
        return now < askedAt || now.timeIntervalSince(askedAt) >= wait
    }

    static func logLine(_ license: HistoryLicense) -> String {
        let bits = String(format: "0x%02X", license.statusBits)
        let left = license.secondsLeft.map { "\($0) s left" } ?? "time left unknown"
        switch license.state {
        case .locked: return "History license: locked, \(left), status \(bits); not asking for history"
        case .valid: return "History license: valid, \(left), status \(bits)"
        case .undetermined: return "History license: not determined by the strap yet, \(left), status \(bits); syncing as usual"
        }
    }
}

extension BLEManager {
    /// Read-only question; the reply comes back through `noteHistoryLicense`.
    func askHistoryLicense(now: Date = Date()) {
        guard selectedModel.deviceFamily == .whoop5 else { return }
        historyLicenseGate.asked(at: now)
        send(.getHello, payload: HistoryLicense.request)
    }

    /// Called for every sync request, which is also the moment to ask the strap again now and then.
    func historyRequestAllowed(now: Date = Date()) -> Bool {
        if historyLicenseGate.shouldAskAgain(now: now) { askHistoryLicense(now: now) }
        return historyLicenseGate.allowsHistory(now: now)
    }

    func noteHistoryLicense(_ frame: [UInt8], now: Date = Date()) {
        guard let license = HistoryLicense.decode(frame) else { return }
        state.append(log: AppModel.stamped(HistoryLicenseGate.logLine(license)))
        state.historyLicense = license
        let unlocked = historyLicenseGate.answered(license, at: now)
        // On a slow link the first sync can start before the answer.
        if license.state == .locked, state.backfilling { abortBackfill(reason: "history locked") }
        if unlocked { requestSync(.connect) }
    }
}
