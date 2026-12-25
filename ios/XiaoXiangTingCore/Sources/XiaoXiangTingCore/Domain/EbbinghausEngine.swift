import Foundation

// MARK: - Ebbinghaus Supporting Types

public struct ReviewQueueCandidate: Codable, Sendable, Equatable, Hashable, Identifiable {
    public var id: String { trackId }
    public var trackId: String
    public var stepIndex: Int
    public var nextDueDate: String
    public var durationSec: Int

    public init(trackId: String, stepIndex: Int, nextDueDate: String, durationSec: Int) {
        self.trackId = trackId
        self.stepIndex = stepIndex
        self.nextDueDate = nextDueDate
        self.durationSec = max(0, durationSec)
    }

    public init(schedule: ReviewSchedule, durationSec: Int) {
        self.trackId = schedule.trackId
        self.stepIndex = schedule.stepIndex
        self.nextDueDate = schedule.nextDueDate
        self.durationSec = max(0, durationSec)
    }

    enum CodingKeys: String, CodingKey {
        case trackId = "track_id"
        case stepIndex = "step_index"
        case nextDueDate = "next_due_date"
        case durationSec = "duration_sec"
    }
}

public struct ReviewQueueItem: Sendable, Equatable, Hashable, Identifiable {
    public var id: String { trackId }
    public var trackId: String
    public var originalStepIndex: Int
    public var effectiveStepIndex: Int
    public var wasDemoted: Bool
    public var nextDueDate: String
    public var overdueDays: Int
    public var durationSec: Int

    public init(
        trackId: String,
        originalStepIndex: Int,
        effectiveStepIndex: Int,
        wasDemoted: Bool,
        nextDueDate: String,
        overdueDays: Int,
        durationSec: Int
    ) {
        self.trackId = trackId
        self.originalStepIndex = originalStepIndex
        self.effectiveStepIndex = effectiveStepIndex
        self.wasDemoted = wasDemoted
        self.nextDueDate = nextDueDate
        self.overdueDays = overdueDays
        self.durationSec = durationSec
    }

    public var isNewD1: Bool {
        originalStepIndex == 0
    }

    public var stepLabel: String {
        EbbinghausEngine.stepLabel(for: effectiveStepIndex)
    }
}

public struct DailyQueueResult: Sendable, Equatable {
    public var selected: [ReviewQueueItem]
    public var deferred: [ReviewQueueItem]
    public var totalSelectedDurationSec: Int

    public init(selected: [ReviewQueueItem], deferred: [ReviewQueueItem], totalSelectedDurationSec: Int) {
        self.selected = selected
        self.deferred = deferred
        self.totalSelectedDurationSec = totalSelectedDurationSec
    }

    public var isTruncated: Bool {
        !deferred.isEmpty
    }
}

public struct ReviewCompletionResult: Sendable, Equatable {
    public var updatedSchedule: ReviewSchedule
    public var payload: ReviewCompletedPayload
    public var wasDemoted: Bool
    public var overdueDays: Int
    public var graduated: Bool

    public init(
        updatedSchedule: ReviewSchedule,
        payload: ReviewCompletedPayload,
        wasDemoted: Bool,
        overdueDays: Int,
        graduated: Bool
    ) {
        self.updatedSchedule = updatedSchedule
        self.payload = payload
        self.wasDemoted = wasDemoted
        self.overdueDays = overdueDays
        self.graduated = graduated
    }
}

public struct PlaybackSegment: Codable, Sendable, Equatable, Hashable {
    public var start: Double
    public var end: Double

    public init(start: Double, end: Double) {
        self.start = start
        self.end = end
    }

    public var length: Double {
        max(0, end - start)
    }
}

public struct EffectivePlaybackResult: Sendable, Equatable {
    public var mergedSegments: [PlaybackSegment]
    public var effectiveSec: Double
    public var completionRatio: Double
    public var isCompleted: Bool

