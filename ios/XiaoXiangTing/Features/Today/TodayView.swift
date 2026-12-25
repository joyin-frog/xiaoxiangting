import SwiftUI
import XiaoXiangTingCore

public struct TodayView: View {
    @Bindable public var vm: AppViewModel

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var mascotBreathe = false
    @State private var mascotBounce = false
    @State private var ringImpactScale: CGFloat = 1.0
    @State private var qualifiedCheckTrim: CGFloat = 1.0
    @State private var queueClearBurstStart: Date? = nil

    public init(vm: AppViewModel) {
        self.vm = vm
    }

    private var palette: SkyPalette { vm.palette }

    private var visibleQueue: [TodayQueueItem] {
        vm.todayQueue.filter { item in
            switch vm.todayQueueFilter {
            case .all: return true
            case .new: return item.isNew
            case .review: return !item.isNew
            }
        }
    }

    private var todayMascotAsset: String {
        if vm.currentMood == .night {
            return AppAsset.mascotSleepy
        }
        if !vm.todayQueue.isEmpty && vm.todayQueuePendingCount == 0 {
            return AppAsset.mascotCelebrate
        }
        return AppAsset.mascot
    }

    private var formattedSelectedDateLabel: String {
        let rawDate = AppViewModel.parseLogicalDate(vm.selectedDayEntry.logicalDate)
            ?? AppViewModel.parseLogicalDate(vm.todayLogicalDate)
            ?? Date()
        let cal = Calendar.current
        let month = cal.component(.month, from: rawDate)
        let day = cal.component(.day, from: rawDate)
        let weekdayIdx = cal.component(.weekday, from: rawDate)
        let weekdays = ["", "周日", "周一", "周二", "周三", "周四", "周五", "周六"]
        let wd = (weekdayIdx >= 1 && weekdayIdx < weekdays.count) ? weekdays[weekdayIdx] : ""
        return "\(month)月\(day)日 · \(wd)"
    }

