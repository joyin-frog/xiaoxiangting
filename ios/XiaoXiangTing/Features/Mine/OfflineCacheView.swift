import SwiftUI
import XiaoXiangTingCore

// MARK: - Storage Segment Identifier

private enum StorageSegment: String, CaseIterable, Identifiable {
    case queue
    case series
    case auto

    var id: String { rawValue }

    var label: String {
        switch self {
        case .queue: return "今日队列保护"
        case .series: return "固定系列缓存"
        case .auto: return "自动边播缓存"
        }
    }

    var color: Color {
        switch self {
        case .queue: return Color(hex: "#2563EB")
        case .series: return Color(hex: "#10B981")
        case .auto: return Color(hex: "#F59E0B")
        }
    }
}

private enum CacheButtonMorphState: Equatable {
    case idle
    case downloading
    case done
}

// MARK: - OfflineCacheView (Interactive 3-Color Storage Meter + Morph Cache Button + Series Management)

public struct OfflineCacheView: View {
    public let vm: AppViewModel

    @Environment(\.dismiss) private var dismiss
    @Namespace private var quotaNamespace
    @State private var highlightedSegment: StorageSegment? = nil
    @State private var buttonMorphState: CacheButtonMorphState = .idle
    @State private var showClearAllAlert: Bool = false
    @State private var pendingDeleteSeries: CachedSeriesSummary? = nil

    public init(vm: AppViewModel) {
        self.vm = vm
    }

    private var palette: SkyPalette { vm.palette }

    public var body: some View {
        let breakdown = vm.cacheStorageBreakdown

        GeometryReader { outerGeo in
            let topInset = outerGeo.safeAreaInsets.top
            ZStack(alignment: .top) {
                palette.canvas.ignoresSafeArea()

                FixedSkyGradientBackdrop(mood: vm.currentMood, height: topInset + 220)

                VStack(spacing: 0) {
                    topBar(breakdown: breakdown)
                        .padding(.horizontal, AppSpacing.pageHorizontal)
                        .padding(.top, 8)
                        .padding(.bottom, 8)

                    ScrollView(showsIndicators: false) {
                        ZStack(alignment: .top) {
                            ScrollingSkyDecorations(mood: vm.currentMood, height: 140)

                            VStack(alignment: .leading, spacing: 20) {
                                storageMeterCard(breakdown: breakdown)
                                quotaSelectorSection
                                autoCacheToggleRow
                                cachedSeriesSection
                            }
                            .padding(.horizontal, AppSpacing.pageHorizontal)
                            .padding(.top, 8)
                            .padding(.bottom, AppSpacing.bottomScrollClearance)
                        }
                        .trackScrollOffset(coordinateSpaceName: "offlineCacheScroll") { offset in
                            vm.handleScrollOffset(offset)
                        }
                    }
                    .coordinateSpace(name: "offlineCacheScroll")
                    .trackAppScrollOffset { offset in
                        vm.handleScrollOffset(offset)
                    }
                }
            }
        }
        .navigationBarHidden(true)
        .enableInteractivePopGesture()
        .confirmationDialog(
            "清理系列缓存？",
            isPresented: Binding(
                get: { pendingDeleteSeries != nil },
                set: { if !$0 { pendingDeleteSeries = nil } }
            ),
            titleVisibility: .visible,
            presenting: pendingDeleteSeries
        ) { item in
            Button("清理「\(item.seriesName)」缓存", role: .destructive) {
                Haptics.medium()
                withAnimation(AppSpring.settle) {
                    vm.clearSeriesCache(item.seriesId)
                }
                pendingDeleteSeries = nil
            }
            Button("取消", role: .cancel) {
                pendingDeleteSeries = nil
            }
        } message: { item in
            Text("将释放 \(formatBytes(item.sizeBytes)) 空间，不会影响历史听读时长与收藏。")
        }
        .alert("清空全部离线缓存？", isPresented: $showClearAllAlert) {
            Button("取消", role: .cancel) {}
            Button("全部清空", role: .destructive) {
                Haptics.medium()
                withAnimation(AppSpring.settle) {
                    vm.clearAllCache()
                    highlightedSegment = nil
                }
            }
        } message: {
            Text("清空后不会影响你的历史听读时长与收藏，无网状态下将无法播放未重新缓存的音频。")
        }
    }

