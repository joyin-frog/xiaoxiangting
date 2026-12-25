import Foundation
import XCTest
@testable import XiaoXiangTingCore

final class EventReplayAndStoreTests: XCTestCase {
    // MARK: - Fixture Decoders

    private struct EventReplayFixture: Decodable {
        let logicalDateCases: [LogicalDateCase]
        let multiDeviceMerge: MultiDeviceMergeCase
        let compensatingEventsCase: CompensatingEventsCase

        enum CodingKeys: String, CodingKey {
            case logicalDateCases = "logical_date_cases"
            case multiDeviceMerge = "multi_device_merge"
            case compensatingEventsCase = "compensating_events_case"
        }
    }

    private struct LogicalDateCase: Decodable {
        let localISO: String
        let expectedLogicalDate: String

        enum CodingKeys: String, CodingKey {
            case localISO = "local_iso"
            case expectedLogicalDate = "expected_logical_date"
        }
    }

    private struct MultiDeviceMergeCase: Decodable {
        let deviceAEvents: [EventRecord]
        let deviceBEvents: [EventRecord]
        let tracksMissingInNAS: [String]
        let expectedDailyStats: ExpectedMultiDeviceStats

        enum CodingKeys: String, CodingKey {
            case deviceAEvents = "device_a_events"
            case deviceBEvents = "device_b_events"
            case tracksMissingInNAS = "tracks_missing_in_nas"
            case expectedDailyStats = "expected_daily_stats_2026_12_22"
        }
    }

    private struct ExpectedMultiDeviceStats: Decodable {
        let audioSec: Int
        let manualMin: Int
        let totalMin: Int
        let qualified: Bool
        let stage1AddedSec: Int

        enum CodingKeys: String, CodingKey {
            case audioSec = "audio_sec"
            case manualMin = "manual_min"
            case totalMin = "total_min"
            case qualified
            case stage1AddedSec = "stage_1_added_sec"
        }
    }

    private struct CompensatingEventsCase: Decodable {
        let events: [EventRecord]
        let expected: ExpectedCompensatingResult
    }

    private struct ExpectedCompensatingResult: Decodable {
        let dailyStats: ExpectedCompensatingDailyStats
        let activeCompanionRecordCount: Int
        let reviewScheduleTrackAA69: ExpectedReviewSchedule
        let hiddenSeriesIds: [String]
        let stage1TargetHoursMin: Int

        enum CodingKeys: String, CodingKey {
            case dailyStats = "daily_stats_2026_12_23"
            case activeCompanionRecordCount = "active_companion_record_count"
            case reviewScheduleTrackAA69 = "review_schedule_track_aa_69"
            case hiddenSeriesIds = "hidden_series_ids"
            case stage1TargetHoursMin = "stage_1_target_hours_min"
        }
    }

    private struct ExpectedCompensatingDailyStats: Decodable {
        let audioSec: Int
        let manualMin: Int
        let qualified: Bool

        enum CodingKeys: String, CodingKey {
            case audioSec = "audio_sec"
            case manualMin = "manual_min"
            case qualified
        }
    }

    private struct ExpectedReviewSchedule: Decodable {
        let stepIndex: Int
        let nextDueDate: String

        enum CodingKeys: String, CodingKey {
            case stepIndex = "step_index"
            case nextDueDate = "next_due_date"
        }
    }

    private func loadFixture() throws -> EventReplayFixture {
        let data = try TestFixtures.loadFixtureData("event_replay_cases.json")
        return try JSONDecoder().decode(EventReplayFixture.self, from: data)
    }

    // MARK: - TC-TIME-01: 04:00 Logical Date Rollover & Streak Calculation

    func testLogicalDateRolloverGoldenCases() throws {
        let fixture = try loadFixture()
        for c in fixture.logicalDateCases {
            let actual = LogicalClock.logicalDate(fromISO8601: c.localISO)
            XCTAssertEqual(actual, c.expectedLogicalDate, "Rollover failed for \(c.localISO)")
        }
    }

