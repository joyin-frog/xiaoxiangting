import Foundation
import XCTest
@testable import XiaoXiangTingCore

final class EbbinghausTests: XCTestCase {
    // MARK: - Fixture Decoders

    private struct EbbinghausFixture: Decodable {
        let intervalsDays: [Int]
        let onTimeProgression: OnTimeProgression
        let overduePriorityAndDemotion: OverdueCase
        let softCapCase: SoftCapCase
        let effectivePlaybackCompletion: EffectivePlaybackCase

        enum CodingKeys: String, CodingKey {
            case intervalsDays = "intervals_days"
            case onTimeProgression = "on_time_progression"
            case overduePriorityAndDemotion = "overdue_priority_and_demotion"
            case softCapCase = "soft_cap_case"
            case effectivePlaybackCompletion = "effective_playback_completion"
        }
    }

    private struct OnTimeProgression: Decodable {
        let markedReadDate: String
        let expectedDueDates: [ExpectedDue]

        enum CodingKeys: String, CodingKey {
            case markedReadDate = "marked_read_date"
            case expectedDueDates = "expected_due_dates"
        }
    }

    private struct ExpectedDue: Decodable {
        let stepIndex: Int
        let dueDate: String
        let label: String

        enum CodingKeys: String, CodingKey {
            case stepIndex = "step_index"
            case dueDate = "due_date"
            case label
        }
    }

    private struct OverdueCase: Decodable {
        let today: String
        let candidates: [ReviewQueueCandidate]
        let expectedQueueOrder: [String]
        let expectedDemotionOnSevereOverdue: ExpectedDemotion

        enum CodingKeys: String, CodingKey {
            case today
            case candidates
            case expectedQueueOrder = "expected_queue_order"
            case expectedDemotionOnSevereOverdue = "expected_demotion_on_severe_overdue"
        }
    }

    private struct ExpectedDemotion: Decodable {
        let trackId: String
        let demotedStepIndex: Int

        enum CodingKeys: String, CodingKey {
            case trackId = "track_id"
            case demotedStepIndex = "demoted_step_index"
        }
    }

    private struct SoftCapCase: Decodable {
        let maxBooks: Int
        let maxMinutes: Int
        let inputBooks: [SoftCapBook]
        let expectedSelectedCount: Int
        let expectedDeferredCount: Int

        enum CodingKeys: String, CodingKey {
            case maxBooks = "max_books"
            case maxMinutes = "max_minutes"
            case inputBooks = "input_books"
            case expectedSelectedCount = "expected_selected_count"
            case expectedDeferredCount = "expected_deferred_count"
        }
    }

    private struct SoftCapBook: Decodable {
        let trackId: String
        let durationSec: Int

        enum CodingKeys: String, CodingKey {
            case trackId = "track_id"
            case durationSec = "duration_sec"
        }
    }

    private struct EffectivePlaybackCase: Decodable {
        let durationSec: Double
        let listenedSegments: [[Double]]
        let expectedEffectiveSec: Double
        let expectedCompleted: Bool

        enum CodingKeys: String, CodingKey {
            case durationSec = "duration_sec"
            case listenedSegments = "listened_segments"
            case expectedEffectiveSec = "expected_effective_sec"
            case expectedCompleted = "expected_completed"
        }
    }

    private func loadFixture() throws -> EbbinghausFixture {
        let data = try TestFixtures.loadFixtureData("ebbinghaus_cases.json")
        return try JSONDecoder().decode(EbbinghausFixture.self, from: data)
    }

    // MARK: - TC-REV-01: Exact Delta Intervals & On-Time Progression

