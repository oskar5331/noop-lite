import Foundation

/// noop-lite continuous-sync diagnostics: what actually arrived from the strap in the last keep-alive
/// window (~30 s), summarised as ONE debug-log line instead of a line per frame. Answers "does live
/// data flow between history pulls?" from an ordinary debug log. Pure value type, unit-tested.
struct StreamDiagnostics: Equatable {
    /// Live (non-offload) puffin frames by packet type (byte 8): 40 realtime HR, 43/51 realtime raw/IMU,
    /// 48 event, 50 console, 36 command response, …
    private(set) var liveByType: [UInt8: Int] = [:]
    /// Beats carried by live packet-40 frames (declared interval count, byte 17).
    private(set) var rr40 = 0
    /// Standard Heart Rate (0x2A37) notifications.
    private(set) var std2A37 = 0
    /// Live realtime IMU buffers that decoded (100 samples each).
    private(set) var imuDecoded = 0
    /// History records the decoder rejected, keyed "type/layout" (bytes 8 and 9), e.g. "47/21".
    private(set) var rejected: [String: Int] = [:]
    /// Automatic sync kicks the rate limiter skipped (logged here instead of a line each).
    private(set) var rateLimitedSkips = 0

    mutating func noteLiveFrame(_ f: [UInt8]) {
        guard f.count > 8 else { return }
        liveByType[f[8], default: 0] += 1
        if f[8] == 40, f.count > 17 { rr40 += Int(f[17]) }
    }
    mutating func noteStandardHR() { std2A37 += 1 }
    mutating func noteImuDecoded() { imuDecoded += 1 }
    mutating func noteRateLimitedSkip() { rateLimitedSkips += 1 }
    mutating func noteRejected(_ frames: [[UInt8]]) {
        for f in frames {
            let key = f.count > 9 ? "\(f[8])/\(f[9])" : "short"
            rejected[key, default: 0] += 1
        }
    }

    var isEmpty: Bool { self == StreamDiagnostics() }

    /// e.g. "Live stats 30s: hr40=30 rr40=31 imu=0 std2A37=1 live types 40:30 50:2 · rejected history 47/21:120 · rate-limited skips 4"
    func summary(seconds: Int) -> String? {
        guard !isEmpty else { return nil }
        var s = "Live stats \(seconds)s: hr40=\(liveByType[40] ?? 0) rr40=\(rr40) imu=\(imuDecoded) std2A37=\(std2A37)"
        let types = liveByType.sorted { $0.key < $1.key }.map { "\($0.key):\($0.value)" }.joined(separator: " ")
        s += " live types " + (types.isEmpty ? "none" : types)
        if !rejected.isEmpty {
            s += " · rejected history " + rejected.sorted { $0.key < $1.key }.map { "\($0.key):\($0.value)" }.joined(separator: " ")
        }
        if rateLimitedSkips > 0 { s += " · rate-limited skips \(rateLimitedSkips)" }
        return s
    }
}
