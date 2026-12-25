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
    @State private var preSelectedTrackIds: Set<String> = []

    // Settlement state
    @State private var overrideFinishMinutes: Int? = nil
    @State private var finishEnqueueD1: Bool = true
    @State private var finishSearchQuery: String = ""

    // Interactive pull-to-dismiss / pull-to-minimize states
    @State private var launcherDragOffsetY: CGFloat = 0
    @State private var runningDragOffsetY: CGFloat = 0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var launcherTabNamespace
    @State private var ripplePhase: Bool = false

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
        let dragProgress = min(1.0, max(0.0, launcherDragOffsetY / 260.0))

        return ZStack {
            palette.canvas.ignoresSafeArea()

            VStack(spacing: 0) {
                // Top Grabber + Header Bar (supports interactive pull-down to dismiss)
                VStack(spacing: 8) {
                    Capsule()
                        .fill(palette.textMuted.opacity(0.45))
                        .frame(width: 36, height: 4.5)
                        .padding(.top, 8)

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
                    DragGesture(minimumDistance: 10)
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

                // Pinned Bottom Primary CTA
                VStack(spacing: 0) {
                    Divider().overlay(palette.borderHairline)
                    if launcherTab == .timer {
                        Button {
                            Haptics.medium()
                            startTimerWithSelection()
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "play.fill")
                                    .font(.system(size: 14, weight: .bold))
                                Text(preSelectedTrackIds.isEmpty
                                     ? "开始计时"
                                     : "开始计时（已关联 \(preSelectedTrackIds.count) 本）")
                                    .font(.system(size: 15.5, weight: .bold))
                            }
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 15)
                            .background(
                                RoundedRectangle(cornerRadius: AppRadius.strip, style: .continuous)
                                    .fill(palette.accentGradient)
                                    .shadow(color: palette.accent.opacity(0.28), radius: 14, y: 6)
                            )
                        }
                        .buttonStyle(SpringPressButtonStyle())
                        .padding(.horizontal, AppSpacing.pageHorizontal)
                        .padding(.vertical, 12)
                    } else {
                        Button {
                            Haptics.medium()
                            commitManualLog()
                        } label: {
                            Text("确认补录 +\(manualPresetMinutes) 分钟\(preSelectedTrackIds.isEmpty || isUsingCustomInManual ? "" : " · \(preSelectedTrackIds.count) 本入明日")")
                                .font(.system(size: 15.5, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 15)
                                .background(
                                    RoundedRectangle(cornerRadius: AppRadius.strip, style: .continuous)
                                        .fill(palette.accentGradient)
                                        .shadow(color: palette.accent.opacity(0.28), radius: 14, y: 6)
                                )
                        }
                        .buttonStyle(SpringPressButtonStyle())
                        .padding(.horizontal, AppSpacing.pageHorizontal)
                        .padding(.vertical, 12)
                    }
                }
                .background(palette.canvas)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: dragProgress * 28, style: .continuous))
        .offset(y: max(0, launcherDragOffsetY))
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

            if !trimmedQuery.isEmpty {
                HStack(spacing: 10) {
                    scopePill(title: "当前阶段", active: !searchAllStages) { searchAllStages = false }
                    scopePill(title: "全部阶段", active: searchAllStages) { searchAllStages = true }
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            // Out-of-library custom entry card when user enters text
            if !trimmedQuery.isEmpty {
                outOfLibraryCustomCard(customTitle: trimmedQuery, isTimerMode: true)
            }
        }

        // Recent custom items (if any)
        if trimmedQuery.isEmpty && !vm.customSeriesHistory.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("近期库外陪读")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(palette.textSecondary)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(vm.customSeriesHistory.prefix(5)) { item in
                            Button {
                                Haptics.medium()
                                vm.startCompanionTimer(
                                    seriesId: nil,
                                    customTitle: item.title,
                                    categoryKey: item.categoryKey,
                                    stageId: vm.activeStage.id
                                )
                            } label: {
                                HStack(spacing: 6) {
                                    ClayIconImage(item.categoryKey.assetName, fallbackSymbol: item.categoryKey.fallbackSymbol, fallbackColor: item.categoryKey.accentColor(isNight: palette.isNight))
                                        .frame(width: 18, height: 18)
                                    Text(item.title)
                                        .font(.system(size: 12.5, weight: .semibold))
                                        .foregroundStyle(palette.textPrimary)
                                        .lineLimit(1)
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(Capsule().fill(palette.cardNeutral))
                            }
                            .buttonStyle(SpringPressButtonStyle())
                        }
                    }
                }
            }
        }

        // 2x2 "猜你今晚想读" Smart Recommendations or Search Series Matches
        let cards = timerGridSeriesCards(trimmedQuery: trimmedQuery)
        VStack(alignment: .leading, spacing: 10) {
            Text(trimmedQuery.isEmpty ? "猜你今晚想读" : "匹配系列")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(palette.textPrimary)

            if cards.isEmpty {
                Text("无匹配系列")
                    .font(AppTypography.bodyMeta)
                    .foregroundStyle(palette.textSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
            } else {
                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), spacing: AppSpacing.gridGutter),
                        GridItem(.flexible(), spacing: AppSpacing.gridGutter)
                    ],
                    spacing: AppSpacing.gridGutter
                ) {
                    ForEach(cards) { card in
                        let cat = card.categoryKey
                        let hrs = card.seriesId.map { vm.seriesHours(for: $0).totalHours } ?? 0
                        Button {
                            Haptics.medium()
                            selectedSeriesId = card.seriesId
                            preSelectedTrackIds.removeAll()
                            vm.startCompanionTimer(
                                seriesId: card.seriesId,
                                customTitle: card.isCustom ? card.title : nil,
                                categoryKey: card.categoryKey,
                                stageId: card.stageId
                            )
                        } label: {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack(alignment: .top) {
                                    ClayIconImage(cat.assetName, fallbackSymbol: cat.fallbackSymbol, fallbackColor: cat.accentColor(isNight: palette.isNight))
                                        .frame(width: 40, height: 40)
                                    Spacer()
                                    Text(card.subtitle)
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundStyle(cat.accentColor(isNight: palette.isNight))
                                        .lineLimit(1)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(
                                            Capsule()
                                                .fill(palette.isNight ? Color.black.opacity(0.25) : Color.white.opacity(0.86))
                                        )
                                }

                                Spacer(minLength: 4)

                                VStack(alignment: .leading, spacing: 3) {
                                    Text(card.title)
                                        .font(.system(size: 14, weight: .bold))
                                        .foregroundStyle(palette.textPrimary)
                                        .lineLimit(1)
                                    Text("\(cat.displayName) · 累计 \(formatHours(hrs))H")
                                        .font(.system(size: 11, weight: .medium))
                                        .monospacedDigit()
                                        .foregroundStyle(palette.textSecondary)
                                        .lineLimit(1)
                                }
                            }
                            .padding(14)
                            .frame(maxWidth: .infinity, minHeight: 126, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                                    .fill(cat.tileColor(isNight: palette.isNight))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                                            .strokeBorder(
                                                selectedSeriesId == card.seriesId
                                                    ? palette.accent
                                                    : (palette.isNight ? Color.white.opacity(0.08) : Color.white.opacity(0.85)),
                                                lineWidth: selectedSeriesId == card.seriesId ? 1.5 : 1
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
                    Text("关联匹配的绘本单集")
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
    }

    // MARK: - Manual Log Body (Does NOT interrupt active background audio!)

    @ViewBuilder
    private func manualLogBody() -> some View {
        let stage = vm.activeStage
        let progress = vm.stageProgress(for: stage.id)
        let target = vm.targetHours(for: stage.id)
        let previewHours = progress.totalHours + Double(manualPresetMinutes) / 60.0
        let filledSegs = min(10, max(1, Int((previewHours / Double(max(1, target)) * 10.0).rounded())))
        let chosenSeries = selectedSeriesId.flatMap { vm.series(id: $0) }
        let previewCat = isUsingCustomInManual ? customCategory : (chosenSeries?.categoryKey ?? .storybook)

        // Stage Goal Preview Card
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(stage.name) 阶段目标预览")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(palette.streakText)
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(formatHours(previewHours))
                            .font(.system(size: 28, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(palette.textPrimary)
                        Text("/ \(target)H")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(palette.textSecondary)
                    }
                }
                Spacer()
                ClayIconImage(previewCat.assetName, fallbackSymbol: previewCat.fallbackSymbol, fallbackColor: previewCat.accentColor(isNight: palette.isNight))
                    .frame(width: 46, height: 46)
            }

            HStack(spacing: 5) {
                ForEach(0..<10, id: \.self) { idx in
                    Capsule()
                        .fill(idx < filledSegs ? palette.accent : (palette.isNight ? Color.white.opacity(0.12) : Color.black.opacity(0.08)))
                        .frame(height: 9)
                }
            }
            .animation(AppSpring.settle, value: filledSegs)
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: AppRadius.bridge, style: .continuous)
                .fill(palette.cardNeutral)
                .overlay(
                    RoundedRectangle(cornerRadius: AppRadius.bridge, style: .continuous)
                        .strokeBorder(Color(hex: "#F59E0B", alpha: palette.isNight ? 0.20 : 0.25), lineWidth: 1)
                )
        )

        // Out-of-library custom input
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "plus.circle.fill")
                    .font(.system(size: 16))
                    .foregroundStyle(palette.streakText)

                TextField("或输入库外绘本 / 动画 / APP 名称...", text: $manualCustomTitle)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(palette.textPrimary)
                    .onChange(of: manualCustomTitle) { _, newValue in
                        if !newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            isUsingCustomInManual = true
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
            .padding(.vertical, 11)
            .background(
                RoundedRectangle(cornerRadius: AppRadius.strip, style: .continuous)
                    .fill(palette.cardNeutral)
            )

            if isUsingCustomInManual && !manualCustomTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                outOfLibraryCustomCard(
                    customTitle: manualCustomTitle.trimmingCharacters(in: .whitespacesAndNewlines),
                    isTimerMode: false
                )
            }
        }

        // Library series chips
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("或选择库内系列")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(palette.textPrimary)
                Spacer()
                HStack(spacing: 6) {
                    scopePill(title: "当前", active: !searchAllStages) { searchAllStages = false }
                    scopePill(title: "全部", active: searchAllStages) { searchAllStages = true }
                }
            }

            let pool: [RoadmapSeries] = searchAllStages
                ? vm.orderedStages.flatMap { vm.visibleSeries(forStage: $0.id) }
                : vm.visibleSeries(forStage: vm.activeStage.id)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(pool) { ser in
                        let active = !isUsingCustomInManual && selectedSeriesId == ser.id
                        Button {
                            Haptics.selection()
                            if selectedSeriesId != ser.id {
                                preSelectedTrackIds.removeAll()
                            }
                            selectedSeriesId = ser.id
                            isUsingCustomInManual = false
                        } label: {
                            HStack(spacing: 6) {
                                ClayIconImage(ser.categoryKey.assetName, fallbackSymbol: ser.categoryKey.fallbackSymbol, fallbackColor: active ? .white : ser.categoryKey.accentColor(isNight: palette.isNight))
                                    .frame(width: 18, height: 18)
                                Text(ser.name)
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .lineLimit(1)
                            }
                            .foregroundStyle(active ? .white : palette.textPrimary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(active ? palette.accent : palette.cardNeutral)
                            )
                        }
                        .buttonStyle(SpringPressButtonStyle())
                    }
                }
            }
        }

        // Duration presets + fine stepper
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("补录时长")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(palette.textPrimary)
                Spacer()
                Stepper(value: $manualPresetMinutes, in: 1...180, step: 5) {
                    Text("\(manualPresetMinutes) 分钟")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(palette.accent)
                }
                .fixedSize()
            }

            HStack(spacing: 8) {
                ForEach([15, 20, 30, 45], id: \.self) { m in
                    let active = manualPresetMinutes == m
                    Button {
                        Haptics.selection()
                        manualPresetMinutes = m
                    } label: {
                        Text("+\(m)m")
                            .font(.system(size: 14.5, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(active ? .white : palette.textPrimary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(
                                RoundedRectangle(cornerRadius: 15, style: .continuous)
                                    .fill(active ? (palette.isNight ? palette.accent : Color(hex: "#111216")) : palette.cardNeutral)
                            )
                    }
                    .buttonStyle(SpringPressButtonStyle())
                }
            }
        }

        // Optional book association chips
        if !isUsingCustomInManual, let sid = selectedSeriesId {
            let candidates = candidateTracks(forSeries: sid)
            if !candidates.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("关联绘本")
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

    private func outOfLibraryCustomCard(customTitle: String, isTimerMode: Bool) -> some View {
        let customCategories: [(CategoryKey, String)] = [
            (.storybook, "绘本"),
            (.animation, "动画"),
            (.app, "APP")
        ]
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text("库外 · \(customTitle)")
                    .font(.system(size: 13.5, weight: .bold))
                    .foregroundStyle(palette.streakText)
                    .lineLimit(1)
                Spacer()
                if isTimerMode {
                    Button {
                        Haptics.medium()
                        vm.startCompanionTimer(
                            seriesId: nil,
                            customTitle: customTitle,
                            categoryKey: customCategory,
                            stageId: vm.activeStage.id
                        )
                    } label: {
                        Text("直接开表")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 13)
                            .padding(.vertical, 7)
                            .background(Capsule().fill(Color(hex: "#F59E0B")))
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
                    } label: {
                        Text(label)
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(active ? .white : palette.streakText)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 5)
                            .background(
                                Capsule().fill(active ? Color(hex: "#B45309") : (palette.isNight ? Color.white.opacity(0.10) : Color.white))
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: AppRadius.row, style: .continuous)
                .fill(palette.streakBg)
                .overlay(
                    RoundedRectangle(cornerRadius: AppRadius.row, style: .continuous)
                        .strokeBorder(Color(hex: "#F59E0B", alpha: palette.isNight ? 0.25 : 0.30), lineWidth: 1)
                )
        )
    }

    // =========================================================================
    // MARK: - STATE 2: High-Immersive Full-Screen 60-Second Sky Dial
    // =========================================================================

    private var runningSkyDialView: some View {
        let isRunning = vm.companionTimer.isRunning
        let cat = vm.companionTimer.categoryKey
        let trayTracks = vm.companionTimer.selectedSeriesId.map { candidateTracks(forSeries: $0) } ?? []

        return TimelineView(.animation(minimumInterval: 0.5, paused: !isRunning)) { timeline in
            let elapsed = vm.companionTimer.elapsedSeconds(at: timeline.date)
            let secInMin = elapsed % 60
            let progressFrac: Double = (secInMin == 0 && elapsed > 0) ? 1.0 : (Double(secInMin) / 60.0)
            let isMinuteWrapReset = (secInMin == 1 && elapsed > 1) || elapsed == 0
            let angleDeg: Double = (Double(elapsed) / 60.0) * 360.0

            LivingSkyStage(mood: vm.currentMood, fullScreen: true) {
                VStack(spacing: 0) {
                    // Top Bar: Native Icon-Only Collapse + Center Title Pill + Native Circular HoldToDiscardButton
                    HStack(spacing: 10) {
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

                        Spacer(minLength: 4)

                        HStack(spacing: 6) {
                            Circle()
                                .fill(isRunning ? palette.accent : Color(hex: "#94A3B8"))
                                .frame(width: 8, height: 8)
                            Text(vm.companionTimer.title.isEmpty ? "自由计时" : vm.companionTimer.title)
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(palette.textPrimary)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 13)
                        .padding(.vertical, 7)
                        .appLiquidGlass(in: Capsule(), isNight: palette.isNight)

                        Spacer(minLength: 4)

                        HoldToDiscardButton(
                            requiresHold: elapsed >= 60,
                            isNight: palette.isNight,
                            holdDuration: 0.8,
                            label: "取消",
                            onDiscard: {
                                vm.discardCompanionTimer()
                            },
                            onShortTapHint: nil
                        )
                    }
                    .padding(.horizontal, AppSpacing.pageHorizontal)
                    .padding(.top, 14)

                    Spacer(minLength: 16)

                    // Center 60-Second Sky Dial (Strict Z-Index Hierarchy: Halo z0 < Ring z1 < Glass Dial z2)
                    ZStack {
                        // Layer 0: Atmospheric Halo + Gentle Breathing Ripple Rings (STRICTLY BEHIND DIAL!)
                        ZStack {
                            Circle()
                                .fill(
                                    RadialGradient(
                                        colors: [
                                            palette.accent.opacity(palette.isNight ? 0.28 : 0.26),
                                            palette.sunGlow.opacity(0.20),
                                            Color.clear
                                        ],
                                        center: .center,
                                        startRadius: 20,
                                        endRadius: 155
                                    )
                                )
                                .frame(width: 300, height: 300)
                                .blur(radius: 18)
                                .scaleEffect(isRunning && ripplePhase && !reduceMotion ? 1.09 : 0.98)

                            if isRunning && !reduceMotion {
                                Circle()
                                    .stroke(palette.accent.opacity(palette.isNight ? 0.24 : 0.20), lineWidth: 1.5)
                                    .frame(width: 266, height: 266)
                                    .scaleEffect(ripplePhase ? 1.18 : 0.92)
                                    .opacity(ripplePhase ? 0.0 : 0.55)

                                Circle()
                                    .stroke(palette.accentGradientStart.opacity(palette.isNight ? 0.18 : 0.16), lineWidth: 1.2)
                                    .frame(width: 254, height: 254)
                                    .scaleEffect(ripplePhase ? 1.28 : 0.96)
                                    .opacity(ripplePhase ? 0.0 : 0.38)
                            }
                        }
                        .zIndex(0)
                        .allowsHitTesting(false)

                        // Layer 1: 60-Second Clock Dial Track + 12 Ticks + Clockwise Arc + Pointer Dot
                        ZStack {
                            let dialDiameter: CGFloat = 232
                            let dialRadius: CGFloat = dialDiameter / 2

                            Circle()
                                .stroke(
                                    palette.isNight ? Color.white.opacity(0.11) : palette.accent.opacity(0.13),
                                    lineWidth: 6.5
                                )
                                .frame(width: dialDiameter, height: dialDiameter)

                            // 12 Clock-Face Tick Dots (highlight as second hand sweeps past)
                            ForEach(0..<12, id: \.self) { i in
                                let tickAngle = Double(i) * 30.0
                                let isMajor = i % 3 == 0
                                let passed = (progressFrac * 360.0) >= tickAngle && elapsed > 0
                                Circle()
                                    .fill(
                                        passed
                                            ? palette.accent.opacity(isMajor ? 0.85 : 0.55)
                                            : (palette.isNight ? Color.white.opacity(isMajor ? 0.42 : 0.18) : palette.accent.opacity(isMajor ? 0.34 : 0.16))
                                    )
                                    .frame(width: isMajor ? 5.5 : 3.2, height: isMajor ? 5.5 : 3.2)
                                    .offset(y: -(dialRadius - 15))
                                    .rotationEffect(.degrees(tickAngle))
                            }

                            // Clockwise 60s Progress Arc
                            Circle()
                                .trim(from: 0, to: progressFrac)
                                .stroke(
                                    palette.accentGradient,
                                    style: StrokeStyle(lineWidth: 6.5, lineCap: .round)
                                )
                                .rotationEffect(.degrees(-90))
                                .frame(width: dialDiameter, height: dialDiameter)
                                .animation((reduceMotion || isMinuteWrapReset) ? .none : .easeOut(duration: 0.45), value: progressFrac)

                            // Moving Second-Hand Pointer Dot (continuous angle prevents 354° backward whip)
                            Circle()
                                .fill(palette.accent)
                                .overlay(
                                    Circle().strokeBorder(palette.isNight ? Color(hex: "#0D1426") : Color.white, lineWidth: 2.5)
                                )
                                .shadow(color: palette.accent.opacity(0.45), radius: 5, y: 2)
                                .frame(width: 13, height: 13)
                                .offset(y: -dialRadius)
                                .rotationEffect(.degrees(angleDeg))
                                .animation(reduceMotion ? .none : .easeOut(duration: 0.45), value: angleDeg)
                        }
                        .zIndex(1)
                        .allowsHitTesting(false)

                        // Layer 2: High-Contrast Frosted Glass Inner Dial Disc (Strictly Above Halo!)
                        VStack(spacing: 6) {
                            ClayIconImage(cat.assetName, fallbackSymbol: cat.fallbackSymbol, fallbackColor: cat.accentColor(isNight: palette.isNight))
                                .frame(width: 42, height: 42)

                            Text(formatMMSS(elapsed))
                                .font(AppTypography.displayClock)
                                .monospacedDigit()
                                .foregroundStyle(palette.textPrimary)
                                .contentTransition(.numericText())
                                .frame(minWidth: 134)

                            HStack(spacing: 5) {
                                Circle()
                                    .fill(isRunning ? palette.accent : Color(hex: "#94A3B8"))
                                    .frame(width: 6, height: 6)
                                Text(isRunning ? "计时中" : "已暂停")
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(isRunning ? palette.accent : palette.textSecondary)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(
                                Capsule().fill(isRunning ? palette.accentSoft : palette.cardNeutral)
                            )
                        }
                        .frame(width: 186, height: 186)
                        .background(
                            Circle()
                                .fill(palette.isNight ? Color(hex: "#162238", alpha: 0.92) : Color.white.opacity(0.95))
                                .overlay(
                                    Circle()
                                        .strokeBorder(
                                            palette.isNight ? Color.white.opacity(0.14) : Color.white,
                                            lineWidth: 1.2
                                        )
                                )
                                .shadow(
                                    color: palette.isNight ? Color.black.opacity(0.42) : Color.black.opacity(0.08),
                                    radius: 20,
                                    y: 10
                                )
                        )
                        .zIndex(2)
                    }
                    .frame(width: 276, height: 276)

                    // Compact Keep-Screen-Awake toggle
                    Button {
                        Haptics.selection()
                        vm.isTimerKeepScreenAwake.toggle()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: vm.isTimerKeepScreenAwake ? "sun.max.fill" : "moon.zzz")
                                .font(.system(size: 11.5, weight: .bold))
                            Text(vm.isTimerKeepScreenAwake ? "屏幕常亮" : "防熄屏")
                                .font(.system(size: 11.5, weight: .bold))
                        }
                        .foregroundStyle(vm.isTimerKeepScreenAwake ? .white : palette.textPrimary)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 7)
                        .background {
                            if vm.isTimerKeepScreenAwake {
                                Capsule().fill(palette.accent)
                            } else {
                                Capsule()
                                    .fill(palette.isNight ? Color.white.opacity(0.10) : Color.white.opacity(0.84))
                                    .overlay(
                                        Capsule().strokeBorder(palette.borderHairline, lineWidth: 1)
                                    )
                            }
                        }
                    }
                    .buttonStyle(SpringPressButtonStyle())
                    .accessibilityLabel(vm.isTimerKeepScreenAwake ? "关闭屏幕常亮" : "开启屏幕常亮")
                    .padding(.top, 12)

                    // Frosted Translucent "顺手勾已读" Tray
                    if !trayTracks.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text("顺手勾已读")
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(palette.textPrimary)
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
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .background(
                                        Capsule()
                                            .fill(picked ? palette.accent : (palette.isNight ? Color.white.opacity(0.10) : Color.white.opacity(0.90)))
                                    )
                                }
                                .buttonStyle(SpringPressButtonStyle())
                            }
                        }
                        .padding(16)
                        .background(
                            RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                                .fill(palette.isNight ? Color.white.opacity(0.08) : Color.white.opacity(0.76))
                                .overlay(
                                    RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                                        .strokeBorder(palette.isNight ? Color.white.opacity(0.12) : Color.white.opacity(0.92), lineWidth: 1)
                                )
                        )
                        .padding(.horizontal, AppSpacing.pageHorizontal)
                        .padding(.top, 20)
                    }

                    Spacer(minLength: 16)

                    // Bottom Controls: Pause/Resume + End & Settle
                    HStack(spacing: 12) {
                        Button {
                            Haptics.light()
                            vm.toggleCompanionTimerPause()
                        } label: {
                            HStack(spacing: 7) {
                                Image(systemName: isRunning ? "pause.fill" : "play.fill")
                                    .font(.system(size: 14, weight: .bold))
                                Text(isRunning ? "暂停" : "继续")
                                    .font(.system(size: 15, weight: .semibold))
                            }
                            .foregroundStyle(palette.textPrimary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                            .background(
                                RoundedRectangle(cornerRadius: AppRadius.strip, style: .continuous)
                                    .fill(palette.isNight ? Color.white.opacity(0.12) : Color.white.opacity(0.90))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: AppRadius.strip, style: .continuous)
                                            .strokeBorder(palette.borderHairline, lineWidth: 1)
                                    )
                            )
                        }
                        .buttonStyle(SpringPressButtonStyle())

                        Button {
                            Haptics.medium()
                            vm.openCompanionTimerFinish()
                        } label: {
                            HStack(spacing: 7) {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 15, weight: .bold))
                                Text("结束并结算")
                                    .font(.system(size: 15, weight: .semibold))
                            }
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                            .background(
                                RoundedRectangle(cornerRadius: AppRadius.strip, style: .continuous)
                                    .fill(palette.accentGradient)
                                    .shadow(color: palette.accent.opacity(0.28), radius: 14, y: 6)
                            )
                        }
                        .buttonStyle(SpringPressButtonStyle())
                    }
                    .padding(.horizontal, AppSpacing.pageHorizontal)
                    .padding(.bottom, 26)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: min(1.0, max(0.0, runningDragOffsetY / 260.0)) * 32, style: .continuous))
            .scaleEffect(1.0 - min(1.0, max(0.0, runningDragOffsetY / 260.0)) * 0.04, anchor: .bottom)
            .offset(y: max(0, runningDragOffsetY))
            .gesture(
                DragGesture(minimumDistance: 14)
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
        }
    }

    private func syncRippleAnimation() {
        if vm.companionTimer.isRunning && !reduceMotion {
            ripplePhase = false
            withAnimation(.easeInOut(duration: 2.4).repeatForever(autoreverses: false)) {
                ripplePhase = true
            }
        } else {
            withAnimation(.easeOut(duration: 0.2)) {
                ripplePhase = false
            }
        }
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
        let filledBlocks = min(10, max(1, Int((previewHours / Double(max(1, targetHours)) * 10.0).rounded())))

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

                    Text("陪读结算")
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
                        // Hero Celebration Card (Single Clean Celebrate Elephant — Zero Overlap!)
                        VStack(alignment: .leading, spacing: 14) {
                            HStack(alignment: .center, spacing: 14) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("\(vm.companionTimer.title)\(vm.companionTimer.isCustom ? "（库外）" : "")")
                                        .font(.system(size: 12.5, weight: .bold))
                                        .foregroundStyle(palette.streakText)
                                        .lineLimit(1)

                                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                                        Text("\(displayMin)")
                                            .font(.system(size: 42, weight: .bold, design: .rounded))
                                            .monospacedDigit()
                                            .foregroundStyle(palette.textPrimary)
                                            .contentTransition(.numericText())
                                        Text("分钟")
                                            .font(.system(size: 15, weight: .bold))
                                            .foregroundStyle(palette.textSecondary)
                                    }

                                    Text("实际走表 \(formatMMSS(elapsed))")
                                        .font(.system(size: 11.5, weight: .medium))
                                        .monospacedDigit()
                                        .foregroundStyle(palette.textSecondary)
                                }

                                Spacer()

                                ClayIconImage(AppAsset.mascotCelebrate, fallbackSymbol: "party.popper.fill", fallbackColor: Color(hex: "#F59E0B"))
                                    .frame(width: 70, height: 70)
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
                                            .font(.system(size: 12, weight: .bold))
                                            .monospacedDigit()
                                            .foregroundStyle(active ? .white : palette.streakText)
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 6)
                                            .background(
                                                Capsule().fill(active ? Color(hex: "#F59E0B") : palette.streakBg)
                                            )
                                    }
                                    .buttonStyle(SpringPressButtonStyle())
                                }
                            }

                            Divider().overlay(palette.borderHairline)

                            // Stage Progress Bar Preview
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text(stageName)
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(palette.textSecondary)
                                    Spacer()
                                    Text("\(formatHours(stageStats.totalHours))H → \(formatHours(previewHours))H / \(targetHours)H")
                                        .font(.system(size: 12, weight: .bold, design: .rounded))
                                        .monospacedDigit()
                                        .foregroundStyle(palette.textPrimary)
                                }

                                HStack(spacing: 5) {
                                    ForEach(0..<10, id: \.self) { idx in
                                        Capsule()
                                            .fill(idx < filledBlocks ? Color(hex: "#F59E0B") : (palette.isNight ? Color.white.opacity(0.10) : Color(hex: "#F59E0B", alpha: 0.18)))
                                            .frame(height: 9)
                                    }
                                }
                                .animation(AppSpring.settle, value: filledBlocks)
                            }
                        }
                        .padding(18)
                        .background(
                            RoundedRectangle(cornerRadius: AppRadius.hero, style: .continuous)
                                .fill(palette.cardNeutral)
                                .overlay(
                                    RoundedRectangle(cornerRadius: AppRadius.hero, style: .continuous)
                                        .strokeBorder(Color(hex: "#F59E0B", alpha: palette.isNight ? 0.22 : 0.30), lineWidth: 1)
                                )
                        )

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

                // Pinned Bottom Save CTA
                VStack(spacing: 0) {
                    Divider().overlay(palette.borderHairline)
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
                            .padding(.vertical, 15)
                            .background(
                                RoundedRectangle(cornerRadius: AppRadius.strip, style: .continuous)
                                    .fill(palette.accentGradient)
                                    .shadow(color: palette.accent.opacity(0.30), radius: 14, y: 6)
                            )
                    }
                    .buttonStyle(SpringPressButtonStyle())
                    .padding(.horizontal, AppSpacing.pageHorizontal)
                    .padding(.vertical, 12)
                }
                .background(palette.canvas)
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
        if !trimmed.isEmpty && timerGridSeriesCards(trimmedQuery: trimmed).isEmpty {
            vm.startCompanionTimer(
                seriesId: nil,
                customTitle: trimmed,
                categoryKey: customCategory,
                stageId: vm.activeStage.id
            )
        } else {
            let sid = selectedSeriesId ?? vm.visibleSeries(forStage: vm.activeStage.id).first?.id
            let ser = sid.flatMap { vm.series(id: $0) }
            let resolvedStage = sid.flatMap { vm.roadmap.stageForSeries(id: $0)?.id } ?? vm.activeStage.id
            vm.startCompanionTimer(
                seriesId: sid,
                customTitle: nil,
                categoryKey: ser?.categoryKey ?? .storybook,
                stageId: resolvedStage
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
