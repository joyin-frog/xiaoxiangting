import SwiftUI
import UIKit
import XiaoXiangTingCore

// MARK: - CompanionTimerSheet (Launchpad / Manual Log + Full-Screen 60s Sky Dial + Settlement)

public struct CompanionTimerSheet: View {
    public let vm: AppViewModel

    @State private var launcherTab: CompanionLauncherTab = .timer
    @State private var searchQuery: String = ""
    @State private var searchAllStages: Bool = false
    @State private var selectedSeriesId: String? = nil
    @State private var customCategory: CategoryKey = .storybook
    @State private var isUsingCustomInManual: Bool = false
    @State private var manualCustomTitle: String = ""
    @State private var manualPresetMinutes: Int = 25
    @State private var timerUsesCountdown: Bool = false
    @State private var countdownMinutes: Int = 20
    @State private var preSelectedTrackIds: Set<String> = []

    // Settlement state
    @State private var overrideFinishMinutes: Int? = nil
    @State private var finishEnqueueD1: Bool = true
    @State private var finishSearchQuery: String = ""
    @State private var confettiStart: Date? = nil

    // Interactive pull-to-dismiss / pull-to-minimize states
    @State private var launcherDragOffsetY: CGFloat = 0
    @State private var runningDragOffsetY: CGFloat = 0
    @State private var showRunningOptionsSheet: Bool = false
    @State private var showDiscardConfirmAlert: Bool = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var launcherTabNamespace
    @State private var ripplePhase: Bool = false
    @State private var mascotSway: Bool = false

    public init(vm: AppViewModel) {
        self.vm = vm
    }

    private var palette: SkyPalette { vm.palette }

    public var body: some View {
        Group {
            switch vm.companionOverlayMode {
            case .launcher:
                launcherView()
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            case .running:
                runningSkyDialView
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
            case .finish:
                settlementView
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            case .none:
                EmptyView()
            }
        }
        .animation(reduceMotion ? AppSpring.xswap : AppSpring.soft, value: vm.companionOverlayMode)
        .onAppear {
            syncInitialLauncherState()
        }
        .onChange(of: vm.companionOverlayMode) { _, newMode in
            launcherDragOffsetY = 0
            runningDragOffsetY = 0
            if case .launcher(let prefill, let initialTab) = newMode {
                launcherTab = initialTab
                if let prefill {
                    selectedSeriesId = prefill
                    isUsingCustomInManual = false
                } else if selectedSeriesId == nil {
                    selectedSeriesId = vm.visibleSeries(forStage: vm.activeStage.id).first?.id
                }
            } else if case .finish = newMode {
                overrideFinishMinutes = nil
                finishEnqueueD1 = !vm.companionTimer.isCustom
                finishSearchQuery = ""
            }
        }
    }

    private func syncInitialLauncherState() {
        if case .launcher(let prefill, let initialTab) = vm.companionOverlayMode {
            launcherTab = initialTab
            if let prefill {
                selectedSeriesId = prefill
                isUsingCustomInManual = false
            } else {
                selectedSeriesId = vm.visibleSeries(forStage: vm.activeStage.id).first?.id
            }
        }
    }

    // =========================================================================
    // MARK: - STATE 1: One-Screen Launchpad & Manual Log
    // =========================================================================

