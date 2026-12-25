import Foundation
import XCTest
@testable import XiaoXiangTingCore

final class SessionPersistenceAndResilienceTests: XCTestCase {
    private func makeTempStore() throws -> (store: SessionPersistenceStore, dir: URL, suiteName: String) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("xxt-session-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let suiteName = "xxt.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        let store = SessionPersistenceStore(storageDirectory: dir, userDefaults: defaults)
        return (store, dir, suiteName)
    }

    private func cleanup(dir: URL, suiteName: String) {
        try? FileManager.default.removeItem(at: dir)
        UserDefaults.standard.removePersistentDomain(forName: suiteName)
    }

    // MARK: - Kill-Safe Companion Timer Persistence & Wall-Clock Truth

    func testCompanionTimerSurvivesAppKillWithZeroDrift() throws {
        let (store1, dir, suiteName) = try makeTempStore()
        defer { cleanup(dir: dir, suiteName: suiteName) }

        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        let timer = PersistedCompanionTimerState(
            sessionId: "session-kill-test",
            isActive: true,
            isRunning: true,
            startedAt: t0,
            accumulatedSec: 0,
            selectedStageId: "stage-1",
            selectedSeriesId: "r1-raz-aa-a",
            categoryKey: .graded,
            title: "RAZ aa-A",
            isCustom: false,
            checkedTrackIds: ["rz-01"],
            sessionCreatedAt: t0,
            lastUpdatedAt: t0
        )
        store1.saveCompanionTimer(timer)

        // Simulate complete process termination & cold launch with a fresh store instance
        let freshDefaults = UserDefaults(suiteName: suiteName)!
        let store2 = SessionPersistenceStore(storageDirectory: dir, userDefaults: freshDefaults)
        let restored = try XCTUnwrap(store2.loadCompanionTimer())

        XCTAssertEqual(restored.sessionId, "session-kill-test")
        XCTAssertEqual(restored.title, "RAZ aa-A")
        XCTAssertEqual(restored.checkedTrackIds, ["rz-01"])
        XCTAssertTrue(restored.isRunning)

        // 42 minutes and 15 seconds later -> exact wall-clock truth
        let tAfterKill = t0.addingTimeInterval(42 * 60 + 15)
        XCTAssertEqual(restored.elapsedSeconds(at: tAfterKill), 42 * 60 + 15)

        // Clearing removes both file and UserDefaults mirror
        store2.clearCompanionTimer()
        XCTAssertNil(store2.loadCompanionTimer())
    }

    func testCountdownTargetPersistsAcrossKillPauseAndCompletion() throws {
        let (store1, dir, suiteName) = try makeTempStore()
        defer { cleanup(dir: dir, suiteName: suiteName) }

        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        let countdown = PersistedCompanionTimerState(
            sessionId: "countdown-kill-test",
            isActive: true,
            isRunning: true,
            startedAt: t0,
            accumulatedSec: 0,
            selectedStageId: "stage-2",
            selectedSeriesId: "r2-ort-1",
            categoryKey: .graded,
            title: "牛津树 L1",
            isCustom: false,
            countdownTargetSec: 15 * 60,
            checkedTrackIds: [],
            sessionCreatedAt: t0,
            lastUpdatedAt: t0
        )
        store1.saveCompanionTimer(countdown)

        // Cold restart restores countdownTargetSec and accurate remaining time
        let freshDefaults = UserDefaults(suiteName: suiteName)!
        let store2 = SessionPersistenceStore(storageDirectory: dir, userDefaults: freshDefaults)
        var restored = try XCTUnwrap(store2.loadCompanionTimer())
        XCTAssertTrue(restored.isCountdown)
        XCTAssertEqual(restored.countdownTargetSec, 900)

        let t5Min = t0.addingTimeInterval(300)
        XCTAssertEqual(restored.elapsedSeconds(at: t5Min), 300)
        XCTAssertEqual(restored.remainingSeconds(at: t5Min), 600)
        XCTAssertFalse(restored.isCountdownCompleted(at: t5Min))
        XCTAssertEqual(
            Int((restored.countdownEndDate(at: t5Min)?.timeIntervalSince(t0) ?? 0).rounded()),
            900
        )

        // Pause at 5m, wait 10m, resume: countdown target & remaining time stay intact
        restored.pause(at: t5Min)
        store2.saveCompanionTimer(restored)
        let tResume = t5Min.addingTimeInterval(600)
        let toggled = try XCTUnwrap(store2.toggleCompanionTimerPause(now: tResume))
        XCTAssertTrue(toggled.isRunning)
        XCTAssertEqual(toggled.countdownTargetSec, 900)
        XCTAssertEqual(toggled.remainingSeconds(at: tResume.addingTimeInterval(120)), 480)

        // Once wall-clock passes target (600s after resume = 900s total), elapsed clamps & completes
        let tDone = tResume.addingTimeInterval(700)
        XCTAssertEqual(toggled.elapsedSeconds(at: tDone), 900)
        XCTAssertEqual(toggled.remainingSeconds(at: tDone), 0)
        XCTAssertTrue(toggled.isCountdownCompleted(at: tDone))
    }

