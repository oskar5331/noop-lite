import Foundation

/// When the strap's standard 0x2A37 heart rate notifications may be paused.
///
/// Field log 2026-12-18: with "Live HR in background" off (now Live heart rate Auto), 0x2A37 kept notifying about once a second in
/// the background. Every packet counts as Bluetooth activity, so iOS never suspended the app and the
/// switch did not really stop live heart rate. Pausing the subscription lets the app sleep between strap
/// events and background refreshes; history sync still downloads every banked beat, so no data is lost.
enum StandardHRPause {
    /// True when 0x2A37 should be unsubscribed: the app is in the background, the user turned
    /// Live heart rate to Auto (`LiveHrMode`), and no workout is recording (a workout needs every beat).
    static func shouldPause(appActive: Bool, liveHrInBackground: Bool, workoutRecording: Bool) -> Bool {
        !appActive && !liveHrInBackground && !workoutRecording
    }

    /// The pause reaches the link only once the strap is bonded: on a strap that never bonds (upstream
    /// #1635) the first 0x2A37 packet is what marks the link established and starts the keep-alive, so
    /// pausing it there would leave a background launch stuck waiting for a reconnect.
    static func linkShouldBeQuiet(paused: Bool, bonded: Bool) -> Bool {
        paused && bonded
    }
}