    private func launcherView() -> some View {
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let dragCorner: CGFloat = launcherDragOffsetY > 0 ? min(36, 18 + launcherDragOffsetY * 0.14) : 0

        return GeometryReader { outerGeo in
            let topInset = outerGeo.safeAreaInsets.top
            let bottomInset = outerGeo.safeAreaInsets.bottom
            let fullHeight = outerGeo.size.height + topInset + bottomInset

            ZStack {
                palette.canvas

                VStack(spacing: 0) {
                    // Top Grabber + Header Bar (supports interactive pull-down to dismiss)
                    VStack(spacing: 8) {
                        Capsule()
                            .fill(palette.textMuted.opacity(0.45))
                            .frame(width: 36, height: 4.5)
                            .padding(.top, topInset + 8)

                    HStack {
                        Button {
                            Haptics.light()
                            vm.companionOverlayMode = nil
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 14.5, weight: .semibold))
                                .foregroundStyle(palette.textSecondary)
                                .frame(width: 40, height: 40)
                                .appLiquidGlass(in: Circle(), interactive: true, isNight: palette.isNight)
                        }
                        .appGlassButtonStyle()
                        .accessibilityLabel("关闭")

                        Spacer()

                        HStack(spacing: 4) {
                            ForEach(CompanionLauncherTab.allCases) { tab in
                                let active = launcherTab == tab
                                Button {
                                    withAnimation(AppSpring.settle) {
                                        launcherTab = tab
                                    }
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: tab == .timer ? "timer" : "square.and.pencil")
                                            .font(.system(size: 13.5, weight: .semibold))
                                        Text(tab.title)
                                            .font(.system(size: 14, weight: .bold))
                                    }
                                    .foregroundStyle(active ? (palette.isNight ? .white : palette.textPrimary) : palette.textSecondary)
                                    .frame(minWidth: 86, minHeight: 36)
                                    .background {
                                        if active {
                                            Capsule()
                                                .fill(palette.isNight ? palette.accent : Color.white)
                                                .shadow(color: palette.isNight ? .clear : Color.black.opacity(0.07), radius: 5, y: 1)
                                                .matchedGeometryEffect(id: "launcherTabPill", in: launcherTabNamespace)
                                        }
                                    }
                                    .contentShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(4)
                        .background(Capsule().fill(palette.cardNeutral))

                        Spacer()

                        Color.clear.frame(width: 40, height: 40)
                    }
                    .padding(.horizontal, AppSpacing.pageHorizontal)
                    .padding(.bottom, 8)
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 10, coordinateSpace: .global)
                        .onChanged { value in
                            guard value.translation.height > 0,
                                  abs(value.translation.height) > abs(value.translation.width) * 1.15 else { return }
                            launcherDragOffsetY = value.translation.height
                        }
                        .onEnded { value in
                            let shouldDismiss = value.translation.height > 84 || value.predictedEndTranslation.height > 150
                            if shouldDismiss && value.translation.height > 0 {
                                Haptics.light()
                                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                                withAnimation(reduceMotion ? AppSpring.xswap : AppSpring.soft) {
                                    vm.companionOverlayMode = nil
                                }
                                launcherDragOffsetY = 0
                            } else {
                                withAnimation(AppSpring.settle) {
                                    launcherDragOffsetY = 0
                                }
                            }
                        }
                )

                // Swipeable Timer <-> Manual Log Pager (arbitrates cleanly with inner horizontal ScrollView)
                TabView(selection: $launcherTab) {
                    ScrollView(showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 18) {
                            timerLaunchpadBody(trimmedQuery: trimmed)
                        }
                        .padding(.horizontal, AppSpacing.pageHorizontal)
                        .padding(.top, 6)
                        .padding(.bottom, 24)
                    }
                    .tag(CompanionLauncherTab.timer)

                    ScrollView(showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 18) {
                            manualLogBody()
                        }
                        .padding(.horizontal, AppSpacing.pageHorizontal)
                        .padding(.top, 6)
                        .padding(.bottom, 24)
                    }
                    .tag(CompanionLauncherTab.manual)
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .animation(AppSpring.settle, value: launcherTab)
                .onChange(of: launcherTab) { _, _ in
                    Haptics.selection()
                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                }

                // Pinned Bottom Area (100% Identical Duration Ruler Card + Primary CTA Capsule across Timer & Manual)
                VStack(spacing: 10) {
                    if launcherTab == .timer {
                        HorizontalDurationRuler(
                            minutes: Binding(
                                get: { timerUsesCountdown ? countdownMinutes : 0 },
                                set: { newVal in
                                    if newVal <= 0 {
                                        timerUsesCountdown = false
                                    } else {
                                        timerUsesCountdown = true
                                        countdownMinutes = newVal
                                    }
                                }
                            ),
                            palette: palette,
                            allowUnlimited: true
                        )
                    } else {
                        HorizontalDurationRuler(
                            minutes: $manualPresetMinutes,
                            palette: palette,
                            allowUnlimited: false
                        )
                    }

                    if launcherTab == .timer {
                        Button {
                            Haptics.medium()
                            startTimerWithSelection()
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "play.fill")
                                    .font(.system(size: 14, weight: .bold))
                                Text(timerPrimaryButtonTitle)
                                    .font(.system(size: 15.5, weight: .bold))
                            }
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 52)
                            .background(
                                Capsule()
                                    .fill(palette.accentGradient)
                                    .shadow(color: palette.accent.opacity(0.28), radius: 14, y: 6)
                            )
                        }
                        .buttonStyle(SpringPressButtonStyle())
                    } else {
                        Button {
                            Haptics.medium()
                            commitManualLog()
                        } label: {
                            Text("确认补录 +\(manualPresetMinutes) 分钟\(preSelectedTrackIds.isEmpty || isUsingCustomInManual ? "" : " · \(preSelectedTrackIds.count) 本入明日")")
                                .font(.system(size: 15.5, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: 52)
                                .background(
                                    Capsule()
                                        .fill(palette.accentGradient)
                                        .shadow(color: palette.accent.opacity(0.28), radius: 14, y: 6)
                                )
                        }
                        .buttonStyle(SpringPressButtonStyle())
                    }
                }
                .animation(AppSpring.soft, value: launcherTab)
                .padding(.horizontal, AppSpacing.pageHorizontal)
                .padding(.top, 10)
                .padding(.bottom, bottomInset + 14)
                .background(
                    LinearGradient(
                        colors: [palette.canvas.opacity(0), palette.canvas.opacity(0.94), palette.canvas],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            }
            }
            .frame(width: outerGeo.size.width, height: fullHeight)
            .clipShape(RoundedRectangle(cornerRadius: dragCorner, style: .continuous))
            .shadow(color: Color.black.opacity(launcherDragOffsetY > 0 ? 0.14 : 0), radius: 22, y: -4)
            .offset(y: -topInset + max(0, launcherDragOffsetY))
        }
    }

    // MARK: - Timer Launchpad Body

    @ViewBuilder
    private func timerLaunchpadBody(trimmedQuery: String) -> some View {
        // Search + Scope (当前 / 全部)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(palette.accent)
                TextField(
                    searchAllStages ? "搜全部阶段或输入任意库外绘本/动画..." : "搜 \(vm.activeStage.name) 或输入任意库外绘本/动画...",
                    text: $searchQuery
                )
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(palette.textPrimary)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

                if !searchQuery.isEmpty {
                    Button {
                        searchQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(palette.textMuted)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: AppRadius.strip, style: .continuous)
                    .fill(palette.cardNeutral)
                    .overlay(
                        RoundedRectangle(cornerRadius: AppRadius.strip, style: .continuous)
                            .strokeBorder(palette.borderHairline, lineWidth: 1)
                    )
            )

            // Scope Pills (Always visible on left, matching Manual Log & Route)
            HStack(spacing: 8) {
                scopePill(title: "当前", active: !searchAllStages) { searchAllStages = false }
                scopePill(title: "全部", active: searchAllStages) { searchAllStages = true }
                Spacer()
                if !trimmedQuery.isEmpty {
                    Text("\(timerFilteredSeries(trimmedQuery: trimmedQuery).count) 个匹配")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(palette.textSecondary)
                }
            }
        }

        // 2-Column Series Grid (Mirrors Manual Log layout: recommended first + all visible series)
        let seriesList = timerFilteredSeries(trimmedQuery: trimmedQuery)
        let recMap = Dictionary(uniqueKeysWithValues: vm.recommendedCompanionItems.compactMap { item -> (String, String)? in
            guard let sid = item.seriesId else { return nil }
            return (sid, item.subtitle)
        })
        if !seriesList.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text(trimmedQuery.isEmpty ? "选择系列" : "匹配系列")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(palette.textPrimary)

                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), spacing: AppSpacing.gridGutter),
                        GridItem(.flexible(), spacing: AppSpacing.gridGutter)
                    ],
                    spacing: 10
                ) {
                    ForEach(seriesList) { ser in
                        let cat = ser.categoryKey
                        let hrs = vm.seriesHours(for: ser.id).totalHours
                        let resolvedStage = vm.roadmap.stageForSeries(id: ser.id)?.id ?? vm.activeStage.id
                        let badgeText = recMap[ser.id] ?? cat.displayName
                        let isSelected = selectedSeriesId == ser.id

                        Button {
                            Haptics.medium()
                            selectedSeriesId = ser.id
                            preSelectedTrackIds.removeAll()
                            vm.startCompanionTimer(
                                seriesId: ser.id,
                                customTitle: nil,
                                categoryKey: cat,
                                stageId: resolvedStage,
                                countdownMinutes: timerUsesCountdown ? countdownMinutes : nil
                            )
                        } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(alignment: .top) {
                                    ClayIconImage(cat.assetName, fallbackSymbol: cat.fallbackSymbol, fallbackColor: cat.accentColor(isNight: palette.isNight))
                                        .frame(width: 30, height: 30)
                                    Spacer()
                                    Text(badgeText)
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundStyle(cat.accentColor(isNight: palette.isNight))
                                        .lineLimit(1)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2.5)
                                        .background(
                                            Capsule()
                                                .fill(palette.isNight ? Color.black.opacity(0.25) : Color.white.opacity(0.86))
                                        )
                                }

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(ser.name)
                                        .font(.system(size: 13.5, weight: .bold))
                                        .foregroundStyle(palette.textPrimary)
                                        .lineLimit(1)
                                    Text("累计 \(formatHours(hrs))H")
                                        .font(.system(size: 11, weight: .medium))
                                        .monospacedDigit()
                                        .foregroundStyle(palette.textSecondary)
                                        .lineLimit(1)
                                }
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, minHeight: 92, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                                    .fill(cat.tileColor(isNight: palette.isNight))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                                            .strokeBorder(
                                                isSelected
                                                    ? palette.accent
                                                    : (palette.isNight ? Color.white.opacity(0.08) : Color.white.opacity(0.85)),
                                                lineWidth: isSelected ? 1.8 : 1
                                            )
                                    )
                            )
                        }
                        .buttonStyle(SpringPressButtonStyle(pressedScale: 0.96))
                    }
                }
            }
        }

        // Only show matching tracks when actively searching (no cluttered default track list!)
        if !trimmedQuery.isEmpty {
            let matchingTracks = searchTracks(query: trimmedQuery)
            if !matchingTracks.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("匹配单集")
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundStyle(palette.textPrimary)

                    ForEach(matchingTracks.prefix(4)) { track in
                        let picked = preSelectedTrackIds.contains(track.id)
                        Button {
                            Haptics.light()
                            selectedSeriesId = track.seriesId
                            if picked {
                                preSelectedTrackIds.remove(track.id)
                            } else {
                                preSelectedTrackIds.insert(track.id)
                            }
                        } label: {
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(track.displayTitle)
                                        .font(AppTypography.bodyCard)
                                        .foregroundStyle(palette.textPrimary)
                                        .lineLimit(1)
                                    Text("\(vm.seriesName(for: track.seriesId)) · \(formatMMSS(track.durationSec))")
                                        .font(AppTypography.bodyMeta)
                                        .foregroundStyle(palette.textSecondary)
                                }
                                Spacer()
                                Text(picked ? "✓ 已选" : "+ 关联")
                                    .font(.system(size: 11.5, weight: .bold))
                                    .foregroundStyle(picked ? .white : palette.accent)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Capsule().fill(picked ? palette.accent : palette.accentSoft))
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 11)
                            .background(
                                RoundedRectangle(cornerRadius: AppRadius.row, style: .continuous)
                                    .fill(picked ? palette.accentSoft.opacity(0.65) : palette.cardNeutral)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        // Secondary out-of-library fallback card placed BELOW matches (or primary when no match)
        if !trimmedQuery.isEmpty {
            outOfLibraryCustomCard(
                customTitle: trimmedQuery,
                isTimerMode: true,
                isSecondary: !seriesList.isEmpty
            )
        }
    }

    private func timerFilteredSeries(trimmedQuery: String) -> [RoadmapSeries] {
        manualFilteredSeries(trimmedQuery: trimmedQuery)
    }

    // MARK: - Manual Log Body (Clean 2-Zone Layout aligned with Timer Launchpad; Duration Ruler pinned at bottom)

    @ViewBuilder
    private func manualLogBody() -> some View {
        let trimmed = manualCustomTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let filteredSeries = manualFilteredSeries(trimmedQuery: trimmed)

        // 1. Unified Search + Scope (directly above the series grid)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(palette.accent)

                TextField(
                    searchAllStages ? "搜全部阶段或输入任意库外绘本/动画..." : "搜 \(vm.activeStage.name) 或输入任意库外绘本/动画...",
                    text: $manualCustomTitle
                )
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(palette.textPrimary)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .onChange(of: manualCustomTitle) { _, newValue in
                    let q = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                    if q.isEmpty {
                        isUsingCustomInManual = false
                    } else if manualFilteredSeries(trimmedQuery: q).isEmpty {
                        isUsingCustomInManual = true
                    } else {
                        isUsingCustomInManual = false
                    }
                }

                if !manualCustomTitle.isEmpty {
                    Button {
                        manualCustomTitle = ""
                        isUsingCustomInManual = false
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(palette.textMuted)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: AppRadius.strip, style: .continuous)
                    .fill(palette.cardNeutral)
                    .overlay(
                        RoundedRectangle(cornerRadius: AppRadius.strip, style: .continuous)
                            .strokeBorder(palette.borderHairline, lineWidth: 1)
                    )
            )

            // Scope Pills (Left-aligned, directly above the grid)
            HStack(spacing: 8) {
                scopePill(title: "当前", active: !searchAllStages) { searchAllStages = false }
                scopePill(title: "全部", active: searchAllStages) { searchAllStages = true }
                Spacer()
                if !trimmed.isEmpty {
                    Text("\(filteredSeries.count) 个匹配")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(palette.textSecondary)
                }
            }
        }

        // 2. 2-Column Semantic Series Grid (matches Timer Launchpad visual system!)
        if !filteredSeries.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text(trimmed.isEmpty ? "选择系列" : "匹配系列")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(palette.textPrimary)

                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), spacing: AppSpacing.gridGutter),
                        GridItem(.flexible(), spacing: AppSpacing.gridGutter)
                    ],
                    spacing: 10
                ) {
                    ForEach(filteredSeries) { ser in
                        let cat = ser.categoryKey
                        let active = !isUsingCustomInManual && selectedSeriesId == ser.id
                        let hrs = vm.seriesHours(for: ser.id).totalHours

                        Button {
                            Haptics.selection()
                            if selectedSeriesId != ser.id {
                                preSelectedTrackIds.removeAll()
                            }
                            selectedSeriesId = ser.id
                            isUsingCustomInManual = false
                        } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(alignment: .top) {
                                    ClayIconImage(cat.assetName, fallbackSymbol: cat.fallbackSymbol, fallbackColor: cat.accentColor(isNight: palette.isNight))
                                        .frame(width: 30, height: 30)
                                    Spacer()
                                    if active {
                                        Image(systemName: "checkmark.circle.fill")
                                            .font(.system(size: 16, weight: .bold))
                                            .foregroundStyle(palette.accent)
                                    } else {
                                        Text(cat.displayName)
                                            .font(.system(size: 10, weight: .bold))
                                            .foregroundStyle(cat.accentColor(isNight: palette.isNight))
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 2.5)
                                            .background(
                                                Capsule()
                                                    .fill(palette.isNight ? Color.black.opacity(0.25) : Color.white.opacity(0.86))
                                            )
                                    }
                                }

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(ser.name)
                                        .font(.system(size: 13.5, weight: .bold))
                                        .foregroundStyle(palette.textPrimary)
                                        .lineLimit(1)
                                    Text("累计 \(formatHours(hrs))H")
                                        .font(.system(size: 11, weight: .medium))
                                        .monospacedDigit()
                                        .foregroundStyle(palette.textSecondary)
                                        .lineLimit(1)
                                }
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, minHeight: 92, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                                    .fill(cat.tileColor(isNight: palette.isNight))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                                            .strokeBorder(
                                                active
                                                    ? palette.accent
                                                    : (palette.isNight ? Color.white.opacity(0.08) : Color.white.opacity(0.85)),
                                                lineWidth: active ? 1.8 : 1
                                            )
                                    )
                            )
                        }
                        .buttonStyle(SpringPressButtonStyle(pressedScale: 0.96))
                    }
                }
            }
        }

        // 3. Secondary out-of-library fallback card placed BELOW matches
        if !trimmed.isEmpty {
            outOfLibraryCustomCard(
                customTitle: trimmed,
                isTimerMode: false,
                isSecondary: !filteredSeries.isEmpty,
                isSelectedInManual: isUsingCustomInManual,
                onSelectInManual: {
                    Haptics.selection()
                    isUsingCustomInManual = true
                }
            )
        }

        // 4. Optional book association chips
        if !isUsingCustomInManual, let sid = selectedSeriesId {
            let candidates = candidateTracks(forSeries: sid)
            if !candidates.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("关联单集")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(palette.textPrimary)

                    FlowChipWrap(items: Array(candidates.prefix(5))) { track in
                        let picked = preSelectedTrackIds.contains(track.id)
                        Button {
                            Haptics.light()
                            if picked { preSelectedTrackIds.remove(track.id) }
                            else { preSelectedTrackIds.insert(track.id) }
                        } label: {
                            HStack(spacing: 4) {
                                Text(picked ? "✓" : "+")
                                Text(track.displayTitle)
                                    .lineLimit(1)
                            }
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(picked ? .white : palette.textSecondary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(Capsule().fill(picked ? palette.accent : palette.cardNeutral))
                        }
                        .buttonStyle(SpringPressButtonStyle())
                    }
                }
            }
        }
    }

    private func manualFilteredSeries(trimmedQuery: String) -> [RoadmapSeries] {
        let basePool: [RoadmapSeries] = searchAllStages
            ? vm.orderedStages.flatMap { vm.visibleSeries(forStage: $0.id) }
            : vm.visibleSeries(forStage: vm.activeStage.id)

        guard !trimmedQuery.isEmpty else {
            let recIds = vm.recommendedCompanionItems.compactMap(\.seriesId)
            let recSet = Set(recIds)
            let prioritized = recIds.compactMap { id in basePool.first(where: { $0.id == id }) }
            let rest = basePool.filter { !recSet.contains($0.id) }
            return prioritized + rest
        }

        let q = trimmedQuery.lowercased()
        return basePool.filter { ser in
            let stageName = vm.roadmap.stageForSeries(id: ser.id)?.name ?? ""
            return "\(ser.name) \(ser.categoryLabel) \(stageName)".lowercased().contains(q)
        }
    }

    private func outOfLibraryCustomCard(
        customTitle: String,
        isTimerMode: Bool,
        isSecondary: Bool = false,
        isSelectedInManual: Bool = false,
        onSelectInManual: (() -> Void)? = nil
    ) -> some View {
        let customCategories: [(CategoryKey, String)] = [
            (.storybook, "绘本"),
            (.animation, "动画"),
            (.app, "APP")
        ]
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "plus.circle")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(palette.textSecondary)
                    Text("库外 · \(customTitle)")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(1)
                }

                Spacer()

                if isTimerMode {
                    Button {
                        Haptics.medium()
                        vm.startCompanionTimer(
                            seriesId: nil,
                            customTitle: customTitle,
                            categoryKey: customCategory,
                            stageId: vm.activeStage.id,
                            countdownMinutes: timerUsesCountdown ? countdownMinutes : nil
                        )
                    } label: {
                        Text("按库外计时")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(isSecondary ? palette.accent : .white)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(
                                Capsule().fill(isSecondary ? palette.accentSoft : palette.accent)
                            )
                    }
                    .buttonStyle(SpringPressButtonStyle())
                } else if let onSelectInManual {
                    Button(action: onSelectInManual) {
                        Text(isSelectedInManual ? "✓ 已选" : "按库外补录")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(isSelectedInManual ? .white : palette.accent)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(
                                Capsule().fill(isSelectedInManual ? palette.accent : palette.accentSoft)
                            )
                    }
                    .buttonStyle(SpringPressButtonStyle())
                }
            }

            HStack(spacing: 8) {
                ForEach(customCategories, id: \.0) { cat, label in
                    let active = customCategory == cat
                    Button {
                        Haptics.selection()
                        customCategory = cat
                        onSelectInManual?()
                    } label: {
                        Text(label)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(active ? .white : palette.textSecondary)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 5)
                            .background(
                                Capsule().fill(active ? palette.accent : (palette.isNight ? Color.white.opacity(0.08) : Color.white))
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                .fill(palette.cardNeutral)
                .overlay(
                    RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                        .strokeBorder(
                            (isSelectedInManual || !isSecondary)
                                ? palette.accent.opacity(0.45)
                                : palette.borderHairline,
                            lineWidth: isSelectedInManual ? 1.5 : 1
                        )
                )
        )
    }

    // =========================================================================
    // MARK: - STATE 2: Warm Mascot Focus Stage (Reading Elephant + Big Digits + Progress Bar)
    // =========================================================================

    private var runningSkyDialView: some View {
        let isRunning = vm.companionTimer.isRunning
        let isCountdown = vm.companionTimer.isCountdown
        let trayTracks = vm.companionTimer.selectedSeriesId.map { candidateTracks(forSeries: $0) } ?? []

        return TimelineView(.animation(minimumInterval: 0.5, paused: !isRunning)) { timeline in
            let elapsed = vm.companionTimer.elapsedSeconds(at: timeline.date)
            let displaySeconds = isCountdown
                ? vm.companionTimer.remainingSeconds(at: timeline.date)
                : elapsed
            let progressFrac: Double = {
                if isCountdown {
                    return vm.companionTimer.countdownProgress(at: timeline.date)
                }
                let secInMin = elapsed % 60
                return (secInMin == 0 && elapsed > 0) ? 1.0 : (Double(secInMin) / 60.0)
            }()
            let isMinuteWrapReset = !isCountdown && ((elapsed % 60 == 1 && elapsed > 1) || elapsed == 0)

            let dragCorner: CGFloat = runningDragOffsetY > 0 ? min(36, 18 + runningDragOffsetY * 0.14) : 0

            GeometryReader { outerGeo in
                let topInset = outerGeo.safeAreaInsets.top
                let bottomInset = outerGeo.safeAreaInsets.bottom
                let fullHeight = outerGeo.size.height + topInset + bottomInset

                LivingSkyStage(mood: vm.currentMood, fullScreen: true) {
                    VStack(spacing: 0) {
                        // Top Bar: Symmetrical Collapse (Left) + Centered Title Pill + More ··· (Right)
                        ZStack {
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(isRunning ? palette.accent : Color(hex: "#94A3B8"))
                                    .frame(width: 7, height: 7)
                                Text(vm.companionTimer.title.isEmpty ? "自由阅读" : vm.companionTimer.title)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(palette.textPrimary)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 13)
                            .padding(.vertical, 8)
                            .appLiquidGlass(in: Capsule(), isNight: palette.isNight)
                            .padding(.horizontal, 52)

                            HStack {
                                Button {
                                    Haptics.light()
                                    vm.minimizeCompanionTimer()
                                } label: {
                                    Image(systemName: "chevron.down")
                                        .font(.system(size: 14.5, weight: .semibold))
                                        .foregroundStyle(palette.isNight ? Color.white.opacity(0.92) : Color(hex: "#475569"))
                                        .frame(width: 40, height: 40)
                                        .appLiquidGlass(in: Circle(), interactive: true, isNight: palette.isNight)
                                }
                                .appGlassButtonStyle()
                                .accessibilityLabel("收起计时")

                                Spacer()

                                Button {
                                    Haptics.light()
                                    showRunningOptionsSheet = true
                                } label: {
                                    ZStack(alignment: .topTrailing) {
                                        Image(systemName: "ellipsis")
                                            .font(.system(size: 15, weight: .bold))
                                            .foregroundStyle(palette.textSecondary)
                                            .frame(width: 40, height: 40)

                                        if vm.isTimerKeepScreenAwake {
                                            Circle()
                                                .fill(palette.accent)
                                                .frame(width: 7, height: 7)
                                                .offset(x: -7, y: 7)
                                        }
                                    }
                                    .frame(width: 40, height: 40)
                                    .appLiquidGlass(in: Circle(), interactive: true, isNight: palette.isNight)
                                }
                                .appGlassButtonStyle()
                                .accessibilityLabel("更多选项")
                            }
                        }
                        .frame(minHeight: 44)
                        .padding(.horizontal, AppSpacing.pageHorizontal)
                        .padding(.top, topInset + 10)

                        Spacer(minLength: 12)

                        // Center Reading Elephant Mascot Stage (Warm & Playful)
                        ZStack {
                            Circle()
                                .fill(
                                    RadialGradient(
                                        colors: palette.isNight
                                            ? [Color(hex: "#FDE09B", alpha: 0.22), Color(hex: "#3B82F6", alpha: 0.22), .clear]
                                            : (palette.isAfternoon
                                                ? [Color(hex: "#FDBA74", alpha: 0.48), Color(hex: "#FED7AA", alpha: 0.24), .clear]
                                                : [Color(hex: "#93C5FD", alpha: 0.60), Color(hex: "#BFDBFE", alpha: 0.26), .clear]),
                                        center: .center,
                                        startRadius: 12,
                                        endRadius: 126
                                    )
                                )
                                .frame(width: 248, height: 248)
                                .blur(radius: 18)
                                .scaleEffect(reduceMotion ? 1.0 : (ripplePhase ? (isRunning ? 1.08 : 1.02) : 0.96))

                            if isRunning && !reduceMotion {
                                Text("✦")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundStyle(palette.isNight ? Color(hex: "#FDE68A") : palette.accent.opacity(0.75))
                                    .offset(x: 82, y: mascotSway ? -74 : -58)
                                    .opacity(mascotSway ? 0.85 : 0.25)

                                Text("✦")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(palette.isNight ? Color(hex: "#93C5FD") : palette.accent.opacity(0.60))
                                    .offset(x: -78, y: mascotSway ? -44 : -60)
                                    .opacity(mascotSway ? 0.28 : 0.80)
                            }

                            ClayIconImage(AppAsset.mascotReading, fallbackSymbol: "book.fill", fallbackColor: palette.accent)
                                .frame(width: 204, height: 204)
                                .shadow(color: palette.accent.opacity(0.20), radius: 18, y: 12)
                                .offset(y: reduceMotion ? 0 : (isRunning ? (mascotSway ? -6 : 1) : 0))
                                .rotationEffect(.degrees(reduceMotion || !isRunning ? 0 : (mascotSway ? -1.4 : 1.4)))
                        }
                        .frame(height: 230)

                        // Monumental Digits + Minimal Linear Progress Bar (Zero redundant status copy)
                        VStack(spacing: 16) {
                            Text(formatMMSS(displaySeconds))
                                .font(.system(size: 66, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(palette.textPrimary)
                                .opacity(isRunning ? 1.0 : 0.62)
                                .contentTransition(.numericText())
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)

                            // Clean Horizontal Progress Bar with Accent End Dot (Reference Video Style)
                            GeometryReader { geo in
                                let trackW = max(1, geo.size.width)
                                let fillW = max(8, trackW * progressFrac)
                                ZStack(alignment: .leading) {
                                    Capsule()
                                        .fill(palette.isNight ? Color.white.opacity(0.12) : palette.accent.opacity(0.14))
                                        .frame(height: 6)

                                    Capsule()
                                        .fill(palette.accentGradient)
                                        .frame(width: fillW, height: 6)
                                        .animation((reduceMotion || isMinuteWrapReset) ? .none : .easeOut(duration: 0.45), value: progressFrac)

                                    Circle()
                                        .fill(palette.accent)
                                        .frame(width: 11, height: 11)
                                        .shadow(color: palette.accent.opacity(0.35), radius: 4, y: 1)
                                        .offset(x: min(trackW - 11, max(0, fillW - 6)))
                                        .animation((reduceMotion || isMinuteWrapReset) ? .none : .easeOut(duration: 0.45), value: progressFrac)
                                }
                                .frame(maxHeight: .infinity)
                            }
                            .frame(height: 14)
                            .padding(.horizontal, 36)
                        }
                        .padding(.top, 4)

                        // Optional Compact "顺手勾已读" Tray
                        if !trayTracks.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text("顺手勾已读")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(palette.textSecondary)
                                    Spacer()
                                    Text("已勾 \(vm.companionTimer.checkedTrackIds.count) 本")
                                        .font(.system(size: 11.5, weight: .bold))
                                        .monospacedDigit()
                                        .foregroundStyle(palette.accent)
                                }

                                FlowChipWrap(items: Array(trayTracks.prefix(5))) { track in
                                    let picked = vm.companionTimer.checkedTrackIds.contains(track.id)
                                    Button {
                                        Haptics.light()
                                        vm.toggleTimerCheckedTrack(track.id)
                                    } label: {
                                        HStack(spacing: 4) {
                                            Text(picked ? "✓" : "+")
                                            Text(track.displayTitle)
                                                .lineLimit(1)
                                        }
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(picked ? .white : palette.textPrimary)
                                        .padding(.horizontal, 11)
                                        .padding(.vertical, 6)
                                        .background(
                                            Capsule()
                                                .fill(picked ? palette.accent : (palette.isNight ? Color.white.opacity(0.10) : Color.white.opacity(0.88)))
                                        )
                                    }
                                    .buttonStyle(SpringPressButtonStyle())
                                }
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            .background(
                                RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                                    .fill(palette.isNight ? Color.white.opacity(0.07) : Color.white.opacity(0.72))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                                            .strokeBorder(palette.isNight ? Color.white.opacity(0.10) : Color.white.opacity(0.90), lineWidth: 1)
                                    )
                            )
                            .padding(.horizontal, AppSpacing.pageHorizontal)
                            .padding(.top, 18)
                        }

                        Spacer(minLength: 16)

                        // Bottom Controls (Reference Video Style: Prominent Pause/Resume + End & Settle)
                        HStack(spacing: 12) {
                            Button {
                                Haptics.light()
                                vm.toggleCompanionTimerPause()
                            } label: {
                                HStack(spacing: 7) {
                                    Image(systemName: isRunning ? "pause.fill" : "play.fill")
                                        .font(.system(size: 14.5, weight: .bold))
                                        .contentTransition(.symbolEffect(.replace))
                                    Text(isRunning ? "暂停" : "继续")
                                        .font(.system(size: 15.5, weight: .bold))
                                }
                                .foregroundStyle(palette.isNight ? Color(hex: "#0D1426") : .white)
                                .frame(maxWidth: .infinity)
                                .frame(height: 54)
                                .background(
                                    Capsule()
                                        .fill(palette.isNight ? Color.white : Color(hex: "#18181B"))
                                        .shadow(color: Color.black.opacity(palette.isNight ? 0.20 : 0.16), radius: 12, y: 5)
                                )
                            }
                            .buttonStyle(SpringPressButtonStyle())

                            Button {
                                Haptics.medium()
                                vm.openCompanionTimerFinish()
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 14.5, weight: .bold))
                                    Text("完成")
                                        .font(.system(size: 15.5, weight: .bold))
                                }
                                .foregroundStyle(.white)
                                .padding(.horizontal, 26)
                                .frame(height: 54)
                                .background(
                                    Capsule()
                                        .fill(palette.accentGradient)
                                        .shadow(color: palette.accent.opacity(0.28), radius: 12, y: 5)
                                )
                            }
                            .buttonStyle(SpringPressButtonStyle())
                        }
                        .padding(.horizontal, AppSpacing.pageHorizontal)
                        .padding(.bottom, bottomInset + 22)
                    }
                }
                .frame(width: outerGeo.size.width, height: fullHeight)
                .background(palette.canvas)
                .clipShape(RoundedRectangle(cornerRadius: dragCorner, style: .continuous))
                .shadow(color: Color.black.opacity(runningDragOffsetY > 0 ? 0.16 : 0), radius: 24, y: -4)
                .scaleEffect(1.0 - min(1.0, max(0.0, runningDragOffsetY / 260.0)) * 0.04, anchor: .bottom)
                .offset(y: -topInset + max(0, runningDragOffsetY))
            }
            .gesture(
                DragGesture(minimumDistance: 14, coordinateSpace: .global)
                    .onChanged { value in
                        guard value.translation.height > 0,
                              abs(value.translation.height) > abs(value.translation.width) * 1.2 else { return }
                        runningDragOffsetY = value.translation.height
                    }
                    .onEnded { value in
                        let shouldMinimize = value.translation.height > 90 || value.predictedEndTranslation.height > 170
                        if shouldMinimize && value.translation.height > 0 {
                            Haptics.light()
                            withAnimation(reduceMotion ? AppSpring.xswap : AppSpring.soft) {
                                vm.minimizeCompanionTimer()
                            }
                            runningDragOffsetY = 0
                        } else {
                            withAnimation(AppSpring.settle) {
                                runningDragOffsetY = 0
                            }
                        }
                    }
            )
            .onAppear { syncRippleAnimation() }
            .onChange(of: vm.companionTimer.isRunning) { _, _ in syncRippleAnimation() }
            .onChange(of: reduceMotion) { _, _ in syncRippleAnimation() }
            .sheet(isPresented: $showRunningOptionsSheet) {
                runningTimerOptionsSheet
                    .presentationDetents([.height(216)])
                    .presentationCornerRadius(28)
                    .presentationDragIndicator(.visible)
            }
            .alert("放弃本次计时？", isPresented: $showDiscardConfirmAlert) {
                Button("继续计时", role: .cancel) {}
                Button("放弃", role: .destructive) {
                    Haptics.medium()
                    vm.discardCompanionTimer()
                }
            } message: {
                Text("本次计时不会被记录。")
            }
        }
    }

    private var runningTimerOptionsSheet: some View {
        NavigationStack {
            VStack(spacing: 12) {
                Toggle(isOn: Binding(
                    get: { vm.isTimerKeepScreenAwake },
                    set: {
                        Haptics.selection()
                        vm.isTimerKeepScreenAwake = $0
                    }
                )) {
                    HStack(spacing: 10) {
                        Image(systemName: "sun.max")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(palette.textSecondary)
                            .frame(width: 22)
                        Text("屏幕常亮")
                            .font(AppTypography.bodyCard)
                            .foregroundStyle(palette.textPrimary)
                    }
                }
                .tint(palette.accent)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(
                    RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                        .fill(palette.cardNeutral)
                )

                Button {
                    Haptics.light()
                    showRunningOptionsSheet = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                        showDiscardConfirmAlert = true
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "trash")
                            .font(.system(size: 14, weight: .semibold))
                        Text("放弃本次计时")
                            .font(.system(size: 15, weight: .semibold))
                    }
                    .foregroundStyle(palette.destructive)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(
                        RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                            .fill(palette.destructive.opacity(palette.isNight ? 0.14 : 0.08))
                    )
                }
                .buttonStyle(SpringPressButtonStyle())
            }
            .padding(.horizontal, AppSpacing.pageHorizontal)
            .padding(.top, 6)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle("计时选项")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Haptics.light()
                        showRunningOptionsSheet = false
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .tint(palette.textSecondary)
                    .accessibilityLabel("关闭")
                }
            }
        }
    }

    private func syncRippleAnimation() {
        if !reduceMotion {
            ripplePhase = false
            withAnimation(.easeInOut(duration: 3.2).repeatForever(autoreverses: true)) {
                ripplePhase = true
            }
        } else {
            ripplePhase = false
        }
        if vm.companionTimer.isRunning && !reduceMotion {
            mascotSway = false
            withAnimation(.easeInOut(duration: 1.65).repeatForever(autoreverses: true)) {
                mascotSway = true
            }
        } else {
            withAnimation(.easeOut(duration: 0.2)) {
                mascotSway = false
            }
        }
    }

    private var timerPrimaryButtonTitle: String {
        if timerUsesCountdown {
            return preSelectedTrackIds.isEmpty
                ? "开始 \(countdownMinutes) 分钟倒计时"
                : "开始 \(countdownMinutes)m 倒计时（\(preSelectedTrackIds.count) 本）"
        }
        return preSelectedTrackIds.isEmpty
            ? "开始计时"
            : "开始计时（已关联 \(preSelectedTrackIds.count) 本）"
    }

    private func timerDurationChip(title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.selection()
            withAnimation(AppSpring.settle) { action() }
        } label: {
            Text(title)
                .font(.system(size: 12.5, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(active ? .white : palette.textSecondary)
                .frame(maxWidth: .infinity)
                .frame(height: 34)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(active ? palette.accent : Color.clear)
                )
        }
        .buttonStyle(.plain)
    }

    // =========================================================================
    // MARK: - STATE 3: Companion Settlement Screen
    // =========================================================================

    private var settlementView: some View {
        let elapsed = vm.companionTimer.elapsedSeconds(at: Date())
        let computedMin = max(1, Int((Double(elapsed) / 60.0).rounded()))
        let displayMin = overrideFinishMinutes ?? computedMin
        let stageId = vm.companionTimer.selectedStageId
        let stageName = vm.stage(id: stageId)?.name ?? vm.activeStage.name
        let stageStats = vm.stageProgress(for: stageId)
        let targetHours = vm.targetHours(for: stageId)
        let previewHours = stageStats.totalHours + Double(displayMin) / 60.0

        let candidateList: [TrackRecord] = {
            let q = finishSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !q.isEmpty {
                return Array(vm.tracks.filter { !$0.isMissing && "\($0.displayTitle) \(vm.seriesName(for: $0.seriesId))".lowercased().contains(q) }.prefix(8))
            }
            if let sid = vm.companionTimer.selectedSeriesId {
                return Array(candidateTracks(forSeries: sid).prefix(6))
            }
            return []
        }()

        return ZStack {
            palette.canvas.ignoresSafeArea()

            VStack(spacing: 0) {
                // Top Bar (Native Icon-Only Back & Discard)
                HStack {
                    Button {
                        Haptics.light()
                        vm.companionOverlayMode = .running
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(palette.textSecondary)
                            .frame(width: 40, height: 40)
                            .appLiquidGlass(in: Circle(), interactive: true, isNight: palette.isNight)
                    }
                    .appGlassButtonStyle()
                    .accessibilityLabel("返回计时")

                    Spacer()

                    Text("阅读结算")
                        .font(.system(size: 15.5, weight: .bold))
                        .foregroundStyle(palette.textPrimary)

                    Spacer()

                    HoldToDiscardButton(
                        requiresHold: elapsed >= 60,
                        isNight: palette.isNight,
                        holdDuration: 0.8,
                        label: "放弃",
                        iconName: "trash",
                        onDiscard: { vm.discardCompanionTimer() },
                        onShortTapHint: nil
                    )
                }
                .padding(.horizontal, AppSpacing.pageHorizontal)
                .padding(.top, 14)
                .padding(.bottom, 10)

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 18) {
                        // Hero Celebration Stage (Celebrate Elephant + Confetti Easter Egg!)
                        VStack(spacing: 14) {
                            ZStack {
                                if let start = confettiStart, !reduceMotion {
                                    TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { timeline in
                                        let t = min(1.0, max(0.0, timeline.date.timeIntervalSince(start) / 1.4))
                                        Canvas { ctx, size in
                                            guard t < 1.0 else { return }
                                            let cx = size.width / 2
                                            let cy = size.height * 0.45
                                            let colors: [Color] = [
                                                Color(hex: "#F59E0B"),
                                                Color(hex: "#10B981"),
                                                Color(hex: "#3B82F6"),
                                                Color(hex: "#EC4899"),
                                                Color(hex: "#8B5CF6")
                                            ]
                                            ctx.opacity = max(0, 1.0 - pow(t, 2.2))
                                            for i in 0..<22 {
                                                let angle = Double(i) * (2.0 * .pi / 22.0) + 0.15
                                                let speed = 58.0 + Double((i * 19) % 52)
                                                let ease = 1.0 - pow(1.0 - t, 2.5)
                                                let px = cx + CGFloat(cos(angle) * speed * ease)
                                                let py = cy + CGFloat(sin(angle) * speed * ease) + CGFloat(t * t * 34.0)
                                                let w: CGFloat = (i % 2 == 0) ? 7 : 5
                                                let h: CGFloat = (i % 3 == 0) ? 4 : 7
                                                var sub = ctx
                                                sub.translateBy(x: px, y: py)
                                                sub.rotate(by: .radians(t * Double((i % 2 == 0) ? 4 : -4)))
                                                sub.fill(
                                                    Path(roundedRect: CGRect(x: -w / 2, y: -h / 2, width: w, height: h), cornerRadius: 1.5),
                                                    with: .color(colors[i % colors.count])
                                                )
                                            }
                                        }
                                        .frame(height: 150)
                                        .allowsHitTesting(false)
                                    }
                                }

                                Circle()
                                    .fill(
                                        RadialGradient(
                                            colors: [Color(hex: "#FBBF24", alpha: palette.isNight ? 0.24 : 0.32), .clear],
                                            center: .center,
                                            startRadius: 10,
                                            endRadius: 86
                                        )
                                    )
                                    .frame(width: 170, height: 170)
                                    .blur(radius: 10)

                                ClayIconImage(AppAsset.mascotCelebrate, fallbackSymbol: "party.popper.fill", fallbackColor: Color(hex: "#F59E0B"))
                                    .frame(width: 126, height: 126)
                                    .shadow(color: Color(hex: "#F59E0B", alpha: 0.24), radius: 14, y: 8)
                            }
                            .frame(height: 146)

                            VStack(spacing: 4) {
                                HStack(spacing: 5) {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.system(size: 16, weight: .bold))
                                        .foregroundStyle(palette.qualifiedText)
                                    Text("太棒了！")
                                        .font(.system(size: 22, weight: .bold, design: .rounded))
                                        .foregroundStyle(palette.textPrimary)
                                }

                                Text("完成 \(displayMin) 分钟 · \(vm.companionTimer.title)\(vm.companionTimer.isCustom ? "（库外）" : "")")
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .foregroundStyle(palette.textSecondary)
                                    .lineLimit(1)
                            }

                            if elapsed >= PersistedCompanionTimerState.defaultOvertimeWarningThresholdSec && overrideFinishMinutes == nil {
                                HStack(spacing: 6) {
                                    Image(systemName: "clock.badge.exclamationmark")
                                        .font(.system(size: 13, weight: .bold))
                                        .foregroundStyle(palette.streakText)
                                    Text("计时超 3 小时，可点下方修正")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(palette.streakText)
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(palette.streakBg)
                                )
                            }

                            // Quick duration correction pills
                            HStack(spacing: 8) {
                                ForEach([15, 20, 30, 45], id: \.self) { m in
                                    let active = displayMin == m
                                    Button {
                                        Haptics.selection()
                                        overrideFinishMinutes = m
                                    } label: {
                                        Text("\(m)m")
                                            .font(.system(size: 12, weight: .bold, design: .rounded))
                                            .monospacedDigit()
                                            .foregroundStyle(active ? .white : palette.textSecondary)
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 6)
                                            .background(
                                                Capsule().fill(active ? palette.accent : (palette.isNight ? Color.white.opacity(0.08) : Color.white))
                                            )
                                    }
                                    .buttonStyle(SpringPressButtonStyle())
                                }
                            }

                            // Compact Stage Progress Preview
                            HStack(spacing: 8) {
                                Text(stageName)
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(palette.textSecondary)
                                GeometryReader { geo in
                                    let ratio = min(1.0, previewHours / Double(max(1, targetHours)))
                                    ZStack(alignment: .leading) {
                                        Capsule().fill(palette.isNight ? Color.white.opacity(0.10) : Color.black.opacity(0.06))
                                        Capsule()
                                            .fill(palette.accent)
                                            .frame(width: max(6, geo.size.width * ratio))
                                    }
                                }
                                .frame(height: 6)
                                Text("\(formatHours(previewHours)) / \(targetHours)H")
                                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(palette.textPrimary)
                            }
                            .padding(.top, 2)
                        }
                        .padding(18)
                        .background(
                            RoundedRectangle(cornerRadius: AppRadius.hero, style: .continuous)
                                .fill(palette.cardNeutral)
                                .overlay(
                                    RoundedRectangle(cornerRadius: AppRadius.hero, style: .continuous)
                                        .strokeBorder(palette.borderHairline, lineWidth: 1)
                                )
                        )
                        .onAppear {
                            confettiStart = Date()
                            Haptics.success()
                        }

                        // Associate Books & Enqueue into Tomorrow D+1
                        if !vm.companionTimer.isCustom {
                            VStack(alignment: .leading, spacing: 12) {
                                HStack {
                                    Text("关联绘本")
                                        .font(AppTypography.sectionTitle)
                                        .foregroundStyle(palette.textPrimary)
                                    Spacer()
                                    Text("已选 \(vm.companionTimer.checkedTrackIds.count) 本")
                                        .font(.system(size: 12.5, weight: .bold))
                                        .foregroundStyle(palette.accent)
                                }

                                HStack(spacing: 8) {
                                    Image(systemName: "magnifyingglass")
                                        .foregroundStyle(palette.accent)
                                    TextField("搜绘本或剧集...", text: $finishSearchQuery)
                                        .font(.system(size: 14, weight: .medium))
                                        .foregroundStyle(palette.textPrimary)
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                                .background(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .fill(palette.cardNeutral)
                                )

                                if !candidateList.isEmpty {
                                    VStack(spacing: 8) {
                                        ForEach(candidateList) { track in
                                            let picked = vm.companionTimer.checkedTrackIds.contains(track.id)
                                            Button {
                                                Haptics.light()
                                                vm.toggleTimerCheckedTrack(track.id)
                                            } label: {
                                                HStack(spacing: 12) {
                                                    VStack(alignment: .leading, spacing: 2) {
                                                        Text(track.displayTitle)
                                                            .font(AppTypography.bodyCard)
                                                            .foregroundStyle(palette.textPrimary)
                                                            .lineLimit(1)
                                                        Text("\(vm.seriesName(for: track.seriesId)) · \(formatMMSS(track.durationSec))")
                                                            .font(AppTypography.bodyMeta)
                                                            .foregroundStyle(palette.textSecondary)
                                                    }
                                                    Spacer()
                                                    CheckCircleIndicator(
                                                        isChecked: picked,
                                                        accentColor: palette.accent,
                                                        isNight: palette.isNight,
                                                        size: 26
                                                    )
                                                }
                                                .padding(.horizontal, 14)
                                                .padding(.vertical, 11)
                                                .contentShape(Rectangle())
                                                .background(
                                                    RoundedRectangle(cornerRadius: AppRadius.row, style: .continuous)
                                                        .fill(picked ? palette.accentSoft.opacity(0.65) : palette.cardNeutral)
                                                )
                                            }
                                            .buttonStyle(SpringPressButtonStyle(pressedScale: 0.98))
                                            .accessibilityLabel("\(track.displayTitle)，\(picked ? "已选中" : "未选中")")
                                        }
                                    }
                                }

                                if !vm.companionTimer.checkedTrackIds.isEmpty {
                                    Toggle(isOn: $finishEnqueueD1) {
                                        Text("加入明日 D+1 复习")
                                            .font(.system(size: 13.5, weight: .semibold))
                                            .foregroundStyle(palette.accent)
                                    }
                                    .tint(palette.accent)
                                    .padding(14)
                                    .background(
                                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                                            .fill(palette.accentSoft)
                                    )
                                }
                            }
                        }
                    }
                    .padding(.horizontal, AppSpacing.pageHorizontal)
                    .padding(.top, 6)
                    .padding(.bottom, 24)
                }

                // Pinned Bottom Save CTA (Clean Floating Capsule, no harsh divider)
                Button {
                    Haptics.success()
                    vm.commitCompanionTimer(
                        adjustedMinutes: displayMin,
                        enqueueD1: !vm.companionTimer.isCustom && finishEnqueueD1
                    )
                } label: {
                    let count = vm.companionTimer.checkedTrackIds.count
                    let suffix = (!vm.companionTimer.isCustom && count > 0 && finishEnqueueD1)
                        ? " · \(count) 本入明日 D+1"
                        : ""
                    Text("保存 \(displayMin) 分钟\(suffix)")
                        .font(.system(size: 15.5, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 52)
                        .background(
                            Capsule()
                                .fill(palette.accentGradient)
                                .shadow(color: palette.accent.opacity(0.30), radius: 14, y: 6)
                        )
                }
                .buttonStyle(SpringPressButtonStyle())
                .padding(.horizontal, AppSpacing.pageHorizontal)
                .padding(.top, 10)
                .padding(.bottom, 16)
                .background(
                    LinearGradient(
                        colors: [palette.canvas.opacity(0), palette.canvas.opacity(0.94), palette.canvas],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            }
        }
    }

    // MARK: - Helpers

    private func scopePill(title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.selection()
            withAnimation(AppSpring.soft) { action() }
        } label: {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(active ? .white : palette.textSecondary)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Capsule().fill(active ? palette.accent : palette.cardNeutral))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(SpringPressButtonStyle())
    }

    private func timerGridSeriesCards(trimmedQuery: String) -> [CompanionRecommendationItem] {
        if trimmedQuery.isEmpty {
            return vm.recommendedCompanionItems
        }
        let q = trimmedQuery.lowercased()
        let stages = searchAllStages ? vm.orderedStages : [vm.activeStage]
        var matches: [CompanionRecommendationItem] = []
        for st in stages {
            for ser in vm.visibleSeries(forStage: st.id) {
                if "\(ser.name) \(ser.categoryLabel) \(st.name)".lowercased().contains(q) {
                    matches.append(
                        CompanionRecommendationItem(
                            id: ser.id,
                            seriesId: ser.id,
                            stageId: st.id,
                            title: ser.name,
                            subtitle: st.name,
                            categoryKey: ser.categoryKey,
                            isCustom: false
                        )
                    )
                }
            }
        }
        return Array(matches.prefix(4))
    }

    private func searchTracks(query: String) -> [TrackRecord] {
        let q = query.lowercased()
        return vm.tracks.filter { tr in
            guard !tr.isMissing, !vm.isSeriesHidden(tr.seriesId) else { return false }
            if !searchAllStages && tr.stageId != vm.activeStage.id { return false }
            return "\(tr.displayTitle) \(vm.seriesName(for: tr.seriesId))".lowercased().contains(q)
        }
    }

    private func candidateTracks(forSeries seriesId: String) -> [TrackRecord] {
        let list = vm.tracks(forSeries: seriesId)
        let unread = list.filter { !$0.isRead }
        let read = list.filter { $0.isRead }
        return unread + read
    }

    private func startTimerWithSelection() {
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let cdMinutes = timerUsesCountdown ? countdownMinutes : nil
        if !trimmed.isEmpty && timerFilteredSeries(trimmedQuery: trimmed).isEmpty {
            vm.startCompanionTimer(
                seriesId: nil,
                customTitle: trimmed,
                categoryKey: customCategory,
                stageId: vm.activeStage.id,
                countdownMinutes: cdMinutes
            )
        } else {
            let sid = selectedSeriesId ?? vm.visibleSeries(forStage: vm.activeStage.id).first?.id
            let ser = sid.flatMap { vm.series(id: $0) }
            let resolvedStage = sid.flatMap { vm.roadmap.stageForSeries(id: $0)?.id } ?? vm.activeStage.id
            vm.startCompanionTimer(
                seriesId: sid,
                customTitle: nil,
                categoryKey: ser?.categoryKey ?? .storybook,
                stageId: resolvedStage,
                countdownMinutes: cdMinutes
            )
            for tid in preSelectedTrackIds {
                vm.toggleTimerCheckedTrack(tid)
            }
        }
        preSelectedTrackIds.removeAll()
    }

    private func commitManualLog() {
        let customTrimmed = manualCustomTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if isUsingCustomInManual && !customTrimmed.isEmpty {
            vm.logManualCompanion(
                stageId: vm.activeStage.id,
                seriesId: nil,
                categoryKey: customCategory,
                title: customTrimmed,
                durationMin: manualPresetMinutes,
                isCustom: true,
                linkedTrackIds: [],
                enqueueD1: false
            )
        } else {
            let sid = selectedSeriesId ?? vm.visibleSeries(forStage: vm.activeStage.id).first?.id
            let ser = sid.flatMap { vm.series(id: $0) }
            let resolvedStage = sid.flatMap { vm.roadmap.stageForSeries(id: $0)?.id } ?? vm.activeStage.id
            vm.logManualCompanion(
                stageId: resolvedStage,
                seriesId: sid,
                categoryKey: ser?.categoryKey ?? .storybook,
                title: ser?.name ?? vm.activeStage.name,
                durationMin: manualPresetMinutes,
                isCustom: false,
                linkedTrackIds: Array(preSelectedTrackIds),
                enqueueD1: true
            )
        }
        preSelectedTrackIds.removeAll()
        manualCustomTitle = ""
        isUsingCustomInManual = false
        vm.companionOverlayMode = nil
    }
}