    // MARK: - Multi-Cycle Pause/Resume & Continuous Live Activity EffectiveStartDate

    func testEffectiveStartDateRemainsContinuousAcrossPauseResumeCycles() {
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        var state = PersistedCompanionTimerState(
            isActive: true,
            isRunning: true,
            startedAt: t0,
            accumulatedSec: 0,
            title: "Oxford Reading Tree",
            sessionCreatedAt: t0,
            lastUpdatedAt: t0
        )

        // Run for 120s, pause at t0 + 120
        let tPause1 = t0.addingTimeInterval(120)
        state.pause(at: tPause1)
        XCTAssertFalse(state.isRunning)
        XCTAssertEqual(state.elapsedSeconds(at: tPause1.addingTimeInterval(600)), 120)

        // Resume 10 minutes later (t0 + 720)
        let tResume1 = t0.addingTimeInterval(720)
        state.resume(at: tResume1)
        XCTAssertTrue(state.isRunning)

        // SwiftUI `Text(effectiveStartDate, style: .timer)` computes `now - effectiveStartDate`.
        // Verify that 45 seconds after resume (tResume1 + 45), `now - effectiveStartDate == 165`!
        let tCheck = tResume1.addingTimeInterval(45)
        let anchor = state.effectiveStartDate(at: tCheck)
        XCTAssertEqual(Int(tCheck.timeIntervalSince(anchor).rounded()), 165)
        XCTAssertEqual(state.elapsedSeconds(at: tCheck), 165)
    }

    // MARK: - Background Live Activity Intent Toggle

    func testBackgroundIntentToggleMutatesPersistedTimerAndWidgetSnapshot() throws {
        let (store, dir, suiteName) = try makeTempStore()
        defer { cleanup(dir: dir, suiteName: suiteName) }

        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        let timer = PersistedCompanionTimerState(
            sessionId: "live-intent-1",
            isActive: true,
            isRunning: true,
            startedAt: t0,
            accumulatedSec: 0,
            title: "Peppa Pig",
            sessionCreatedAt: t0,
            lastUpdatedAt: t0
        )
        store.saveCompanionTimer(timer)
        store.saveWidgetSnapshot(WidgetSummarySnapshot(todayTotalMin: 15, activeTimer: timer, updatedAt: t0))

        // User taps Pause on Lock Screen 300s later while app is terminated
        let tPause = t0.addingTimeInterval(300)
        let paused = try XCTUnwrap(store.toggleCompanionTimerPause(now: tPause))
        XCTAssertFalse(paused.isRunning)
        XCTAssertEqual(paused.elapsedSeconds(at: tPause.addingTimeInterval(999)), 300)

        let snapAfterPause = try XCTUnwrap(store.loadWidgetSnapshot())
        XCTAssertEqual(snapAfterPause.activeTimer?.isRunning, false)
        XCTAssertEqual(snapAfterPause.activeTimer?.elapsedSeconds(at: tPause), 300)

        // User taps Resume on Lock Screen 600s later
        let tResume = tPause.addingTimeInterval(600)
        let resumed = try XCTUnwrap(store.toggleCompanionTimerPause(now: tResume))
        XCTAssertTrue(resumed.isRunning)
        XCTAssertEqual(resumed.elapsedSeconds(at: tResume.addingTimeInterval(60)), 360)
    }

    // MARK: - Overtime Guardrail (>3 hours)

    func testOvertimeWarningThreshold() {
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        let state = PersistedCompanionTimerState(
            isActive: true,
            isRunning: true,
            startedAt: t0,
            accumulatedSec: 0,
            title: "Bedtime Reading",
            sessionCreatedAt: t0,
            lastUpdatedAt: t0
        )

        XCTAssertFalse(state.isOvertimeWarningEligible(at: t0.addingTimeInterval(2 * 3600 + 59 * 60)))
        XCTAssertTrue(state.isOvertimeWarningEligible(at: t0.addingTimeInterval(3 * 3600)))
    }

    // MARK: - Audio Playback Checkpoint & Widget Snapshot Persistence