    public init(
        mergedSegments: [PlaybackSegment],
        effectiveSec: Double,
        completionRatio: Double,
        isCompleted: Bool
    ) {
        self.mergedSegments = mergedSegments
        self.effectiveSec = effectiveSec
        self.completionRatio = completionRatio
        self.isCompleted = isCompleted
    }
}

// MARK: - Ebbinghaus Engine

/// Implements XiaoXiangTing's Ebbinghaus spaced-repetition algorithm:
/// - Exact delta intervals `[1, 1, 2, 3, 8, 15]` (D+1, D+2, D+4, D+7, D+15, D+30)
/// - Severe overdue (> 2x current interval) step demotion
/// - Queue priority: D+1 new > higher overdue days > lower step index
/// - Soft daily cap: max 8 books and max 25 minutes
/// - Effective playback interval merging & >= 80% auto-completion
/// - Compensating `review_reverted` undo restoration
public enum EbbinghausEngine: Sendable {
    public static let intervalsDays: [Int] = [1, 1, 2, 3, 8, 15]
    public static let graduatedDueDate: String = "9999-12-31"
    public static let defaultMaxBooks: Int = 8
    public static let defaultMaxMinutes: Int = 25
    public static let autoCompleteThreshold: Double = 0.80

    public static let stepLabels: [String] = ["D+1", "D+2", "D+4", "D+7", "D+15", "D+30", "已毕业"]

    public static func stepLabel(for stepIndex: Int) -> String {
        guard stepIndex >= 0 else { return stepLabels[0] }
        if stepIndex < stepLabels.count {
            return stepLabels[stepIndex]
        }
        return stepLabels.last ?? "已毕业"
    }

    /// Creates the initial D+1 schedule when a track is marked as read on `markedReadDate`.
    public static func initialSchedule(
        trackId: String,
        markedReadDate: String,
        profileId: String = EventRecord.defaultProfileId,
        updatedAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) -> ReviewSchedule {
        let firstDue = LogicalClock.addDays(intervalsDays[0], to: markedReadDate)
        return ReviewSchedule(
            trackId: trackId,
            profileId: profileId,
            stepIndex: 0,
            nextDueDate: firstDue,
            lastCompletedDate: nil,
            lastReviewEventId: nil,
            updatedAt: updatedAt
        )
    }

    /// Evaluates whether an item at `stepIndex` due on `nextDueDate` should be demoted on `today`.
    /// Rule: if `overdueDays > INTERVALS[stepIndex] * 2` and `stepIndex > 0`, demote to `max(0, stepIndex - 1)`.
    public static func evaluateOverdueDemotion(
        stepIndex: Int,
        nextDueDate: String,
        asOf today: String
    ) -> (effectiveStepIndex: Int, wasDemoted: Bool, overdueDays: Int) {
        let overdueDays = max(0, LogicalClock.daysBetween(nextDueDate, and: today))
        guard stepIndex > 0, stepIndex < intervalsDays.count else {
            return (stepIndex, false, overdueDays)
        }
        let threshold = intervalsDays[stepIndex] * 2
        if overdueDays > threshold {
            return (max(0, stepIndex - 1), true, overdueDays)
        }
        return (stepIndex, false, overdueDays)
    }