    func testExactDeltaIntervalsAndOnTimeProgression() throws {
        let fixture = try loadFixture()
        XCTAssertEqual(EbbinghausEngine.intervalsDays, fixture.intervalsDays)

        var schedule = EbbinghausEngine.initialSchedule(
            trackId: "track-book-01",
            markedReadDate: fixture.onTimeProgression.markedReadDate
        )

        for expected in fixture.onTimeProgression.expectedDueDates {
            XCTAssertEqual(schedule.stepIndex, expected.stepIndex)
            XCTAssertEqual(schedule.nextDueDate, expected.dueDate)
            XCTAssertEqual(EbbinghausEngine.stepLabel(for: schedule.stepIndex), expected.label)

            let completion = EbbinghausEngine.completeReview(
                schedule: schedule,
                on: expected.dueDate,
                trigger: .auto80pct
            )
            XCTAssertFalse(completion.wasDemoted)
            schedule = completion.updatedSchedule
        }

        // After completing D+30 (step 5), schedule graduates to step 6
        XCTAssertEqual(schedule.stepIndex, 6)
        XCTAssertEqual(schedule.nextDueDate, EbbinghausEngine.graduatedDueDate)
    }

    // MARK: - TC-REV-02: Overdue Priority & Severe Overdue (> 2x) Demotion

    func testOverduePriorityAndSevereOverdueDemotion() throws {
        let fixture = try loadFixture()
        let c = fixture.overduePriorityAndDemotion

        let queue = EbbinghausEngine.buildDailyQueue(
            candidates: c.candidates,
            today: c.today
        )

        XCTAssertEqual(queue.selected.map(\.trackId), c.expectedQueueOrder)
        XCTAssertTrue(queue.deferred.isEmpty)

        // Verify demotion flag on severely overdue candidate in queue
        let severeItem = try XCTUnwrap(
            queue.selected.first { $0.trackId == c.expectedDemotionOnSevereOverdue.trackId }
        )
        XCTAssertTrue(severeItem.wasDemoted)
        XCTAssertEqual(severeItem.effectiveStepIndex, c.expectedDemotionOnSevereOverdue.demotedStepIndex)

        // Verify completing severely overdue item demotes it back to step 1 and schedules D+2 (interval[1] = 1d)
        let rawCandidate = try XCTUnwrap(
            c.candidates.first { $0.trackId == c.expectedDemotionOnSevereOverdue.trackId }
        )
        let schedule = ReviewSchedule(
            trackId: rawCandidate.trackId,
            stepIndex: rawCandidate.stepIndex,
            nextDueDate: rawCandidate.nextDueDate
        )
        let completion = EbbinghausEngine.completeReview(
            schedule: schedule,
            on: c.today,
            trigger: .auto80pct
        )
        XCTAssertTrue(completion.wasDemoted)
        XCTAssertEqual(completion.updatedSchedule.stepIndex, c.expectedDemotionOnSevereOverdue.demotedStepIndex)
        XCTAssertEqual(completion.updatedSchedule.nextDueDate, LogicalClock.addDays(1, to: c.today))
    }

    // MARK: - TC-REV-03: Soft Cap (<= 8 books AND <= 25 minutes)

    func testSoftCapDurationTruncation() throws {
        let fixture = try loadFixture()
        let sc = fixture.softCapCase
        let items = sc.inputBooks.map {
            ReviewQueueItem(
                trackId: $0.trackId,
                originalStepIndex: 0,
                effectiveStepIndex: 0,
                wasDemoted: false,
                nextDueDate: "2026-12-20",
                overdueDays: 0,
                durationSec: $0.durationSec
            )
        }

        let result = EbbinghausEngine.applySoftCap(
            sortedItems: items,
            maxBooks: sc.maxBooks,
            maxMinutes: sc.maxMinutes
        )

        XCTAssertEqual(result.selected.count, sc.expectedSelectedCount)
        XCTAssertEqual(result.deferred.count, sc.expectedDeferredCount)
        XCTAssertTrue(result.isTruncated)
        XCTAssertLessThanOrEqual(result.totalSelectedDurationSec, sc.maxMinutes * 60)
    }