    func testAudioCheckpointAndWidgetSnapshotRoundTrip() throws {
        let (store, dir, suiteName) = try makeTempStore()
        defer { cleanup(dir: dir, suiteName: suiteName) }

        let savedAt = Date(timeIntervalSince1970: 1_700_001_000)
        let audio = PersistedAudioPlaybackState(
            trackId: "w1-03",
            trackTitle: "Wow! English S1E03",
            seriesName: "Wow! English",
            sourceType: .daily,
            positionSec: 127.5,
            durationSec: 320.0,
            loopMode: .repeat3,
            playbackRate: .slow,
            wasPlaying: true,
            savedAt: savedAt
        )
        store.saveAudioPlayback(audio)

        let loadedAudio = try XCTUnwrap(store.loadAudioPlayback())
        XCTAssertEqual(loadedAudio.trackId, "w1-03")
        XCTAssertEqual(loadedAudio.positionSec, 127.5, accuracy: 0.01)
        XCTAssertEqual(loadedAudio.loopMode, .repeat3)
        XCTAssertEqual(loadedAudio.playbackRate, .slow)

        let widgetSnap = WidgetSummarySnapshot(
            todayTotalMin: 45,
            dailyGoalMin: 30,
            todayAudioMin: 25,
            todayCompanionMin: 20,
            streakDays: 12,
            stageName: "启蒙起步",
            stageCompletedHours: 42.5,
            stageTargetHours: 100,
            pendingQueueCount: 2,
            nextTrackTitle: "Guli 02",
            isAudioPlaying: true,
            currentAudioTitle: "Wow! English S1E03",
            mood: .afternoon,
            updatedAt: savedAt
        )
        store.saveWidgetSnapshot(widgetSnap)
        let loadedSnap = try XCTUnwrap(store.loadWidgetSnapshot())
        XCTAssertEqual(loadedSnap.todayTotalMin, 45)
        XCTAssertEqual(loadedSnap.dailyGoalProgress, 1.0, accuracy: 0.0001)
        XCTAssertEqual(loadedSnap.streakDays, 12)
        XCTAssertEqual(loadedSnap.mood, .afternoon)
    }

    // MARK: - Pending Cold-Launch Action Single-Consume Semantics

    func testPendingExternalActionConsumesExactlyOnce() throws {
        let (store, dir, suiteName) = try makeTempStore()
        defer { cleanup(dir: dir, suiteName: suiteName) }

        XCTAssertNil(store.consumePendingExternalAction())
        store.setPendingExternalAction(.openTimerFinish)
        XCTAssertEqual(store.consumePendingExternalAction(), .openTimerFinish)
        XCTAssertNil(store.consumePendingExternalAction())
    }

    // MARK: - AudioPlayerEngine Extension-Safe Background Task Hooks

    @MainActor
    func testAudioEngineInvokesInjectedBackgroundTaskHandlersOnFailedPlay() async {
        let engine = AudioPlayerEngine()
        var beganNames: [String] = []
        var endedTokens: [Int] = []

        engine.beginBackgroundTaskHandler = { name, _ in
            beganNames.append(name)
            return 42
        }
        engine.endBackgroundTaskHandler = { token in
            endedTokens.append(token)
        }

        let missingEndpointTrack = TrackRecord(
            id: "remote-1",
            relativePath: "/a/b.mp3",
            fileFingerprint: "b.mp3:10",
            fileSizeBytes: 10,
            displayTitle: "Remote Track",
            stageId: "stage-1",
            seriesId: "r1-wow-s1-3",
            categoryKey: .animation,
            durationSec: 120,
            sourceKind: .webdav
        )

        let started = await engine.play(track: missingEndpointTrack)
        XCTAssertFalse(started)
        XCTAssertEqual(beganNames, ["XiaoXiangTingAudioTransition"])
        XCTAssertEqual(endedTokens, [42])
    }

    // MARK: - EventStore Audio Listening Log Aggregation, Deletion & Replay Idempotency