    /// Advances (or demotes on severe overdue) a schedule upon completion on `completionDate`.
    public static func completeReview(
        schedule: ReviewSchedule,
        on completionDate: String,
        trigger: ReviewTrigger,
        reviewEventId: String? = nil,
        updatedAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) -> ReviewCompletionResult {
        let check = evaluateOverdueDemotion(
            stepIndex: schedule.stepIndex,
            nextDueDate: schedule.nextDueDate,
            asOf: completionDate
        )

        let newStepIndex: Int
        let nextDueDate: String
        let graduated: Bool

        if check.wasDemoted {
            newStepIndex = check.effectiveStepIndex
            nextDueDate = LogicalClock.addDays(intervalsDays[newStepIndex], to: completionDate)
            graduated = false
        } else {
            let advanced = min(intervalsDays.count, schedule.stepIndex + 1)
            newStepIndex = advanced
            if advanced < intervalsDays.count {
                nextDueDate = LogicalClock.addDays(intervalsDays[advanced], to: completionDate)
                graduated = false
            } else {
                nextDueDate = graduatedDueDate
                graduated = true
            }
        }

        let payload = ReviewCompletedPayload(
            trackId: schedule.trackId,
            prevStepIndex: schedule.stepIndex,
            prevDueDate: schedule.nextDueDate,
            newStepIndex: newStepIndex,
            nextDueDate: nextDueDate,
            trigger: trigger
        )

        let updated = ReviewSchedule(
            trackId: schedule.trackId,
            profileId: schedule.profileId,
            stepIndex: newStepIndex,
            nextDueDate: nextDueDate,
            lastCompletedDate: completionDate,
            lastReviewEventId: reviewEventId,
            updatedAt: updatedAt
        )

        return ReviewCompletionResult(
            updatedSchedule: updated,
            payload: payload,
            wasDemoted: check.wasDemoted,
            overdueDays: check.overdueDays,
            graduated: graduated
        )
    }

    /// Creates a `ReviewRevertedPayload` to undo a previously recorded `review_completed` event.
    public static func makeRevertPayload(
        from completedEvent: EventRecord,
        previousLastCompletedDate: String? = nil
    ) -> ReviewRevertedPayload? {
        guard case .reviewCompleted(let completed) = completedEvent.payload,
              let prevStep = completed.prevStepIndex,
              let prevDue = completed.prevDueDate else {
            return nil
        }
        return ReviewRevertedPayload(
            trackId: completed.trackId,
            targetEventId: completedEvent.eventId,
            restoredStepIndex: prevStep,
            restoredDueDate: prevDue,
            restoredLastCompletedDate: previousLastCompletedDate
        )
    }

    /// Applies a `ReviewRevertedPayload` to restore a `ReviewSchedule` to its previous state.
    public static func applyRevert(
        to schedule: ReviewSchedule?,
        payload: ReviewRevertedPayload,
        profileId: String = EventRecord.defaultProfileId,
        updatedAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) -> ReviewSchedule {
        ReviewSchedule(
            trackId: payload.trackId,
            profileId: schedule?.profileId ?? profileId,
            stepIndex: payload.restoredStepIndex,
            nextDueDate: payload.restoredDueDate,
            lastCompletedDate: payload.restoredLastCompletedDate,
            lastReviewEventId: nil,
            updatedAt: updatedAt
        )
    }

    /// Generates the prioritized and soft-capped daily review queue for `today`.
    /// Priority: D+1 new (step 0) > higher overdue days > lower step index > trackId.
    /// Soft cap: <= `maxBooks` books AND cumulative duration <= `maxMinutes * 60` seconds.
    public static func buildDailyQueue(
        candidates: [ReviewQueueCandidate],
        today: String,
        maxBooks: Int = defaultMaxBooks,
        maxMinutes: Int = defaultMaxMinutes
    ) -> DailyQueueResult {
        let dueItems: [ReviewQueueItem] = candidates.compactMap { candidate in
            guard candidate.stepIndex >= 0,
                  candidate.stepIndex < intervalsDays.count,
                  candidate.nextDueDate <= today else {
                return nil
            }
            let check = evaluateOverdueDemotion(
                stepIndex: candidate.stepIndex,
                nextDueDate: candidate.nextDueDate,
                asOf: today
            )
            return ReviewQueueItem(
                trackId: candidate.trackId,
                originalStepIndex: candidate.stepIndex,
                effectiveStepIndex: check.effectiveStepIndex,
                wasDemoted: check.wasDemoted,
                nextDueDate: candidate.nextDueDate,
                overdueDays: check.overdueDays,
                durationSec: candidate.durationSec
            )
        }

        let sorted = dueItems.sorted { lhs, rhs in
            // 1. D+1 new learning (stepIndex == 0) always first
            if lhs.isNewD1 != rhs.isNewD1 {
                return lhs.isNewD1
            }
            // 2. More overdue days first
            if lhs.overdueDays != rhs.overdueDays {
                return lhs.overdueDays > rhs.overdueDays
            }
            // 3. Lower step index first
            if lhs.originalStepIndex != rhs.originalStepIndex {
                return lhs.originalStepIndex < rhs.originalStepIndex
            }
            // 4. Stable deterministic tie-breaker
            return lhs.trackId < rhs.trackId
        }

        return applySoftCap(sortedItems: sorted, maxBooks: maxBooks, maxMinutes: maxMinutes)
    }

