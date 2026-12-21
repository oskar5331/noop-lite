import Foundation
import DebugLog
#if canImport(CryptoKit)
import CryptoKit
#endif
#if canImport(UIKit)
import UIKit
#endif

/// The on-disk debug log (Strap test → Debug). One session per app launch, written as plain text files in
/// `StorePaths.strapLogDirectory()`, so a force-close, crash or iOS kill no longer loses the log.
///
/// Isolation: this type only ever touches files under its own folder. It never writes the health store,
/// and its errors never reach the BLE or sync code (every call just enqueues and returns).
/// Thread safety: all state lives on `queue`; the public API is callable from any thread.
final class DebugLogger: @unchecked Sendable {
    static let verboseKey = "noopLite.debugVerbose"
    static let confirmBuzzKey = "noopLite.debugConfirmBuzz"
    static let saltKey = "noopLite.debugIdSalt"

    let directory: URL
    let sessionId: String
    private let queue = DispatchQueue(label: "noop-lite.debuglog", qos: .utility)
    private let startWall: Date
    private let startUptime: Double
    private let clock: () -> (wall: Date, uptime: Double)
    private let defaults: UserDefaults
    private let headerLines: [String]

    // queue-only state
    private var handle: FileHandle?
    private var part = 1
    private var partBytes = 0
    private var pending = Data()
    private var flushScheduled = false
    private var writeFailed: String?
    private var reassembler = ConsoleReassembler()
    private var reassemblyFlushScheduled = false
    private var recent: [(Date, String)] = []      // this session's formatted lines, for clipboard copy
    private var openTest: (name: String, at: Date)?
    private var markCount = 0
    private var level: LogLevel

    init(directory: URL, defaults: UserDefaults = .standard, extraHeader: [String] = [],
         clock: @escaping () -> (wall: Date, uptime: Double) = { (Date(), ProcessInfo.processInfo.systemUptime) }) {
        self.directory = directory
        self.defaults = defaults
        self.clock = clock
        let now = clock()
        startWall = now.wall; startUptime = now.uptime
        sessionId = String(UUID().uuidString.prefix(6)).lowercased()
        level = defaults.bool(forKey: Self.verboseKey) ? .verbose : .normal
        headerLines = extraHeader
        queue.sync {
            // swiftlint:disable:next unexplained_try_optional - reason: openPart() right after reports a missing folder through writeFailed
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            openPart()
            pruneLocked()
        }
    }

    /// The real app folder; nil if Application Support can't be made (then the app just runs without it).
    static func makeDefault() -> DebugLogger? {
        // swiftlint:disable:next unexplained_try_optional - reason: no Application Support folder means the app runs without a debug log, as before it existed
        guard let dir = try? StorePaths.strapLogDirectory() else { return nil }
        return DebugLogger(directory: dir)
    }

    // MARK: - Writing

    /// Record one in-app log line (already PII-scrubbed by `LiveState.append(log:)`). Non-blocking.
    func record(_ raw: String) {
        let now = clock()
        queue.async { self.recordLocked(raw, now: now) }
    }

    /// Record a line on an explicit channel (marks, notes, tests, state snapshots). Non-blocking.
    func record(_ channel: LogChannel, _ text: String) {
        let now = clock()
        queue.async { self.writeLocked(channel, LiveState.redactPii(text), now: now) }
    }

    /// One Mark: its number in this session and the moment it was tapped, so a later note can link to it.
    struct MarkStamp: Equatable { let number: Int; let at: Date }

    /// Writes `MARK #N` now and returns N with the tap time (sync, so the note sheet can show it at once).
    @discardableResult
    func mark() -> MarkStamp {
        let now = clock()
        return queue.sync {
            markCount += 1
            writeLocked(.user, "MARK #\(markCount)", now: now)
            return MarkStamp(number: markCount, at: now.wall)
        }
    }

    /// The newest `count` lines of this session, shortened for a glance (see `LogLine.glance`), oldest first.
    func glanceLines(_ count: Int) -> [String] {
        queue.sync { recent.suffix(count).map { LogLine.glance($0.1) } }
    }

    /// The note typed after a Mark: `NOTE #N (+15 s): text`, same N as the mark (see `MarkNote`).
    func note(_ text: String, for mark: MarkStamp) {
        guard let line = MarkNote.line(number: mark.number, markedAt: mark.at, now: clock().wall, text: text) else {
            return
        }
        record(.user, line)
    }