    func testDailyQualificationAndStreakDays() {
        XCTAssertTrue(LogicalClock.isQualified(audioSec: 600, manualMin: 0))
        XCTAssertTrue(LogicalClock.isQualified(audioSec: 300, manualMin: 5))
        XCTAssertFalse(LogicalClock.isQualified(audioSec: 540, manualMin: 0))

        let stats = [
            DailyStats(logicalDate: "2026-12-20", audioSec: 600, manualMin: 0),
            DailyStats(logicalDate: "2026-12-21", audioSec: 0, manualMin: 12),
            DailyStats(logicalDate: "2026-12-22", audioSec: 360, manualMin: 4),
            DailyStats(logicalDate: "2026-12-23", audioSec: 120, manualMin: 0) // not yet qualified today
        ]

        // Active streak ending yesterday is still 3 when requireToday == false
        XCTAssertEqual(LogicalClock.streakDays(dailyStats: stats, asOf: "2026-12-23", requireToday: false), 3)
        XCTAssertEqual(LogicalClock.streakDays(dailyStats: stats, asOf: "2026-12-23", requireToday: true), 0)
        XCTAssertEqual(LogicalClock.streakDays(dailyStats: stats, asOf: "2026-12-22", requireToday: true), 3)
    }

    // MARK: - TC-SYNC-03: Multi-Device JSONL Deduplication & Deleted-Track History Retention

    func testMultiDeviceJSONLMergeAndDeletedTrackRetention() throws {
        let fixture = try loadFixture()
        let c = fixture.multiDeviceMerge

        let storeA = try EventStore.inMemory()
        let storeB = try EventStore.inMemory()

        // Mark missing track in tracks table to confirm soft-missing does NOT erase stats
        for missingId in c.tracksMissingInNAS {
            let missingTrack = TrackRecord(
                id: missingId,
                relativePath: "/deleted/\(missingId).mp3",
                fileFingerprint: "\(missingId).mp3:1000",
                fileSizeBytes: 1000,
                displayTitle: missingId,
                stageId: "stage-1",
                seriesId: "s1-wow",
                categoryKey: .animation,
                isMissing: true
            )
            try storeA.upsertTracks([missingTrack])
            try storeB.upsertTracks([missingTrack])
        }

        let jsonlA = try EventJSONLCodec.encodeLines(c.deviceAEvents)
        let jsonlB = try EventJSONLCodec.encodeLines(c.deviceBEvents)

        // Device A starts with A events, then pulls B's JSONL (contains duplicate event_id)
        try storeA.mergeJSONL(jsonlA)
        let insertedOnA = try storeA.mergeJSONL(jsonlB)
        XCTAssertEqual(insertedOnA, 1, "Duplicate event_id must be ignored")

        // Device B starts with B events, then pulls A's JSONL (0 new events)
        try storeB.mergeJSONL(jsonlB)
        let insertedOnB = try storeB.mergeJSONL(jsonlA)
        XCTAssertEqual(insertedOnB, 0)

        for store in [storeA, storeB] {
            let stats = try XCTUnwrap(store.dailyStats(logicalDate: "2026-12-22"))
            XCTAssertEqual(stats.audioSec, c.expectedDailyStats.audioSec)
            XCTAssertEqual(stats.manualMin, c.expectedDailyStats.manualMin)
            XCTAssertEqual(stats.totalMinutesRounded, c.expectedDailyStats.totalMin)
            XCTAssertEqual(stats.qualified, c.expectedDailyStats.qualified)

            let stage1Sec = try store.stageAccumulatedSeconds(stageId: "stage-1")
            XCTAssertEqual(stage1Sec, c.expectedDailyStats.stage1AddedSec)
        }
    }

    // MARK: - TC-SYNC-04 & TC-SYNC-05: Compensating Events & Customization Replay

    func testCompensatingEventsAndCustomizationReplay() throws {
        let fixture = try loadFixture()
        let c = fixture.compensatingEventsCase

        let store = try EventStore.inMemory()
        // Append incrementally first
        for event in c.events {
            XCTAssertTrue(try store.appendEvent(event))
        }

        try assertCompensatingExpectations(store: store, expected: c.expected)

        // Idempotent full rebuild must yield exact same projections
        try store.rebuildProjectionsFromEvents()
        try assertCompensatingExpectations(store: store, expected: c.expected)

        // Out-of-order merge on a fresh SQLite DB must also yield exact same projections
        let storeShuffled = try EventStore.inMemory()
        try storeShuffled.mergeEvents(c.events.reversed())
        try assertCompensatingExpectations(store: storeShuffled, expected: c.expected)
    }