    public var body: some View {
        GeometryReader { outerGeo in
            let topInset = outerGeo.safeAreaInsets.top
            ZStack(alignment: .top) {
                palette.canvas.ignoresSafeArea()

                // Fixed seamless sky gradient fading smoothly into canvas (zero hard cut)
                FixedSkyGradientBackdrop(mood: vm.currentMood, height: topInset + 420)

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 0) {
                        // 1. Scrolling Sky Decorations (clouds/glow/stars) + Clean Vertical Flow to 7-Day Rhythm Card
                        ZStack(alignment: .top) {
                            ScrollingSkyDecorations(mood: vm.currentMood, height: topInset + 220, compact: false)

                            VStack(spacing: 16) {
                                heroStageContent
                                weeklyRhythmBridgeCard
                            }
                            .padding(.horizontal, AppSpacing.pageHorizontal)
                            .padding(.top, topInset + 10)
                        }

                        // 2. Content Canvas Below Sky Bridge
                        VStack(spacing: AppSpacing.sectionGap) {
                            twinBentoCards
                            todayQueueSection
                        }
                        .padding(.horizontal, AppSpacing.pageHorizontal)
                        .padding(.top, AppSpacing.sectionGap)
                        .padding(.bottom, AppSpacing.bottomScrollClearance)
                    }
                    .trackScrollOffset(coordinateSpaceName: "todayScroll") { offset in
                        vm.handleScrollOffset(offset)
                    }
                }
                .coordinateSpace(name: "todayScroll")
                .trackAppScrollOffset { offset in
                    vm.handleScrollOffset(offset)
                }
                .ignoresSafeArea(edges: .top)

                // Soft status-bar fade so scrolled content dissolves behind clock / Dynamic Island
                StatusBarFadeOverlay(mood: vm.currentMood, topInset: topInset)
            }
        }
        .onAppear {
            syncMascotAnimations()
        }
        .onChange(of: vm.isPlaying) { _, _ in
            syncMascotBounce()
        }
        .onChange(of: reduceMotion) { _, _ in
            syncMascotAnimations()
        }
        .onChange(of: vm.todayQueueDoneCount) { oldVal, newVal in
            guard newVal > oldVal, !reduceMotion else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.10) {
                withAnimation(AppSpring.pop) {
                    ringImpactScale = 1.06
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
                    withAnimation(AppSpring.settle) {
                        ringImpactScale = 1.0
                    }
                }
            }
        }
        .onChange(of: vm.todayQueuePendingCount) { oldVal, newVal in
            if oldVal > 0 && newVal == 0 && !vm.todayQueue.isEmpty && !reduceMotion {
                Haptics.success()
                queueClearBurstStart = Date()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.62) {
                    queueClearBurstStart = nil
                }
            }
        }
        .onChange(of: vm.selectedDayEntry.qualified) { oldVal, newVal in
            if !oldVal && newVal && !reduceMotion {
                qualifiedCheckTrim = 0
                withAnimation(.easeOut(duration: 0.22)) {
                    qualifiedCheckTrim = 1.0
                }
            } else {
                qualifiedCheckTrim = newVal ? 1.0 : 0.0
            }
        }
    }

    private func syncMascotAnimations() {
        if !reduceMotion {
            mascotBreathe = false
            withAnimation(.easeInOut(duration: 3.6).repeatForever(autoreverses: true)) {
                mascotBreathe = true
            }
        } else {
            mascotBreathe = false
        }
        syncMascotBounce()
    }

    private func syncMascotBounce() {
        if vm.isPlaying && !reduceMotion {
            mascotBounce = false
            withAnimation(.easeInOut(duration: 1.35).repeatForever(autoreverses: true)) {
                mascotBounce = true
            }
        } else {
            withAnimation(.easeOut(duration: 0.2)) {
                mascotBounce = false
            }
        }
    }

    // MARK: - Hero Sky Stage Content (Focused Metric + Date Eyebrow + Ambient Blue Elephant)

    private var heroStageContent: some View {
        let selDay = vm.selectedDayEntry

        return HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 6) {
                // Lightweight Date Eyebrow (Taps into Calendar; lets Hero Metric lead)
                Button {
                    Haptics.light()
                    vm.openCalendarStats(initialTab: .calendar)
                } label: {
                    Text(formattedSelectedDateLabel)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(palette.textSecondary)
                }
                .buttonStyle(.plain)

                // Line 1: Pure monumental metric ("41 分钟")
                Button {
                    Haptics.light()
                    vm.openCalendarStats(initialTab: .calendar)
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("\(selDay.totalMin)")
                            .font(AppTypography.heroMetric)
                            .monospacedDigit()
                            .contentTransition(.numericText())
                            .foregroundStyle(palette.textPrimary)
                            .animation(reduceMotion ? AppSpring.xswap : AppSpring.settle, value: selDay.totalMin)

                        Text("分钟")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(palette.textSecondary)
                    }
                }
                .buttonStyle(.plain)

                // Line 2: Balanced icon metadata + soft translucent qualified micro-pill
                HStack(spacing: 8) {
                    HStack(spacing: 3.5) {
                        Image(systemName: "headphones")
                            .font(.system(size: 10.5, weight: .semibold))
                        Text("\(selDay.audioMin)m")
                    }
                    .accessibilityLabel("音频 \(selDay.audioMin) 分钟")

                    HStack(spacing: 3.5) {
                        Image(systemName: "book")
                            .font(.system(size: 10.5, weight: .semibold))
                        Text("\(selDay.manualMin)m")
                    }
                    .accessibilityLabel("阅读 \(selDay.manualMin) 分钟")

                    if selDay.qualified {
                        HStack(spacing: 2.5) {
                            CheckmarkStrokeShape()
                                .trim(from: 0, to: qualifiedCheckTrim)
                                .stroke(palette.qualifiedText, style: StrokeStyle(lineWidth: 1.7, lineCap: .round, lineJoin: .round))
                                .frame(width: 9, height: 9)
                            Text("已达标")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        .foregroundStyle(palette.qualifiedText)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(Capsule().fill(palette.qualifiedBg))
                        .padding(.leading, 2)
                        .transition(.opacity.combined(with: .scale(scale: 0.92)))
                    }
                }
                .font(.system(size: 12.5, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(palette.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // Dynamic Blue Elephant Mascot (tapping opens Focus tab)
            Button {
                Haptics.light()
                withAnimation(AppSpring.soft) {
                    vm.selectedTab = .focus
                }
            } label: {
                ZStack {
                    Circle()
                        .fill(
                            palette.isNight
                                ? Color(hex: "#60A5FA", alpha: 0.24)
                                : (palette.isAfternoon ? Color(hex: "#FDBA74", alpha: 0.36) : Color(hex: "#60A5FA", alpha: 0.24))
                        )
                        .frame(width: 108, height: 108)
                        .blur(radius: 18)

                    ClayIconImage(todayMascotAsset, fallbackSymbol: "headphones.circle.fill", fallbackColor: palette.accent)
                        .frame(width: 120, height: 120)
                        .shadow(color: palette.accent.opacity(0.18), radius: 14, y: 8)
                        .offset(y: reduceMotion ? 0 : (vm.isPlaying ? (mascotBounce ? -6 : 1) : (mascotBreathe ? -4 : 0)))
                        .rotationEffect(.degrees(reduceMotion || !vm.isPlaying ? 0 : (mascotBounce ? -1.8 : 1.4)))
                }
            }
            .buttonStyle(SpringPressButtonStyle(pressedScale: 0.94))
            .accessibilityLabel("前往熏听播放器")
        }
    }

    // MARK: - Overlapping 7-Day Slim Two-Tone Stacked Capsule Chart

    private var weeklyRhythmBridgeCard: some View {
        let history = vm.weeklyHistory
        let maxBar = max(45, history.map(\.totalMin).max() ?? 45)

        return VStack(spacing: 12) {
            Button {
                Haptics.light()
                vm.openCalendarStats(initialTab: .calendar)
            } label: {
                HStack(spacing: 8) {
                    Text("本周熏听节奏")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(palette.textPrimary)

                    if vm.streakDays > 0 {
                        HStack(spacing: 3) {
                            ClayIconImage(AppAsset.streakFire, fallbackSymbol: "flame.fill", fallbackColor: palette.streakText)
                                .frame(width: 13, height: 13)
                            Text("\(vm.streakDays)天")
                                .font(.system(size: 11, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(palette.isNight ? Color(hex: "#FCD34D") : palette.streakText)
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(
                            Capsule().fill(palette.isNight ? Color(hex: "#F59E0B", alpha: 0.18) : palette.streakBg)
                        )
                    }

                    Spacer()

                    HStack(spacing: 8) {
                        HStack(spacing: 3.5) {
                            Circle().fill(palette.accent).frame(width: 6, height: 6)
                            Text("音频")
                        }
                        HStack(spacing: 3.5) {
                            Circle().fill(palette.companionColor).frame(width: 6, height: 6)
                            Text("阅读")
                        }
                    }
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(palette.textSecondary)
                }
            }
            .buttonStyle(.plain)

            let goalMin = max(10, vm.settings.maxDailyReviewMinutes)
            let barMaxH: CGFloat = 56
            let goalRatio = min(0.92, max(0.18, CGFloat(goalMin) / CGFloat(maxBar)))
            let goalLineBottomOffset = barMaxH * goalRatio

            ZStack(alignment: .bottom) {
                // Subtle Dashed Daily Goal Reference Line
                HStack(spacing: 4) {
                    GeometryReader { geo in
                        Path { p in
                            p.move(to: CGPoint(x: 0, y: 0.5))
                            p.addLine(to: CGPoint(x: geo.size.width, y: 0.5))
                        }
                        .stroke(
                            palette.isNight ? Color.white.opacity(0.13) : Color.black.opacity(0.08),
                            style: StrokeStyle(lineWidth: 1, dash: [3, 3])
                        )
                    }
                    .frame(height: 1)

                    Text("\(goalMin)m")
                        .font(.system(size: 9, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(palette.textMuted)
                }
                .padding(.bottom, 28 + goalLineBottomOffset)
                .allowsHitTesting(false)

                HStack(spacing: 6) {
                    ForEach(Array(history.enumerated()), id: \.element.id) { idx, day in
                        let isSelected = idx == vm.selectedWeekDayIndex && !day.isFuture
                        let totalH: CGFloat = day.totalMin > 0
                            ? max(12, min(barMaxH, CGFloat(day.totalMin) / CGFloat(maxBar) * barMaxH))
                            : 0
                        let manualRatio: CGFloat = day.totalMin > 0
                            ? CGFloat(day.manualMin) / CGFloat(day.totalMin)
                            : 0
                        let manualH: CGFloat = totalH * manualRatio
                        let audioH: CGFloat = max(0, totalH - manualH)

                        Button {
                            guard !day.isFuture else { return }
                            Haptics.selection()
                            withAnimation(reduceMotion ? AppSpring.xswap : AppSpring.settle) {
                                vm.selectedWeekDayIndex = idx
                            }
                        } label: {
                            VStack(spacing: 6) {
                                // Floating Minute Readout Above Selected Bar
                                Text((isSelected && day.totalMin > 0) ? "\(day.totalMin)m" : " ")
                                    .font(.system(size: 9.5, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(palette.accent)
                                    .frame(height: 12)

                                // Unified Slim 13pt Two-Tone Capsule Bar
                                ZStack(alignment: .bottom) {
                                    Capsule()
                                        .fill(palette.isNight ? Color.white.opacity(0.06) : Color(hex: "#F1F5F9"))
                                        .frame(width: 13, height: barMaxH)

                                    if !day.isFuture && totalH > 0 {
                                        VStack(spacing: 0) {
                                            if manualH > 0 {
                                                Rectangle()
                                                    .fill(
                                                        LinearGradient(
                                                            colors: palette.companionGradientColors,
                                                            startPoint: .top,
                                                            endPoint: .bottom
                                                        )
                                                    )
                                                    .frame(height: manualH)
                                            }
                                            if audioH > 0 {
                                                Rectangle()
                                                    .fill(palette.accentGradient)
                                                    .frame(height: audioH)
                                            }
                                        }
                                        .frame(width: 13, height: totalH)
                                        .clipShape(Capsule())
                                        .opacity(isSelected ? 1.0 : 0.62)
                                        .shadow(
                                            color: isSelected ? palette.accent.opacity(0.24) : Color.clear,
                                            radius: isSelected ? 5 : 0,
                                            y: 2
                                        )
                                    }
                                }

                                // Real Weekday Label + Today Dot
                                VStack(spacing: 3) {
                                    Text(day.weekdayLabel)
                                        .font(.system(size: 11, weight: isSelected ? .bold : .semibold))
                                        .foregroundStyle(isSelected ? palette.accent : (day.isFuture ? palette.textMuted : palette.textSecondary))
                                        .padding(.horizontal, isSelected ? 6 : 0)
                                        .padding(.vertical, isSelected ? 1.5 : 0)
                                        .background(
                                            Capsule().fill(isSelected ? palette.accentSoft : Color.clear)
                                        )

                                    Circle()
                                        .fill(day.isToday ? palette.accent : Color.clear)
                                        .frame(width: 4, height: 4)
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .opacity(day.isFuture ? 0.55 : 1.0)
                        }
                        .disabled(day.isFuture)
                        .buttonStyle(SpringPressButtonStyle(pressedScale: 0.94))
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 12)
        .background(
            RoundedRectangle(cornerRadius: AppRadius.bridge, style: .continuous)
                .fill(palette.cardElevated)
                .overlay(
                    RoundedRectangle(cornerRadius: AppRadius.bridge, style: .continuous)
                        .strokeBorder(palette.borderHairline, lineWidth: 1)
                )
                .shadow(color: palette.shadowColor, radius: 16, y: 6)
        )
    }

    // MARK: - Symmetrical Twin Pastel Bento Cards

    private var twinBentoCards: some View {
        let stage = vm.activeStage
        let prog = vm.stageProgress(for: stage.id)
        let targetH = vm.targetHours(for: stage.id)
        let totalMinutes = Int((prog.totalHours * 60.0).rounded())
        let isSubHour = prog.totalHours > 0 && prog.totalHours < 1.0
        let audioRatio = targetH > 0 ? min(1.0, (Double(prog.audioSec) / 3600.0) / Double(targetH)) : 0
        let manualRatio = targetH > 0 ? min(max(0, 1.0 - audioRatio), (Double(prog.manualMin) / 60.0) / Double(targetH)) : 0
        let routeCompleted = prog.progressRatio >= 1.0

        let hasQueue = !vm.todayQueue.isEmpty
        let doneCount = vm.todayQueueDoneCount
        let totalCount = max(1, vm.todayQueue.count)
        let taskFrac = hasQueue ? Double(doneCount) / Double(totalCount) : 0.0
        let allDone = hasQueue && vm.todayQueuePendingCount == 0

        return HStack(spacing: AppSpacing.gridGutter) {
            // Left Card: Stage Route Progress (Sub-hour minutes + Miniature Route Track)
            Button {
                Haptics.light()
                withAnimation(AppSpring.soft) {
                    vm.selectedTab = .route
                }
            } label: {
                VStack(alignment: .leading, spacing: 0) {
                    Text("\(stage.name) 路线")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(palette.accent)

                    Spacer(minLength: 8)

                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        if isSubHour {
                            Text("\(max(1, totalMinutes))")
                                .font(.system(size: 23, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(palette.textPrimary)
                            Text("m")
                                .font(.system(size: 13, weight: .bold, design: .rounded))
                                .foregroundStyle(palette.textPrimary.opacity(0.85))
                            Text(" / \(targetH)H")
                                .font(.system(size: 12, weight: .medium))
                                .monospacedDigit()
                                .foregroundStyle(palette.textSecondary)
                        } else {
                            Text(formatHours(prog.totalHours))
                                .font(.system(size: 23, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(palette.textPrimary)
                            Text(" / \(targetH)H")
                                .font(.system(size: 12, weight: .medium))
                                .monospacedDigit()
                                .foregroundStyle(palette.textSecondary)
                        }
                    }

                    Spacer(minLength: 10)

                    // Miniature Route Track: Start Node — Dual-Tone Rail — Goal Node
                    HStack(spacing: 4) {
                        Circle()
                            .fill(palette.accent)
                            .frame(width: 6, height: 6)

                        GeometryReader { geo in
                            let gap: CGFloat = (audioRatio > 0 && manualRatio > 0) ? 1.5 : 0
                            let usableW = max(0, geo.size.width - gap)
                            ZStack(alignment: .leading) {
                                Capsule()
                                    .fill(palette.isNight ? Color.white.opacity(0.12) : palette.accent.opacity(0.16))
                                HStack(spacing: 1.5) {
                                    if audioRatio > 0 {
                                        Capsule()
                                            .fill(palette.accent)
                                            .frame(width: max(4, usableW * audioRatio))
                                    }
                                    if manualRatio > 0 {
                                        Capsule()
                                            .fill(palette.accent.opacity(0.45))
                                            .frame(width: max(4, usableW * manualRatio))
                                    }
                                }
                            }
                            .clipShape(Capsule())
                        }
                        .frame(height: 5)

                        Circle()
                            .strokeBorder(
                                routeCompleted ? palette.accent : (palette.isNight ? Color.white.opacity(0.28) : palette.accent.opacity(0.42)),
                                lineWidth: 1.6
                            )
                            .background(Circle().fill(routeCompleted ? palette.accent : Color.clear))
                            .frame(width: 7, height: 7)
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, minHeight: 106, maxHeight: 106, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                        .fill(
                            palette.isNight
                                ? Color(hex: "#162744")
                                : (palette.isAfternoon ? Color(hex: "#FFF3E6") : Color(hex: "#E8F3FF"))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                                .strokeBorder(
                                    palette.isNight ? Color.white.opacity(0.07) : palette.accent.opacity(0.10),
                                    lineWidth: 1
                                )
                        )
                        .shadow(color: palette.shadowColor, radius: 12, y: 5)
                )
            }
            .buttonStyle(SpringPressButtonStyle(pressedScale: 0.97))

            // Right Card: Today's Review (Progress Ring with Integrated Play/Pause Icon)
            Button {
                Haptics.medium()
                if vm.isPlaying {
                    vm.togglePlayPause()
                } else if hasQueue {
                    vm.playTodayQueueNow(switchToFocus: true)
                } else {
                    withAnimation(AppSpring.soft) {
                        vm.selectedTab = .route
                    }
                }
            } label: {
                VStack(alignment: .leading, spacing: 0) {
                    Text("今日复习")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(palette.qualifiedText)

                    Spacer(minLength: 6)

                    HStack(spacing: 11) {
                        ZStack {
                            if let start = queueClearBurstStart, !reduceMotion {
                                TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { timeline in
                                    let t = min(1.0, max(0.0, timeline.date.timeIntervalSince(start) / 0.56))
                                    Canvas { ctx, size in
                                        guard t < 1.0 else { return }
                                        let center = CGPoint(x: size.width / 2, y: size.height / 2)
                                        let ease = 1.0 - pow(1.0 - t, 3)
                                        let r = 22.0 + 18.0 * ease
                                        let dotR = max(0.6, 2.8 * (1.0 - t * 0.72))
                                        let colors: [Color] = [
                                            Color(hex: "#10B981"),
                                            Color(hex: "#34D399"),
                                            Color(hex: "#60A5FA"),
                                            Color(hex: "#FBBF24")
                                        ]
                                        ctx.opacity = max(0.0, 1.0 - t)
                                        for i in 0..<12 {
                                            let a = Double(i) * (.pi / 6.0)
                                            let pt = CGPoint(
                                                x: center.x + CGFloat(cos(a) * r),
                                                y: center.y + CGFloat(sin(a) * r)
                                            )
                                            ctx.fill(
                                                Path(ellipseIn: CGRect(x: pt.x - dotR, y: pt.y - dotR, width: dotR * 2, height: dotR * 2)),
                                                with: .color(colors[i % colors.count])
                                            )
                                        }
                                    }
                                    .frame(width: 84, height: 84)
                                    .allowsHitTesting(false)
                                }
                            }

                            Circle()
                                .fill(palette.isNight ? Color.white.opacity(0.06) : Color(hex: "#16A34A", alpha: 0.08))

                            Circle()
                                .stroke(
                                    palette.isNight ? Color.white.opacity(0.10) : Color(hex: "#16A34A", alpha: 0.16),
                                    lineWidth: 4.5
                                )
                            Circle()
                                .trim(from: 0, to: taskFrac)
                                .stroke(
                                    palette.isNight ? Color(hex: "#34D399") : Color(hex: "#10B981"),
                                    style: StrokeStyle(lineWidth: 4.5, lineCap: .round)
                                )
                                .rotationEffect(.degrees(-90))
                                .animation(reduceMotion ? AppSpring.xswap : AppSpring.settle, value: taskFrac)

                            if !hasQueue {
                                Image(systemName: "book.closed.fill")
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .foregroundStyle(palette.qualifiedText)
                            } else if vm.isPlaying {
                                Image(systemName: "pause.fill")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundStyle(palette.qualifiedText)
                                    .contentTransition(.symbolEffect(.replace))
                            } else if allDone {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundStyle(palette.qualifiedText)
                                    .contentTransition(.symbolEffect(.replace))
                            } else {
                                Image(systemName: "play.fill")
                                    .font(.system(size: 14, weight: .bold))
                                    .offset(x: 1.5)
                                    .foregroundStyle(palette.qualifiedText)
                                    .contentTransition(.symbolEffect(.replace))
                            }
                        }
                        .frame(width: 46, height: 46)
                        .scaleEffect(ringImpactScale)

                        VStack(alignment: .leading, spacing: 2.5) {
                            Text(!hasQueue ? "暂无待复习" : (allDone ? "已清空" : "剩 \(vm.todayQueuePendingCount) 本"))
                                .font(.system(size: 14.5, weight: .bold))
                                .foregroundStyle(palette.textPrimary)
                            Text(!hasQueue ? "去路线选书" : (allDone ? "\(doneCount)/\(vm.todayQueue.count) 完成" : "\(doneCount)/\(vm.todayQueue.count) · 约 \(vm.todayQueueRemainingMinutes)m"))
                                .font(.system(size: 11.5, weight: .medium))
                                .monospacedDigit()
                                .foregroundStyle(palette.textSecondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                        }
                        Spacer(minLength: 0)
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, minHeight: 106, maxHeight: 106, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                        .fill(palette.isNight ? Color(hex: "#152B33") : Color(hex: "#EAF8F1"))
                        .overlay(
                            RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                                .strokeBorder(
                                    palette.isNight ? Color.white.opacity(0.07) : Color(hex: "#16A34A", alpha: 0.10),
                                    lineWidth: 1
                                )
                        )
                        .shadow(color: palette.shadowColor, radius: 12, y: 5)
                )
            }
            .buttonStyle(SpringPressButtonStyle(pressedScale: 0.97))
        }
    }

    // MARK: - Today's Queue Section

    private var todayQueueSection: some View {
        let allCount = vm.todayQueue.count
        let newCount = vm.todayQueue.filter(\.isNew).count
        let revCount = vm.todayQueue.filter { !$0.isNew }.count
        let allDone = allCount > 0 && vm.todayQueuePendingCount == 0

        return VStack(alignment: .leading, spacing: 12) {
            // Section Header + Subtle Text Toggle
            HStack {
                Text("今日熏听队列")
                    .font(AppTypography.sectionTitle)
                    .foregroundStyle(palette.textPrimary)
                Spacer()
                if allCount > 0 {
                    Button {
                        Haptics.light()
                        vm.toggleAllQueueDone()
                    } label: {
                        Text(allDone ? "取消已听" : "全部已听")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(allDone ? palette.textSecondary : palette.accent)
                    }
                    .buttonStyle(.plain)
                }
            }

            // Clean Filter Row: 全部 / 新学 / 复习
            HStack(spacing: 8) {
                queueFilterPill(title: "全部 · \(allCount)", isSelected: vm.todayQueueFilter == .all) {
                    vm.todayQueueFilter = .all
                }
                queueFilterPill(title: "新学 · \(newCount)", isSelected: vm.todayQueueFilter == .new) {
                    vm.todayQueueFilter = .new
                }
                queueFilterPill(title: "复习 · \(revCount)", isSelected: vm.todayQueueFilter == .review) {
                    vm.todayQueueFilter = .review
                }
                Spacer(minLength: 0)
            }

            // Queue Track Rows
            if visibleQueue.isEmpty {
                let emptyMessage: String = {
                    if vm.todayQueue.isEmpty {
                        return "今日暂无待复习绘本"
                    }
                    return allDone ? "今日复习队列已听完" : "当前筛选下暂无待听绘本"
                }()
                VStack(spacing: 8) {
                    Text(emptyMessage)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(palette.textSecondary)
                    if allDone {
                        Button {
                            Haptics.light()
                            vm.playTodayQueueNow(switchToFocus: true)
                        } label: {
                            Text("进入自由熏听")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(palette.accent)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 7)
                                .background(Capsule().fill(palette.accentSoft))
                        }
                        .buttonStyle(SpringPressButtonStyle())
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 28)
            } else {
                LazyVStack(spacing: 8) {
                    ForEach(visibleQueue) { item in
                        TodayQueueRowView(
                            item: item,
                            isCurrent: vm.currentTrack?.id == item.id,
                            palette: palette,
                            onPlay: {
                                vm.playTrack(item.track, source: .daily, switchToFocus: true)
                            },
                            onToggleDone: {
                                withAnimation(reduceMotion ? AppSpring.xswap : AppSpring.soft) {
                                    vm.toggleQueueItemDone(item.id)
                                }
                            }
                        )
                        .transition(.asymmetric(
                            insertion: .opacity.combined(with: .move(edge: .top)),
                            removal: .opacity.combined(with: .move(edge: .trailing))
                        ))
                    }
                }
            }
        }
    }

    private func queueFilterPill(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.selection()
            withAnimation(AppSpring.soft) {
                action()
            }
        } label: {
            Text(title)
                .font(.system(size: 12.5, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(isSelected ? .white : palette.textSecondary)
                .padding(.horizontal, 13)
                .padding(.vertical, 8)
                .background(
                    Capsule().fill(isSelected ? palette.accent : palette.cardNeutral)
                )
                .frame(minHeight: 40)
                .contentShape(Rectangle())
        }
        .buttonStyle(SpringPressButtonStyle())
    }
}

// MARK: - Today Queue Row with 3-Beat Animated Strikethrough

private struct TodayQueueRowView: View {
    let item: TodayQueueItem
    let isCurrent: Bool
    let palette: SkyPalette
    let onPlay: () -> Void
    let onToggleDone: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var strikeProgress: CGFloat = 0

    var body: some View {
        HStack(spacing: 12) {
            Button {
                Haptics.light()
                onPlay()
            } label: {
                HStack(spacing: 12) {
                    CategoryIconBadge(
                        categoryKey: item.track.categoryKey,
                        isNight: palette.isNight,
                        size: 44,
                        cornerRadius: 12
                    )
                    .opacity(item.isDone ? 0.5 : 1.0)

                    VStack(alignment: .leading, spacing: 4) {
                        // Animated Strikethrough Sweep (Beat 1)
                        Text(item.track.displayTitle)
                            .font(AppTypography.bodyCard)
                            .foregroundStyle(item.isDone ? palette.textSecondary.opacity(0.65) : palette.textPrimary)
                            .lineLimit(1)
                            .overlay(alignment: .leading) {
                                GeometryReader { geo in
                                    Capsule()
                                        .fill(palette.accent.opacity(0.75))
                                        .frame(width: geo.size.width * strikeProgress, height: 1.8)
                                        .offset(y: geo.size.height * 0.52)
                                }
                                .allowsHitTesting(false)
                            }

                        HStack(spacing: 6) {
                            Text(item.curveLabel)
                                .font(AppTypography.labelMicro)
                                .foregroundStyle(
                                    item.isNew
                                        ? palette.accent
                                        : palette.textSecondary
                                )
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(
                                            item.isNew
                                                ? palette.accentSoft
                                                : (palette.isNight ? Color.white.opacity(0.08) : Color.black.opacity(0.05))
                                        )
                                )

                            Text(formatMMSS(item.track.durationSec))
                                .font(.system(size: 11, weight: .medium))
                                .monospacedDigit()
                                .foregroundStyle(palette.textSecondary)

                            if item.track.isCachedLocally {
                                Image(systemName: "arrow.down.circle.fill")
                                    .font(.system(size: 10))
                                    .foregroundStyle(palette.qualifiedText.opacity(0.8))
                            }
                        }
                    }

                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            UnifiedCheckCircle(
                isChecked: item.isDone,
                accentColor: palette.accent,
                isNight: palette.isNight,
                size: 28,
                onTap: onToggleDone
            )
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: AppRadius.row, style: .continuous)
                .fill(isCurrent ? palette.accentSoft : palette.cardNeutral)
                .overlay(
                    RoundedRectangle(cornerRadius: AppRadius.row, style: .continuous)
                        .strokeBorder(
                            isCurrent ? palette.accent.opacity(0.28) : palette.borderHairline,
                            lineWidth: 1
                        )
                )
        )
        .onAppear {
            strikeProgress = item.isDone ? 1.0 : 0.0
        }
        .onChange(of: item.isDone) { _, newValue in
            if reduceMotion {
                strikeProgress = newValue ? 1.0 : 0.0
            } else if newValue {
                // Beat 1b: staggered strikethrough slightly after checkmark pop
                withAnimation(.easeOut(duration: 0.20).delay(0.06)) {
                    strikeProgress = 1.0
                }
            } else {
                withAnimation(.easeOut(duration: 0.16)) {
                    strikeProgress = 0.0
                }
            }
        }
    }
}
