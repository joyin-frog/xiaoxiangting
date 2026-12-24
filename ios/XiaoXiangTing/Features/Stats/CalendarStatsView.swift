import SwiftUI
import XiaoXiangTingCore

private enum DonutMode: String, CaseIterable, Identifiable {
    case series
    case category
    var id: String { rawValue }
    var title: String {
        switch self {
        case .series: return "按系列"
        case .category: return "按分类"
        }
    }
}

struct DonutChartSegment: Identifiable {
    let id: String
    let label: String
    let hours: Double
    let percentage: Double
    let colors: [Color]
    let accentColor: Color
}

// MARK: - CalendarStatsView (Unified Month Calendar + Time Distribution + 3x Poster)

public struct CalendarStatsView: View {
    public let vm: AppViewModel

    @Environment(\.dismiss) private var dismiss
    @Namespace private var statsTabNamespace
    @State private var selectedTab: StatsSubTab
    @State private var selectedRange: StatsTimeRange = .all
    @State private var donutMode: DonutMode = .series
    @State private var selectedDonutCategory: CategoryKey? = nil
    @State private var selectedDonutSeriesId: String? = nil

    // Calendar month navigation
    @State private var displayYear: Int
    @State private var displayMonth: Int
    @State private var selectedLogicalDate: String

    // Sheets & Alerts
    @State private var showSharePoster: Bool = false
    @State private var editingLog: CompanionLogRecord? = nil
    @State private var deletingLog: CompanionLogRecord? = nil

    public init(vm: AppViewModel) {
        self.vm = vm
        self._selectedTab = State(initialValue: vm.calendarStatsInitialTab)

        let todayDate = AppViewModel.parseLogicalDate(vm.todayLogicalDate) ?? Date()
        let comps = Calendar.current.dateComponents([.year, .month], from: todayDate)
        self._displayYear = State(initialValue: comps.year ?? 2026)
        self._displayMonth = State(initialValue: comps.month ?? 12)
        self._selectedLogicalDate = State(initialValue: vm.todayLogicalDate)
    }

    private var palette: SkyPalette { vm.palette }

