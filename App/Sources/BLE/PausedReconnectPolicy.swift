import Foundation

/// Pure decisions for the bond-loop pause (upstream #617 / #747 / #1539) that noop-lite changes after a
/// field night on a WHOOP 5.0 (19-20 Dec 2026): the link timed out twice a second after a good handshake,
/// the pause tripped, and the quiet reconnect it is meant to leave behind was never armed, so no history
/// synced for 9.5 hours until the app was opened. Kept out of `BLEManager` so it tests without CoreBluetooth.
enum PausedReconnectPolicy {
    /// What to do with the parked (timeout-free) reconnect while the pause is latched.
    enum ParkStep: Equatable {
        /// Hand CoreBluetooth a standing connect now.
        case park
        /// The link is still marked up (the trip runs inside the disconnect, before teardown): park it
        /// as soon as the teardown marks the link down. Skipping here is the bug that stranded the strap.
        case parkWhenLinkDown
        /// Nothing to do (not paused, user teardown, or inside the retry floor).
        case skip
    }

    /// Same contract as `BLEManager.shouldStandingConnectWhilePaused`, plus the teardown-order case.
    /// `secondsSincePauseTripped` nil means the pause has only just tripped, when the first park is due.
    static func parkStep(pausedForBondLoop: Bool, connected: Bool, intentionalDisconnect: Bool,
                         secondsSincePauseTripped: TimeInterval?, floorSeconds: TimeInterval) -> ParkStep {
        guard pausedForBondLoop, !intentionalDisconnect else { return .skip }
        if let s = secondsSincePauseTripped, s < floorSeconds { return .skip }
        return connected ? .parkWhenLinkDown : .park
    }

    /// Whether a bond-then-quick-timeout counts toward the upstream #617 bond-loop pause. That detector
    /// was built for the WHOOP 4 stale-pairing loop. On the 5.0 a refused bond already has its own path
    /// (the CLIENT_HELLO give-up, upstream #747), and a drop after an acked hello is a weak radio link,
    /// which the normal standing reconnect handles; pausing there only loses history.
    static func countsTowardBondLoop(isWhoop5: Bool) -> Bool {
        !isWhoop5
    }
}