    // MARK: - Top Bar (Native Circular Icon-Only Controls)

    private func topBar(breakdown: CacheStorageBreakdown) -> some View {
        HStack {
            Button {
                Haptics.light()
                dismiss()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(palette.textSecondary)
                    .frame(width: 40, height: 40)
                    .appLiquidGlass(in: Circle(), interactive: true, isNight: palette.isNight)
            }
            .appGlassButtonStyle()
            .accessibilityLabel("返回")

            Spacer()

            Text("离线缓存")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(palette.textPrimary)

            Spacer()

            Button {
                Haptics.light()
                showClearAllAlert = true
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(breakdown.totalBytes > 0 ? palette.destructive : palette.textMuted)
                    .frame(width: 40, height: 40)
                    .appLiquidGlass(in: Circle(), interactive: breakdown.totalBytes > 0, isNight: palette.isNight)
            }
            .disabled(breakdown.totalBytes == 0)
            .appGlassButtonStyle()
            .accessibilityLabel("清空离线缓存")
        }
    }

    // MARK: - Interactive 3-Color Storage Meter + Morphing "一键缓存今日队列" Button

    private func storageMeterCard(breakdown: CacheStorageBreakdown) -> some View {
        let usedPct = Int((breakdown.usedRatio * 100).rounded())

        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("已占用空间")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(palette.textSecondary)

                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(formatBytes(breakdown.totalBytes))
                            .font(.system(size: 28, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(palette.textPrimary)
                            .contentTransition(.numericText())
                        Text("/ \(vm.cacheQuota.displayName)")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(palette.textSecondary)
                    }
                }

                Spacer()

                Text("\(usedPct)%")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(palette.accent)
            }