    public var body: some View {
        ZStack(alignment: .top) {
            palette.canvas.ignoresSafeArea()

            FixedSkyGradientBackdrop(mood: vm.currentMood, height: 220)

            ScrollView(showsIndicators: false) {
                ZStack(alignment: .top) {
                    ScrollingSkyDecorations(mood: vm.currentMood, height: 170)

                    VStack(alignment: .leading, spacing: AppSpacing.sectionGap) {
                        topBar

                        if selectedTab == .calendar {
                            monthCalendarContent
                                .transition(.opacity)
                        } else {
                            timeDistributionContent
                                .transition(.opacity)
                        }
                    }
                    .padding(.horizontal, AppSpacing.pageHorizontal)
                    .padding(.top, 12)
                    .padding(.bottom, 40)
                }
            }
        }
        .animation(AppSpring.xswap, value: selectedTab)
        .sheet(isPresented: $showSharePoster) {
            SharePosterView(vm: vm, timeRange: selectedRange)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .sheet(item: $editingLog) { log in
            EditCompanionLogSheet(vm: vm, log: log)
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
        }
        .alert(
            "删除这条陪读记录？",
            isPresented: Binding(
                get: { deletingLog != nil },
                set: { if !$0 { deletingLog = nil } }
            ),
            presenting: deletingLog
        ) { log in
            Button("取消", role: .cancel) { deletingLog = nil }
            Button("删除", role: .destructive) {
                Haptics.medium()
                vm.deleteCompanionLog(log.eventId)
                deletingLog = nil
            }
        } message: { log in
            Text("将删除「\(log.title)」\(log.durationMin) 分钟，当日打卡与阶段小时数会立即重算。")
        }
    }

    // MARK: - Top Bar (Close + Dual Toggle + Share Poster)

    private var topBar: some View {
        ZStack {
            HStack(spacing: 4) {
                ForEach(StatsSubTab.allCases) { tab in
                    let active = selectedTab == tab
                    Button {
                        Haptics.selection()
                        withAnimation(AppSpring.settle) {
                            selectedTab = tab
                        }
                    } label: {
                        Text(tab.title)
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundStyle(active ? (palette.isNight ? .white : palette.textPrimary) : palette.textSecondary)
                            .padding(.horizontal, 16)
                            .frame(minHeight: 36)
                            .background {
                                if active {
                                    Capsule()
                                        .fill(palette.isNight ? palette.accent : Color.white)
                                        .shadow(color: palette.isNight ? .clear : Color.black.opacity(0.07), radius: 5, y: 1)
                                        .matchedGeometryEffect(id: "statsTabPill", in: statsTabNamespace)
                                }
                            }
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(4)
            .appLiquidGlass(in: Capsule(), interactive: true, isNight: palette.isNight)

            HStack {
                Button {
                    Haptics.light()
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundStyle(palette.textSecondary)
                        .frame(width: 36, height: 36)
                        .appLiquidGlass(in: Circle(), interactive: true, isNight: palette.isNight)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(SpringPressButtonStyle())
                .accessibilityLabel("关闭")

                Spacer()

                Button {
                    Haptics.light()
                    showSharePoster = true
                } label: {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(palette.accent)
                        .frame(width: 36, height: 36)
                        .appLiquidGlass(in: Circle(), interactive: true, isNight: palette.isNight)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(SpringPressButtonStyle())
                .accessibilityLabel("生成成长海报")
            }
        }
    }

    // =========================================================================
    // MARK: - TAB 1: Month Calendar (Heat-map Blue Grid + Editable Single-Day Detail)
    // =========================================================================

    private struct CalendarCell: Identifiable {
        let id: String
        let day: Int?
        let logicalDate: String?
        let totalMin: Int
        let isToday: Bool
        let isFuture: Bool
    }

    private func buildMonthCells() -> (cells: [CalendarCell], qualifiedDays: Int, totalMinutes: Int) {
        let cal = Calendar.current
        var comps = DateComponents()
        comps.year = displayYear
        comps.month = displayMonth
        comps.day = 1
        guard let firstDayDate = cal.date(from: comps),
              let range = cal.range(of: .day, in: .month, for: firstDayDate) else {
            return ([], 0, 0)
        }

        // Convert Sunday=1...Saturday=7 into Monday=0...Sunday=6
        let firstWeekday = (cal.component(.weekday, from: firstDayDate) + 5) % 7
        var cells: [CalendarCell] = []
        for pad in 0..<firstWeekday {
            cells.append(CalendarCell(id: "pad-\(pad)", day: nil, logicalDate: nil, totalMin: 0, isToday: false, isFuture: false))
        }

        var qualified = 0
        var totalMinSum = 0
        for day in range {
            let dateStr = String(format: "%04d-%02d-%02d", displayYear, displayMonth, day)
            let isFuture = dateStr > vm.todayLogicalDate
            let isToday = dateStr == vm.todayLogicalDate
            let stats = vm.dailyStats(for: dateStr)
            let tot = isFuture ? 0 : stats.totalMinutesRounded
            if !isFuture {
                totalMinSum += tot
                if stats.qualified { qualified += 1 }
            }
            cells.append(
                CalendarCell(
                    id: dateStr,
                    day: day,
                    logicalDate: dateStr,
                    totalMin: tot,
                    isToday: isToday,
                    isFuture: isFuture
                )
            )
        }
        return (cells, qualified, totalMinSum)
    }

    private func shiftMonth(by delta: Int) {
        let cal = Calendar.current
        var comps = DateComponents()
        comps.year = displayYear
        comps.month = displayMonth
        comps.day = 1
        guard let cur = cal.date(from: comps),
              let next = cal.date(byAdding: .month, value: delta, to: cur) else { return }
        let nextComps = cal.dateComponents([.year, .month], from: next)
        displayYear = nextComps.year ?? displayYear
        displayMonth = nextComps.month ?? displayMonth

        // Keep selectedLogicalDate inside visible month (or today if current month)
        let prefix = String(format: "%04d-%02d", displayYear, displayMonth)
        if vm.todayLogicalDate.hasPrefix(prefix) {
            selectedLogicalDate = vm.todayLogicalDate
        } else {
            selectedLogicalDate = "\(prefix)-01"
        }
    }

    private var monthCalendarContent: some View {
        let monthData = buildMonthCells()
        let selectedStats = vm.dailyStats(for: selectedLogicalDate)
        let dayLogs = vm.companionLogs(for: selectedLogicalDate)
        let weekdays = ["一", "二", "三", "四", "五", "六", "日"]

        return VStack(spacing: AppSpacing.sectionGap) {
            // Heat-map Calendar Card
            VStack(spacing: 14) {
                HStack {
                    HStack(spacing: 2) {
                        Button {
                            Haptics.selection()
                            shiftMonth(by: -1)
                        } label: {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(palette.textPrimary)
                                .frame(width: 32, height: 32)
                                .background(Circle().fill(palette.isNight ? Color.white.opacity(0.10) : Color.white.opacity(0.88)))
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(SpringPressButtonStyle())
                        .accessibilityLabel("上个月")

                        Text("\(String(displayYear))年 \(displayMonth)月")
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(palette.textPrimary)

                        Button {
                            Haptics.selection()
                            shiftMonth(by: 1)
                        } label: {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(palette.textPrimary)
                                .frame(width: 32, height: 32)
                                .background(Circle().fill(palette.isNight ? Color.white.opacity(0.10) : Color.white.opacity(0.88)))
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(SpringPressButtonStyle())
                        .accessibilityLabel("下个月")
                    }

                    Spacer()

                    VStack(alignment: .trailing, spacing: 2) {
                        Text("达标 \(monthData.qualifiedDays) 天")
                            .font(.system(size: 12.5, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(palette.accent)
                        Text("共 \(formatHours(Double(monthData.totalMinutes) / 60.0)) 小时")
                            .font(AppTypography.bodyMeta)
                            .monospacedDigit()
                            .foregroundStyle(palette.textSecondary)
                    }
                }

                // Weekday Header
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 6) {
                    ForEach(weekdays, id: \.self) { wd in
                        Text(wd)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(palette.textSecondary)
                    }
                }

                // Day Heat-map Grid
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 6) {
                    ForEach(monthData.cells) { cell in
                        if let day = cell.day, let dateStr = cell.logicalDate {
                            let isSelected = dateStr == selectedLogicalDate
                            Button {
                                guard !cell.isFuture else { return }
                                Haptics.selection()
                                withAnimation(AppSpring.settle) {
                                    selectedLogicalDate = dateStr
                                }
                            } label: {
                                VStack(spacing: 2) {
                                    Text("\(day)")
                                        .font(.system(size: 13, weight: .bold, design: .rounded))
                                        .monospacedDigit()
                                    Circle()
                                        .fill(cell.isToday ? (isSelected ? Color.white : palette.accent) : Color.clear)
                                        .frame(width: 4, height: 4)
                                }
                                .foregroundStyle(calendarTextColor(cell: cell, isSelected: isSelected))
                                .frame(maxWidth: .infinity)
                                .frame(height: 38)
                                .background(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(calendarFillColor(cell: cell, isSelected: isSelected))
                                )
                            }
                            .disabled(cell.isFuture)
                            .buttonStyle(.plain)
                        } else {
                            Color.clear.frame(height: 38)
                        }
                    }
                }

                // Heat-map legend
                HStack(spacing: 12) {
                    Spacer()
                    legendDot(color: palette.isNight ? Color.white.opacity(0.06) : Color.white.opacity(0.75), label: "休息")
                    legendDot(color: palette.accent.opacity(palette.isNight ? 0.28 : 0.24), label: "10–29m")
                    legendDot(color: palette.accent.opacity(palette.isNight ? 0.55 : 0.52), label: "30m+")
                }
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: AppRadius.bridge, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: palette.isNight
                                ? [Color(hex: "#1B3159"), Color(hex: "#142340")]
                                : (palette.isAfternoon
                                   ? [Color(hex: "#FFE9CE"), Color(hex: "#FFF5EA")]
                                   : [Color(hex: "#E2F0FF"), Color(hex: "#F4F9FF")]),
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: AppRadius.bridge, style: .continuous)
                            .strokeBorder(palette.borderHairline, lineWidth: 1)
                    )
            )

            // Selected Single-Day Detail Card (Supports Direct Edit & Delete!)
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(selectedLogicalDate)\(selectedLogicalDate == vm.todayLogicalDate ? " · 今天" : "")")
                            .font(.system(size: 12.5, weight: .bold))
                            .foregroundStyle(palette.textSecondary)
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text("\(selectedStats.totalMinutesRounded)")
                                .font(.system(size: 28, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(palette.textPrimary)
                                .contentTransition(.numericText())
                            Text("分钟")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(palette.textSecondary)
                            if selectedStats.qualified {
                                Label("已达标", systemImage: "checkmark.circle.fill")
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(palette.qualifiedText)
                                    .padding(.leading, 4)
                            }
                        }
                    }

                    Spacer()

                    VStack(alignment: .trailing, spacing: 3) {
                        Text("音频熏听 \(Int(selectedStats.audioMinutes.rounded()))m")
                            .font(.system(size: 12, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(palette.accent)
                        Text("陪读补录 \(selectedStats.manualMin)m")
                            .font(.system(size: 12, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(palette.streakText)
                    }
                }

                Divider().overlay(palette.borderHairline)

                HStack {
                    Text("当日陪读明细（\(dayLogs.count)）")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(palette.textPrimary)
                    Spacer()
                    Button {
                        Haptics.light()
                        dismiss()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                            vm.openCompanionLauncher(seriesId: nil, initialTab: .manual)
                        }
                    } label: {
                        Text("+ 补录一笔")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(palette.accent)
                    }
                    .buttonStyle(.plain)
                }

                if dayLogs.isEmpty {
                    Text(selectedStats.audioSec > 0 ? "当日主要为音频自动熏听，无手动陪读记录" : "这一天休息了，没有记录")
                        .font(AppTypography.bodyMeta)
                        .foregroundStyle(palette.textSecondary)
                        .padding(.vertical, 6)
                } else {
                    VStack(spacing: 10) {
                        ForEach(dayLogs) { log in
                            companionLogRow(log)
                        }
                    }
                }
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                    .fill(palette.cardNeutral)
            )
        }
    }

    private func calendarFillColor(cell: CalendarCell, isSelected: Bool) -> Color {
        if cell.isFuture { return .clear }
        if isSelected { return palette.accent }
        if cell.totalMin >= 30 {
            return palette.accent.opacity(palette.isNight ? 0.50 : 0.42)
        }
        if cell.totalMin >= 10 {
            return palette.accent.opacity(palette.isNight ? 0.26 : 0.18)
        }
        return palette.isNight ? Color.white.opacity(0.05) : Color.white.opacity(0.70)
    }

    private func calendarTextColor(cell: CalendarCell, isSelected: Bool) -> Color {
        if cell.isFuture { return palette.textMuted }
        if isSelected { return .white }
        if cell.totalMin >= 30 {
            return palette.isNight ? .white : (palette.isAfternoon ? Color(hex: "#9A3412") : Color(hex: "#1E3A8A"))
        }
        if cell.totalMin >= 10 {
            return palette.isNight ? Color(hex: "#BFDBFE") : palette.accent
        }
        return palette.textSecondary
    }

    private func legendDot(color: Color, label: String) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(color)
                .frame(width: 10, height: 10)
            Text(label)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(palette.textSecondary)
        }
    }

    // =========================================================================
    // MARK: - TAB 2: Time Distribution (3D Clay Donut + Dual Track + KPI + Series + 7 Stages + Logs)
    // =========================================================================

    private var timeDistributionContent: some View {
        let audioHours = vm.totalAudioHours(range: selectedRange)
        let manualHours = vm.totalManualHours(range: selectedRange)
        let totalHours = max(0.0, audioHours + manualHours)
        let safeTotal = max(0.001, totalHours)
        let audioPct = Int((audioHours / safeTotal * 100).rounded())
        let manualPct = max(0, 100 - audioPct)
        let qualifiedDays = vm.totalQualifiedDays(range: selectedRange)
        let readBooksCount = vm.tracks.filter { $0.isRead && !$0.isMissing }.count
        let slices = vm.categoryBreakdown(range: selectedRange)
        let seriesRows = vm.seriesBreakdown(range: selectedRange)

        let activeStage = vm.activeStage
        let activeStats = vm.stageProgress(for: activeStage.id)
        let activeGoal = vm.targetHours(for: activeStage.id)
        let remainingHours = max(0, Double(activeGoal) - activeStats.totalHours)
        let nonBrowseStages = vm.orderedStages.filter { !$0.isBrowseOnly }
        let nextStageName: String = {
            if let idx = nonBrowseStages.firstIndex(where: { $0.id == activeStage.id }),
               idx + 1 < nonBrowseStages.count {
                return nonBrowseStages[idx + 1].name
            }
            return "下阶段"
        }()

        let divisorDays = selectedRange == .thisWeek ? 7.0 : (selectedRange == .thisMonth ? 22.0 : max(1.0, Double(vm.dailyStatsMap.count)))
        let avgDailyMin = Int(((totalHours * 60.0) / divisorDays).rounded())

        let seriesPalette: [([Color], Color)] = [
            ([Color(hex: "#5B9BFF"), Color(hex: "#2563EB")], palette.isNight ? Color(hex: "#93C5FD") : Color(hex: "#1D4ED8")),
            ([Color(hex: "#FBC16E"), Color(hex: "#F59E0B")], palette.isNight ? Color(hex: "#FCD34D") : Color(hex: "#B45309")),
            ([Color(hex: "#6BD8B0"), Color(hex: "#10B981")], palette.isNight ? Color(hex: "#6EE7B7") : Color(hex: "#0F766E")),
            ([Color(hex: "#A5B4FC"), Color(hex: "#6366F1")], palette.isNight ? Color(hex: "#C7D2FE") : Color(hex: "#4F46E5")),
            ([Color(hex: "#F9A8D4"), Color(hex: "#EC4899")], palette.isNight ? Color(hex: "#FBCFE8") : Color(hex: "#BE185D")),
            ([Color(hex: "#94A3B8"), Color(hex: "#64748B")], palette.isNight ? Color(hex: "#CBD5E1") : Color(hex: "#475569"))
        ]

        let chartSegments: [DonutChartSegment] = {
            if donutMode == .series {
                let topRows = Array(seriesRows.prefix(5))
                let restHours = seriesRows.dropFirst(5).reduce(0.0) { $0 + $1.totalHours }
                var built = topRows.enumerated().map { idx, row in
                    let pair = seriesPalette[idx % seriesPalette.count]
                    return DonutChartSegment(
                        id: row.id,
                        label: row.name,
                        hours: row.totalHours,
                        percentage: row.totalHours / safeTotal,
                        colors: pair.0,
                        accentColor: pair.1
                    )
                }
                if restHours > 0.01 {
                    let pair = seriesPalette[5]
                    built.append(
                        DonutChartSegment(
                            id: "__other__",
                            label: "其他 (\(seriesRows.count - 5))",
                            hours: restHours,
                            percentage: restHours / safeTotal,
                            colors: pair.0,
                            accentColor: pair.1
                        )
                    )
                }
                return built
            } else {
                return slices.map { s in
                    DonutChartSegment(
                        id: s.categoryKey.rawValue,
                        label: s.categoryKey.fullLabel,
                        hours: s.hours,
                        percentage: s.percentage,
                        colors: s.categoryKey.gradientColors,
                        accentColor: s.categoryKey.accentColor(isNight: palette.isNight)
                    )
                }
            }
        }()

        let activeSelectedSegmentId: String? = (donutMode == .series)
            ? selectedDonutSeriesId
            : selectedDonutCategory?.rawValue

        return VStack(alignment: .leading, spacing: AppSpacing.sectionGap) {
            // 1. Morning-Sky Hero Card with Series/Category Donut + Clean Controls + Dual Track + KPI Pills
            VStack(spacing: 14) {
                // Header Title Row
                HStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(palette.isNight ? Color.white.opacity(0.10) : Color.white)
                        ClayIconImage(AppAsset.mascot, fallbackSymbol: "sparkles", fallbackColor: palette.accent)
                            .padding(4)
                    }
                    .frame(width: 40, height: 40)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("投入时间分布")
                            .font(.system(size: 15.5, weight: .bold))
                            .foregroundStyle(palette.textPrimary)
                        Text("连续 \(vm.streakDays) 天 · 日均 \(avgDailyMin) 分钟")
                            .font(AppTypography.bodyMeta)
                            .monospacedDigit()
                            .foregroundStyle(palette.textSecondary)
                            .lineLimit(1)
                    }

                    Spacer()
                }

                // Dedicated Controls Row (matchedGeometryEffect + comfortable touch targets)
                HStack(spacing: 8) {
                    HStack(spacing: 2) {
                        ForEach(DonutMode.allCases) { m in
                            let active = donutMode == m
                            Button {
                                Haptics.selection()
                                withAnimation(AppSpring.settle) {
                                    donutMode = m
                                    selectedDonutCategory = nil
                                    selectedDonutSeriesId = nil
                                }
                            } label: {
                                Text(m.title)
                                    .font(.system(size: 12, weight: .bold))
                                    .lineLimit(1)
                                    .fixedSize()
                                    .foregroundStyle(active ? palette.textPrimary : palette.textSecondary)
                                    .padding(.horizontal, 11)
                                    .frame(minHeight: 32)
                                    .background {
                                        if active {
                                            Capsule()
                                                .fill(palette.isNight ? Color.white.opacity(0.16) : Color.white)
                                                .shadow(color: palette.isNight ? .clear : Color.black.opacity(0.06), radius: 3, y: 1)
                                                .matchedGeometryEffect(id: "donutModePill", in: statsTabNamespace)
                                        }
                                    }
                                    .contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(3)
                    .background(Capsule().fill(palette.isNight ? Color.white.opacity(0.08) : Color.black.opacity(0.05)))

                    Spacer(minLength: 4)

                    HStack(spacing: 2) {
                        ForEach(StatsTimeRange.allCases) { r in
                            let active = selectedRange == r
                            Button {
                                Haptics.selection()
                                withAnimation(AppSpring.settle) {
                                    selectedRange = r
                                    selectedDonutCategory = nil
                                    selectedDonutSeriesId = nil
                                }
                            } label: {
                                Text(r.title)
                                    .font(.system(size: 12, weight: .bold))
                                    .lineLimit(1)
                                    .fixedSize()
                                    .foregroundStyle(active ? .white : palette.textSecondary)
                                    .padding(.horizontal, 11)
                                    .frame(minHeight: 32)
                                    .background {
                                        if active {
                                            Capsule()
                                                .fill(palette.accent)
                                                .matchedGeometryEffect(id: "statsRangePill", in: statsTabNamespace)
                                        }
                                    }
                                    .contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(3)
                    .background(Capsule().fill(palette.isNight ? Color.white.opacity(0.09) : Color.white.opacity(0.92)))
                }

                // Interactive Donut with Radial Floating Callout Pills (Smart Anti-Overlap)
                SegmentedDonutChartView(
                    segments: chartSegments,
                    totalHours: totalHours,
                    selectedId: activeSelectedSegmentId,
                    palette: palette,
                    onSelect: { segId in
                        if donutMode == .series {
                            selectedDonutSeriesId = (selectedDonutSeriesId == segId) ? nil : segId
                        } else if let raw = segId, let cat = CategoryKey(rawValue: raw) {
                            selectedDonutCategory = (selectedDonutCategory == cat) ? nil : cat
                        } else {
                            selectedDonutCategory = nil
                        }
                    }
                )

                // Audio vs Companion Dual-Track Bar (Follows Active Theme Palette!)
                VStack(spacing: 7) {
                    HStack(spacing: 8) {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(palette.accent)
                                .frame(width: 7, height: 7)
                            Text("音频 \(formatHours(audioHours))h (\(audioPct)%)")
                                .font(.system(size: 11.5, weight: .bold))
                                .monospacedDigit()
                                .foregroundStyle(palette.accent)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                        }
                        Spacer(minLength: 4)
                        HStack(spacing: 5) {
                            Circle()
                                .fill(palette.isAfternoon ? Color(hex: "#10B981") : Color(hex: "#F59E0B"))
                                .frame(width: 7, height: 7)
                            Text("陪读 \(formatHours(manualHours))h (\(manualPct)%)")
                                .font(.system(size: 11.5, weight: .bold))
                                .monospacedDigit()
                                .foregroundStyle(palette.isAfternoon ? palette.qualifiedText : palette.streakText)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                        }
                    }

                    GeometryReader { geo in
                        let aW = totalHours > 0 ? max(audioHours > 0 ? 8 : 0, geo.size.width * (audioHours / safeTotal)) : geo.size.width * 0.5
                        let mW = totalHours > 0 ? max(manualHours > 0 ? 8 : 0, geo.size.width - aW - (audioHours > 0 && manualHours > 0 ? 4 : 0)) : 0
                        ZStack(alignment: .leading) {
                            Capsule().fill(palette.isNight ? Color.white.opacity(0.10) : palette.accent.opacity(0.12))
                            HStack(spacing: 4) {
                                if audioHours > 0 {
                                    Capsule()
                                        .fill(palette.accentGradient)
                                        .frame(width: aW)
                                }
                                if manualHours > 0 {
                                    Capsule()
                                        .fill(
                                            LinearGradient(
                                                colors: palette.isAfternoon
                                                    ? [Color(hex: "#34D399"), Color(hex: "#10B981")]
                                                    : [Color(hex: "#FBC16E"), Color(hex: "#F59E0B")],
                                                startPoint: .leading,
                                                endPoint: .trailing
                                            )
                                        )
                                        .frame(width: max(0, mW))
                                }
                            }
                            .padding(2)
                        }
                    }
                    .frame(height: 11)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .background(
                    RoundedRectangle(cornerRadius: AppRadius.strip, style: .continuous)
                        .fill(palette.isNight ? Color.white.opacity(0.06) : Color.white.opacity(0.78))
                )

                // 3-Column Core KPI Pills
                HStack(spacing: 8) {
                    kpiTile(
                        value: "\(qualifiedDays) 天",
                        label: "\(selectedRange.title)已达标",
                        bg: palette.accentSoft,
                        fg: palette.accent
                    )
                    kpiTile(
                        value: "\(readBooksCount) 本",
                        label: "累计已陪读",
                        bg: palette.isNight ? Color(hex: "#162F2B") : Color(hex: "#EBF9F2"),
                        fg: palette.isNight ? Color(hex: "#6EE7B7") : Color(hex: "#0F766E")
                    )
                    kpiTile(
                        value: "\(formatHours(remainingHours))H",
                        label: "距\(nextStageName)",
                        bg: palette.isNight ? Color(hex: "#2E251F") : Color(hex: "#FFF4E8"),
                        fg: palette.isNight ? Color(hex: "#FCD34D") : Color(hex: "#B45309")
                    )
                }
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: AppRadius.hero, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: palette.isNight
                                ? [Color(hex: "#1B3159"), Color(hex: "#142340")]
                                : (palette.isAfternoon
                                   ? [Color(hex: "#FFEEDB"), Color(hex: "#FFF6EB"), Color(hex: "#FFFCF8")]
                                   : [Color(hex: "#E2F0FF"), Color(hex: "#EEF6FF"), Color(hex: "#F8FBFF")]),
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: AppRadius.hero, style: .continuous)
                            .strokeBorder(palette.isNight ? Color.white.opacity(0.08) : Color.white.opacity(0.92), lineWidth: 1)
                    )
            )

            // 2. 2-Column Semantic Series Breakdown (Tap syncs with Donut!)
            if !seriesRows.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("系列明细（\(seriesRows.count)）")
                            .font(AppTypography.sectionTitle)
                            .foregroundStyle(palette.textPrimary)
                        Spacer()
                        if selectedDonutCategory != nil {
                            Button("显示全部") {
                                Haptics.selection()
                                withAnimation(AppSpring.soft) { selectedDonutCategory = nil }
                            }
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(palette.accent)
                        }
                    }

                    LazyVGrid(
                        columns: [
                            GridItem(.flexible(), spacing: 10),
                            GridItem(.flexible(), spacing: 10)
                        ],
                        spacing: 10
                    ) {
                        ForEach(seriesRows) { row in
                            let cat = row.categoryKey
                            let pct = max(1, Int((row.totalHours / safeTotal * 100).rounded()))
                            let isSelected = selectedDonutCategory == cat

                            Button {
                                Haptics.selection()
                                withAnimation(AppSpring.settle) {
                                    selectedDonutCategory = (selectedDonutCategory == cat) ? nil : cat
                                }
                            } label: {
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack {
                                        CategoryIconBadge(categoryKey: cat, isNight: palette.isNight, size: 36, cornerRadius: 12)
                                        Spacer()
                                        Text("\(pct)%")
                                            .font(.system(size: 10.5, weight: .bold, design: .rounded))
                                            .monospacedDigit()
                                            .foregroundStyle(cat.accentColor(isNight: palette.isNight))
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 3)
                                            .background(Capsule().fill(palette.isNight ? Color.white.opacity(0.10) : Color.white.opacity(0.86)))
                                    }

                                    Text(row.name)
                                        .font(.system(size: 13, weight: .bold))
                                        .foregroundStyle(palette.textPrimary)
                                        .lineLimit(1)

                                    HStack(alignment: .firstTextBaseline) {
                                        Text("\(formatHours(row.totalHours))h")
                                            .font(.system(size: 16, weight: .bold, design: .rounded))
                                            .monospacedDigit()
                                            .foregroundStyle(palette.textPrimary)
                                        Spacer()
                                        Text(cat.displayName)
                                            .font(.system(size: 10, weight: .semibold))
                                            .foregroundStyle(palette.textSecondary)
                                    }

                                    GeometryReader { geo in
                                        ZStack(alignment: .leading) {
                                            Capsule().fill(palette.isNight ? Color.white.opacity(0.10) : Color.white.opacity(0.82))
                                            Capsule()
                                                .fill(LinearGradient(colors: cat.gradientColors, startPoint: .leading, endPoint: .trailing))
                                                .frame(width: max(8, geo.size.width * min(1.0, Double(pct) / 100.0)))
                                        }
                                    }
                                    .frame(height: 6)

                                    Text("听 \(formatHours(row.audioHours))h · 陪读 \(formatHours(row.manualHours))h")
                                        .font(.system(size: 10, weight: .medium))
                                        .monospacedDigit()
                                        .foregroundStyle(palette.textSecondary)
                                        .lineLimit(1)
                                }
                                .padding(12)
                                .background(
                                    RoundedRectangle(cornerRadius: AppRadius.tile, style: .continuous)
                                        .fill(cat.tileColor(isNight: palette.isNight))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: AppRadius.tile, style: .continuous)
                                                .strokeBorder(isSelected ? palette.accent : Color.clear, lineWidth: 2)
                                        )
                                )
                                .opacity(selectedDonutCategory == nil || isSelected ? 1.0 : 0.45)
                            }
                            .buttonStyle(SpringPressButtonStyle(pressedScale: 0.97))
                        }
                    }
                }
            }

            // 3. Current Stage Sprint + 7-Stage Milestones
            VStack(alignment: .leading, spacing: 14) {
                let stStyle = activeStage.themeStyle
                let stPct = Int((activeStats.progressRatio * 100).rounded())

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("🏆 当前阶段 · \(activeStage.name)")
                            .font(.system(size: 12.5, weight: .bold))
                            .foregroundStyle(stStyle.pillText(isNight: palette.isNight))
                        Spacer()
                        Text("\(formatHours(activeStats.totalHours)) / \(activeGoal)H · \(stPct)%")
                            .font(.system(size: 12.5, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(palette.textPrimary)
                    }

                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(palette.isNight ? Color.white.opacity(0.10) : Color.white.opacity(0.80))
                            Capsule()
                                .fill(LinearGradient(colors: [stStyle.gradientFrom, stStyle.gradientTo], startPoint: .leading, endPoint: .trailing))
                                .frame(width: max(stPct > 0 ? 8 : 0, geo.size.width * activeStats.progressRatio))
                        }
                    }
                    .frame(height: 9)
                }
                .padding(14)
                .background(
                    RoundedRectangle(cornerRadius: AppRadius.strip, style: .continuous)
                        .fill(stStyle.pillBackground(isNight: palette.isNight))
                )