    func note(_ text: String) {
        let t = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(MarkNote.maxChars))
        guard !t.isEmpty else { return }
        record(.user, "NOTE " + t)
    }

    func startTest(_ name: String) {
        let now = clock()
        queue.async {
            if let open = self.openTest { self.writeLocked(.user, "TEST-END \(open.name) result=unsure", now: now) }
            self.openTest = (name, now.wall)
            self.writeLocked(.user, "TEST-START \(name)", now: now)
        }
    }

    func endTest(result: String) {
        let now = clock()
        queue.async {
            guard let open = self.openTest else { return }
            self.openTest = nil
            self.writeLocked(.user, "TEST-END \(open.name) result=\(result)", now: now)
        }
    }

    /// The open test's name, if any (read on the queue; cheap).
    var openTestName: String? { queue.sync { openTest?.name } }

    var verbose: Bool {
        get { queue.sync { level == .verbose } }
        set {
            defaults.set(newValue, forKey: Self.verboseKey)
            let now = clock()
            queue.async {
                self.level = newValue ? .verbose : .normal
                self.writeLocked(.state, "verbosity \(self.level.rawValue)", now: now)
            }
        }
    }

    /// Write everything buffered to disk now (background, disconnect, before export).
    func flush() { queue.sync { flushLocked() } }

    // MARK: - Export, copy, clear

    struct Stats { let bytes: Int; let sessions: Int }

    func stats() -> Stats {
        queue.sync {
            flushLocked()
            let files = listLocked()
            return Stats(bytes: files.reduce(0) { $0 + $1.bytes }, sessions: Set(files.map(\.sessionId)).count)
        }
    }

    /// One plain-text file with every session that fits 10 MB, current first, then newest first.
    func exportFile(summary: [String]) throws -> URL {
        let text: String = queue.sync {
            for l in reassembler.flushAllTagged() { writeFirmwareLocked(l, now: clock()) }
            flushLocked()
            let files = listLocked()
            var bySession: [String: [LogFileInfo]] = [:]
            for f in files { bySession[f.sessionId, default: []].append(f) }
            let sessions = bySession.map { id, fs in
                (id: id, bytes: fs.reduce(0) { $0 + $1.bytes }, modified: fs.map(\.modified).max() ?? .distantPast)
            }
            let plan = Retention.exportPlan(sessions: sessions, currentSession: sessionId)
            var out = "noop-lite debug log export\n"
            out += "build: \(BuildLabel.current)\n"
            out += "exported: \(LogLine.isoStamp(clock().wall, timeZone: .current))\n"
            out += "current session: \(sessionId)\n"
            out += "sessions included (newest first): \(plan.included.joined(separator: ", "))\n"
            if !plan.omitted.isEmpty { out += "sessions omitted (10 MB cap): \(plan.omitted.joined(separator: ", "))\n" }
            out += summary.map(LiveState.redactPii).joined(separator: "\n") + "\n"
            for id in plan.included {
                out += "\n===== session \(id) =====\n"
                for f in (bySession[id] ?? []).sorted(by: { $0.name < $1.name }) {
                    // swiftlint:disable:next unexplained_try_optional - reason: an unreadable old session is left out of the export; the summary still lists the sessions included
                    if let d = try? Data(contentsOf: directory.appendingPathComponent(f.name)) {
                        out += String(decoding: d, as: UTF8.self)
                    }
                }
            }
            return out
        }
        let f = DateFormatter(); f.dateFormat = "yyyyMMdd-HHmm"; f.locale = Locale(identifier: "en_US_POSIX")
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("noop-lite-log_\(f.string(from: clock().wall))_\(sessionId).txt")
        try Data(text.utf8).write(to: url, options: .atomic)
        return url
    }

    /// Text for the clipboard: the open test from its start, or the last 30 minutes, newest 200 KB.
    /// The 30 minutes reach back into earlier sessions too, since iOS often relaunches the app in the
    /// background (a new session) in the middle of a test.
    func clipboardText() -> String {
        queue.sync {
            flushLocked()
            let since = openTest?.at ?? clock().wall.addingTimeInterval(-30 * 60)
            var lines = earlierSessionLinesLocked(since: since)
            lines += recent.filter { $0.0 >= since }.map(\.1)
            let t = Retention.tail(lines, cap: Retention.maxClipboardBytes - 1024)
            var head = "noop-lite debug log (clipboard) build \(BuildLabel.current), session \(sessionId)"
            head += openTest.map { ", test \($0.name)" } ?? ", last 30 min"
            if t.cut > 0 { head += ", \(t.cut) older lines cut (share the file for everything)" }
            return ([head] + headerLines + t.lines).joined(separator: "\n")
        }
    }

    /// Lines from earlier sessions' files written at or after `since`, oldest first, each session
    /// introduced by a `--- session <id> ---` line.
    private func earlierSessionLinesLocked(since: Date) -> [String] {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var out: [String] = []
        let files = listLocked().filter { $0.sessionId != sessionId && $0.modified >= since }
            .sorted { $0.name < $1.name }
        var lastSession: String?
        for f in files {
            // swiftlint:disable:next unexplained_try_optional - reason: an unreadable old session is left out of the clipboard copy
            guard let d = try? Data(contentsOf: directory.appendingPathComponent(f.name)) else { continue }
            for line in String(decoding: d, as: UTF8.self).split(separator: "\n") {
                guard let sp = line.firstIndex(of: " "), let t = iso.date(from: String(line[..<sp])), t >= since
                else { continue }
                if lastSession != f.sessionId { out.append("--- session \(f.sessionId) ---"); lastSession = f.sessionId }
                out.append(String(line))
            }
        }
        if lastSession != nil { out.append("--- session \(sessionId) ---") }
        return out
    }

    /// Delete every debug log file. The open session restarts with a fresh header. Health data untouched.
    func clearAll() {
        let now = clock()
        queue.sync {
            // swiftlint:disable:next unexplained_try_optional - reason: closing a handle we are about to drop; nothing to recover
            try? handle?.close(); handle = nil
            pending.removeAll(); recent.removeAll()
            // swiftlint:disable:next unexplained_try_optional - reason: clearing is best effort; a file that stays is cleared again next time or aged out by Retention
            for f in listLocked() { try? FileManager.default.removeItem(at: directory.appendingPathComponent(f.name)) }
            part = 1
            openPart()
            writeLocked(.state, "logs-cleared", now: now)
            flushLocked()
        }
    }

    // MARK: - Hashing

    /// A short salted hash of a strap identifier, stable per install, so logs can tell straps apart
    /// without carrying the serial or Bluetooth address.
    func hashedId(_ id: String) -> String {
        let salt: String
        if let existing = defaults.string(forKey: Self.saltKey) {
            salt = existing
        } else {
            salt = UUID().uuidString
            defaults.set(salt, forKey: Self.saltKey)
        }
        let input = Data((salt + id).utf8)
        #if canImport(CryptoKit)
        return SHA256.hash(data: input).prefix(6).map { String(format: "%02x", $0) }.joined()
        #else
        var h: UInt64 = 0xcbf29ce484222325
        for b in input { h = (h ^ UInt64(b)) &* 0x100000001b3 }
        return String(format: "%012llx", h & 0xffffffffffff)
        #endif
    }

    // MARK: - Queue-only internals

    private func monotonic(_ now: (wall: Date, uptime: Double)) -> Double { now.uptime - startUptime }

    private func recordLocked(_ raw: String, now: (wall: Date, uptime: Double)) {
        let (channel, text) = LogLine.classify(raw)
        guard channel == .firmware else { writeLocked(channel, text, now: now); return }
        let (strapTime, body) = LogLine.splitStrapTime(text)
        let tag = strapTime.map { "[strap " + LogLine.shortStamp(Date(timeIntervalSince1970: $0), timeZone: .current) + "]" }
        for l in reassembler.feedTagged(body, now: monotonic(now), tag: tag) { writeFirmwareLocked(l, now: now) }
        if reassembler.hasPending && !reassemblyFlushScheduled {
            reassemblyFlushScheduled = true
            queue.asyncAfter(deadline: .now() + reassembler.maxAge + 0.05) { [weak self] in
                guard let self else { return }
                self.reassemblyFlushScheduled = false
                let n = self.clock()
                for l in self.reassembler.flushIfStaleTagged(now: self.monotonic(n)) { self.writeFirmwareLocked(l, now: n) }
            }
        }
    }

    private func writeFirmwareLocked(_ l: (line: String, tag: String?), now: (wall: Date, uptime: Double)) {
        writeLocked(.firmware, l.tag.map { $0 + " " + l.line } ?? l.line, now: now)
    }

    private func writeLocked(_ channel: LogChannel, _ text: String, now: (wall: Date, uptime: Double)) {
        let body = level == .verbose ? text : LogLine.compactHex(text)
        let line = LogLine.format(wall: now.wall, timeZone: .current, monotonic: monotonic(now),
                                  channel: channel, text: body)
        recent.append((now.wall, line))
        if recent.count > 20_000 { recent.removeFirst(recent.count - 15_000) }
        pending.append(Data((line + "\n").utf8))
        // Marks, notes, tests and state changes hit the disk at once; the rest within a second.
        if channel == .user || channel == .state { flushLocked() } else { scheduleFlushLocked() }
    }

    private func scheduleFlushLocked() {
        guard !flushScheduled else { return }
        flushScheduled = true
        queue.asyncAfter(deadline: .now() + 1) { [weak self] in
            self?.flushScheduled = false
            self?.flushLocked()
        }
    }

    private func flushLocked() {
        guard !pending.isEmpty else { return }
        if handle == nil { openPart() }
        guard let h = handle else {
            if writeFailed == nil { writeFailed = "no file" }
            if pending.count > 4 * 1024 * 1024 { pending.removeFirst(pending.count - 2 * 1024 * 1024) }
            return
        }
        do {
            if let reason = writeFailed {
                writeFailed = nil
                let n = clock()
                let l = LogLine.format(wall: n.wall, timeZone: .current, monotonic: monotonic(n),
                                       channel: .state, text: "log-write-failed earlier: \(reason)")
                pending.insert(contentsOf: Data((l + "\n").utf8), at: 0)
            }
            try h.write(contentsOf: pending)
            partBytes += pending.count
            pending.removeAll(keepingCapacity: true)
            if partBytes >= Retention.maxPartBytes {
                // swiftlint:disable:next unexplained_try_optional - reason: rolling to the next part; the old handle is dropped either way
                try? h.close(); handle = nil
                part += 1
                openPart()
                pruneLocked()
            }
        } catch {
            writeFailed = String(describing: error).prefix(120).description
            // swiftlint:disable:next unexplained_try_optional - reason: the write already failed and is recorded in writeFailed
            try? h.close(); handle = nil
            if pending.count > 4 * 1024 * 1024 { pending.removeFirst(pending.count - 2 * 1024 * 1024) }
        }
    }

    private func partName(_ n: Int) -> String {
        let f = DateFormatter(); f.dateFormat = "yyyyMMdd-HHmmss"; f.locale = Locale(identifier: "en_US_POSIX")
        return "session-\(f.string(from: startWall))-\(sessionId)-p\(String(format: "%03d", n)).log"
    }

    private func openPart() {
        let url = directory.appendingPathComponent(partName(part))
        let fm = FileManager.default
        if !fm.fileExists(atPath: url.path) {
            guard fm.createFile(atPath: url.path, contents: Data(headerText().utf8)) else { return }
        }
        // swiftlint:disable:next unexplained_try_optional - reason: nil handle is handled by flushLocked, which records log-write-failed
        handle = try? FileHandle(forWritingTo: url)
        // swiftlint:disable:next unexplained_try_optional - reason: a failed seek fails the next write, which flushLocked records
        _ = try? handle?.seekToEnd()
        // swiftlint:disable:next unexplained_try_optional - reason: unknown size counts as 0, so the part rolls a little late at worst
        partBytes = (try? fm.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
    }

    private func headerText() -> String {
        var lines = [
            "# noop-lite debug log",
            "format: \(LogLine.formatVersion)",
            "session: \(sessionId) part: \(part)",
            "app: \(BuildLabel.current) \(Bundle.main.bundleIdentifier ?? "")",
            "os: \(ProcessInfo.processInfo.operatingSystemVersionString)",
            "device: \(Self.deviceModel())",
            "timezone: \(TimeZone.current.identifier) \(LogLine.isoStamp(startWall, timeZone: .current).suffix(6))",
            "started: \(LogLine.isoStamp(startWall, timeZone: .current)) uptime \(String(format: "%.3f", startUptime))",
            "level: \(level.rawValue)",
        ]
        lines += headerLines
        lines.append("line format: <local time> +<seconds since session start> <CHANNEL> <text>")
        return lines.joined(separator: "\n") + "\n# ---\n"
    }

    static func deviceModel() -> String {
        var u = utsname(); uname(&u)
        return withUnsafePointer(to: &u.machine) {
            $0.withMemoryRebound(to: CChar.self, capacity: 256) { String(cString: $0) }
        }
    }

    private func listLocked() -> [LogFileInfo] {
        let fm = FileManager.default
        // swiftlint:disable:next unexplained_try_optional - reason: an unreadable folder lists as empty; nothing is deleted or exported from it
        guard let names = try? fm.contentsOfDirectory(atPath: directory.path) else { return [] }
        return names.compactMap { name in
            // session-<yyyyMMdd>-<HHmmss>-<id>-p<NNN>.log
            guard name.hasPrefix("session-"), name.hasSuffix(".log") else { return nil }
            let parts = name.dropLast(4).split(separator: "-")
            guard parts.count == 5 else { return nil }
            // swiftlint:disable:next unexplained_try_optional - reason: missing attributes count as size 0 and distant past, so the file sorts oldest
            let attrs = try? fm.attributesOfItem(atPath: directory.appendingPathComponent(name).path)
            return LogFileInfo(name: name, sessionId: String(parts[3]),
                               bytes: attrs?[.size] as? Int ?? 0,
                               modified: attrs?[.modificationDate] as? Date ?? .distantPast)
        }
    }

    private func pruneLocked() {
        for f in Retention.filesToDelete(listLocked(), currentSession: sessionId, now: clock().wall) {
            // swiftlint:disable:next unexplained_try_optional - reason: pruning is best effort; the next prune retries
            try? FileManager.default.removeItem(at: directory.appendingPathComponent(f.name))
        }
    }
}
