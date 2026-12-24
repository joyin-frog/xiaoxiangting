import SwiftUI
import XiaoXiangTingCore

public struct TodayView: View {
    @Bindable public var vm: AppViewModel

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showStageSwitcher = false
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
            if vm.hideDoneInQueue && item.isDone { return false }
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

    public var body: some View {
        GeometryReader { outerGeo in
            let topInset = outerGeo.safeAreaInsets.top
            ZStack(alignment: .top) {
                palette.canvas.ignoresSafeArea()

                // Fixed seamless sky gradient fading smoothly into canvas (zero hard cut)
                FixedSkyGradientBackdrop(mood: vm.currentMood, height: topInset + 420)

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 0) {
                        // 1. Scrolling Sky Decorations (clouds/glow/stars) + Overlapping 7-Day Rhythm Bridge Card
                        ZStack(alignment: .bottom) {
                            VStack(spacing: 0) {
                                LivingSkyStage(mood: vm.currentMood, fullScreen: false, showGradient: false) {
                                    heroStageContent
                                        .padding(.horizontal, AppSpacing.pageHorizontal)
                                        .padding(.top, topInset + 8)
                                        .padding(.bottom, 64)
                                }
                                Spacer().frame(height: 86)
                            }

                            weeklyRhythmBridgeCard
                                .padding(.horizontal, AppSpacing.pageHorizontal)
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
                        withAnimation(reduceMotion ? AppSpring.xswap : AppSpring.soft) {
                            vm.handleScrollOffset(offset)
                        }
                    }
                }
                .coordinateSpace(name: "todayScroll")
                .trackAppScrollOffset { offset in
                    withAnimation(reduceMotion ? AppSpring.xswap : AppSpring.soft) {
                        vm.handleScrollOffset(offset)
                    }
                }
                .ignoresSafeArea(edges: .top)

                // Soft status-bar fade so scrolled content dissolves behind clock / Dynamic Island
                StatusBarFadeOverlay(mood: vm.currentMood, topInset: topInset)
            }
        }
        .sheet(isPresented: $showStageSwitcher) {
            StageSwitcherSheet(vm: vm)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 3.6).repeatForever(autoreverses: true)) {
                mascotBreathe = true
            }
            withAnimation(.easeInOut(duration: 1.35).repeatForever(autoreverses: true)) {
                mascotBounce = true
            }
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

    // MARK: - Hero Sky Stage Content

    private var heroStageContent: some View {
        let stage = vm.activeStage
        let stageStyle = stage.themeStyle
        let selDay = vm.selectedDayEntry
        let allDone = !vm.todayQueue.isEmpty && vm.todayQueuePendingCount == 0
        let activeTitle = vm.currentTrack?.displayTitle ?? "开始熏听"

        return VStack(spacing: 16) {
            // Top Floating Pills: Stage Switcher (Left) + Streak Counter (Right)
            HStack(spacing: 8) {
                Button {
                    Haptics.selection()
                    showStageSwitcher = true
                } label: {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(stageStyle.dot)
                            .frame(width: 8, height: 8)
                        Text(stage.name)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(palette.isNight ? Color.white.opacity(0.92) : Color(hex: "#111827"))
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(palette.textSecondary)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .appLiquidGlass(in: Capsule(), interactive: true, isNight: palette.isNight)
                    .shadow(color: palette.shadowColor, radius: 6, y: 2)
                }
                .buttonStyle(SpringPressButtonStyle())

                Spacer()

                Button {
                    Haptics.light()
                    vm.openCalendarStats(initialTab: .calendar)
                } label: {
                    HStack(spacing: 5) {
                        ClayIconImage(AppAsset.streakFire, fallbackSymbol: "flame.fill", fallbackColor: palette.streakText)
                            .frame(width: 16, height: 16)
                        Text("连续 \(vm.streakDays) 天")
                            .font(.system(size: 12, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(palette.streakText)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .appLiquidGlass(in: Capsule(), interactive: true, tint: Color(hex: "#F59E0B", alpha: 0.18), isNight: palette.isNight)
                    .shadow(color: Color(hex: "#F59E0B", alpha: 0.08), radius: 6, y: 2)
                }
                .buttonStyle(SpringPressButtonStyle())
            }

            // Hero Odometer Metric (Left) + Dynamic Mascot (Right)
            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 6) {
                    // Line 1: Pure monumental metric ("41 分钟")
                    Button {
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

                    // Line 2: Balanced metadata + soft translucent qualified micro-pill
                    HStack(spacing: 6) {
                        Text("音频 \(selDay.audioMin)m")
                        Text("·").opacity(0.4)
                        Text("陪读 \(selDay.manualMin)m")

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

                    // Minimalist Play CTA — ONLY shown while NOT playing! (Mini dock owns playing controls)
                    if !vm.isPlaying {
                        Button {
                            Haptics.medium()
                            vm.playTodayQueueNow(switchToFocus: false)
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "play.fill")
                                    .font(.system(size: 11, weight: .bold))
                                Text(allDone ? "自由熏听" : "继续听 · \(activeTitle)")
                                    .font(.system(size: 13, weight: .semibold))
                                    .lineLimit(1)
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 9)
                            .background(
                                Capsule()
                                    .fill(palette.accentGradient)
                                    .shadow(color: palette.accent.opacity(0.28), radius: 12, y: 5)
                            )
                        }
                        .buttonStyle(SpringPressButtonStyle())
                        .padding(.top, 6)
                        .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: .leading)))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .animation(AppSpring.soft, value: vm.isPlaying)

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
    }

    // MARK: - Overlapping 7-Day Slim Two-Tone Stacked Capsule Chart

    private var weeklyRhythmBridgeCard: some View {
        let history = vm.weeklyHistory
        let maxBar = max(45, history.map(\.totalMin).max() ?? 45)
        let selDay = vm.selectedDayEntry

        return VStack(spacing: 12) {
            Button {
                Haptics.light()
                vm.openCalendarStats(initialTab: .calendar)
            } label: {
                HStack(spacing: 10) {
                    Text("本周熏听节奏")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(palette.textPrimary)
                    Spacer()
                    HStack(spacing: 8) {
                        HStack(spacing: 3.5) {
                            Circle().fill(palette.accent).frame(width: 6, height: 6)
                            Text("音频 \(selDay.audioMin)m")
                        }
                        HStack(spacing: 3.5) {
                            Circle().fill(Color(hex: "#F59E0B")).frame(width: 6, height: 6)
                            Text("陪读 \(selDay.manualMin)m")
                        }
                    }
                    .font(.system(size: 11, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(palette.textSecondary)
                }
            }
            .buttonStyle(.plain)

            HStack(spacing: 6) {
                ForEach(Array(history.enumerated()), id: \.element.id) { idx, day in
                    let isSelected = idx == vm.selectedWeekDayIndex && !day.isFuture
                    let totalH: CGFloat = day.totalMin > 0
                        ? max(12, min(52, CGFloat(day.totalMin) / CGFloat(maxBar) * 52))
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
                        VStack(spacing: 7) {
                            // Unified Slim 14pt Two-Tone Capsule Bar (Zero gap — no detached yellow dot!)
                            ZStack(alignment: .bottom) {
                                Capsule()
                                    .fill(palette.isNight ? Color.white.opacity(0.06) : Color(hex: "#F1F5F9"))
                                    .frame(width: 14, height: 58)

                                if !day.isFuture && totalH > 0 {
                                    VStack(spacing: 0) {
                                        if manualH > 0 {
                                            Rectangle()
                                                .fill(
                                                    LinearGradient(
                                                        colors: [Color(hex: "#FBBF24"), Color(hex: "#F59E0B")],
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
                                    .frame(width: 14, height: totalH)
                                    .clipShape(Capsule())
                                    .opacity(isSelected ? 1.0 : 0.62)
                                    .shadow(
                                        color: isSelected ? palette.accent.opacity(0.24) : Color.clear,
                                        radius: isSelected ? 5 : 0,
                                        y: 2
                                    )
                                }
                            }

                            // Day Label + Single Dot ONLY Under Today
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
        let pctNum = min(100, Int((prog.progressRatio * 100).rounded()))
        let filledSegs = min(10, max(prog.totalHours > 0 ? 1 : 0, Int((prog.progressRatio * 10).rounded())))

        let doneCount = vm.todayQueueDoneCount
        let totalCount = max(1, vm.todayQueue.count)
        let taskFrac = vm.todayQueue.isEmpty ? 1.0 : Double(doneCount) / Double(totalCount)
        let taskPct = Int((taskFrac * 100).rounded())
        let allDone = vm.todayQueuePendingCount == 0

        return HStack(spacing: AppSpacing.gridGutter) {
            // Left Card: Stage Route Progress
            Button {
                Haptics.light()
                withAnimation(AppSpring.soft) {
                    vm.selectedTab = .route
                }
            } label: {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        HStack(spacing: 3) {
                            Text("\(stage.name) 路线")
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10, weight: .bold))
                        }
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(palette.accent)
                        Spacer()
                        Text("\(pctNum)%")
                            .font(.system(size: 11, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(palette.accent.opacity(0.85))
                    }

                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(formatHours(prog.totalHours))
                            .font(.system(size: 22, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(palette.textPrimary)
                        Text("/ \(targetH)H")
                            .font(.system(size: 12, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(palette.textSecondary)
                    }

                    // 10-Segment Capsule Progress Bar
                    HStack(spacing: 3) {
                        ForEach(0..<10, id: \.self) { idx in
                            Capsule()
                                .fill(
                                    idx < filledSegs
                                        ? palette.accent
                                        : (palette.isNight ? Color.white.opacity(0.14) : palette.accent.opacity(0.16))
                                )
                                .frame(height: 7)
                        }
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, minHeight: 122, alignment: .leading)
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

            // Right Card: Today's Review Progress Ring
            Button {
                Haptics.medium()
                vm.playTodayQueueNow(switchToFocus: true)
            } label: {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("今日复习")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(palette.qualifiedText)
                        Spacer()
                        Text("\(taskPct)%")
                            .font(.system(size: 11, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(palette.qualifiedText.opacity(0.85))
                    }

                    HStack(spacing: 10) {
                        ZStack {
                            if let start = queueClearBurstStart, !reduceMotion {
                                TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { timeline in
                                    let t = min(1.0, max(0.0, timeline.date.timeIntervalSince(start) / 0.56))
                                    Canvas { ctx, size in
                                        guard t < 1.0 else { return }
                                        let center = CGPoint(x: size.width / 2, y: size.height / 2)
                                        let ease = 1.0 - pow(1.0 - t, 3)
                                        let r = 24.0 + 18.0 * ease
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
                                    .frame(width: 88, height: 88)
                                    .allowsHitTesting(false)
                                }
                            }

                            Circle()
                                .stroke(
                                    palette.isNight ? Color.white.opacity(0.10) : Color(hex: "#16A34A", alpha: 0.16),
                                    lineWidth: 5.5
                                )
                            Circle()
                                .trim(from: 0, to: taskFrac)
                                .stroke(
                                    palette.isNight ? Color(hex: "#34D399") : Color(hex: "#10B981"),
                                    style: StrokeStyle(lineWidth: 5.5, lineCap: .round)
                                )
                                .rotationEffect(.degrees(-90))
                                .animation(reduceMotion ? AppSpring.xswap : AppSpring.settle, value: taskFrac)

                            Text("\(doneCount)/\(vm.todayQueue.count)")
                                .font(.system(size: 11.5, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(palette.textPrimary)
                        }
                        .frame(width: 50, height: 50)
                        .scaleEffect(ringImpactScale)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(allDone ? "已清空" : "剩 \(vm.todayQueuePendingCount) 本")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(palette.textPrimary)
                            Text(allDone ? "可自由听" : "约 \(vm.todayQueueRemainingMinutes)m")
                                .font(.system(size: 11, weight: .medium))
                                .monospacedDigit()
                                .foregroundStyle(palette.textSecondary)
                        }
                        Spacer(minLength: 0)
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, minHeight: 122, alignment: .leading)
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
            // Section Header + Right Select-All Check Circle
            HStack {
                Text("今日熏听队列")
                    .font(AppTypography.sectionTitle)
                    .foregroundStyle(palette.textPrimary)
                Spacer()
                UnifiedCheckCircle(
                    isChecked: allDone,
                    accentColor: palette.accent,
                    isNight: palette.isNight,
                    size: 28,
                    accessibilityLabelText: allDone ? "取消全选" : "全部标为已听"
                ) {
                    vm.toggleAllQueueDone()
                }
            }

            // Unified Filter Row: 全部 / 新学 / 复习 / 隐藏已听
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    queueFilterPill(title: "全部 · \(allCount)", isSelected: vm.todayQueueFilter == .all) {
                        vm.todayQueueFilter = .all
                    }
                    queueFilterPill(title: "新学 · \(newCount)", isSelected: vm.todayQueueFilter == .new) {
                        vm.todayQueueFilter = .new
                    }
                    queueFilterPill(title: "复习 · \(revCount)", isSelected: vm.todayQueueFilter == .review) {
                        vm.todayQueueFilter = .review
                    }

                    Button {
                        Haptics.selection()
                        withAnimation(reduceMotion ? AppSpring.xswap : AppSpring.soft) {
                            vm.hideDoneInQueue.toggle()
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: vm.hideDoneInQueue ? "eye.slash" : "eye")
                                .font(.system(size: 11.5, weight: .semibold))
                            Text("隐藏已听")
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .foregroundStyle(vm.hideDoneInQueue ? palette.accent : palette.textSecondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(
                            Capsule().fill(vm.hideDoneInQueue ? palette.accentSoft : palette.cardNeutral)
                        )
                    }
                    .buttonStyle(SpringPressButtonStyle())
                }
            }

            // Queue Track Rows
            if visibleQueue.isEmpty {
                VStack(spacing: 8) {
                    Text(allDone ? "今日复习队列都听完啦 ✨" : "当前筛选下暂无待听绘本")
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
                .font(.system(size: 12, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(isSelected ? .white : palette.textSecondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(
                    Capsule().fill(isSelected ? palette.accent : palette.cardNeutral)
                )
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
