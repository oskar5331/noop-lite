import XCTest
import WhoopProtocol
import WhoopStore
@testable import NoopLite

@MainActor
final class WorkoutRecorderTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_765_969_200)

    private final class Calls {
        var realtime: [Bool] = []
        var buzzes: [Int] = []
        var shortBuzzes = 0
        var syncs = 0
        var logs: [String] = []
    }

    private struct Rig {
        let recorder: WorkoutRecorder
        let store: WhoopStore
        let calls: Calls
        let defaults: UserDefaults
    }

    private func makeRig(defaults: UserDefaults? = nil, store: WhoopStore? = nil) async throws -> Rig {
        let defaults = defaults ?? UserDefaults(suiteName: UUID().uuidString) ?? .standard
        let openStore: WhoopStore
        if let store { openStore = store } else { openStore = try await WhoopStore.inMemory() }
        let calls = Calls()
        let recorder = WorkoutRecorder(
            store: openStore, defaults: defaults, deviceId: { "test-whoop" },
            setRealtime: { calls.realtime.append($0) }, buzz: { calls.buzzes.append($0) },
            shortBuzz: { calls.shortBuzzes += 1 },
            requestSync: { calls.syncs += 1 }, log: { calls.logs.append($0) })
        return Rig(recorder: recorder, store: openStore, calls: calls, defaults: defaults)
    }

    private func setup(buzz: Bool = false, doubleTap: Bool = true, rest: Int? = nil) -> WorkoutSetup {
        WorkoutSetup(placement: .upperArm, heavyData: true, buzzOnStartEnd: buzz, doubleTapMarks: doubleTap,
                     restTimerOn: rest != nil, restSeconds: rest)
    }

    func testPulseCountsRespectTheStrapBuzzCap() {
        for pulses in [WorkoutRecorder.startBuzzPulses, WorkoutRecorder.endBuzzPulses, WorkoutRecorder.restEndBuzzPulses] {
            XCTAssertLessThanOrEqual(pulses, StrapProbe.maxBuzzLoops)
            XCTAssertEqual(WorkoutRecorder.cappedPulses(pulses), pulses)
        }
        XCTAssertEqual(WorkoutRecorder.cappedPulses(99), StrapProbe.maxBuzzLoops)
        XCTAssertEqual(WorkoutRecorder.cappedPulses(0), 1)
    }

    func testStartOpensAWorkoutAndArmsRealtime() async throws {
        let rig = try await makeRig()
        await rig.recorder.start(setup: setup(), activity: "Strength", now: t0)
        let open = try await rig.store.openWorkout()
        XCTAssertEqual(open?.id, rig.recorder.active?.workoutId)
        XCTAssertEqual(open?.placement, WorkoutPlacement.upperArm.rawValue)
        XCTAssertEqual(open?.heavyData, true)
        XCTAssertEqual(open?.activity, "Strength")
        XCTAssertEqual(rig.calls.realtime, [true])
        XCTAssertEqual(WorkoutRecents.recent(rig.defaults), ["Strength"])
        XCTAssertTrue(rig.calls.logs.contains { $0.hasPrefix("Workout: start #") })
    }

    func testStartWithRestTimerOnAndNoDurationIsRefused() async throws {
        let rig = try await makeRig()
        var bad = setup()
        bad.restTimerOn = true
        await rig.recorder.start(setup: bad, activity: nil, now: t0)
        XCTAssertNil(rig.recorder.active)
        XCTAssertTrue(rig.calls.realtime.isEmpty)
    }

    func testMarksAreStoredWithTheirSource() async throws {
        let rig = try await makeRig()
        await rig.recorder.start(setup: setup(), activity: nil, now: t0)
        await rig.recorder.mark(source: .button, strapTs: nil, now: t0.addingTimeInterval(10))
        await rig.recorder.mark(source: .strap, strapTs: 1_765_969_215, now: t0.addingTimeInterval(20))
        let id = try XCTUnwrap(rig.recorder.active?.workoutId)
        let marks = try await rig.store.workoutMarks(workoutId: id)
        XCTAssertEqual(marks.map(\.source), ["button", "strap"])
        XCTAssertEqual(marks.last?.strapTs, 1_765_969_215)
        XCTAssertEqual(marks.first?.tsMs, 1_765_969_210_000)
        XCTAssertEqual(rig.recorder.markCount, 2)
    }

    func testStrapMarkIsIgnoredWhenDoubleTapMarksAreOff() async throws {
        let rig = try await makeRig()
        await rig.recorder.start(setup: setup(doubleTap: false), activity: nil, now: t0)
        await rig.recorder.mark(source: .strap, strapTs: 5, now: t0.addingTimeInterval(5))
        XCTAssertEqual(rig.recorder.markCount, 0)
        await rig.recorder.mark(source: .button, strapTs: nil, now: t0.addingTimeInterval(6))
        XCTAssertEqual(rig.recorder.markCount, 1)
    }

    func testRestTimerBuzzesThreeExactlyOnce() async throws {
        let rig = try await makeRig()
        await rig.recorder.start(setup: setup(rest: 60), activity: nil, now: t0)
        await rig.recorder.mark(source: .button, strapTs: nil, now: t0.addingTimeInterval(10))
        rig.recorder.tick(now: t0.addingTimeInterval(40), bpm: 120)
        XCTAssertEqual(rig.recorder.restRemaining, 30)
        XCTAssertTrue(rig.calls.buzzes.isEmpty)
        rig.recorder.tick(now: t0.addingTimeInterval(70), bpm: nil)
        rig.recorder.tick(now: t0.addingTimeInterval(71), bpm: nil)
        XCTAssertEqual(rig.calls.buzzes, [WorkoutRecorder.restEndBuzzPulses])
        // A new mark re-arms the one-shot.
        await rig.recorder.mark(source: .button, strapTs: nil, now: t0.addingTimeInterval(80))
        rig.recorder.tick(now: t0.addingTimeInterval(141), bpm: nil)
        XCTAssertEqual(rig.calls.buzzes.count, 2)
    }

    func testRestCountdownBuzzesEachCueOnceAndLogsIt() async throws {
        let rig = try await makeRig()
        await rig.recorder.start(setup: setup(rest: 30), activity: nil, now: t0)
        await rig.recorder.mark(source: .button, strapTs: nil, now: t0)
        for second in 0...31 { rig.recorder.tick(now: t0.addingTimeInterval(Double(second)), bpm: nil) }
        XCTAssertEqual(rig.calls.shortBuzzes, 4, "10, 5, 3 and 2 s: one short buzz each")
        XCTAssertEqual(rig.calls.buzzes, [3])
        XCTAssertNil(rig.recorder.restRemaining, "a finished rest hides its countdown")
        let cueLogs = rig.calls.logs.filter { $0.hasPrefix("Workout: rest cue") }
        XCTAssertEqual(cueLogs, ["Workout: rest cue 10 s, short buzz", "Workout: rest cue 5 s, short buzz",
                                 "Workout: rest cue 3 s, short buzz", "Workout: rest cue 2 s, short buzz",
                                 "Workout: rest cue 1 s, buzz x3"])
    }

    func testIdleTicksDoNotRepublishTheRestRemaining() async throws {
        let rig = try await makeRig()
        await rig.recorder.start(setup: setup(), activity: nil, now: t0)
        var changes = 0
        let sub = rig.recorder.$restRemaining.dropFirst().sink { _ in changes += 1 }
        for second in 0..<20 { rig.recorder.tick(now: t0.addingTimeInterval(Double(second)), bpm: nil) }
        sub.cancel()
        XCTAssertEqual(changes, 0)
    }

    func testHRFactsAreRecountedOnceAfterTheEndSync() async throws {
        let rig = try await makeRig()
        await rig.recorder.start(setup: setup(), activity: nil, now: t0)
        let start = Int(t0.timeIntervalSince1970)
        let id = try XCTUnwrap(rig.recorder.active?.workoutId)
        await rig.recorder.end(now: t0.addingTimeInterval(60))
        XCTAssertTrue(rig.calls.logs.contains("Workout: 0 HR samples, max gap 0 s, gaps over 5 s: 0"))
        // The sync delivers the strap's stored HR for the workout.
        try await rig.store.insert(Streams(hr: (start..<(start + 30)).map { HRSample(ts: $0, bpm: 90) }),
                                   deviceId: "test-whoop")
        await rig.recorder.historySyncCompleted(now: t0.addingTimeInterval(90))
        XCTAssertTrue(rig.calls.logs.contains("Workout: #\(id) after sync: 30 HR samples, max gap 1 s, gaps over 5 s: 0"))
        await rig.recorder.historySyncCompleted(now: t0.addingTimeInterval(120))
        XCTAssertEqual(rig.calls.logs.filter { $0.contains("after sync") }.count, 1, "only the first sync re-counts")
    }

    func testRecountWaitsForTheSecondSyncWhenOneWasRunningAtEnd() async throws {
        let rig = try await makeRig()
        await rig.recorder.start(setup: setup(), activity: nil, now: t0)
        await rig.recorder.end(now: t0.addingTimeInterval(60), syncInProgress: true)
        await rig.recorder.historySyncCompleted(now: t0.addingTimeInterval(90))
        XCTAssertFalse(rig.calls.logs.contains { $0.contains("after sync") })
        await rig.recorder.historySyncCompleted(now: t0.addingTimeInterval(120))
        XCTAssertEqual(rig.calls.logs.filter { $0.contains("after sync") }.count, 1)
    }

    func testRestRemainingPublishesWholeSecondsRoundedUp() async throws {
        let rig = try await makeRig()
        await rig.recorder.start(setup: setup(rest: 60), activity: nil, now: t0)
        await rig.recorder.mark(source: .button, strapTs: nil, now: t0)
        rig.recorder.tick(now: t0.addingTimeInterval(10.25), bpm: nil)
        XCTAssertEqual(rig.recorder.restRemaining, 50)
        var changes = 0
        let sub = rig.recorder.$restRemaining.dropFirst().sink { _ in changes += 1 }
        // 49.5, 49.3, 49.1 s left: all round up to 50, so nothing new is published.
        for step in 0..<3 { rig.recorder.tick(now: t0.addingTimeInterval(10.5 + Double(step) * 0.2), bpm: nil) }
        sub.cancel()
        XCTAssertEqual(changes, 0)
    }

    func testTheRecountTimesOutWhenNoSyncCompletes() async throws {
        let rig = try await makeRig()
        await rig.recorder.start(setup: setup(), activity: nil, now: t0)
        await rig.recorder.end(now: t0.addingTimeInterval(60))
        rig.recorder.tick(now: t0.addingTimeInterval(60 + PostSyncRecount.timeoutSeconds - 1), bpm: nil)
        XCTAssertFalse(rig.calls.logs.contains { $0.contains("timed out") })
        rig.recorder.tick(now: t0.addingTimeInterval(60 + PostSyncRecount.timeoutSeconds), bpm: nil)
        XCTAssertEqual(rig.calls.logs.filter { $0.contains("re-count timed out") }.count, 1)
        await rig.recorder.historySyncCompleted(now: t0.addingTimeInterval(9_999))
        XCTAssertFalse(rig.calls.logs.contains { $0.contains("after sync") })
    }

    func testTickTracksCurrentAndMaxBpm() async throws {
        let rig = try await makeRig()
        await rig.recorder.start(setup: setup(), activity: nil, now: t0)
        for bpm in [100, 150, 120] { rig.recorder.tick(now: t0, bpm: bpm) }
        XCTAssertEqual(rig.recorder.currentBpm, 120)
        XCTAssertEqual(rig.recorder.maxBpm, 150)
    }

    func testStartAndEndBuzzOnlyWhenEnabled() async throws {
        let quiet = try await makeRig()
        await quiet.recorder.start(setup: setup(buzz: false), activity: nil, now: t0)
        await quiet.recorder.end(now: t0.addingTimeInterval(60))
        XCTAssertTrue(quiet.calls.buzzes.isEmpty)

        let loud = try await makeRig()
        await loud.recorder.start(setup: setup(buzz: true), activity: nil, now: t0)
        await loud.recorder.end(now: t0.addingTimeInterval(60))
        XCTAssertEqual(loud.calls.buzzes, [WorkoutRecorder.startBuzzPulses, WorkoutRecorder.endBuzzPulses])
    }

    func testEndClosesTheWorkoutDisarmsAndRequestsSync() async throws {
        let rig = try await makeRig()
        await rig.recorder.start(setup: setup(), activity: nil, now: t0)
        await rig.recorder.end(now: t0.addingTimeInterval(60))
        let open = try await rig.store.openWorkout()
        XCTAssertNil(open)
        XCTAssertNil(rig.recorder.active)
        XCTAssertNil(ActiveWorkoutState.load(from: rig.defaults))
        XCTAssertEqual(rig.calls.realtime, [true, false])
        XCTAssertEqual(rig.calls.syncs, 1)
        XCTAssertTrue(rig.calls.logs.contains { $0.hasPrefix("Workout: 0 HR samples") })
    }

    func testResumeRestoresTheSameWorkout() async throws {
        let first = try await makeRig()
        await first.recorder.start(setup: setup(rest: 90), activity: "Run", now: t0)
        await first.recorder.mark(source: .button, strapTs: nil, now: t0.addingTimeInterval(5))
        let id = try XCTUnwrap(first.recorder.active?.workoutId)

        // "App restart": a new recorder over the same store and defaults.
        let second = try await makeRig(defaults: first.defaults, store: first.store)
        await second.recorder.resume(now: t0.addingTimeInterval(30))
        XCTAssertEqual(second.recorder.active?.workoutId, id)
        XCTAssertEqual(second.recorder.markCount, 1)
        XCTAssertEqual(second.recorder.active?.restTimer.startedAt, t0.addingTimeInterval(5))
        XCTAssertEqual(second.calls.realtime, [true])
        XCTAssertTrue(second.calls.logs.contains("Workout: resumed #\(id) after app restart"))
    }

    func testResumeWithoutASnapshotRebuildsWithTheRestTimerOff() async throws {
        let first = try await makeRig()
        await first.recorder.start(setup: setup(rest: 90), activity: nil, now: t0)
        ActiveWorkoutState.clear(from: first.defaults)
        let second = try await makeRig(defaults: first.defaults, store: first.store)
        await second.recorder.resume(now: t0)
        XCTAssertEqual(second.recorder.active?.workoutId, first.recorder.active?.workoutId)
        XCTAssertEqual(second.recorder.active?.setup?.restTimerOn, false)
        XCTAssertNil(second.recorder.active?.restTimer.startedAt)
    }

    func testResumeClearsASnapshotWhenNothingIsOpen() async throws {
        let rig = try await makeRig()
        ActiveWorkoutState(workoutId: 9, startedAt: t0, activity: nil, placement: .other,
                           restTimer: RestTimer()).store(in: rig.defaults)
        await rig.recorder.resume(now: t0)
        XCTAssertNil(rig.recorder.active)
        XCTAssertNil(ActiveWorkoutState.load(from: rig.defaults))
        XCTAssertTrue(rig.calls.realtime.isEmpty)
    }
}
