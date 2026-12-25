import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit
import XiaoXiangTingCore

// MARK: - Companion Timer Live Activity (Lock Screen + Dynamic Island)

public struct CompanionTimerLiveActivity: Widget {
    public init() {}

    public var body: some WidgetConfiguration {
        ActivityConfiguration(for: CompanionTimerAttributes.self) { context in
            CompanionLockScreenBanner(
                attributes: context.attributes,
                state: context.state
            )
            .widgetURL(URL(string: "xiaoxiangting://timer"))
            .activityBackgroundTint(lockScreenBackground(for: context.state.mood))
            .activitySystemActionForegroundColor(accentColor(for: context.state))
        } dynamicIsland: { context in
            let accent = accentColor(for: context.state)
            let isRunning = context.state.isRunning

            return DynamicIsland {
                // Expanded Leading: Category Badge + Title + Stage
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 8) {
                        ZStack {
                            Circle()
                                .fill(accent.opacity(0.20))
                                .frame(width: 34, height: 34)
                            Image(systemName: categorySymbol(for: context.attributes.categoryKey))
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(accent)
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            Text(context.state.title)
                                .font(.system(size: 13.5, weight: .bold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            HStack(spacing: 4) {
                                Circle()
                                    .fill(isRunning ? Color(red: 0.29, green: 0.87, blue: 0.50) : Color.orange)
                                    .frame(width: 6, height: 6)
                                Text(isRunning ? (context.state.isCountdown ? "倒计时中" : "阅读计时中") : "已暂停")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(.white.opacity(0.75))
                                if context.state.checkedBookCount > 0 {
                                    Text("· \(context.state.checkedBookCount)本")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(accent)
                                }
                            }
                        }
                    }
                    .padding(.leading, 2)
                }

                // Expanded Trailing: System-Driven Live Timer
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 2) {
                        liveClockText(state: context.state, fontSize: 22, color: .white)
                        Text("今日 \(context.state.todayTotalMin)/\(context.state.dailyGoalMin)m")
                            .font(.system(size: 10.5, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.white.opacity(0.65))
                    }
                    .padding(.trailing, 2)
                }

                // Expanded Bottom: Interactive Lock-Screen-Ready Controls
                DynamicIslandExpandedRegion(.bottom) {
                    HStack(spacing: 10) {
                        Button(intent: ToggleCompanionTimerIntent()) {
                            HStack(spacing: 5) {
                                Image(systemName: isRunning ? "pause.fill" : "play.fill")
                                    .font(.system(size: 12, weight: .bold))
                                Text(isRunning ? "暂停" : "继续")
                                    .font(.system(size: 13, weight: .bold))
                            }
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(
                                Capsule().fill(Color.white.opacity(0.16))
                            )
                        }
                        .buttonStyle(.plain)

                        Button(intent: OpenCompanionFinishIntent()) {
                            HStack(spacing: 5) {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 12.5, weight: .bold))
                                Text("结束结算")
                                    .font(.system(size: 13, weight: .bold))
                            }
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(
                                Capsule().fill(accent)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.top, 4)
                }
            } compactLeading: {
                HStack(spacing: 4) {
                    Image(systemName: isRunning ? "timer" : "pause.circle.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(accent)
                }
                .padding(.leading, 2)
            } compactTrailing: {
                liveClockText(state: context.state, fontSize: 13, color: accent)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 56, alignment: .trailing)
                    .padding(.trailing, 2)
            } minimal: {
                Image(systemName: isRunning ? "timer" : "pause.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(accent)
            }
            .widgetURL(URL(string: "xiaoxiangting://timer"))
            .keylineTint(accent)
        }
    }