    func testAudioListeningSummariesCollapseChunksAndDeleteIdempotently() throws {
        let store = try EventStore.inMemory()
        let day = "2026-12-24"
        let baseTs: Int64 = 1_766_560_000_000

        // Simulate 3 incremental 30s checkpoints for track A (total 90s) + 1 long session for track B (600s -> qualifies day)
        let e1 = EventRecord(
            eventId: "evt-a-1",
            deviceId: "dev1",
            logicalDate: day,
            createdAt: baseTs + 1,
            payload: .trackListened(TrackListenedPayload(
                trackId: "w1-01", stageId: "stage-1", seriesId: "r1-wow-s1-3",
                effectiveSec: 30, completionRatio: 0.25, sourceType: .daily
            ))
        )
        let e2 = EventRecord(
            eventId: "evt-a-2",
            deviceId: "dev1",
            logicalDate: day,
            createdAt: baseTs + 2,
            payload: .trackListened(TrackListenedPayload(
                trackId: "w1-01", stageId: "stage-1", seriesId: "r1-wow-s1-3",
                effectiveSec: 30, completionRatio: 0.50, sourceType: .daily
            ))
        )
        let e3 = EventRecord(
            eventId: "evt-a-3",
            deviceId: "dev1",
            logicalDate: day,
            createdAt: baseTs + 3,
            payload: .trackListened(TrackListenedPayload(
                trackId: "w1-01", stageId: "stage-1", seriesId: "r1-wow-s1-3",
                effectiveSec: 30, completionRatio: 0.75, sourceType: .daily
            ))
        )
        let e4 = EventRecord(
            eventId: "evt-b-1",
            deviceId: "dev1",
            logicalDate: day,
            createdAt: baseTs + 4,
            payload: .trackListened(TrackListenedPayload(
                trackId: "g1-01", stageId: "stage-1", seriesId: "r1-guli-1",
                effectiveSec: 600, completionRatio: 1.0, sourceType: .daily
            ))
        )

        for e in [e1, e2, e3, e4] {
            _ = try store.appendEvent(e)
        }

        // Summaries collapse the 3 chunks of w1-01 into 1 clean row (90s) + 1 row for g1-01 (600s)
        let summaries = try store.audioListeningSummaries(logicalDate: day)
        XCTAssertEqual(summaries.count, 2)
        let summaryA = try XCTUnwrap(summaries.first(where: { $0.trackId == "w1-01" }))
        let summaryB = try XCTUnwrap(summaries.first(where: { $0.trackId == "g1-01" }))
        XCTAssertEqual(summaryA.totalEffectiveSec, 90)
        XCTAssertEqual(Set(summaryA.eventIds), Set(["evt-a-1", "evt-a-2", "evt-a-3"]))
        XCTAssertEqual(summaryB.totalEffectiveSec, 600)

        XCTAssertEqual(try store.dailyStats(logicalDate: day)?.audioSec, 690)
        XCTAssertEqual(try store.dailyStats(logicalDate: day)?.qualified, true)
        XCTAssertEqual(try store.stageAccumulatedSeconds(stageId: "stage-1"), 690)
        XCTAssertEqual(try store.seriesAccumulatedSeconds()["r1-guli-1"], 600)

        // Delete g1-01 (600s) -> remaining audioSec = 90s (< 10m -> no longer qualified!)
        let delB = EventRecord(
            eventId: "evt-del-b",
            deviceId: "dev1",
            logicalDate: day,
            createdAt: baseTs + 5,
            payload: .trackListenedDeleted(TrackListenedDeletedPayload(targetEventIds: summaryB.eventIds))
        )
        _ = try store.appendEvent(delB)

        // Duplicate deletion event targeting already-deleted ID must be a no-op (idempotent!)
        let dupDelB = EventRecord(
            eventId: "evt-del-b-dup",
            deviceId: "dev2",
            logicalDate: day,
            createdAt: baseTs + 6,
            payload: .trackListenedDeleted(TrackListenedDeletedPayload(targetEventIds: summaryB.eventIds))
        )
        _ = try store.appendEvent(dupDelB)

        XCTAssertEqual(try store.dailyStats(logicalDate: day)?.audioSec, 90)
        XCTAssertEqual(try store.dailyStats(logicalDate: day)?.qualified, false)
        XCTAssertEqual(try store.stageAccumulatedSeconds(stageId: "stage-1"), 90)
        XCTAssertNil(try store.seriesAccumulatedSeconds()["r1-guli-1"])
        XCTAssertEqual(try store.audioListeningSummaries(logicalDate: day).count, 1)

        // Listening to g1-01 again later produces a brand-new eventId and is NOT affected by prior deletion
        let e5 = EventRecord(
            eventId: "evt-b-later",
            deviceId: "dev1",
            logicalDate: day,
            createdAt: baseTs + 7,
            payload: .trackListened(TrackListenedPayload(
                trackId: "g1-01", stageId: "stage-1", seriesId: "r1-guli-1",
                effectiveSec: 120, completionRatio: 0.9, sourceType: .daily
            ))
        )
        _ = try store.appendEvent(e5)
        XCTAssertEqual(try store.dailyStats(logicalDate: day)?.audioSec, 210)
        XCTAssertEqual(try store.seriesAccumulatedSeconds()["r1-guli-1"], 120)

        // Full projection rebuild reproduces exact same totals
        try store.rebuildProjectionsFromEvents()
        XCTAssertEqual(try store.dailyStats(logicalDate: day)?.audioSec, 210)
        XCTAssertEqual(try store.stageAccumulatedSeconds(stageId: "stage-1"), 210)
        XCTAssertEqual(try store.seriesAccumulatedSeconds()["r1-guli-1"], 120)

        // JSONL codec round-trip for track_listened_deleted
        let line = try EventJSONLCodec.encodeLine(delB)
        let decoded = try EventJSONLCodec.decodeLine(line)
        XCTAssertEqual(decoded, delB)
    }
}