    private func assertCompensatingExpectations(
        store: EventStore,
        expected: ExpectedCompensatingResult
    ) throws {
        let daily = try XCTUnwrap(store.dailyStats(logicalDate: "2026-12-23"))
        XCTAssertEqual(daily.audioSec, expected.dailyStats.audioSec)
        XCTAssertEqual(daily.manualMin, expected.dailyStats.manualMin)
        XCTAssertEqual(daily.qualified, expected.dailyStats.qualified)

        let activeLogs = try store.companionLogs(includeDeleted: false)
        XCTAssertEqual(activeLogs.count, expected.activeCompanionRecordCount)
        XCTAssertEqual(activeLogs.first?.durationMin, 15)

        let review = try XCTUnwrap(store.reviewSchedule(trackId: "track-aa-69"))
        XCTAssertEqual(review.stepIndex, expected.reviewScheduleTrackAA69.stepIndex)
        XCTAssertEqual(review.nextDueDate, expected.reviewScheduleTrackAA69.nextDueDate)

        let hidden = try store.hiddenSeriesIds()
        XCTAssertEqual(Array(hidden).sorted(), expected.hiddenSeriesIds.sorted())

        let stage1Goal = try store.stageGoal(stageId: "stage-1")
        XCTAssertEqual(stage1Goal, expected.stage1TargetHoursMin)
    }

    // MARK: - All 13 Event Types JSONL Codec & Disk WAL Persistence