    @ViewBuilder
    private func liveClockText(
        state: CompanionTimerAttributes.ContentState,
        fontSize: CGFloat,
        color: Color
    ) -> some View {
        if state.isCountdown {
            if state.isRunning,
               let endDate = state.countdownEndDate,
               endDate > state.effectiveStartDate,
               endDate > Date() {
                Text(timerInterval: state.effectiveStartDate...endDate, countsDown: true)
                    .font(.system(size: fontSize, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(color)
            } else {
                Text(WidgetClockFormat.mmss(state.remainingSec))
                    .font(.system(size: fontSize, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(color)
            }
        } else if state.isRunning {
            Text(state.effectiveStartDate, style: .timer)
                .font(.system(size: fontSize, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(color)
        } else {
            Text(WidgetClockFormat.mmss(state.accumulatedSec))
                .font(.system(size: fontSize, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(color)
        }
    }

    private func accentColor(for state: CompanionTimerAttributes.ContentState) -> Color {
        if !state.isRunning {
            return Color(red: 0.96, green: 0.62, blue: 0.04) // Warm Amber when paused
        }
        switch state.mood {
        case .morning:
            return Color(red: 0.25, green: 0.55, blue: 1.0)
        case .afternoon:
            return Color(red: 0.96, green: 0.50, blue: 0.14)
        case .night:
            return Color(red: 0.45, green: 0.68, blue: 1.0)
        }
    }

    private func lockScreenBackground(for mood: SkyMood) -> Color {
        switch mood {
        case .morning:
            return Color(red: 0.09, green: 0.16, blue: 0.30).opacity(0.92)
        case .afternoon:
            return Color(red: 0.22, green: 0.14, blue: 0.09).opacity(0.92)
        case .night:
            return Color(red: 0.06, green: 0.10, blue: 0.20).opacity(0.95)
        }
    }

    private func categorySymbol(for key: CategoryKey) -> String {
        switch key {
        case .animation: return "tv.fill"
        case .storybook: return "book.closed.fill"
        case .graded: return "books.vertical.fill"
        case .app: return "ipad"
        case .explore: return "sparkles"
        }
    }
}

// MARK: - Lock Screen Banner Layout

private struct CompanionLockScreenBanner: View {
    let attributes: CompanionTimerAttributes
    let state: CompanionTimerAttributes.ContentState

    private var accent: Color {
        if !state.isRunning {
            return Color(red: 0.98, green: 0.72, blue: 0.20)
        }
        switch state.mood {
        case .morning:
            return Color(red: 0.36, green: 0.64, blue: 1.0)
        case .afternoon:
            return Color(red: 0.98, green: 0.58, blue: 0.24)
        case .night:
            return Color(red: 0.50, green: 0.72, blue: 1.0)
        }
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(accent.opacity(0.22))
                        .frame(width: 42, height: 42)
                    Image(systemName: state.isRunning ? "timer" : "pause.circle.fill")
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(accent)
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(state.title)
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)

                        Text(state.isRunning ? (state.isCountdown ? "倒计时" : "计时中") : "已暂停")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(state.isRunning ? Color(red: 0.45, green: 0.95, blue: 0.65) : Color(red: 1.0, green: 0.80, blue: 0.35))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(
                                Capsule().fill(Color.white.opacity(0.12))
                            )
                    }

                    HStack(spacing: 6) {
                        Text("小象听 · \(attributes.stageName)")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.72))
                            .lineLimit(1)
                        if state.checkedBookCount > 0 {
                            Text("· 已勾 \(state.checkedBookCount) 本")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(accent)
                        }
                    }
                }
                .layoutPriority(1)

                Spacer(minLength: 4)

                if state.isCountdown {
                    if state.isRunning,
                       let endDate = state.countdownEndDate,
                       endDate > state.effectiveStartDate,
                       endDate > Date() {
                        Text(timerInterval: state.effectiveStartDate...endDate, countsDown: true)
                            .font(.system(size: 24, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.trailing)
                            .fixedSize()
                    } else {
                        Text(WidgetClockFormat.mmss(state.remainingSec))
                            .font(.system(size: 24, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(state.isRunning ? .white : Color(red: 1.0, green: 0.82, blue: 0.42))
                            .fixedSize()
                    }
                } else if state.isRunning {
                    Text(state.effectiveStartDate, style: .timer)
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.trailing)
                        .fixedSize()
                } else {
                    Text(WidgetClockFormat.mmss(state.accumulatedSec))
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Color(red: 1.0, green: 0.82, blue: 0.42))
                        .fixedSize()
                }
            }

            HStack(spacing: 10) {
                Button(intent: ToggleCompanionTimerIntent()) {
                    HStack(spacing: 6) {
                        Image(systemName: state.isRunning ? "pause.fill" : "play.fill")
                            .font(.system(size: 12, weight: .bold))
                        Text(state.isRunning ? "暂停计时" : "继续计时")
                            .font(.system(size: 13, weight: .bold))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color.white.opacity(0.15))
                    )
                }
                .buttonStyle(.plain)

                Button(intent: OpenCompanionFinishIntent()) {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 13, weight: .bold))
                        Text("结束并结算")
                            .font(.system(size: 13, weight: .bold))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(accent)
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }
}

// MARK: - Formatting Helper

enum WidgetClockFormat {
    static func mmss(_ totalSeconds: Int) -> String {
        let clamped = max(0, totalSeconds)
        let h = clamped / 3600
        let m = (clamped % 3600) / 60
        let s = clamped % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%02d:%02d", m, s)
    }
}
