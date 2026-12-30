import Foundation
import WhoopProtocol

/// Decides whether to ask the strap for history, from what it last said about its history lock. Only a clear
/// "locked" stops the requests; no answer means syncing as before, so an unclear reply never costs data.
struct HistoryLicenseGate: Equatable, Codable {
    /// Once a day is enough (Oskar, 2026-12-30); Settings has a button for a check right now.
    static let recheckSeconds: TimeInterval = 24 * 3600
    /// The question can go out while the reply channel is still being switched on, so an answer can get lost.
    static let unansweredRecheckSeconds: TimeInterval = 3600
    /// A strap that stopped answering is not held to an old "locked": three missed daily checks.
    static let lockedAnswerMaxAgeSeconds: TimeInterval = 3 * 24 * 3600

    /// The strap's last answer; nil until it has given one it understands.
    private(set) var license: HistoryLicense?
    private var answeredAt: Date?
    private var askedAt: Date?
    private(set) var awaitingAnswer = false

    mutating func asked(at now: Date) {
        askedAt = now
        awaitingAnswer = true
    }

    /// `license` is nil when the strap refused the question (older firmware). Returns true when this answer
    /// unlocked a strap that was locked before.
    mutating func answered(_ license: HistoryLicense?, at now: Date) -> Bool {
        let wasLocked = self.license?.state == .locked
        self.license = license
        answeredAt = now
        awaitingAnswer = false
        return wasLocked && license?.state == .valid
    }

    func allowsHistory(now: Date) -> Bool {
        guard license?.state == .locked, let answeredAt else { return true }
        // A phone clock set back must not stretch the lock.
        return now < answeredAt || now.timeIntervalSince(answeredAt) >= Self.lockedAnswerMaxAgeSeconds
    }

    func shouldAsk(now: Date) -> Bool {
        guard let askedAt else { return true }
        let wait = awaitingAnswer ? Self.unansweredRecheckSeconds : Self.recheckSeconds
        return now < askedAt || now.timeIntervalSince(askedAt) >= wait
    }

    static func logLine(_ license: HistoryLicense?) -> String {
        guard let license else { return "History license: this firmware does not report it; syncing as usual" }
        let bits = String(format: "0x%02X", license.statusBits)
        let left = license.secondsLeft.map { "\($0) s left" } ?? "time left unknown"
        switch license.state {
        case .locked: return "History license: locked, \(left), status \(bits); not asking for history"
        case .valid: return "History license: valid, \(left), status \(bits)"
        case .undetermined: return "History license: not determined by the strap yet, \(left), status \(bits); syncing as usual"
        }
    }
}

/// Keeps the last answer per strap, so the daily check also holds across app launches.
struct HistoryLicenseStore {
    let defaults: UserDefaults

    private func key(_ strapId: String) -> String { "noop.historyLicense.\(strapId.lowercased())" }

    /// An unreadable record starts over: the strap is simply asked again.
    func load(_ strapId: String) -> HistoryLicenseGate {
        guard let data = defaults.data(forKey: key(strapId)),
              // swiftlint:disable:next unexplained_try_optional - reason: a record from another version is replaced by asking again
              let gate = try? JSONDecoder().decode(HistoryLicenseGate.self, from: data) else { return HistoryLicenseGate() }
        return gate
    }

    func save(_ gate: HistoryLicenseGate, _ strapId: String) {
        // swiftlint:disable:next unexplained_try_optional - reason: encoding plain numbers and dates cannot fail
        defaults.set(try? JSONEncoder().encode(gate), forKey: key(strapId))
    }

    func clear(_ strapId: String) { defaults.removeObject(forKey: key(strapId)) }
}

/// What Settings shows about it.
enum HistoryLicenseStatus: Equatable {
    case unknown, checking, noAnswer, notReported
    case known(HistoryLicense)
}

extension BLEManager {
    /// The reply comes within a second on a good link; after this the button says there was none.
    static let licenseAnswerWaitSeconds = 10

    /// Paired links only: an extra write on a link that has not done the handshake could cost the link.
    private var canAskHistoryLicense: Bool {
        selectedModel.deviceFamily == .whoop5 && state.connected && state.encryptedBond && connectHandshakeDone
    }

    /// On connect and before each sync; sends the read-only question at most once a day.
    func askHistoryLicenseIfDue(now: Date = Date()) {
        guard canAskHistoryLicense else { return }
        loadHistoryLicense()
        if historyLicenseGate.shouldAsk(now: now) { askHistoryLicense(now: now) }
    }

    /// Settings → "Check history license".
    func checkHistoryLicenseNow() {
        guard canAskHistoryLicense else { return }
        loadHistoryLicense()
        state.historyLicense = .checking
        askHistoryLicense(now: Date())
        DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(Self.licenseAnswerWaitSeconds)) { [weak self] in
            guard let self, self.state.historyLicense == .checking else { return }
            self.state.historyLicense = .noAnswer
            self.state.append(log: AppModel.stamped("History license: no answer from the strap"))
        }
    }

    func historyRequestAllowed(now: Date = Date()) -> Bool {
        askHistoryLicenseIfDue(now: now)
        return historyLicenseGate.allowsHistory(now: now)
    }

    func noteHistoryLicense(_ frame: [UInt8], now: Date = Date()) {
        let license = HistoryLicense.decode(frame)
        guard license != nil || (historyLicenseGate.awaitingAnswer && HistoryLicense.isRefusal(frame)) else { return }
        state.append(log: AppModel.stamped(HistoryLicenseGate.logLine(license)))
        let unlocked = historyLicenseGate.answered(license, at: now)
        saveHistoryLicense()
        state.historyLicense = license.map { .known($0) } ?? .notReported
        // The first sync after a connect can start before the answer.
        if license?.state == .locked, state.backfilling { abortBackfill(reason: "history locked") }
        if unlocked { requestSync(.connect) }
    }

    func forgetHistoryLicense(strapId: String?) {
        if let strapId { historyLicenseStore?.clear(strapId) }
        historyLicenseGate = HistoryLicenseGate()
        historyLicenseStrapId = nil
        state.historyLicense = .unknown
    }

    private func askHistoryLicense(now: Date) {
        historyLicenseGate.asked(at: now)
        saveHistoryLicense()
        send(.getHello, payload: HistoryLicense.request)
    }

    private func loadHistoryLicense() {
        guard historyLicenseStrapId != pairingStrapId else { return }
        historyLicenseStrapId = pairingStrapId
        historyLicenseGate = historyLicenseStore?.load(pairingStrapId) ?? HistoryLicenseGate()
        state.historyLicense = historyLicenseGate.license.map { .known($0) } ?? .unknown
    }

    private func saveHistoryLicense() { historyLicenseStore?.save(historyLicenseGate, pairingStrapId) }
}