                HStack {
                    Text("7 阶段里程碑")
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundStyle(palette.textPrimary)
                    Spacer()
                    Text("深蓝音频 · 暖杏陪读")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(palette.textSecondary)
                }

                VStack(spacing: 10) {
                    ForEach(nonBrowseStages) { st in
                        let sp = vm.stageProgress(for: st.id)
                        let goal = vm.targetHours(for: st.id)
                        let p = Int((sp.progressRatio * 100).rounded())
                        let isCur = st.id == activeStage.id
                        let audioRatio = goal > 0 ? min(1.0, (Double(sp.audioSec) / 3600.0) / Double(goal)) : 0
                        let manualRatio = goal > 0 ? min(max(0, 1.0 - audioRatio), (Double(sp.manualMin) / 60.0) / Double(goal)) : 0

                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                HStack(spacing: 6) {
                                    Circle().fill(st.themeStyle.dot).frame(width: 7, height: 7)
                                    Text(st.name + (isCur ? " · 当前" : ""))
                                        .font(.system(size: 12.5, weight: .bold))
                                        .foregroundStyle(isCur ? palette.accent : palette.textPrimary)
                                }
                                Spacer()
                                Text("\(formatHours(sp.totalHours)) / \(goal)H (\(p)%)")
                                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(palette.textSecondary)
                            }

                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(palette.isNight ? Color.white.opacity(0.10) : Color(hex: "#EAF1FA"))
                                    HStack(spacing: 1) {
                                        if audioRatio > 0 {
                                            Capsule()
                                                .fill(palette.accentGradient)
                                                .frame(width: max(4, geo.size.width * audioRatio))
                                        }
                                        if manualRatio > 0 {
                                            Capsule()
                                                .fill(LinearGradient(colors: [Color(hex: "#FBC16E"), Color(hex: "#F59E0B")], startPoint: .leading, endPoint: .trailing))
                                                .frame(width: max(4, geo.size.width * manualRatio))
                                        }
                                    }
                                }
                            }
                            .frame(height: 7)
                        }
                        .opacity(isCur ? 1.0 : 0.82)
                    }
                }
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: AppRadius.bridge, style: .continuous)
                    .fill(palette.cardNeutral)
            )

            // 4. Companion Logs List (Editable & Deletable!)
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("陪读记录（\(vm.activeCompanionLogs.count)）")
                        .font(AppTypography.sectionTitle)
                        .foregroundStyle(palette.textPrimary)
                    Spacer()
                    Button {
                        Haptics.light()
                        dismiss()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                            vm.openCompanionLauncher(seriesId: nil, initialTab: .manual)
                        }
                    } label: {
                        Text("+ 补录")
                            .font(.system(size: 12.5, weight: .bold))
                            .foregroundStyle(palette.accent)
                    }
                    .buttonStyle(.plain)
                }

                if vm.activeCompanionLogs.isEmpty {
                    Text("暂无陪读记录")
                        .font(AppTypography.bodyMeta)
                        .foregroundStyle(palette.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                } else {
                    VStack(spacing: 10) {
                        ForEach(vm.activeCompanionLogs) { log in
                            companionLogRow(log)
                        }
                    }
                }
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: AppRadius.bridge, style: .continuous)
                    .fill(palette.cardNeutral)
            )
        }
    }

    private func kpiTile(value: String, label: String, bg: Color, fg: Color) -> some View {
        VStack(spacing: 3) {
            Text(value)
                .font(.system(size: 15.5, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(fg)
            Text(label)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(palette.textSecondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 11)
        .padding(.horizontal, 6)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(bg)
        )
    }

    private func companionLogRow(_ log: CompanionLogRecord) -> some View {
        let stageName = vm.stage(id: log.stageId)?.name ?? log.stageId
        return HStack(spacing: 10) {
            CategoryIconBadge(categoryKey: log.categoryKey, isNight: palette.isNight, size: 36, cornerRadius: 11)

            VStack(alignment: .leading, spacing: 2) {
                Text("\(log.title) · \(log.durationMin)m")
                    .font(AppTypography.bodyCard)
                    .monospacedDigit()
                    .foregroundStyle(palette.textPrimary)
                    .lineLimit(1)

                Text("\(log.logicalDate) · \(stageName)\(log.isCustom ? " · 库外" : "")")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            Button {
                Haptics.light()
                editingLog = log
            } label: {
                Image(systemName: "pencil")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(palette.textSecondary)
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(palette.isNight ? Color.white.opacity(0.08) : Color.white))
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(SpringPressButtonStyle())
            .accessibilityLabel("编辑陪读记录")

            Button {
                Haptics.light()
                deletingLog = log
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(palette.destructive)
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(palette.destructive.opacity(palette.isNight ? 0.16 : 0.10)))
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(SpringPressButtonStyle())
            .accessibilityLabel("删除陪读记录")
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(palette.isNight ? Color.white.opacity(0.04) : Color.white.opacity(0.76))
        )
    }
}

// MARK: - Generic Interactive Donut Chart with Radial Floating Callout Pills

private struct DonutCalloutPlacement: Identifiable {
    let seg: DonutChartSegment
    let isRightSide: Bool
    let y: CGFloat
    var id: String { seg.id }
}

struct SegmentedDonutChartView: View {
    let segments: [DonutChartSegment]
    let totalHours: Double
    let selectedId: String?
    let palette: SkyPalette
    let onSelect: (String?) -> Void

    private var isNight: Bool { palette.isNight }
    private var ringDiameter: CGFloat { 132 }
    private var wellSize: CGFloat { 160 }
    private var centerDiscSize: CGFloat { 94 }
    private var canvasHeight: CGFloat { 244 }

    private var selectedSegment: DonutChartSegment? {
        guard let selectedId else { return nil }
        return segments.first(where: { $0.id == selectedId })
    }

    private var segmentRanges: [(seg: DonutChartSegment, start: Double, end: Double)] {
        var cursor = 0.0
        let gap = segments.count > 1 ? 0.014 : 0.0
        return segments.map { s in
            let start = cursor
            let end = min(1.0, cursor + max(0.02, s.percentage - gap))
            cursor += s.percentage
            return (s, start, end)
        }
    }

    private func computeCallouts(in height: CGFloat) -> [DonutCalloutPlacement] {
        let cy = height / 2.0
        let anchorR: CGFloat = 88.0
        let minGap: CGFloat = 27.0
        let topLimit: CGFloat = 18.0
        let bottomLimit: CGFloat = height - 18.0

        var leftRaw: [(DonutChartSegment, CGFloat)] = []
        var rightRaw: [(DonutChartSegment, CGFloat)] = []

        for entry in segmentRanges {
            let midFraction = (entry.start + entry.end) / 2.0
            let angle = midFraction * 2.0 * .pi - .pi / 2.0
            let idealY = min(bottomLimit, max(topLimit, cy + CGFloat(sin(angle)) * anchorR))
            if cos(angle) >= 0 {
                rightRaw.append((entry.seg, idealY))
            } else {
                leftRaw.append((entry.seg, idealY))
            }
        }

        func repel(_ list: [(DonutChartSegment, CGFloat)], isRight: Bool) -> [DonutCalloutPlacement] {
            let sorted = list.sorted { $0.1 < $1.1 }
            var ys = sorted.map(\.1)
            if ys.count > 1 {
                for i in 1..<ys.count {
                    if ys[i] - ys[i - 1] < minGap {
                        ys[i] = ys[i - 1] + minGap
                    }
                }
                if let last = ys.last, last > bottomLimit {
                    let overflow = last - bottomLimit
                    for i in 0..<ys.count {
                        ys[i] -= overflow
                    }
                }
                if let first = ys.first, first < topLimit {
                    let underflow = topLimit - first
                    for i in 0..<ys.count {
                        ys[i] += underflow
                    }
                }
            }
            return zip(sorted, ys).map { item, y in
                DonutCalloutPlacement(seg: item.0, isRightSide: isRight, y: y)
            }
        }

        return repel(leftRaw, isRight: false) + repel(rightRaw, isRight: true)
    }

    private func shortLabel(_ raw: String) -> String {
        let base = raw.split(separator: "(").first.map(String.init)?.trimmingCharacters(in: .whitespaces) ?? raw
        if base.count <= 7 { return base }
        return String(base.prefix(6)) + "…"
    }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let cx = w / 2.0
            let cy = canvasHeight / 2.0
            let sideMaxW = max(72, cx - 58)
            let callouts = computeCallouts(in: canvasHeight)

            ZStack {
                // Centered Donut Ring
                ZStack {
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: isNight
                                    ? [Color.white.opacity(0.05), Color(hex: "#0B1426", alpha: 0.40)]
                                    : [Color.white.opacity(0.78), palette.accent.opacity(0.10)],
                                center: .center,
                                startRadius: 8,
                                endRadius: wellSize / 2
                            )
                        )
                        .frame(width: wellSize, height: wellSize)

                    Circle()
                        .stroke(isNight ? Color.white.opacity(0.07) : palette.accent.opacity(0.12), lineWidth: 22)
                        .frame(width: ringDiameter, height: ringDiameter)

                    ForEach(segmentRanges, id: \.seg.id) { entry in
                        let isSel = selectedSegment?.id == entry.seg.id
                        let dimmed = selectedSegment != nil && !isSel
                        Circle()
                            .trim(from: entry.start, to: max(entry.start + 0.008, entry.end))
                            .stroke(
                                LinearGradient(
                                    colors: entry.seg.colors,
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                style: StrokeStyle(lineWidth: isSel ? 26 : 22, lineCap: .round)
                            )
                            .rotationEffect(.degrees(-90))
                            .frame(width: ringDiameter, height: ringDiameter)
                            .shadow(
                                color: (isNight ? Color.black : palette.accent).opacity(isNight ? 0.30 : 0.14),
                                radius: 4,
                                y: 2
                            )
                            .opacity(dimmed ? 0.32 : 1.0)
                            .animation(AppSpring.settle, value: selectedId)
                    }

                    Circle()
                        .stroke(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(isNight ? 0.22 : 0.56),
                                    Color.clear,
                                    palette.accent.opacity(isNight ? 0.20 : 0.10)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 3
                        )
                        .frame(width: ringDiameter + 10, height: ringDiameter + 10)
                        .allowsHitTesting(false)

                    if !segments.isEmpty {
                        Color.clear
                            .frame(width: wellSize, height: wellSize)
                            .contentShape(Circle())
                            .onTapGesture { location in
                                let center = CGPoint(x: wellSize / 2, y: wellSize / 2)
                                let dx = location.x - center.x
                                let dy = location.y - center.y
                                let dist = hypot(dx, dy)
                                if dist < centerDiscSize / 2 {
                                    Haptics.selection()
                                    withAnimation(AppSpring.settle) { onSelect(nil) }
                                    return
                                }
                                var angle = atan2(dy, dx) + .pi / 2
                                if angle < 0 { angle += 2 * .pi }
                                let fraction = angle / (2 * .pi)
                                if let hit = segmentRanges.first(where: { fraction >= $0.start && fraction <= $0.end + 0.02 }) {
                                    Haptics.selection()
                                    withAnimation(AppSpring.settle) { onSelect(hit.seg.id) }
                                }
                            }
                    }

                    // Center Disc
                    VStack(spacing: 2) {
                        if let sel = selectedSegment {
                            Text(shortLabel(sel.label))
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(sel.accentColor)
                                .lineLimit(1)
                            Text("\(formatHours(sel.hours))h")
                                .font(.system(size: 18, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(isNight ? .white : Color(hex: "#111216"))
                            Text("\(Int((sel.percentage * 100).rounded()))%")
                                .font(.system(size: 9.5, weight: .bold))
                                .monospacedDigit()
                                .foregroundStyle(sel.accentColor)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 1.5)
                                .background(Capsule().fill(sel.accentColor.opacity(isNight ? 0.18 : 0.12)))
                        } else {
                            Text("累计总投入")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(isNight ? Color.white.opacity(0.55) : palette.textSecondary)
                            Text(formatHours(totalHours))
                                .font(.system(size: 21, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(isNight ? .white : Color(hex: "#111216"))
                            Text("小时")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(palette.accent)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 1.5)
                                .background(Capsule().fill(palette.accentSoft))
                        }
                    }
                    .frame(width: centerDiscSize, height: centerDiscSize)
                    .background(
                        Circle()
                            .fill(isNight ? Color(hex: "#1A2D4F") : Color.white)
                            .shadow(
                                color: (isNight ? Color.black : palette.accent).opacity(isNight ? 0.30 : 0.08),
                                radius: 6,
                                y: 2
                            )
                    )
                    .allowsHitTesting(false)
                }
                .position(x: cx, y: cy)

                // Radial Floating Pill Callouts (Smart Anti-Overlap)
                ForEach(callouts) { item in
                    let isSel = selectedSegment?.id == item.seg.id
                    let dimmed = selectedSegment != nil && !isSel
                    let pill = Button {
                        Haptics.selection()
                        withAnimation(AppSpring.settle) { onSelect(item.seg.id) }
                    } label: {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(LinearGradient(colors: item.seg.colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                                .frame(width: 6, height: 6)
                            Text(shortLabel(item.seg.label))
                                .font(.system(size: 9.5, weight: isSel ? .bold : .semibold))
                                .foregroundStyle(palette.textPrimary)
                                .lineLimit(1)
                            Text("\(formatHours(item.seg.hours))h")
                                .font(.system(size: 9.5, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(item.seg.accentColor)
                                .fixedSize()
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .background(
                            Capsule()
                                .fill(isNight ? Color(hex: "#1A2B4B", alpha: 0.92) : Color.white.opacity(0.92))
                                .shadow(color: Color.black.opacity(isNight ? 0.28 : 0.07), radius: 5, y: 2)
                        )
                        .overlay(
                            Capsule()
                                .strokeBorder(isSel ? item.seg.accentColor.opacity(0.55) : Color.clear, lineWidth: 1)
                        )
                        .opacity(dimmed ? 0.42 : 1.0)
                    }
                    .buttonStyle(.plain)

                    // Hug left or right side cleanly without ever clipping outside card
                    if item.isRightSide {
                        HStack(spacing: 0) {
                            Spacer(minLength: 0)
                            pill
                                .frame(maxWidth: sideMaxW, alignment: .leading)
                        }
                        .position(x: w / 2, y: item.y)
                    } else {
                        HStack(spacing: 0) {
                            pill
                                .frame(maxWidth: sideMaxW, alignment: .trailing)
                            Spacer(minLength: 0)
                        }
                        .position(x: w / 2, y: item.y)
                    }
                }
            }
            .frame(width: w, height: canvasHeight)
        }
        .frame(height: canvasHeight)
    }
}

// MARK: - Interactive Lightweight 3D Matte Clay Donut Chart

public struct InteractiveClayDonutView: View {
    public let slices: [CategoryStatSlice]
    public let totalHours: Double
    @Binding public var selectedCategory: CategoryKey?
    public let isNight: Bool
    public var size: CGFloat = 188
    public var interactive: Bool = true

    public init(
        slices: [CategoryStatSlice],
        totalHours: Double,
        selectedCategory: Binding<CategoryKey?>,
        isNight: Bool,
        size: CGFloat = 188,
        interactive: Bool = true
    ) {
        self.slices = slices
        self.totalHours = totalHours
        self._selectedCategory = selectedCategory
        self.isNight = isNight
        self.size = size
        self.interactive = interactive
    }

    private var selectedSlice: CategoryStatSlice? {
        guard interactive, let cat = selectedCategory else { return nil }
        return slices.first(where: { $0.categoryKey == cat })
    }

    private var sliceRanges: [(slice: CategoryStatSlice, start: Double, end: Double)] {
        var cursor = 0.0
        let gap = slices.count > 1 ? 0.016 : 0.0
        return slices.map { s in
            let start = cursor
            let end = min(1.0, cursor + max(0.02, s.percentage - gap))
            cursor += s.percentage
            return (s, start, end)
        }
    }

    public var body: some View {
        let wellSize = size + 18
        let ringDiameter = size * 0.78
        let centerDiscSize = size * 0.56

        ZStack {
            // Soft matte clay recessed well
            Circle()
                .fill(
                    RadialGradient(
                        colors: isNight
                            ? [Color.white.opacity(0.05), Color(hex: "#0B1426", alpha: 0.40)]
                            : [Color.white.opacity(0.75), Color(hex: "#E0EEFF", alpha: 0.58)],
                        center: .center,
                        startRadius: 10,
                        endRadius: wellSize / 2
                    )
                )
                .frame(width: wellSize, height: wellSize)

            // Base ring groove
            Circle()
                .stroke(isNight ? Color.white.opacity(0.07) : Color(hex: "#DCE8F9"), lineWidth: 24)
                .frame(width: ringDiameter, height: ringDiameter)

            // Gradient 3D clay arcs
            ForEach(sliceRanges, id: \.slice.id) { seg in
                let isSel = selectedSlice?.categoryKey == seg.slice.categoryKey
                let dimmed = selectedSlice != nil && !isSel
                Circle()
                    .trim(from: seg.start, to: max(seg.start + 0.008, seg.end))
                    .stroke(
                        LinearGradient(
                            colors: seg.slice.categoryKey.gradientColors,
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        style: StrokeStyle(lineWidth: isSel ? 28 : 24, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .frame(width: ringDiameter, height: ringDiameter)
                    .shadow(
                        color: (isNight ? Color.black : Color(hex: "#2563EB")).opacity(isNight ? 0.30 : 0.14),
                        radius: 4,
                        y: 2
                    )
                    .opacity(dimmed ? 0.32 : 1.0)
                    .animation(AppSpring.settle, value: selectedCategory)
            }

            // Subtle specular clay rim highlight
            Circle()
                .stroke(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(isNight ? 0.22 : 0.52),
                            Color.clear,
                            Color(hex: "#1E3A8A", alpha: isNight ? 0.25 : 0.10)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 3.5
                )
                .frame(width: ringDiameter + 12, height: ringDiameter + 12)
                .allowsHitTesting(false)

            // Interactive hit-test overlay by angle
            if interactive && !slices.isEmpty {
                Color.clear
                    .frame(width: size, height: size)
                    .contentShape(Circle())
                    .onTapGesture { location in
                        let center = CGPoint(x: size / 2, y: size / 2)
                        let dx = location.x - center.x
                        let dy = location.y - center.y
                        let dist = hypot(dx, dy)
                        if dist < centerDiscSize / 2 {
                            Haptics.selection()
                            withAnimation(AppSpring.settle) { selectedCategory = nil }
                            return
                        }
                        var angle = atan2(dy, dx) + .pi / 2
                        if angle < 0 { angle += 2 * .pi }
                        let fraction = angle / (2 * .pi)
                        if let hit = sliceRanges.first(where: { fraction >= $0.start && fraction <= $0.end + 0.02 }) {
                            Haptics.selection()
                            withAnimation(AppSpring.settle) {
                                selectedCategory = (selectedCategory == hit.slice.categoryKey) ? nil : hit.slice.categoryKey
                            }
                        }
                    }
            }

            // Center matte clay disc
            VStack(spacing: 3) {
                if let sel = selectedSlice {
                    Text(sel.categoryKey.fullLabel)
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(sel.categoryKey.accentColor(isNight: isNight))
                        .lineLimit(1)
                    Text("\(formatHours(sel.hours))h")
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(isNight ? .white : Color(hex: "#111216"))
                    Text("占比 \(Int((sel.percentage * 100).rounded()))%")
                        .font(.system(size: 10, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(sel.categoryKey.accentColor(isNight: isNight))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(sel.categoryKey.tileColor(isNight: isNight)))
                } else {
                    Text("累计总投入")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(isNight ? Color.white.opacity(0.55) : Color(hex: "#64748B"))
                    Text(formatHours(totalHours))
                        .font(AppTypography.metricCard)
                        .monospacedDigit()
                        .foregroundStyle(isNight ? .white : Color(hex: "#111216"))
                    Text("小时")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(isNight ? Color(hex: "#93C5FD") : Color(hex: "#2563EB"))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(isNight ? Color.white.opacity(0.10) : Color(hex: "#EAF3FF")))
                }
            }
            .frame(width: centerDiscSize, height: centerDiscSize)
            .background(
                Circle()
                    .fill(isNight ? Color(hex: "#1A2D4F") : Color.white)
                    .shadow(
                        color: (isNight ? Color.black : Color(hex: "#2563EB")).opacity(isNight ? 0.30 : 0.08),
                        radius: 8,
                        y: 3
                    )
            )
            .allowsHitTesting(false)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Edit Companion Log Sheet

private struct EditCompanionLogSheet: View {
    let vm: AppViewModel
    let log: CompanionLogRecord

    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var durationMin: Int
    @State private var categoryKey: CategoryKey

    init(vm: AppViewModel, log: CompanionLogRecord) {
        self.vm = vm
        self.log = log
        self._title = State(initialValue: log.title)
        self._durationMin = State(initialValue: log.durationMin)
        self._categoryKey = State(initialValue: log.categoryKey)
    }

    private var palette: SkyPalette { vm.palette }

    var body: some View {
        NavigationStack {
            ZStack {
                palette.canvas.ignoresSafeArea()

                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("内容名称")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(palette.textSecondary)
                        TextField("绘本 / 动画名称", text: $title)
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(palette.textPrimary)
                            .padding(13)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(palette.cardNeutral)
                            )
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("陪读时长")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(palette.textSecondary)
                            Spacer()
                            Stepper(value: $durationMin, in: 1...240, step: 5) {
                                Text("\(durationMin) 分钟")
                                    .font(.system(size: 15, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(palette.accent)
                            }
                            .fixedSize()
                        }

                        HStack(spacing: 8) {
                            ForEach([10, 15, 20, 30, 45], id: \.self) { m in
                                Button {
                                    Haptics.selection()
                                    durationMin = m
                                } label: {
                                    Text("\(m)m")
                                        .font(.system(size: 12.5, weight: .bold))
                                        .monospacedDigit()
                                        .foregroundStyle(durationMin == m ? .white : palette.textPrimary)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 9)
                                        .background(
                                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                .fill(durationMin == m ? palette.accent : palette.cardNeutral)
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("品类")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(palette.textSecondary)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(CategoryKey.allCases) { cat in
                                    let active = categoryKey == cat
                                    Button {
                                        Haptics.selection()
                                        categoryKey = cat
                                    } label: {
                                        Text(cat.fullLabel)
                                            .font(.system(size: 12.5, weight: .semibold))
                                            .foregroundStyle(active ? .white : palette.textPrimary)
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 8)
                                            .background(Capsule().fill(active ? palette.accent : palette.cardNeutral))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    Spacer()
                }
                .padding(AppSpacing.pageHorizontal)
                .padding(.top, 10)
            }
            .navigationTitle("编辑陪读记录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        Haptics.light()
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .tint(palette.textSecondary)
                    .accessibilityLabel("取消")
                }

                ToolbarItem(placement: .topBarTrailing) {
                    let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
                    Button {
                        Haptics.success()
                        vm.updateCompanionLog(
                            log,
                            newTitle: trimmedTitle,
                            newDurationMin: durationMin,
                            newCategoryKey: categoryKey
                        )
                        dismiss()
                    } label: {
                        Image(systemName: "checkmark")
                    }
                    .tint(palette.accent)
                    .disabled(trimmedTitle.isEmpty)
                    .accessibilityLabel("保存修改")
                }
            }
        }
    }
}
