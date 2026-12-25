import AppIntents
import SwiftUI
import WidgetKit
import XiaoXiangTingCore

// MARK: - Timeline Entry & Provider

public struct XiaoXiangTingWidgetEntry: TimelineEntry {
    public let date: Date
    public let snapshot: WidgetSummarySnapshot?

    public init(date: Date, snapshot: WidgetSummarySnapshot?) {
        self.date = date
        self.snapshot = snapshot
    }
}

public struct XiaoXiangTingTodayProvider: TimelineProvider {
    public init() {}

    public func placeholder(in context: Context) -> XiaoXiangTingWidgetEntry {
        XiaoXiangTingWidgetEntry(
            date: Date(),
            snapshot: WidgetSummarySnapshot(
                todayTotalMin: 22,
                dailyGoalMin: 30,
                todayAudioMin: 12,
                todayCompanionMin: 10,
                streakDays: 7,
                stageName: "启蒙起步",
                stageCompletedHours: 24.5,
                stageTargetHours: 100,
                pendingQueueCount: 3,
                nextTrackTitle: "Wow! English S1E03",
                isAudioPlaying: false,
                mood: .morning
            )
        )
    }

    public func getSnapshot(in context: Context, completion: @escaping (XiaoXiangTingWidgetEntry) -> Void) {
        let loaded = SessionPersistenceStore.shared.loadWidgetSnapshot()
        completion(XiaoXiangTingWidgetEntry(date: Date(), snapshot: loaded ?? placeholder(in: context).snapshot))
    }

    public func getTimeline(in context: Context, completion: @escaping (Timeline<XiaoXiangTingWidgetEntry>) -> Void) {
        let now = Date()
        let loaded = SessionPersistenceStore.shared.loadWidgetSnapshot()
        var entries = [XiaoXiangTingWidgetEntry(date: now, snapshot: loaded)]
        let nextRefresh = Calendar.current.date(byAdding: .minute, value: 15, to: now) ?? now.addingTimeInterval(900)
        if let timer = loaded?.activeTimer,
           timer.isActive,
           timer.isRunning,
           let endDate = timer.countdownEndDate(at: now),
           endDate > now,
           endDate < nextRefresh {
            entries.append(XiaoXiangTingWidgetEntry(date: endDate, snapshot: loaded))
        }
        completion(Timeline(entries: entries, policy: .after(nextRefresh)))
    }
}

// MARK: - Main Home Screen & Lock Screen Widget

public struct XiaoXiangTingTodayWidget: Widget {
    public static let kind = "XiaoXiangTingTodayWidget"

    public init() {}

    public var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: XiaoXiangTingTodayProvider()) { entry in
            XiaoXiangTingTodayWidgetView(entry: entry)
        }
        .configurationDisplayName("小象听 · 今日熏听与计时")
        .description("随时查看今日英语启蒙进度，一键启动阅读计时或继续熏听。")
        .supportedFamilies([
            .systemSmall,
            .systemMedium,
            .accessoryCircular,
            .accessoryRectangular
        ])
    }
}

// MARK: - Adaptive Widget Views

private struct XiaoXiangTingTodayWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: XiaoXiangTingWidgetEntry

    private var snap: WidgetSummarySnapshot? { entry.snapshot }
    private var activeTimer: PersistedCompanionTimerState? {
        guard let t = snap?.activeTimer, t.isActive else { return nil }
        return t
    }

    private var mood: SkyMood {
        snap?.mood ?? SkyMood.forDate(entry.date)
    }

    private var accentColor: Color {
        switch mood {
        case .morning: return Color(red: 0.15, green: 0.39, blue: 0.92)
        case .afternoon: return Color(red: 0.92, green: 0.35, blue: 0.05)
        case .night: return Color(red: 0.38, green: 0.65, blue: 0.98)
        }
    }

    private var skyTop: Color {
        switch mood {
        case .morning: return Color(red: 0.87, green: 0.93, blue: 1.0)
        case .afternoon: return Color(red: 1.0, green: 0.91, blue: 0.79)
        case .night: return Color(red: 0.07, green: 0.11, blue: 0.21)
        }
    }

    private var skyBottom: Color {
        switch mood {
        case .morning: return Color.white
        case .afternoon: return Color(red: 1.0, green: 0.98, blue: 0.96)
        case .night: return Color(red: 0.10, green: 0.15, blue: 0.28)
        }
    }

    private var primaryText: Color {
        mood == .night ? .white : Color(red: 0.07, green: 0.07, blue: 0.09)
    }

    private var secondaryText: Color {
        mood == .night ? Color.white.opacity(0.70) : Color(red: 0.39, green: 0.45, blue: 0.55)
    }

    var body: some View {
        switch family {
        case .systemSmall:
            smallView
                .containerBackground(for: .widget) {
                    LinearGradient(colors: [skyTop, skyBottom], startPoint: .topLeading, endPoint: .bottomTrailing)
                }
        case .systemMedium:
            mediumView
                .containerBackground(for: .widget) {
                    LinearGradient(colors: [skyTop, skyBottom], startPoint: .topLeading, endPoint: .bottomTrailing)
                }
        case .accessoryCircular:
            accessoryCircularView
                .containerBackground(.fill.tertiary, for: .widget)
        case .accessoryRectangular:
            accessoryRectangularView
                .containerBackground(.fill.tertiary, for: .widget)
        default:
            smallView
                .containerBackground(for: .widget) {
                    LinearGradient(colors: [skyTop, skyBottom], startPoint: .topLeading, endPoint: .bottomTrailing)
                }
        }
    }

    // MARK: System Small

    private var smallView: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                HStack(spacing: 4) {
                    Image(systemName: activeTimer != nil ? (activeTimer?.isRunning == true ? "timer" : "pause.circle.fill") : "headphones")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(activeTimer?.isRunning == false ? Color.orange : accentColor)
                    Text(activeTimer == nil ? "小象听" : (activeTimer?.isRunning == true ? "计时中" : "已暂停"))
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(primaryText)
                }
                Spacer()
                if let s = snap, s.streakDays > 0 {
                    Text("🔥\(s.streakDays)天")
                        .font(.system(size: 10.5, weight: .bold, design: .rounded))
                        .foregroundStyle(Color(red: 0.85, green: 0.47, blue: 0.02))
                }
            }

            Spacer(minLength: 0)

            if let timer = activeTimer {
                VStack(alignment: .leading, spacing: 3) {
                    Text(timer.title.isEmpty ? "亲子阅读" : timer.title)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(secondaryText)
                        .lineLimit(1)
                    widgetTimerClock(timer: timer, fontSize: 26, runningColor: accentColor, pausedColor: .orange)
                }
            } else if let s = snap {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text("\(s.todayTotalMin)")
                            .font(.system(size: 30, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(primaryText)
                        Text("/ \(s.dailyGoalMin)m")
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundStyle(secondaryText)
                    }

                    ProgressView(value: s.dailyGoalProgress)
                        .tint(accentColor)

                    if s.pendingQueueCount > 0 {
                        Text("待听 \(s.pendingQueueCount) 首")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(secondaryText)
                            .lineLimit(1)
                    }
                }
            } else {
                Text("阅读计时")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(primaryText)
            }
        }
        .padding(2)
        .widgetURL(URL(string: "xiaoxiangting://timer"))
    }

    // MARK: System Medium

    private var mediumView: some View {
        HStack(spacing: 14) {
            // Left: Today Ring / Active Timer Status
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 5) {
                    Image(systemName: activeTimer != nil ? "timer" : "sparkles")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(accentColor)
                    Text(snap?.stageName ?? "小象听")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(secondaryText)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)

                if let timer = activeTimer {
                    Text(timer.title.isEmpty ? "亲子阅读" : timer.title)
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundStyle(primaryText)
                        .lineLimit(1)

                    widgetTimerClock(timer: timer, fontSize: 28, runningColor: accentColor, pausedColor: .orange)
                    if !timer.isRunning {
                        Text("已暂停")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(secondaryText)
                    } else if timer.isCountdownCompleted(at: entry.date) {
                        Text("倒计时已结束")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(accentColor)
                    }
                } else if let s = snap {
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text("\(s.todayTotalMin)")
                            .font(.system(size: 32, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(primaryText)
                        Text("分钟")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(secondaryText)
                    }

                    ProgressView(value: s.dailyGoalProgress)
                        .tint(accentColor)

                    Text("熏听 \(s.todayAudioMin)m · 阅读 \(s.todayCompanionMin)m")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(secondaryText)
                        .lineLimit(1)
                } else {
                    Text("小象听")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(primaryText)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // Right: Two Interactive Quick Action Buttons
            VStack(spacing: 8) {
                Button(intent: StartQuickCompanionTimerIntent()) {
                    HStack(spacing: 6) {
                        Image(systemName: activeTimer != nil ? "timer" : "stopwatch.fill")
                            .font(.system(size: 13, weight: .bold))
                        Text(activeTimer != nil ? "查看计时" : "阅读计时")
                            .font(.system(size: 13, weight: .bold))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(accentColor)
                    )
                }
                .buttonStyle(.plain)

                Button(intent: PlayTodayQueueIntent()) {
                    HStack(spacing: 6) {
                        Image(systemName: snap?.isAudioPlaying == true ? "waveform" : "play.fill")
                            .font(.system(size: 12.5, weight: .bold))
                        Text(snap?.isAudioPlaying == true ? "正在熏听" : "今日熏听")
                            .font(.system(size: 13, weight: .bold))
                    }
                    .foregroundStyle(accentColor)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(accentColor.opacity(mood == .night ? 0.22 : 0.12))
                    )
                }
                .buttonStyle(.plain)
            }
            .frame(width: 122)
        }
        .padding(2)
    }

    // MARK: Lock Screen Circular

    private var accessoryCircularView: some View {
        let progress = snap?.dailyGoalProgress ?? 0.0
        return ZStack {
            Gauge(value: progress) {
                Image(systemName: activeTimer != nil ? "timer" : "headphones")
            } currentValueLabel: {
                if let s = snap {
                    Text("\(s.todayTotalMin)m")
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .monospacedDigit()
                } else {
                    Image(systemName: "timer")
                        .font(.system(size: 14, weight: .bold))
                }
            }
            .gaugeStyle(.accessoryCircular)
        }
        .widgetURL(URL(string: "xiaoxiangting://timer"))
    }

    // MARK: Lock Screen Rectangular

    private var accessoryRectangularView: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Image(systemName: activeTimer != nil ? "timer" : "headphones")
                    .font(.system(size: 11, weight: .bold))
                Text(activeTimer != nil ? "阅读计时" : "小象听")
                    .font(.system(size: 12, weight: .bold))
                    .lineLimit(1)
            }

            if let timer = activeTimer {
                if timer.isCountdown {
                    let startDate = timer.effectiveStartDate(at: entry.date)
                    if timer.isRunning,
                       let endDate = timer.countdownEndDate(at: entry.date),
                       endDate > startDate,
                       endDate > entry.date {
                        Text(timerInterval: startDate...endDate, countsDown: true)
                            .font(.system(size: 18, weight: .bold, design: .rounded))
                            .monospacedDigit()
                    } else if timer.isRunning {
                        Text("\(WidgetClockFormat.mmss(0)) · 待结算")
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .monospacedDigit()
                    } else {
                        Text("\(WidgetClockFormat.mmss(timer.remainingSeconds(at: entry.date))) · 已暂停")
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .monospacedDigit()
                    }
                } else if timer.isRunning {
                    Text(timer.effectiveStartDate(at: entry.date), style: .timer)
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                        .monospacedDigit()
                } else {
                    Text("\(WidgetClockFormat.mmss(timer.elapsedSeconds(at: entry.date))) · 已暂停")
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .monospacedDigit()
                }
            } else if let s = snap {
                Text("今日 \(s.todayTotalMin)/\(s.dailyGoalMin) 分钟")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .monospacedDigit()
                ProgressView(value: s.dailyGoalProgress)
            } else {
                Text("开始计时")
                    .font(.system(size: 13, weight: .semibold))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .widgetURL(URL(string: "xiaoxiangting://timer"))
    }

    @ViewBuilder
    private func widgetTimerClock(
        timer: PersistedCompanionTimerState,
        fontSize: CGFloat,
        runningColor: Color,
        pausedColor: Color
    ) -> some View {
        if timer.isCountdown {
            let startDate = timer.effectiveStartDate(at: entry.date)
            if timer.isRunning,
               let endDate = timer.countdownEndDate(at: entry.date),
               endDate > startDate,
               endDate > entry.date {
                Text(timerInterval: startDate...endDate, countsDown: true)
                    .font(.system(size: fontSize, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(runningColor)
            } else {
                Text(WidgetClockFormat.mmss(timer.remainingSeconds(at: entry.date)))
                    .font(.system(size: fontSize, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(timer.isRunning ? runningColor : pausedColor)
            }
        } else if timer.isRunning {
            Text(timer.effectiveStartDate(at: entry.date), style: .timer)
                .font(.system(size: fontSize, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(runningColor)
        } else {
            Text(WidgetClockFormat.mmss(timer.elapsedSeconds(at: entry.date)))
                .font(.system(size: fontSize, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(pausedColor)
        }
    }
}