            // Highlighted Segment Floating Pill Readout
            if let seg = highlightedSegment {
                let bytes = segmentBytes(seg, in: breakdown)
                HStack(spacing: 6) {
                    Circle().fill(seg.color).frame(width: 8, height: 8)
                    Text("\(seg.label) · \(formatBytes(bytes))")
                        .font(.system(size: 12, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(palette.textPrimary)
                    Spacer()
                    Button("清除高亮") {
                        withAnimation(AppSpring.settle) { highlightedSegment = nil }
                    }
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(palette.accent)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(Capsule().fill(palette.isNight ? Color.white.opacity(0.09) : Color.white.opacity(0.90)))
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }

            // 3-Color Interactive Segmented Storage Bar
            GeometryReader { geo in
                let activeSegments = (breakdown.queueBytes > 0 ? 1 : 0)
                    + (breakdown.seriesBytes > 0 ? 1 : 0)
                    + (breakdown.autoBytes > 0 ? 1 : 0)
                let spacingTotal = CGFloat(max(0, activeSegments - 1)) * 3.0
                let usableW = max(1, geo.size.width - 4 - spacingTotal)
                let quota = Double(max(1, breakdown.quotaBytes))
                let qRatio = min(1.0, Double(breakdown.queueBytes) / quota)
                let sRatio = min(max(0, 1.0 - qRatio), Double(breakdown.seriesBytes) / quota)
                let aRatio = min(max(0, 1.0 - qRatio - sRatio), Double(breakdown.autoBytes) / quota)

                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(palette.isNight ? Color.white.opacity(0.10) : Color.white.opacity(0.85))

                    HStack(spacing: 3) {
                        if breakdown.queueBytes > 0 {
                            segmentBar(.queue, width: max(8, usableW * qRatio))
                        }
                        if breakdown.seriesBytes > 0 {
                            segmentBar(.series, width: max(8, usableW * sRatio))
                        }
                        if breakdown.autoBytes > 0 {
                            segmentBar(.auto, width: max(8, usableW * aRatio))
                        }
                    }
                    .padding(2)
                }
                .clipShape(Capsule())
            }
            .frame(height: 15)
            .animation(AppSpring.settle, value: breakdown)

            // Interactive 3-Segment Legend Buttons
            HStack(spacing: 8) {
                ForEach(StorageSegment.allCases) { seg in
                    let isSel = highlightedSegment == seg
                    let dimmed = highlightedSegment != nil && !isSel
                    Button {
                        Haptics.selection()
                        withAnimation(AppSpring.settle) {
                            highlightedSegment = isSel ? nil : seg
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Circle().fill(seg.color).frame(width: 7, height: 7)
                            Text(seg.label)
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(palette.textPrimary)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(
                            Capsule()
                                .fill(isSel ? seg.color.opacity(0.18) : (palette.isNight ? Color.white.opacity(0.06) : Color.white.opacity(0.75)))
                        )
                        .opacity(dimmed ? 0.42 : 1.0)
                    }
                    .buttonStyle(.plain)
                }
            }

            // Loading -> Success Morphing "一键缓存今日队列" Button (Fixed Height Zero Jitter!)
            morphQueueCacheButton
        }
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: AppRadius.bridge, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: palette.isNight
                            ? [Color(hex: "#1B2E52"), Color(hex: "#13203B")]
                            : (palette.isAfternoon
                               ? [Color(hex: "#FFE9CE"), Color(hex: "#FFF5EA")]
                               : [Color(hex: "#E2F0FF"), Color(hex: "#EEF6FF"), Color(hex: "#F8FBFF")]),
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: AppRadius.bridge, style: .continuous)
                        .strokeBorder(palette.borderHairline, lineWidth: 1)
                )
        )
    }

    private func segmentBar(_ seg: StorageSegment, width: CGFloat) -> some View {
        let isSel = highlightedSegment == seg
        let dimmed = highlightedSegment != nil && !isSel
        return Capsule()
            .fill(seg.color)
            .frame(width: width)
            .opacity(dimmed ? 0.35 : 1.0)
            .onTapGesture {
                Haptics.selection()
                withAnimation(AppSpring.settle) {
                    highlightedSegment = isSel ? nil : seg
                }
            }
    }

    private func segmentBytes(_ seg: StorageSegment, in breakdown: CacheStorageBreakdown) -> Int64 {
        switch seg {
        case .queue: return breakdown.queueBytes
        case .series: return breakdown.seriesBytes
        case .auto: return breakdown.autoBytes
        }
    }

    private var morphQueueCacheButton: some View {
        let completed = vm.todayQueueCacheProgress.completed
        let total = max(1, vm.todayQueueCacheProgress.total)
        let progressFrac = min(1.0, Double(completed) / Double(total))
        let isQueueEmpty = vm.todayQueue.isEmpty

        return Button {
            guard buttonMorphState == .idle && !vm.isCachingTodayQueue && !isQueueEmpty else { return }
            Haptics.medium()
            withAnimation(AppSpring.soft) {
                buttonMorphState = .downloading
            }
            Task {
                let result = await vm.cacheTodayQueue()
                if result.failed > 0 {
                    withAnimation(AppSpring.soft) {
                        buttonMorphState = .idle
                    }
                    if result.cached > 0 {
                        vm.showToast("已缓存 \(result.cached) 首，\(result.failed) 首失败")
                    } else {
                        vm.showToast("缓存失败，请检查网络连接与云盘配置")
                    }
                } else if result.cached > 0 {
                    withAnimation(AppSpring.pop) {
                        buttonMorphState = .done
                    }
                    try? await Task.sleep(nanoseconds: 1_800_000_000)
                    withAnimation(AppSpring.soft) {
                        buttonMorphState = .idle
                    }
                } else {
                    withAnimation(AppSpring.soft) {
                        buttonMorphState = .idle
                    }
                }
            }
        } label: {
            ZStack {
                switch buttonMorphState {
                case .idle:
                    Capsule()
                        .fill(isQueueEmpty ? AnyShapeStyle(palette.textTertiary.opacity(0.35)) : AnyShapeStyle(palette.accentGradient))
                case .downloading:
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(palette.accent.opacity(0.28))
                            Capsule()
                                .fill(palette.accentGradient)
                                .frame(width: max(24, geo.size.width * progressFrac))
                                .animation(AppSpring.settle, value: progressFrac)
                        }
                    }
                case .done:
                    Capsule()
                        .fill(Color(hex: "#16A34A"))
                }

                HStack(spacing: 7) {
                    switch buttonMorphState {
                    case .idle:
                        Image(systemName: "arrow.down.circle.fill")
                            .font(.system(size: 14, weight: .bold))
                        Text(isQueueEmpty ? "今日暂无待缓存曲目" : "一键缓存今日队列")
                            .font(.system(size: 14, weight: .bold))
                    case .downloading:
                        ProgressView()
                            .tint(.white)
                            .controlSize(.small)
                        Text("缓存中 \(completed)/\(total)")
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .monospacedDigit()
                    case .done:
                        Image(systemName: "checkmark")
                            .font(.system(size: 14, weight: .bold))
                        Text("今日队列已缓存")
                            .font(.system(size: 14, weight: .bold))
                    }
                }
                .foregroundStyle(.white)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 44)
        }
        .disabled(isQueueEmpty)
        .buttonStyle(SpringPressButtonStyle())
    }

    // MARK: - Quota Selector (500MB / 1GB / 2GB / 5GB)

    private var quotaSelectorSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("缓存容量上限")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(palette.textSecondary)

            HStack(spacing: 4) {
                ForEach(CacheQuotaOption.allCases) { option in
                    let active = vm.cacheQuota == option
                    Button {
                        Haptics.selection()
                        withAnimation(AppSpring.settle) {
                            vm.setCacheQuota(option)
                        }
                    } label: {
                        Text(option.displayName)
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(active ? .white : palette.textPrimary)
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: 38)
                            .background {
                                if active {
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .fill(palette.accent)
                                        .matchedGeometryEffect(id: "cacheQuotaPill", in: quotaNamespace)
                                }
                            }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(4)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(palette.cardNeutral)
            )
        }
    }

    // MARK: - Auto-Cache While Playing Toggle

    private var autoCacheToggleRow: some View {
        Toggle(isOn: Binding(
            get: { vm.settings.autoCacheWhilePlaying },
            set: { vm.setAutoCacheWhilePlaying($0) }
        )) {
            Text("边播边自动离线缓存")
                .font(AppTypography.bodyCard)
                .foregroundStyle(palette.textPrimary)
        }
        .tint(palette.accent)
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: AppRadius.tile, style: .continuous)
                .fill(palette.cardNeutral)
        )
    }

    // MARK: - Cached Series List

    private var cachedSeriesSection: some View {
        let summaries = vm.cachedSeriesSummaries
        return VStack(alignment: .leading, spacing: 10) {
            Text("已缓存系列（\(summaries.count)）")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(palette.textSecondary)

            if summaries.isEmpty {
                Text("暂无离线缓存")
                    .font(AppTypography.bodyMeta)
                    .foregroundStyle(palette.textSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                    .background(
                        RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                            .fill(palette.cardNeutral)
                    )
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(summaries.enumerated()), id: \.element.id) { idx, item in
                        HStack(spacing: 12) {
                            CategoryIconBadge(categoryKey: item.categoryKey, isNight: palette.isNight, size: 40, cornerRadius: 12)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.seriesName)
                                    .font(AppTypography.bodyCard)
                                    .foregroundStyle(palette.textPrimary)
                                    .lineLimit(1)
                                Text("已缓存 \(item.cachedTrackCount)/\(item.totalTrackCount) 集 · \(formatBytes(item.sizeBytes))")
                                    .font(AppTypography.bodyMeta)
                                    .monospacedDigit()
                                    .foregroundStyle(palette.textSecondary)
                            }

                            Spacer(minLength: 4)

                            Button {
                                Haptics.light()
                                pendingDeleteSeries = item
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(palette.destructive)
                                    .frame(width: 34, height: 34)
                                    .background(Circle().fill(palette.destructive.opacity(palette.isNight ? 0.16 : 0.10)))
                                    .frame(minWidth: 44, minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(SpringPressButtonStyle())
                            .accessibilityLabel("清理\(item.seriesName)缓存")
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)

                        if idx < summaries.count - 1 {
                            Divider()
                                .overlay(palette.borderHairline)
                                .padding(.leading, 66)
                        }
                    }
                }
                .background(
                    RoundedRectangle(cornerRadius: AppRadius.tile, style: .continuous)
                        .fill(palette.cardNeutral)
                )
            }
        }
    }
}