    func testAll13EventTypesJSONLRoundTripAndDiskSQLitePersistence() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("xxt-sqlite-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let dbPath = tempDir.appendingPathComponent("xxt.sqlite").path

        let baseTs: Int64 = 1_766_500_000_000
        let allEvents: [EventRecord] = [
            EventRecord(eventId: "listened-evt-1", deviceId: "dev1", logicalDate: "2026-12-23", createdAt: baseTs + 1, payload: .trackListened(
                TrackListenedPayload(trackId: "t1", stageId: "stage-1", seriesId: "r1-wow-s1-3", effectiveSec: 300, completionRatio: 0.9, sourceType: .daily, deviceMode: .local)
            )),
            EventRecord(deviceId: "dev1", logicalDate: "2026-12-23", createdAt: baseTs + 2, payload: .trackListenedDeleted(
                TrackListenedDeletedPayload(targetEventIds: ["listened-evt-1"])
            )),
            EventRecord(deviceId: "dev1", logicalDate: "2026-12-23", createdAt: baseTs + 3, payload: .trackReadToggled(
                TrackReadToggledPayload(trackId: "t1", isRead: true)
            )),
            EventRecord(deviceId: "dev1", logicalDate: "2026-12-23", createdAt: baseTs + 4, payload: .reviewCompleted(
                ReviewCompletedPayload(trackId: "t1", prevStepIndex: 0, prevDueDate: "2026-12-24", newStepIndex: 1, nextDueDate: "2026-12-24", trigger: .auto80pct)
            )),
            EventRecord(deviceId: "dev1", logicalDate: "2026-12-23", createdAt: baseTs + 5, payload: .reviewReverted(
                ReviewRevertedPayload(trackId: "t1", targetEventId: "prev-evt", restoredStepIndex: 0, restoredDueDate: "2026-12-24", restoredLastCompletedDate: nil)
            )),
            EventRecord(deviceId: "dev1", logicalDate: "2026-12-23", createdAt: baseTs + 6, payload: .trackFavoriteToggled(
                TrackFavoriteToggledPayload(trackId: "t1", isFavorite: true)
            )),
            EventRecord(eventId: "comp-evt-1", deviceId: "dev1", logicalDate: "2026-12-23", createdAt: baseTs + 7, payload: .companionLogged(
                CompanionLoggedPayload(stageId: "stage-1", seriesId: nil, categoryKey: .storybook, durationMin: 12, isCustom: true, title: "自定义绘本")
            )),
            EventRecord(deviceId: "dev1", logicalDate: "2026-12-23", createdAt: baseTs + 8, payload: .companionUpdated(
                CompanionUpdatedPayload(targetEventId: "comp-evt-1", stageId: "stage-1", seriesId: nil, categoryKey: .storybook, durationMin: 15, isCustom: true, title: "自定义绘本(改)")
            )),
            EventRecord(deviceId: "dev1", logicalDate: "2026-12-23", createdAt: baseTs + 9, payload: .companionDeleted(
                CompanionDeletedPayload(targetEventId: "comp-evt-1")
            )),
            EventRecord(deviceId: "dev1", logicalDate: "2026-12-23", createdAt: baseTs + 10, payload: .folderBound(
                FolderBoundPayload(folderPath: "/custom/dir", stageId: "stage-2", seriesId: "r2-raz-b", categoryKey: .graded)
            )),
            EventRecord(deviceId: "dev1", logicalDate: "2026-12-23", createdAt: baseTs + 11, payload: .stageChanged(
                StageChangedPayload(stageId: "stage-2")
            )),
            EventRecord(deviceId: "dev1", logicalDate: "2026-12-23", createdAt: baseTs + 12, payload: .seriesVisibilityChanged(
                SeriesVisibilityChangedPayload(seriesId: "r1-peppa", hidden: true)
            )),
            EventRecord(deviceId: "dev1", logicalDate: "2026-12-23", createdAt: baseTs + 13, payload: .stageGoalUpdated(
                StageGoalUpdatedPayload(stageId: "stage-2", targetHoursMin: 120)
            )),
            EventRecord(eventId: "base-evt-1", deviceId: "dev1", logicalDate: "2026-12-23", createdAt: baseTs + 14, payload: .baselineLogged(
                BaselineLoggedPayload(batchId: "batch-1", source: .ihourOCR, stageId: "stage-1", seriesId: "r1-wow-s1-3", categoryKey: .animation, durationMin: 90, title: "Wow English", externalFingerprint: "ihour:stage-1:wowenglish:90")
            )),
            EventRecord(deviceId: "dev1", logicalDate: "2026-12-23", createdAt: baseTs + 15, payload: .baselineUpdated(
                BaselineUpdatedPayload(targetEventId: "base-evt-1", stageId: "stage-1", seriesId: "r1-wow-s1-3", categoryKey: .animation, durationMin: 120, title: "Wow English S1-3")
            )),
            EventRecord(deviceId: "dev1", logicalDate: "2026-12-23", createdAt: baseTs + 16, payload: .baselineDeleted(
                BaselineDeletedPayload(targetEventIds: ["base-evt-1"])
            ))
        ]

        XCTAssertEqual(Set(allEvents.map(\.eventType)).count, EventType.allCases.count)
        XCTAssertTrue(allEvents.allSatisfy { $0.schemaVersion == "1.0.0" && $0.profileId == "default" })

        // Verify JSONL round-trip
        let jsonl = try EventJSONLCodec.encodeLines(allEvents)
        let decoded = try EventJSONLCodec.decodeLines(jsonl)
        XCTAssertEqual(decoded, allEvents)

        // Write to on-disk SQLite store
        do {
            let store = try EventStore(path: dbPath)
            try store.upsertTracks([
                TrackRecord(
                    id: "t1",
                    relativePath: "/wow/01.mp3",
                    fileFingerprint: "01.mp3:1024",
                    fileSizeBytes: 1024,
                    displayTitle: "01",
                    stageId: "stage-1",
                    seriesId: "r1-wow-s1-3",
                    categoryKey: .animation
                )
            ])
            let inserted = try store.mergeEvents(decoded)
            XCTAssertEqual(inserted, EventType.allCases.count)
        }

        // Reopen DB from disk and verify projections persisted
        do {
            let reopened = try EventStore(path: dbPath)
            XCTAssertEqual(try reopened.allEvents().count, EventType.allCases.count)
            let track = try XCTUnwrap(reopened.track(id: "t1"))
            XCTAssertTrue(track.isFavorite)
            XCTAssertTrue(track.isRead)
            XCTAssertEqual(try reopened.allFolderBindings().first?.folderPath, "/custom/dir")
            XCTAssertEqual(try reopened.loadSettings().activeStageId, "stage-2")
            XCTAssertEqual(try reopened.stageGoal(stageId: "stage-2"), 120)
            XCTAssertTrue(try reopened.hiddenSeriesIds().contains("r1-peppa"))
            XCTAssertTrue(try reopened.companionLogs(includeDeleted: false).isEmpty)
            XCTAssertTrue(try reopened.baselineLogs(includeDeleted: false).isEmpty)
        }
    }