    /// Applies the `maxBooks` / `maxMinutes` soft cap to an already-ordered list of items.
    public static func applySoftCap(
        sortedItems: [ReviewQueueItem],
        maxBooks: Int = defaultMaxBooks,
        maxMinutes: Int = defaultMaxMinutes
    ) -> DailyQueueResult {
        let maxDurationSec = max(0, maxMinutes) * 60
        var selected: [ReviewQueueItem] = []
        var deferred: [ReviewQueueItem] = []
        var accumulatedSec = 0
        var capped = false

        for item in sortedItems {
            if capped {
                deferred.append(item)
                continue
            }
            let fitsBookCount = selected.count < maxBooks
            let fitsDuration = (accumulatedSec + item.durationSec) <= maxDurationSec
            let allowOversizedLead = selected.isEmpty && maxBooks > 0
            if fitsBookCount && (fitsDuration || allowOversizedLead) {
                selected.append(item)
                accumulatedSec += item.durationSec
            } else {
                capped = true
                deferred.append(item)
            }
        }

        return DailyQueueResult(
            selected: selected,
            deferred: deferred,
            totalSelectedDurationSec: accumulatedSec
        )
    }

    /// Merges overlapping or contiguous playback intervals, optionally clamped to `[0, durationSec]`.
    public static func mergeSegments(
        _ segments: [PlaybackSegment],
        clampTo durationSec: Double? = nil
    ) -> [PlaybackSegment] {
        let normalized: [PlaybackSegment] = segments.compactMap { seg in
            var s = max(0.0, seg.start)
            var e = max(0.0, seg.end)
            if let maxDur = durationSec, maxDur > 0 {
                s = min(s, maxDur)
                e = min(e, maxDur)
            }
            guard e > s else { return nil }
            return PlaybackSegment(start: s, end: e)
        }.sorted { lhs, rhs in
            if lhs.start != rhs.start { return lhs.start < rhs.start }
            return lhs.end < rhs.end
        }

        var merged: [PlaybackSegment] = []
        for seg in normalized {
            if let last = merged.last, seg.start <= last.end {
                merged[merged.count - 1].end = max(last.end, seg.end)
            } else {
                merged.append(seg)
            }
        }
        return merged
    }

    /// Evaluates effective playback duration and whether the >= 80% auto-completion threshold was reached.
    public static func evaluatePlayback(
        durationSec: Double,
        segments: [PlaybackSegment],
        threshold: Double = autoCompleteThreshold
    ) -> EffectivePlaybackResult {
        guard durationSec > 0 else {
            return EffectivePlaybackResult(
                mergedSegments: [],
                effectiveSec: 0,
                completionRatio: 0,
                isCompleted: false
            )
        }
        let merged = mergeSegments(segments, clampTo: durationSec)
        let effectiveSec = merged.reduce(0.0) { $0 + $1.length }
        let ratio = min(1.0, effectiveSec / durationSec)
        return EffectivePlaybackResult(
            mergedSegments: merged,
            effectiveSec: effectiveSec,
            completionRatio: ratio,
            isCompleted: ratio >= threshold
        )
    }
}
