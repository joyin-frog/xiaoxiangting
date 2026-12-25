import Foundation
import XiaoXiangTingCore

#if canImport(AppIntents) && os(iOS)
import AppIntents
#endif

#if canImport(ActivityKit) && os(iOS)
import ActivityKit
#endif

#if canImport(WidgetKit) && os(iOS)
import WidgetKit
#endif

// MARK: - Main-App Intent Bridge

/// In-memory bridge registered by `AppViewModel` while the main app UI is active.
/// When a Lock Screen `LiveActivityIntent` runs while the app was terminated in background,
/// the bridge handlers are `nil`, and the intent safely falls back to mutating
/// `SessionPersistenceStore.shared` and updating the active `ActivityKit` Live Activity directly.
@MainActor
public final class CompanionTimerIntentBridge {
    public static let shared = CompanionTimerIntentBridge()

    public var onTogglePause: (@MainActor () async -> Void)?
    public var onOpenFinish: (() -> Void)?
    public var onOpenTimer: (() -> Void)?
    public var onPlayTodayQueue: (() -> Void)?

    private init() {}
}

#if canImport(AppIntents) && os(iOS)

// MARK: - Lock Screen & Dynamic Island Live Activity Intents (iOS 17+)

/// Toggles Pause / Resume on the active Companion Timer directly from the Lock Screen
/// or Dynamic Island without unlocking or bringing the app to the foreground.
@available(iOS 17.0, *)
public struct ToggleCompanionTimerIntent: LiveActivityIntent {
    public static var title: LocalizedStringResource = "暂停或继续陪读计时"
    public static var description = IntentDescription("直接在锁屏或灵动岛上暂停/继续当前陪读计时")
    public static var openAppWhenRun: Bool = false

    public init() {}

    public func perform() async throws -> some IntentResult {
        let handler: (@MainActor () async -> Void)? = await MainActor.run {
            CompanionTimerIntentBridge.shared.onTogglePause
        }

        let handledInLiveUI: Bool
        if let handler {
            await handler()
            handledInLiveUI = true
        } else {
            handledInLiveUI = false
        }

        if !handledInLiveUI {
            // App process was woken up in background without UI mounted:
            // mutate durable timer state directly and refresh Live Activity + Widgets.
            let now = Date()
            if let updated = SessionPersistenceStore.shared.toggleCompanionTimerPause(now: now) {
                #if canImport(ActivityKit)
                let snap = SessionPersistenceStore.shared.loadWidgetSnapshot()
                let contentState = CompanionTimerAttributes.ContentState.from(
                    persisted: updated,
                    todayTotalMin: snap?.todayTotalMin ?? 0,
                    dailyGoalMin: snap?.dailyGoalMin ?? 30,
                    mood: snap?.mood ?? SkyMood.forDate(now),
                    now: now
                )
                let content = ActivityContent(state: contentState, staleDate: nil)
                for activity in Activity<CompanionTimerAttributes>.activities {
                    await activity.update(content)
                }
                #endif

                #if canImport(WidgetKit)
                WidgetCenter.shared.reloadAllTimelines()
                #endif
            }
        }

        return .result()
    }
}

/// Opens XiaoXiangTing directly into the Companion Timer Settlement screen.
@available(iOS 17.0, *)
public struct OpenCompanionFinishIntent: LiveActivityIntent {
    public static var title: LocalizedStringResource = "结束并结算陪读计时"
    public static var description = IntentDescription("打开小象听进入陪读结算页")
    public static var openAppWhenRun: Bool = true

    public init() {}

    public func perform() async throws -> some IntentResult {
        await MainActor.run {
            if let handler = CompanionTimerIntentBridge.shared.onOpenFinish {
                handler()
            } else {
                SessionPersistenceStore.shared.setPendingExternalAction(.openTimerFinish)
            }
        }
        return .result()
    }
}

// MARK: - Home Screen Interactive Widget Intents (iOS 17+)

/// Opens XiaoXiangTing directly into the active timer dial or timer launchpad.
@available(iOS 17.0, *)
public struct StartQuickCompanionTimerIntent: AppIntent {
    public static var title: LocalizedStringResource = "开始或查看陪读计时"
    public static var description = IntentDescription("打开小象听开始或恢复陪读计时")
    public static var openAppWhenRun: Bool = true

    public init() {}

    public func perform() async throws -> some IntentResult {
        await MainActor.run {
            if let handler = CompanionTimerIntentBridge.shared.onOpenTimer {
                handler()
            } else {
                SessionPersistenceStore.shared.setPendingExternalAction(.openTimer)
            }
        }
        return .result()
    }
}

/// Opens XiaoXiangTing and starts/resumes today's English listening queue.
@available(iOS 17.0, *)
public struct PlayTodayQueueIntent: AppIntent {
    public static var title: LocalizedStringResource = "继续今日熏听"
    public static var description = IntentDescription("打开小象听并播放今日熏听队列")
    public static var openAppWhenRun: Bool = true

    public init() {}

    public func perform() async throws -> some IntentResult {
        await MainActor.run {
            if let handler = CompanionTimerIntentBridge.shared.onPlayTodayQueue {
                handler()
            } else {
                SessionPersistenceStore.shared.setPendingExternalAction(.playTodayQueue)
            }
        }
        return .result()
    }
}

#endif