    func testEventIDGeneratorIsTimeOrderedAndUnique() {
        let now = Date()
        var ids: [String] = []
        for _ in 0..<200 {
            ids.append(EventIDGenerator.nextID(at: now))
        }
        XCTAssertEqual(Set(ids).count, 200)
        XCTAssertEqual(ids, ids.sorted(), "UUIDv7 IDs generated sequentially must be monotonically ordered")
    }

    func testSchemaV2MultiSourcePathsAndMultiProfileReviewSchedules() throws {
        let store = try EventStore.inMemory()
        try store.upsertTracks([
            TrackRecord(
                id: "t-webdav",
                relativePath: "/RAZ/aa/01.mp3",
                fileFingerprint: "fp-webdav",
                fileSizeBytes: 1000,
                displayTitle: "01",
                stageId: "stage-1",
                seriesId: "r1-raz-aa-a",
                categoryKey: .graded,
                durationSec: 120,
                sourceKind: .webdav
            ),
            TrackRecord(
                id: "t-local",
                relativePath: "/RAZ/aa/01.mp3",
                fileFingerprint: "fp-local",
                fileSizeBytes: 1000,
                displayTitle: "01",
                stageId: "stage-1",
                seriesId: "r1-raz-aa-a",
                categoryKey: .graded,
                durationSec: 120,
                sourceKind: .local
            )
        ])
        XCTAssertEqual(try store.allTracks().count, 2)

        // Two profiles can hold independent review schedules for the same track
        try store.appendEvent(EventRecord(
            eventId: EventIDGenerator.nextID(),
            profileId: "kid-a",
            deviceId: "dev-1",
            logicalDate: "2026-12-20",
            payload: .trackReadToggled(TrackReadToggledPayload(trackId: "t-webdav", isRead: true))
        ))
        try store.appendEvent(EventRecord(
            eventId: EventIDGenerator.nextID(),
            profileId: "kid-b",
            deviceId: "dev-1",
            logicalDate: "2026-12-21",
            payload: .trackReadToggled(TrackReadToggledPayload(trackId: "t-webdav", isRead: true))
        ))
        XCTAssertEqual(try store.reviewSchedule(trackId: "t-webdav", profileId: "kid-a")?.nextDueDate, "2026-12-21")
        XCTAssertEqual(try store.reviewSchedule(trackId: "t-webdav", profileId: "kid-b")?.nextDueDate, "2026-12-22")

        // companionUpdated syncs added/removed D+1 linked tracks cleanly
        let logId = EventIDGenerator.nextID()
        try store.appendEvent(EventRecord(
            eventId: logId,
            profileId: "kid-c",
            deviceId: "dev-1",
            logicalDate: "2026-12-20",
            payload: .companionLogged(CompanionLoggedPayload(
                stageId: "stage-1",
                seriesId: "r1-raz-aa-a",
                categoryKey: .graded,
                durationMin: 15,
                isCustom: false,
                title: "RAZ",
                linkedTrackIds: ["t-webdav"],
                enqueueD1: true
            ))
        ))
        XCTAssertNotNil(try store.reviewSchedule(trackId: "t-webdav", profileId: "kid-c"))
        XCTAssertNil(try store.reviewSchedule(trackId: "t-local", profileId: "kid-c"))

        try store.appendEvent(EventRecord(
            eventId: EventIDGenerator.nextID(),
            profileId: "kid-c",
            deviceId: "dev-1",
            logicalDate: "2026-12-20",
            payload: .companionUpdated(CompanionUpdatedPayload(
                targetEventId: logId,
                stageId: "stage-1",
                seriesId: "r1-raz-aa-a",
                categoryKey: .graded,
                durationMin: 20,
                isCustom: false,
                title: "RAZ",
                linkedTrackIds: ["t-local"],
                enqueueD1: true
            ))
        ))
        XCTAssertNil(try store.reviewSchedule(trackId: "t-webdav", profileId: "kid-c"))
        XCTAssertNotNil(try store.reviewSchedule(trackId: "t-local", profileId: "kid-c"))
    }
}
