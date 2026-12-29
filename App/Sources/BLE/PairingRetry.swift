import Foundation

/// When an unpaired WHOOP 5.0 link may try the pairing handshake (CLIENT_HELLO) again.
///
/// Field bug (29 Dec 2026): on a -95 to -99 dBm link the radio timed out under a second after the hello
/// three times in 45 s. The upstream #1635 give-up read that as "the strap never answers", switched the
/// hello off and remembered it, so alarms, buzzes and history stayed dead until a manual Re-pair. The
/// give-up stays (it keeps live HR running on a weak link); this is the way back once the strap is near.
enum PairingRetryPolicy {
    /// In the field logs a held link reads -35 to -80 dBm and the drops cluster below it.
    static let goodSignalDbm = -80
    /// Wait after the 1st, 2nd and every later failed try. A strap that really refuses drops the link on
    /// each hello (upstream #1635), so tries must get rare for its battery and for live HR.
    static let retryWaitSeconds: [TimeInterval] = [15 * 60, 60 * 60, 6 * 60 * 60]
    /// How often the signal is read while unpaired and the app is awake.
    static let signalCheckSeconds: TimeInterval = 60

    enum Decision: Equatable {
        case attempt
        case weakSignal
        case wait(secondsLeft: Int)
    }

    /// Seconds until the next try is allowed; 0 when it is due. A last try in the future means the phone's
    /// clock was set back, which must not block pairing.
    static func waitSeconds(history: PairingRetryHistory, now: Date) -> Int {
        guard history.attempts > 0, let last = history.lastAttemptAt else { return 0 }
        let elapsed = now.timeIntervalSince(last)
        guard elapsed >= 0 else { return 0 }
        let wait = retryWaitSeconds[min(history.attempts, retryWaitSeconds.count) - 1]
        return max(0, Int((wait - elapsed).rounded(.up)))
    }

    static func decide(signalDbm: Int, history: PairingRetryHistory, now: Date) -> Decision {
        let left = waitSeconds(history: history, now: now)
        if left > 0 { return .wait(secondsLeft: left) }
        return signalDbm >= goodSignalDbm ? .attempt : .weakSignal
    }

    /// A link iOS hands back after relaunching the app counts as paired, except when the hello was switched
    /// off for that strap: then no handshake ran on it, and calling it paired would hide the lost pairing.
    static func restoredLinkIsPaired(helloSuppressed: Bool) -> Bool { !helloSuppressed }

    /// Settings hint while the hello is switched off. Replaces upstream's "tap Connect" text, because the
    /// app now tries again by itself.
    static let hint = "Heart rate still works, but alarms, buzzes and history are paused. "
        + "The app pairs again by itself when the strap is close to the phone."
}

/// Tries since the strap was last paired.
struct PairingRetryHistory: Equatable {
    var attempts = 0
    var lastAttemptAt: Date?
}

/// Keeps the history per strap across launches: iOS ends and relaunches the app often, and each launch
/// starting over would turn the 6 h wait into a try per launch.
struct PairingRetryStore {
    let defaults: UserDefaults

    private func key(_ strapId: String) -> String { "noop.pairingRetry.\(strapId.lowercased())" }

    func load(_ strapId: String) -> PairingRetryHistory {
        guard let raw = defaults.array(forKey: key(strapId)) as? [Double], raw.count == 2 else {
            return PairingRetryHistory()
        }
        return PairingRetryHistory(attempts: Int(raw[0]), lastAttemptAt: Date(timeIntervalSince1970: raw[1]))
    }

    func save(_ history: PairingRetryHistory, _ strapId: String) {
        guard history.attempts > 0, let last = history.lastAttemptAt else { return clear(strapId) }
        defaults.set([Double(history.attempts), last.timeIntervalSince1970], forKey: key(strapId))
    }

    func clear(_ strapId: String) { defaults.removeObject(forKey: key(strapId)) }
}

/// Runs the retry on an unpaired link: reads the signal about once a minute while the app is awake, and
/// sends one hello when the signal is good and the wait is over. `BLEManager` owns the radio.
@MainActor
final class PairingRetrier {
    /// The unpaired strap that could take a hello right now, else nil.
    var unpairedStrapId: () -> String? = { nil }
    var readSignal: () -> Void = {}
    /// Writes one hello; false when the link could not take it.
    var sendHello: () -> Bool = { false }
    var log: (String) -> Void = { _ in }