// MARK: - Horizontal Tactile Duration Ruler (Unified for Timer [∞ + 5m–180m] & Manual [5m–180m])

private struct HorizontalDurationRuler: View {
    @Binding var minutes: Int
    let palette: SkyPalette
    var allowUnlimited: Bool = false

    private var minMinutes: Int { allowUnlimited ? 0 : 5 }
    private let maxMinutes: Int = 180
    private let stepMinutes: Int = 5
    private let tickSpacing: CGFloat = 14
    private var presets: [Int] { allowUnlimited ? [0, 15, 20, 30] : [15, 20, 30, 45] }

    @State private var dragStartMinutes: Int? = nil
    @State private var dragDeltaX: CGFloat = 0

    private var totalSteps: Int { (maxMinutes - minMinutes) / stepMinutes }

    private var continuousStepIndex: CGFloat {
        let baseVal = max(minMinutes, dragStartMinutes ?? minutes)
        let baseStep = CGFloat(baseVal - minMinutes) / CGFloat(stepMinutes)
        let deltaSteps = -dragDeltaX / tickSpacing
        return min(CGFloat(totalSteps), max(0, baseStep + deltaSteps))
    }

    var body: some View {
        VStack(spacing: 8) {
            // Top Row: Quick preset pills + live rounded readout
            HStack(spacing: 6) {
                HStack(spacing: 5) {
                    ForEach(presets, id: \.self) { m in
                        let active = minutes == m
                        Button {
                            Haptics.selection()
                            withAnimation(AppSpring.settle) {
                                minutes = m
                            }
                        } label: {
                            Text(m == 0 ? "不限时" : "\(m)m")
                                .font(.system(size: 12, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(active ? .white : palette.textSecondary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(
                                    Capsule()
                                        .fill(active ? palette.accent : (palette.isNight ? Color.white.opacity(0.08) : Color.white))
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }

                Spacer(minLength: 4)

                if allowUnlimited && minutes == 0 {
                    Text("不限时")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundStyle(palette.accent)
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text("\(minutes)")
                            .font(.system(size: 19, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(palette.accent)
                            .contentTransition(.numericText())
                        Text("分钟")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(palette.textSecondary)
                    }
                }
            }

            // Bottom Row: Horizontal Ratchet Tick Ruler
            GeometryReader { geo in
                let centerX = geo.size.width / 2.0
                let currentIdx = continuousStepIndex

                ZStack {
                    Canvas { ctx, size in
                        let visibleHalfTicks = Int((size.width / 2.0) / tickSpacing) + 3
                        let centerTick = Int(currentIdx.rounded())
                        let low = max(0, centerTick - visibleHalfTicks)
                        let high = min(totalSteps, centerTick + visibleHalfTicks)

                        for idx in low...high {
                            let val = minMinutes + idx * stepMinutes
                            let x = centerX + (CGFloat(idx) - currentIdx) * tickSpacing
                            let isMajor = (val == 0) || (val % 15 == 0)
                            let tickH: CGFloat = isMajor ? 14 : 8
                            let distFromCenter = abs(x - centerX)
                            let proximity = max(0, 1.0 - distFromCenter / (size.width * 0.5))

                            let tickColor = isMajor
                                ? palette.textPrimary.opacity(0.18 + 0.42 * proximity)
                                : palette.textSecondary.opacity(0.14 + 0.28 * proximity)

                            let rect = CGRect(
                                x: x - (isMajor ? 0.9 : 0.65),
                                y: 4,
                                width: isMajor ? 1.8 : 1.3,
                                height: tickH
                            )
                            ctx.fill(Path(roundedRect: rect, cornerRadius: 1), with: .color(tickColor))

                            if isMajor {
                                let labelStr = (val == 0) ? "∞" : "\(val)"
                                let text = Text(labelStr)
                                    .font(.system(size: val == 0 ? 11.5 : 9.5, weight: .semibold, design: .rounded))
                                    .foregroundStyle(palette.textSecondary.opacity(0.25 + 0.60 * proximity))
                                ctx.draw(text, at: CGPoint(x: x, y: 27), anchor: .center)
                            }
                        }
                    }
                    .mask(
                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: 0.0),
                                .init(color: .black, location: 0.14),
                                .init(color: .black, location: 0.86),
                                .init(color: .clear, location: 1.0)
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )

                    // Fixed Center Accent Needle
                    VStack(spacing: 1) {
                        Circle()
                            .fill(palette.accent)
                            .frame(width: 5, height: 5)
                        Capsule()
                            .fill(palette.accent)
                            .frame(width: 2.5, height: 17)
                    }
                    .offset(y: -6)
                    .allowsHitTesting(false)
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 2)
                        .onChanged { value in
                            if dragStartMinutes == nil {
                                dragStartMinutes = minutes
                            }
                            dragDeltaX = value.translation.width
                            let start = dragStartMinutes ?? minutes
                            let stepped = start - Int((value.translation.width / tickSpacing).rounded()) * stepMinutes
                            let clamped = min(maxMinutes, max(minMinutes, stepped))
                            if clamped != minutes {
                                minutes = clamped
                                Haptics.selection()
                            }
                        }
                        .onEnded { _ in
                            withAnimation(AppSpring.settle) {
                                dragStartMinutes = nil
                                dragDeltaX = 0
                            }
                        }
                )
            }
            .frame(height: 36)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(palette.cardNeutral)
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(palette.borderHairline, lineWidth: 1)
                )
        )
    }
}

// MARK: - Compact Wrapping Chip Flow Layout

private struct FlowChipWrap<Item: Identifiable, Content: View>: View {
    let items: [Item]
    let content: (Item) -> Content

    init(items: [Item], @ViewBuilder content: @escaping (Item) -> Content) {
        self.items = items
        self.content = content
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(items) { item in
                    content(item)
                }
            }
        }
    }
}
