import Foundation
import UserNotifications
import XiaoXiangTingCore

#if canImport(ActivityKit) && os(iOS)
import ActivityKit
#endif

#if canImport(WidgetKit) && os(iOS)
import WidgetKit
#endif

/// Coordinates iOS Lock Screen / Dynamic Island Live Activities, Home Screen Widget refreshes,
/// and gentle local forgot-to-stop timer reminders for XiaoXiangTing.
@MainActor
public final class LiveActivityManager {
    public static let shared = LiveActivityManager()

    private static let overtimeReminderNotificationId = "xxt.companion_timer.overtime_reminder"
    private static let overtimeReminderDelaySec: TimeInterval = 90 * 60 // 90 minutes
    private var reminderGeneration: UInt64 = 0

    private init() {}

    /// Synchronizes the Lock Screen & Dynamic Island Live Activity with the current persisted timer state.
    public func syncCompanionTimer(
        _ persisted: PersistedCompanionTimerState?,
        stageName: String,
        todayTotalMin: Int,
        dailyGoalMin: Int,
        mood: SkyMood
    ) {
        Task { @MainActor in
            await syncCompanionTimerAwaitingUpdate(
                persisted,
                stageName: stageName,
                todayTotalMin: todayTotalMin,
                dailyGoalMin: dailyGoalMin,
                mood: mood
            )
        }
    }

    /// Awaits ActivityKit updates so background `LiveActivityIntent.perform()` completes before iOS suspends the process.
    public func syncCompanionTimerAwaitingUpdate(
        _ persisted: PersistedCompanionTimerState?,
        stageName: String,
        todayTotalMin: Int,
        dailyGoalMin: Int,
        mood: SkyMood
    ) async {
        #if canImport(ActivityKit) && os(iOS)
        guard let state = persisted, state.isActive else {
            await endAllCompanionActivitiesAwaiting()
            cancelOvertimeReminder()
            return
        }

        let now = Date()
        if state.isRunning && !state.isCountdown {
            let elapsed = Double(state.elapsedSeconds(at: now))
            scheduleOvertimeReminderIfAuthorized(title: state.title, elapsedSec: elapsed)
        } else {
            cancelOvertimeReminder()
        }

        let contentState = CompanionTimerAttributes.ContentState.from(
            persisted: state,
            todayTotalMin: todayTotalMin,
            dailyGoalMin: dailyGoalMin,
            mood: mood,
            now: now
        )
        let content = ActivityContent(state: contentState, staleDate: nil)

        // Only reuse an existing Live Activity when sessionId matches (ActivityAttributes are immutable)
        let existingActivities = Activity<CompanionTimerAttributes>.activities
        if let current = existingActivities.first(where: { $0.attributes.sessionId == state.sessionId }) {
            for stray in existingActivities where stray.id != current.id {
                await stray.end(nil, dismissalPolicy: .immediate)
            }
            await current.update(content)
            return
        }

        // End any stale activities from previous sessions before requesting a new one
        for stale in existingActivities {
            await stale.end(nil, dismissalPolicy: .immediate)
        }

        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }

        let attributes = CompanionTimerAttributes(
            sessionId: state.sessionId,
            stageName: stageName,
            isCustom: state.isCustom,
            categoryRawValue: state.categoryKey.rawValue
        )

        do {
            _ = try Activity.request(
                attributes: attributes,
                content: content,
                pushType: nil
            )
        } catch {
            // Non-fatal: e.g., user disabled Live Activities or system limit reached.
            // Core timestamp persistence remains 100% active regardless.
        }
        #else
        _ = (persisted, stageName, todayTotalMin, dailyGoalMin, mood)
        #endif
    }

    public func endAllCompanionActivities() {
        Task { @MainActor in
            await endAllCompanionActivitiesAwaiting()
        }
    }

    private func endAllCompanionActivitiesAwaiting() async {
        #if canImport(ActivityKit) && os(iOS)
        let running = Activity<CompanionTimerAttributes>.activities
        guard !running.isEmpty else { return }
        for activity in running {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
        #endif
    }

    /// Triggers WidgetKit to refresh Home Screen and Lock Screen widgets.
    public func reloadWidgets() {
        #if canImport(WidgetKit) && os(iOS)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }

    // MARK: - Gentle Local Reminder (Prevents Forgetting an Overnight Running Timer)

    private func scheduleOvertimeReminderIfAuthorized(title: String, elapsedSec: TimeInterval) {
        let remaining = Self.overtimeReminderDelaySec - max(0, elapsedSec)
        guard remaining > 60 else {
            cancelOvertimeReminder()
            return
        }
        reminderGeneration &+= 1
        let expectedGen = reminderGeneration
        let center = UNUserNotificationCenter.current()
        Task { @MainActor [weak self] in
            let settings = await center.notificationSettings()
            let allowed: Bool
            switch settings.authorizationStatus {
            case .authorized, .provisional, .ephemeral:
                allowed = true
            case .notDetermined:
                allowed = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
            default:
                allowed = false
            }
            guard allowed, let self, self.reminderGeneration == expectedGen else { return }

            let content = UNMutableNotificationContent()
            content.title = "小象还在帮你计时哦"
            let label = title.isEmpty ? "亲子阅读" : title
            content.body = "「\(label)」已持续计时 90 分钟，读完记得回来一键结算时长。"
            content.sound = .default

            let trigger = UNTimeIntervalNotificationTrigger(
                timeInterval: remaining,
                repeats: false
            )
            let req = UNNotificationRequest(
                identifier: Self.overtimeReminderNotificationId,
                content: content,
                trigger: trigger
            )
            center.removePendingNotificationRequests(withIdentifiers: [Self.overtimeReminderNotificationId])
            try? await center.add(req)
        }
    }

    public func cancelOvertimeReminder() {
        reminderGeneration &+= 1
        UNUserNotificationCenter.current()
            .removePendingNotificationRequests(withIdentifiers: [Self.overtimeReminderNotificationId])
    }
}