    private let store: PairingRetryStore
    private let clock: () -> Date
    private var timer: DispatchSourceTimer?
    /// Set by our own signal read, so a reading the keep-alive asked for doesn't start a try early.
    private var awaitingSignal = false
    /// The strap whose hello is unanswered.
    private(set) var attemptStrapId: String?
    private var lastLoggedHold: String?

    init(store: PairingRetryStore = PairingRetryStore(defaults: .standard), clock: @escaping () -> Date = Date.init) {
        self.store = store
        self.clock = clock
    }

    var isRunning: Bool { timer != nil }
    var attemptInFlight: Bool { attemptStrapId != nil }

    /// The link is up but not paired. `checkNow` false leaves the first check to the timer.
    func start(checkNow: Bool = true) {
        timer?.cancel()
        let newTimer = DispatchSource.makeTimerSource(queue: .main)
        let every = PairingRetryPolicy.signalCheckSeconds
        newTimer.schedule(deadline: .now() + every, repeating: every, leeway: .seconds(5))
        newTimer.setEventHandler { [weak self] in
            MainActor.assumeIsolated { _ = self?.check() }
        }
        newTimer.resume()
        timer = newTimer
        lastLoggedHold = nil
        if checkNow { check() }
    }

    /// Reads the signal when a try is due. Returns whether a reading was asked for.
    @discardableResult
    func check() -> Bool {
        guard isRunning, !attemptInFlight, let strapId = unpairedStrapId() else { return false }
        let left = PairingRetryPolicy.waitSeconds(history: store.load(strapId), now: clock())
        guard left == 0 else {
            logHold("wait", "next try in \(Self.minutes(left)) min")
            return false
        }
        awaitingSignal = true
        readSignal()
        return true
    }

    func signalRead(_ dbm: Int) {
        guard awaitingSignal else { return }
        awaitingSignal = false
        guard isRunning, !attemptInFlight, let strapId = unpairedStrapId() else { return }
        var history = store.load(strapId)
        switch PairingRetryPolicy.decide(signalDbm: dbm, history: history, now: clock()) {
        case .attempt:
            guard sendHello() else {
                log("Pairing retry: the link could not take the handshake")
                return
            }
            history.attempts += 1
            history.lastAttemptAt = clock()
            store.save(history, strapId)
            attemptStrapId = strapId
            lastLoggedHold = nil
            log("Pairing retry: try \(history.attempts) sent at \(dbm) dBm")
        case .weakSignal:
            logHold("weak", "signal too weak (\(dbm) dBm, needs \(PairingRetryPolicy.goodSignalDbm)), waiting")
        case .wait(let left):
            logHold("wait", "next try in \(Self.minutes(left)) min")
        }
    }

    /// The strap refused a hello and the link stayed up: keep checking, with this refusal as a failed try.
    func refused(strapId: String) {
        if attemptInFlight {
            logFailure("the strap refused", strapId: strapId)
        } else {
            var history = store.load(strapId)
            history.attempts += 1
            history.lastAttemptAt = clock()
            store.save(history, strapId)
        }
        attemptStrapId = nil
        if !isRunning { start(checkNow: false) }
    }

    /// The strap acknowledged a hello.
    func paired(strapId: String) {
        if attemptInFlight { log("Pairing retry: paired again") }
        stop()
        store.clear(strapId)
    }

    func linkEnded() {
        if let strapId = attemptStrapId { logFailure("no answer, the link dropped", strapId: strapId) }
        stop()
    }

    /// The user released the strap, or the lost-pairing check starts over.
    func forget(strapId: String) {
        stop()
        store.clear(strapId)
    }

    private func stop() {
        timer?.cancel()
        timer = nil
        awaitingSignal = false
        attemptStrapId = nil
        lastLoggedHold = nil
    }

    private func logFailure(_ why: String, strapId: String) {
        let left = PairingRetryPolicy.waitSeconds(history: store.load(strapId), now: clock())
        log("Pairing retry: failed (\(why)), next try in \(Self.minutes(left)) min")
    }

    /// Once per reason: a line a minute through a night out of range would bury the rest of the log.
    private func logHold(_ reason: String, _ line: String) {
        guard lastLoggedHold != reason else { return }
        lastLoggedHold = reason
        log("Pairing retry: \(line)")
    }

    private static func minutes(_ seconds: Int) -> Int { (seconds + 59) / 60 }
}
