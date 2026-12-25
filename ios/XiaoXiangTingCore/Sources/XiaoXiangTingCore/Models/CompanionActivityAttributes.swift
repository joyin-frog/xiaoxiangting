import Foundation

#if canImport(ActivityKit) && os(iOS)
import ActivityKit

/// Shared ActivityKit definition for the Companion Timer Live Activity
/// (Lock Screen banner + Dynamic Island compact/minimal/expanded presentations).
///
/// Because `effectiveStartDate` collapses accumulated paused segments into a single anchor
/// (`startedAt - accumulatedSec`), SwiftUI's `Text(effectiveStartDate, style: .timer)` renders
/// real-time ticking directly inside iOS SpringBoard without requiring the app to stay alive
/// in the background.
public struct CompanionTimerAttributes: ActivityAttributes, Sendable {
    public struct ContentState: Codable, Hashable, Sendable {
        public var title: String
        public var isRunning: Bool
        public var effectiveStartDate: Date
        public var accumulatedSec: Int
        public var countdownTargetSec: Int?
        public var countdownEndDate: Date?
        public var checkedBookCount: Int
        public var todayTotalMin: Int
        public var dailyGoalMin: Int
        public var moodRawValue: String

        public init(
            title: String,
            isRunning: Bool,
            effectiveStartDate: Date,
            accumulatedSec: Int,
            countdownTargetSec: Int? = nil,
            countdownEndDate: Date? = nil,
            checkedBookCount: Int = 0,
            todayTotalMin: Int = 0,
            dailyGoalMin: Int = 30,
            moodRawValue: String = SkyMood.morning.rawValue
        ) {
            self.title = title
            self.isRunning = isRunning
            self.effectiveStartDate = effectiveStartDate
            self.accumulatedSec = max(0, accumulatedSec)
            if let target = countdownTargetSec, target > 0 {
                self.countdownTargetSec = target
                self.countdownEndDate = countdownEndDate
            } else {
                self.countdownTargetSec = nil
                self.countdownEndDate = nil
            }
            self.checkedBookCount = max(0, checkedBookCount)
            self.todayTotalMin = max(0, todayTotalMin)
            self.dailyGoalMin = max(1, dailyGoalMin)
            self.moodRawValue = moodRawValue
        }

        public var mood: SkyMood {
            SkyMood(rawValue: moodRawValue) ?? .morning
        }

        public var isCountdown: Bool {
            if let target = countdownTargetSec, target > 0 { return true }
            return false
        }

        public var remainingSec: Int {
            guard let target = countdownTargetSec, target > 0 else { return 0 }
            return max(0, target - accumulatedSec)
        }

        public static func from(
            persisted: PersistedCompanionTimerState,
            todayTotalMin: Int,
            dailyGoalMin: Int,
            mood: SkyMood,
            now: Date = Date()
        ) -> ContentState {
            ContentState(
                title: persisted.title.isEmpty ? "亲子阅读" : persisted.title,
                isRunning: persisted.isRunning,
                effectiveStartDate: persisted.effectiveStartDate(at: now),
                accumulatedSec: persisted.elapsedSeconds(at: now),
                countdownTargetSec: persisted.countdownTargetSec,
                countdownEndDate: persisted.countdownEndDate(at: now),
                checkedBookCount: persisted.checkedTrackIds.count,
                todayTotalMin: todayTotalMin,
                dailyGoalMin: dailyGoalMin,
                moodRawValue: mood.rawValue
            )
        }
    }

    public var sessionId: String
    public var stageName: String
    public var isCustom: Bool
    public var categoryRawValue: String

    public init(
        sessionId: String,
        stageName: String,
        isCustom: Bool,
        categoryRawValue: String
    ) {
        self.sessionId = sessionId
        self.stageName = stageName
        self.isCustom = isCustom
        self.categoryRawValue = categoryRawValue
    }

    public var categoryKey: CategoryKey {
        CategoryKey(rawValue: categoryRawValue) ?? .storybook
    }
}
#endif