    func testSoftCapBookCountTruncation() {
        let candidates = (1...12).map { idx in
            ReviewQueueCandidate(
                trackId: String(format: "short-%02d", idx),
                stepIndex: 0,
                nextDueDate: "2026-12-20",
                durationSec: 60 // 1 min each -> 12 min total, capped by 8 books
            )
        }

        let result = EbbinghausEngine.buildDailyQueue(candidates: candidates, today: "2026-12-20")
        XCTAssertEqual(result.selected.count, 8)
        XCTAssertEqual(result.deferred.count, 4)
        XCTAssertEqual(result.totalSelectedDurationSec, 480)
    }

    func testOversizedSingleTrackAdmittedWhenQueueEmpty() {
        let candidates = [
            ReviewQueueCandidate(trackId: "long-01", stepIndex: 0, nextDueDate: "2026-12-20", durationSec: 2100), // 35 min
            ReviewQueueCandidate(trackId: "short-02", stepIndex: 0, nextDueDate: "2026-12-20", durationSec: 180)
        ]

        let result = EbbinghausEngine.buildDailyQueue(
            candidates: candidates,
            today: "2026-12-20",
            maxBooks: 8,
            maxMinutes: 25
        )
        XCTAssertEqual(result.selected.map(\.trackId), ["long-01"])
        XCTAssertEqual(result.deferred.map(\.trackId), ["short-02"])
        XCTAssertEqual(result.totalSelectedDurationSec, 2100)
    }

    // MARK: - TC-PLAY-04: Effective Playback Interval Merging & >= 80% Auto-Completion

    func testEffectivePlaybackSeekSkipDoesNotAutoComplete() throws {
        let fixture = try loadFixture()
        let ep = fixture.effectivePlaybackCompletion
        let segments = ep.listenedSegments.map { PlaybackSegment(start: $0[0], end: $0[1]) }

        let result = EbbinghausEngine.evaluatePlayback(durationSec: ep.durationSec, segments: segments)
        XCTAssertEqual(result.effectiveSec, ep.expectedEffectiveSec, accuracy: 0.001)
        XCTAssertEqual(result.isCompleted, ep.expectedCompleted)
    }

    func testEffectivePlaybackOverlappingMergeAndThreshold() {
        // Overlapping segments [0, 150], [100, 240] -> merged [0, 240] out of 300s = 80%
        let result = EbbinghausEngine.evaluatePlayback(
            durationSec: 300,
            segments: [
                PlaybackSegment(start: 0, end: 150),
                PlaybackSegment(start: 100, end: 240)
            ]
        )
        XCTAssertEqual(result.mergedSegments.count, 1)
        XCTAssertEqual(result.effectiveSec, 240, accuracy: 0.001)
        XCTAssertEqual(result.completionRatio, 0.80, accuracy: 0.0001)
        XCTAssertTrue(result.isCompleted)

        // 79.9% should NOT auto-complete
        let below = EbbinghausEngine.evaluatePlayback(
            durationSec: 300,
            segments: [PlaybackSegment(start: 0, end: 239.7)]
        )
        XCTAssertFalse(below.isCompleted)
    }

    // MARK: - Review Revert Helper

    func testReviewRevertRestoresPreviousStepAndDueDate() throws {
        let initial = ReviewSchedule(
            trackId: "track-undo",
            stepIndex: 0,
            nextDueDate: "2026-12-23",
            lastCompletedDate: nil
        )
        let completed = EbbinghausEngine.completeReview(
            schedule: initial,
            on: "2026-12-23",
            trigger: .manualCheck,
            reviewEventId: "evt-rev-1"
        )
        let event = EventRecord(
            eventId: "evt-rev-1",
            deviceId: "iphone-test",
            logicalDate: "2026-12-23",
            payload: .reviewCompleted(completed.payload)
        )

        let revertPayload = try XCTUnwrap(EbbinghausEngine.makeRevertPayload(from: event, previousLastCompletedDate: nil))
        let restored = EbbinghausEngine.applyRevert(to: completed.updatedSchedule, payload: revertPayload)

        XCTAssertEqual(restored.stepIndex, 0)
        XCTAssertEqual(restored.nextDueDate, "2026-12-23")
        XCTAssertNil(restored.lastCompletedDate)
    }
}
