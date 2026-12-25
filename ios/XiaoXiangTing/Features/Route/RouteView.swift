import SwiftUI
import XiaoXiangTingCore

// MARK: - Search Scope

private enum RouteSearchScope: String, CaseIterable, Identifiable {
    case current
    case all

    var id: String { rawValue }
    var title: String {
        switch self {
        case .current: return "当前"
        case .all: return "全部"
        }
    }
}

// MARK: - RouteView (7-Stage Roadmap & NAS Library)

public struct RouteView: View {
    public let vm: AppViewModel

    @State private var searchQuery: String = ""
    @Namespace private var scopeNamespace
    @State private var searchScope: RouteSearchScope = .current
    @State private var showStageSwitcher: Bool = false
    @State private var showHiddenSeriesSheet: Bool = false
    @State private var selectedSeriesForDetail: RoadmapSeries? = nil
    @State private var pullRefreshArmed: Bool = false
    @State private var isPullRefreshing: Bool = false

    public init(vm: AppViewModel) {
        self.vm = vm
    }

    private var palette: SkyPalette { vm.palette }
    private var activeStage: RoadmapStage { vm.activeStage }
    private var stageStyle: StageThemeStyle { activeStage.themeStyle }

    private var trimmedQuery: String {
        searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var displayedSeries: [(series: RoadmapSeries, stage: RoadmapStage)] {
        let pool: [(RoadmapSeries, RoadmapStage)]
        if searchScope == .current {
            pool = vm.visibleSeries(forStage: activeStage.id).map { ($0, activeStage) }
        } else {
            pool = vm.orderedStages.flatMap { st in
                vm.visibleSeries(forStage: st.id).map { ($0, st) }
            }
        }
        guard !trimmedQuery.isEmpty else {
            return pool
        }
        return pool.filter { item in
            let haystack = "\(item.0.name) \(item.0.categoryLabel) \(item.1.name)".lowercased()
            return haystack.contains(trimmedQuery)
        }
    }

    private var matchedTracks: [TrackRecord] {
        guard !trimmedQuery.isEmpty else { return [] }
        let pool = vm.tracks.filter { !$0.isMissing && !vm.isSeriesHidden($0.seriesId) }
        let scoped = (searchScope == .current)
            ? pool.filter { $0.stageId == activeStage.id }
            : pool
        return Array(
            scoped.filter { tr in
                let serName = vm.seriesName(for: tr.seriesId)
                return "\(tr.displayTitle) \(serName)".lowercased().contains(trimmedQuery)
            }.prefix(12)
        )
    }

    private var isCloudBusy: Bool {
        vm.isScanningLibrary || vm.isScanningBaiduPan || isPullRefreshing
    }

    private func handleRouteScrollOffset(_ offset: CGFloat) {
        vm.handleScrollOffset(offset)
        guard vm.hasAnyCloudSource else { return }
        if offset < -72 && !pullRefreshArmed && !isCloudBusy {
            pullRefreshArmed = true
            isPullRefreshing = true
            Haptics.medium()
            Task {
                await vm.refreshAllAudioSources()
                await MainActor.run {
                    withAnimation(AppSpring.soft) {
                        isPullRefreshing = false
                    }
                }
            }
        } else if offset > -16 && pullRefreshArmed {
            pullRefreshArmed = false
        }
    }

    public var body: some View {
        let foundTracks = matchedTracks
        let hiddenCount = vm.hiddenSeriesList.count

        NavigationStack {
            GeometryReader { outerGeo in
                let topInset = outerGeo.safeAreaInsets.top
                ZStack(alignment: .top) {
                    palette.canvas.ignoresSafeArea()

                    FixedSkyGradientBackdrop(mood: vm.currentMood, height: topInset + 220)

                    ScrollView(showsIndicators: false) {
                        ZStack(alignment: .top) {
                            ScrollingSkyDecorations(mood: vm.currentMood, height: topInset + 175)

                            VStack(alignment: .leading, spacing: AppSpacing.sectionGap) {
                                headerSection
                                stageQuickProgressStrip
                                searchSection
                                seriesFolderGridSection(hasHiddenSeries: hiddenCount > 0)

                                if !trimmedQuery.isEmpty && !foundTracks.isEmpty {
                                    matchedTracksSection(foundTracks)
                                }

                                if hiddenCount > 0 {
                                    hiddenSeriesFooterButton(count: hiddenCount)
                                }
                            }
                            .padding(.horizontal, AppSpacing.pageHorizontal)
                            .padding(.top, topInset + 10)
                            .padding(.bottom, AppSpacing.bottomScrollClearance)
                        }
                        .trackScrollOffset(coordinateSpaceName: "routeScroll") { offset in
                            handleRouteScrollOffset(offset)
                        }
                    }
                    .coordinateSpace(name: "routeScroll")
                    .trackAppScrollOffset { offset in
                        handleRouteScrollOffset(offset)
                    }
                    .ignoresSafeArea(edges: .top)

                    if vm.hasAnyCloudSource && isCloudBusy {
                        ProgressView()
                            .controlSize(.small)
                            .tint(palette.accent)
                            .frame(width: 36, height: 36)
                            .appLiquidGlass(in: Circle(), isNight: palette.isNight)
                            .accessibilityLabel("刷新曲库")
                            .padding(.top, topInset + 6)
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }

                    StatusBarFadeOverlay(mood: vm.currentMood, topInset: topInset)
                }
            }
            .navigationBarHidden(true)
            .navigationDestination(item: $selectedSeriesForDetail) { series in
                SeriesDetailView(vm: vm, series: series)
            }
            .sheet(isPresented: $showStageSwitcher) {
                StageSwitcherSheet(vm: vm)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showHiddenSeriesSheet) {
                HiddenSeriesManagerSheet(vm: vm)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            }
        }
    }

    // MARK: - Header

    private var headerSection: some View {
        HStack(alignment: .center, spacing: 10) {
            Text("路线")
                .font(AppTypography.pageTitle)
                .foregroundStyle(palette.textPrimary)

            Spacer()

            Button {
                Haptics.light()
                showStageSwitcher = true
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(palette.textSecondary)
                    .frame(width: 40, height: 40)
                    .appLiquidGlass(in: Circle(), interactive: true, isNight: palette.isNight)
            }
            .appGlassButtonStyle()
            .accessibilityLabel("切换阶段与目标")
        }
    }

    // MARK: - Search & 2-Capsule Scope (当前 / 全部)

    private var searchSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(palette.accent)

                TextField(
                    searchScope == .current
                        ? "搜 \(activeStage.name) 绘本、动画或系列..."
                        : "搜全部阶段绘本、动画或系列...",
                    text: $searchQuery
                )
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(palette.textPrimary)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

                if !searchQuery.isEmpty {
                    Button {
                        Haptics.light()
                        searchQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 16))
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
                    .overlay(
                        RoundedRectangle(cornerRadius: AppRadius.strip, style: .continuous)
                            .strokeBorder(palette.borderHairline, lineWidth: 1)
                    )
            )

            HStack(spacing: 8) {
                HStack(spacing: 2) {
                    ForEach(RouteSearchScope.allCases) { scope in
                        let active = searchScope == scope
                        Button {
                            Haptics.selection()
                            withAnimation(AppSpring.settle) {
                                searchScope = scope
                            }
                        } label: {
                            Text(scope.title)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(active ? .white : palette.textSecondary)
                                .padding(.horizontal, 16)
                                .frame(minHeight: 34)
                                .background {
                                    if active {
                                        Capsule()
                                            .fill(palette.accent)
                                            .matchedGeometryEffect(id: "routeScopePill", in: scopeNamespace)
                                    }
                                }
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(3)
                .background(Capsule().fill(palette.cardNeutral))

                Spacer()

                if searchScope == .all {
                    Text("共 \(vm.orderedStages.count) 个阶段")
                        .font(AppTypography.bodyMeta)
                        .foregroundStyle(palette.textSecondary)
                } else if !activeStage.isBrowseOnly {
                    Text(activeStage.vocabRange)
                        .font(AppTypography.bodyMeta)
                        .foregroundStyle(palette.textSecondary)
                } else {
                    Text("时长计入当前阶段")
                        .font(AppTypography.labelMicro)
                        .foregroundStyle(palette.textSecondary)
                }
            }
        }
    }

    // MARK: - Compact Stage Progress Strip

    @ViewBuilder
    private var stageQuickProgressStrip: some View {
        Button {
            Haptics.light()
            showStageSwitcher = true
        } label: {
            if !activeStage.isBrowseOnly {
                let progress = vm.stageProgress(for: activeStage.id)
                let target = vm.targetHours(for: activeStage.id)
                let pct = Int((progress.progressRatio * 100).rounded())

                VStack(spacing: 8) {
                    HStack {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(stageStyle.dot)
                                .frame(width: 8, height: 8)
                            Text("\(activeStage.name) · 累计输入")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(stageStyle.pillText(isNight: palette.isNight))
                        }
                        Spacer()
                        Text("\(formatHours(progress.totalHours)) / \(target)H · \(pct)%")
                            .font(.system(size: 12.5, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(palette.textPrimary)
                    }

                    GeometryReader { geo in
                        let audioRatio = target > 0 ? min(1.0, (Double(progress.audioSec) / 3600.0) / Double(target)) : 0
                        let manualRatio = target > 0 ? min(max(0, 1.0 - audioRatio), (Double(progress.manualMin) / 60.0) / Double(target)) : 0
                        let gap: CGFloat = (audioRatio > 0 && manualRatio > 0) ? 2 : 0
                        let usableW = max(0, geo.size.width - gap)
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(palette.isNight ? Color.white.opacity(0.10) : Color.white.opacity(0.80))
                            HStack(spacing: 2) {
                                if audioRatio > 0 {
                                    Capsule()
                                        .fill(LinearGradient(colors: [stageStyle.gradientFrom, stageStyle.gradientTo], startPoint: .leading, endPoint: .trailing))
                                        .frame(width: max(6, usableW * audioRatio))
                                }
                                if manualRatio > 0 {
                                    Capsule()
                                        .fill(LinearGradient(colors: [Color(hex: "#FCD34D"), Color(hex: "#F59E0B")], startPoint: .leading, endPoint: .trailing))
                                        .frame(width: max(6, usableW * manualRatio))
                                }
                            }
                        }
                        .clipShape(Capsule())
                    }
                    .frame(height: 8)
                }
                .padding(14)
                .background(
                    RoundedRectangle(cornerRadius: AppRadius.row, style: .continuous)
                        .fill(stageStyle.pillBackground(isNight: palette.isNight))
                        .overlay(
                            RoundedRectangle(cornerRadius: AppRadius.row, style: .continuous)
                                .strokeBorder(stageStyle.dot.opacity(palette.isNight ? 0.22 : 0.14), lineWidth: 1)
                        )
                )
            } else {
                HStack(spacing: 8) {
                    Circle()
                        .fill(stageStyle.dot)
                        .frame(width: 8, height: 8)
                    Text(activeStage.name)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(stageStyle.pillText(isNight: palette.isNight))
                    Spacer()
                    Text("时长计入当前阶段")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(palette.textSecondary)
                }
                .padding(14)
                .background(
                    RoundedRectangle(cornerRadius: AppRadius.row, style: .continuous)
                        .fill(stageStyle.pillBackground(isNight: palette.isNight))
                        .overlay(
                            RoundedRectangle(cornerRadius: AppRadius.row, style: .continuous)
                                .strokeBorder(stageStyle.dot.opacity(palette.isNight ? 0.22 : 0.14), lineWidth: 1)
                        )
                )
            }
        }
        .buttonStyle(SpringPressButtonStyle(pressedScale: 0.98))
    }

    // MARK: - 2-Column Plan A Semantic Pastel Folders

    private func seriesFolderGridSection(hasHiddenSeries: Bool) -> some View {
        let items = displayedSeries
        let sectionHeading: String = {
            if !trimmedQuery.isEmpty {
                return "匹配系列（\(items.count)）"
            }
            if searchScope == .all {
                return "全部阶段素材（\(items.count)）"
            }
            return "\(activeStage.name) 素材（\(items.count)）"
        }()

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(sectionHeading)
                    .font(AppTypography.sectionTitle)
                    .foregroundStyle(palette.textPrimary)
                Spacer()
                if !trimmedQuery.isEmpty && searchScope == .current {
                    Button("搜全部阶段 ›") {
                        Haptics.selection()
                        withAnimation(AppSpring.soft) {
                            searchScope = .all
                        }
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(palette.accent)
                }
            }

            if items.isEmpty {
                EmptyStateCard(
                    title: trimmedQuery.isEmpty ? "该阶段暂无可见系列" : "未找到「\(searchQuery)」",
                    mood: vm.currentMood,
                    actionTitle: trimmedQuery.isEmpty
                        ? (hasHiddenSeries ? "恢复已隐藏系列" : nil)
                        : (searchScope == .current ? "在全部阶段搜索" : "清空搜索"),
                    onAction: {
                        if trimmedQuery.isEmpty {
                            if hasHiddenSeries {
                                showHiddenSeriesSheet = true
                            }
                        } else if searchScope == .current {
                            searchScope = .all
                        } else {
                            searchQuery = ""
                        }
                    }
                )
                .background(
                    RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                        .fill(palette.cardNeutral)
                )
            } else {
                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), spacing: AppSpacing.gridGutter),
                        GridItem(.flexible(), spacing: AppSpacing.gridGutter)
                    ],
                    spacing: 16
                ) {
                    ForEach(items, id: \.series.id) { pair in
                        seriesFolderCard(series: pair.series, stage: pair.stage)
                    }
                }
                .padding(.top, 4)
            }
        }
    }

    private func seriesFolderCard(series: RoadmapSeries, stage: RoadmapStage) -> some View {
        let cat = series.categoryKey
        let seriesTracks = vm.tracks(forSeries: series.id)
        let readCount = seriesTracks.filter(\.isRead).count
        let hrs = vm.seriesHours(for: series.id).totalHours
        let isCached = vm.isSeriesCached(series.id)
        let tileColor = cat.tileColor(isNight: palette.isNight)
        let accentColor = cat.accentColor(isNight: palette.isNight)

        return Button {
            Haptics.light()
            selectedSeriesForDetail = series
        } label: {
            ZStack(alignment: .topLeading) {
                // Subtle pastel folder ear tab
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(tileColor)
                    .frame(width: 58, height: 14)
                    .offset(x: 12, y: -6)

                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .top) {
                        ZStack {
                            RoundedRectangle(cornerRadius: AppRadius.innerIcon, style: .continuous)
                                .fill(palette.isNight ? Color.white.opacity(0.09) : Color.white.opacity(0.86))
                            ClayIconImage(cat.assetName, fallbackSymbol: cat.fallbackSymbol, fallbackColor: accentColor)
                                .padding(6)
                        }
                        .frame(width: 42, height: 42)

                        Spacer(minLength: 4)

                        VStack(alignment: .trailing, spacing: 4) {
                            Text(series.categoryLabel)
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(accentColor)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(
                                    Capsule()
                                        .fill(palette.isNight ? Color.black.opacity(0.24) : Color.white.opacity(0.82))
                                )

                            if isCached {
                                Image(systemName: "arrow.down.circle.fill")
                                    .font(.system(size: 12))
                                    .foregroundStyle(palette.qualifiedText)
                            }
                        }
                    }

                    Spacer(minLength: 4)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(series.name)
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundStyle(palette.textPrimary)
                            .lineLimit(1)

                        if series.externalOnly {
                            Text("\(formatHours(hrs))H · 点此记陪读")
                                .font(.system(size: 11, weight: .medium))
                                .monospacedDigit()
                                .foregroundStyle(palette.textSecondary)
                                .lineLimit(1)
                        } else if !seriesTracks.isEmpty {
                            Text("已读 \(readCount)/\(seriesTracks.count) · \(formatHours(hrs))H")
                                .font(.system(size: 11, weight: .medium))
                                .monospacedDigit()
                                .foregroundStyle(palette.textSecondary)
                                .lineLimit(1)
                        } else {
                            Text(searchScope == .all ? "\(stage.name) · 待扫库" : "待扫库 · 点此查看")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(palette.textSecondary)
                                .lineLimit(1)
                        }
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, minHeight: 122, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: AppRadius.tile, style: .continuous)
                        .fill(tileColor)
                        .overlay(
                            RoundedRectangle(cornerRadius: AppRadius.tile, style: .continuous)
                                .strokeBorder(
                                    palette.isNight ? Color.white.opacity(0.08) : Color.white.opacity(0.85),
                                    lineWidth: 1
                                )
                        )
                )
            }
        }
        .buttonStyle(SpringPressButtonStyle(pressedScale: 0.96))
        .contextMenu {
            Button {
                vm.openCompanionLauncher(seriesId: series.id, initialTab: .timer)
            } label: {
                Label("开始陪读计时", systemImage: "timer")
            }

            if !series.externalOnly && !seriesTracks.isEmpty {
                Button {
                    Task {
                        if isCached {
                            vm.clearSeriesCache(series.id)
                        } else {
                            await vm.cacheSeries(series.id)
                        }
                    }
                } label: {
                    Label(isCached ? "清理离线缓存" : "离线缓存", systemImage: isCached ? "trash" : "arrow.down.circle")
                }
            }

            Button(role: .destructive) {
                withAnimation(AppSpring.soft) {
                    vm.setSeriesHidden(series.id, hidden: true)
                }
            } label: {
                Label("隐藏此系列", systemImage: "eye.slash")
            }
        }
    }

    // MARK: - Matched Tracks (during search)

    private func matchedTracksSection(_ tracks: [TrackRecord]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("匹配单集（\(tracks.count)）")
                .font(AppTypography.sectionTitle)
                .foregroundStyle(palette.textPrimary)

            VStack(spacing: 0) {
                ForEach(Array(tracks.enumerated()), id: \.element.id) { index, track in
                    let isUnavailableOffline = vm.networkMode == .offline && !track.isCachedLocally && vm.offlineCacheEntries[track.id] == nil
                    HStack(spacing: 12) {
                        Button {
                            vm.playTrack(track, source: .series, switchToFocus: false)
                        } label: {
                            HStack(spacing: 10) {
                                CategoryIconBadge(categoryKey: track.categoryKey, isNight: palette.isNight, size: 36, cornerRadius: 11)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(track.displayTitle)
                                        .font(AppTypography.bodyCard)
                                        .foregroundStyle(palette.textPrimary)
                                        .lineLimit(1)
                                    Text("\(vm.seriesName(for: track.seriesId)) · \(formatMMSS(track.durationSec))")
                                        .font(AppTypography.bodyMeta)
                                        .monospacedDigit()
                                        .foregroundStyle(palette.textSecondary)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 4)
                            }
                            .opacity(isUnavailableOffline ? 0.45 : 1.0)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        UnifiedCheckCircle(
                            isChecked: track.isRead,
                            accentColor: palette.accent,
                            isNight: palette.isNight,
                            size: 28
                        ) {
                            vm.toggleTrackRead(track.id)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)

                    if index < tracks.count - 1 {
                        Divider()
                            .overlay(palette.borderHairline)
                            .padding(.leading, 60)
                    }
                }
            }
            .background(
                RoundedRectangle(cornerRadius: AppRadius.tile, style: .continuous)
                    .fill(palette.cardNeutral)
            )
        }
    }

    // MARK: - Hidden Series Recovery Entry

    private func hiddenSeriesFooterButton(count: Int) -> some View {
        Button {
            Haptics.light()
            showHiddenSeriesSheet = true
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "eye.slash")
                    .font(.system(size: 13, weight: .semibold))
                Text("管理已隐藏系列（\(count) 个）")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(palette.textSecondary)
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
            .background(
                RoundedRectangle(cornerRadius: AppRadius.row, style: .continuous)
                    .fill(palette.cardNeutral)
            )
        }
        .buttonStyle(SpringPressButtonStyle())
    }
}

// MARK: - In-Tab SeriesDetailView (Stays Inside Route Tab!)

public struct SeriesDetailView: View {
    public let vm: AppViewModel
    public let series: RoadmapSeries

    @Environment(\.dismiss) private var dismiss
    @State private var selectedSubLevel: String = "全部"
    @State private var showSeriesSettingsSheet: Bool = false
    @State private var showFolderBindingSheet: Bool = false
    @State private var isCachingThisSeries: Bool = false

    public init(vm: AppViewModel, series: RoadmapSeries) {
        self.vm = vm
        self.series = series
    }

    private var palette: SkyPalette { vm.palette }
    private var cat: CategoryKey { series.categoryKey }
    private var allTracks: [TrackRecord] { vm.tracks(forSeries: series.id) }
    private var isCached: Bool { vm.isSeriesCached(series.id) }
    private var isGroupedByFolder: Bool { vm.isSeriesGroupedByFolder(series.id) }

    private var availableSubLevels: [String] {
        let raw = series.subLevels.filter { $0 != "全部" }
        return raw.count > 1 ? (["全部"] + raw) : []
    }

    private var filteredTracks: [TrackRecord] {
        guard selectedSubLevel != "全部" else { return allTracks }
        return allTracks.filter { $0.subLevel == selectedSubLevel }
    }

    private var folderGroups: [(folderPath: String, folderName: String, tracks: [TrackRecord])] {
        let grouped = Dictionary(grouping: filteredTracks, by: \.folderPath)
        return grouped.keys.sorted().map { path in
            let list = grouped[path] ?? []
            let name = path.split(separator: "/").last.map(String.init) ?? path
            return (folderPath: path, folderName: name, tracks: list)
        }
    }

    public var body: some View {
        GeometryReader { outerGeo in
            let topInset = outerGeo.safeAreaInsets.top
            ZStack(alignment: .top) {
                palette.canvas.ignoresSafeArea()

                FixedSkyGradientBackdrop(mood: vm.currentMood, height: topInset + 220)

                VStack(spacing: 0) {
                    topNavigationBar
                        .padding(.horizontal, AppSpacing.pageHorizontal)
                        .padding(.top, 8)
                        .padding(.bottom, 8)

                    ScrollView(showsIndicators: false) {
                        ZStack(alignment: .top) {
                            ScrollingSkyDecorations(mood: vm.currentMood, height: 140)

                            VStack(alignment: .leading, spacing: AppSpacing.sectionGap) {
                                seriesHeroCard

                                if !availableSubLevels.isEmpty {
                                    subLevelSelector
                                }

                                if series.externalOnly || series.categoryKey == .app {
                                    externalAppGuideCard
                                } else if filteredTracks.isEmpty {
                                    EmptyStateCard(
                                        title: "暂未扫入本套音频",
                                        mood: vm.currentMood,
                                        actionTitle: "手动绑定目录",
                                        onAction: { showFolderBindingSheet = true }
                                    )
                                    .background(
                                        RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                                            .fill(palette.cardNeutral)
                                    )
                                } else if isGroupedByFolder {
                                    groupedFolderTrackList
                                } else {
                                    flatTrackList
                                }
                            }
                            .padding(.horizontal, AppSpacing.pageHorizontal)
                            .padding(.top, 8)
                            .padding(.bottom, AppSpacing.bottomScrollClearance)
                        }
                        .trackScrollOffset(coordinateSpaceName: "seriesDetailScroll") { offset in
                            withAnimation(AppSpring.soft) {
                                vm.handleScrollOffset(offset)
                            }
                        }
                    }
                    .coordinateSpace(name: "seriesDetailScroll")
                    .trackAppScrollOffset { offset in
                        withAnimation(AppSpring.soft) {
                            vm.handleScrollOffset(offset)
                        }
                    }
                }
            }
        }
        .navigationBarHidden(true)
        .enableInteractivePopGesture()
        .sheet(isPresented: $showSeriesSettingsSheet) {
            SeriesSettingsSheet(
                vm: vm,
                series: series,
                onOpenFolderBinding: {
                    showSeriesSettingsSheet = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                        showFolderBindingSheet = true
                    }
                },
                onHideSeries: {
                    vm.setSeriesHidden(series.id, hidden: true)
                    showSeriesSettingsSheet = false
                    dismiss()
                }
            )
            .presentationDetents([.height(310)])
            .presentationCornerRadius(28)
            .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showFolderBindingSheet) {
            FolderBindingSheet(vm: vm, preselectedSeries: series)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
    }

    // MARK: - Top Bar (Native Icon-Only Circular Buttons)

    private var topNavigationBar: some View {
        HStack(spacing: 8) {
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
            .accessibilityLabel("返回路线")

            Spacer()

            if !series.externalOnly {
                Button {
                    Haptics.light()
                    guard !isCachingThisSeries else { return }
                    Task {
                        if isCached {
                            withAnimation(AppSpring.settle) {
                                vm.clearSeriesCache(series.id)
                            }
                        } else {
                            isCachingThisSeries = true
                            await vm.cacheSeries(series.id)
                            isCachingThisSeries = false
                        }
                    }
                } label: {
                    Group {
                        if isCachingThisSeries {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Image(systemName: isCached ? "checkmark.circle.fill" : "arrow.down.circle")
                                .font(.system(size: 16.5, weight: .semibold))
                                .contentTransition(.symbolEffect(.replace))
                        }
                    }
                    .foregroundStyle(isCached ? palette.qualifiedText : palette.textSecondary)
                    .frame(width: 40, height: 40)
                    .appLiquidGlass(
                        in: Circle(),
                        interactive: true,
                        tint: isCached ? Color(hex: "#10B981", alpha: 0.20) : nil,
                        isNight: palette.isNight
                    )
                    .animation(AppSpring.settle, value: isCached)
                }
                .appGlassButtonStyle()
                .accessibilityLabel(isCached ? "已离线缓存，点击清理" : "离线缓存本套")
            }

            Button {
                Haptics.medium()
                vm.openCompanionLauncher(seriesId: series.id, initialTab: .timer)
            } label: {
                Image(systemName: "timer")
                    .font(.system(size: 15.5, weight: .semibold))
                    .foregroundStyle(palette.streakText)
                    .frame(width: 40, height: 40)
                    .appLiquidGlass(
                        in: Circle(),
                        interactive: true,
                        tint: Color(hex: "#F59E0B", alpha: 0.18),
                        isNight: palette.isNight
                    )
            }
            .appGlassButtonStyle()
            .accessibilityLabel("计时")

            Button {
                Haptics.light()
                showSeriesSettingsSheet = true
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 14.5, weight: .bold))
                    .foregroundStyle(palette.textSecondary)
                    .frame(width: 40, height: 40)
                    .appLiquidGlass(in: Circle(), interactive: true, isNight: palette.isNight)
            }
            .appGlassButtonStyle()
            .accessibilityLabel("系列设置")
        }
    }

    // MARK: - Hero Header

    private var seriesHeroCard: some View {
        let hours = vm.seriesHours(for: series.id)
        let readCnt = allTracks.filter(\.isRead).count

        return HStack(spacing: 14) {
            CategoryIconBadge(categoryKey: cat, isNight: palette.isNight, size: 54, cornerRadius: 18)

            VStack(alignment: .leading, spacing: 4) {
                Text(series.name)
                    .font(AppTypography.trackTitle)
                    .foregroundStyle(palette.textPrimary)
                    .lineLimit(2)

                HStack(spacing: 6) {
                    Text(series.categoryLabel)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(cat.accentColor(isNight: palette.isNight))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(cat.tileColor(isNight: palette.isNight)))

                    if !series.externalOnly {
                        Text("已读 \(readCnt)/\(allTracks.count)")
                            .font(AppTypography.bodyMeta)
                            .monospacedDigit()
                            .foregroundStyle(palette.textSecondary)
                    }

                    Text("累计 \(formatHours(hours.totalHours))H")
                        .font(AppTypography.bodyMeta)
                        .monospacedDigit()
                        .foregroundStyle(palette.textSecondary)
                }
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: - Sub-Level Selector

    private var subLevelSelector: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(availableSubLevels, id: \.self) { level in
                    let active = selectedSubLevel == level
                    Button {
                        Haptics.selection()
                        withAnimation(AppSpring.soft) {
                            selectedSubLevel = level
                        }
                    } label: {
                        Text(level)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(active ? .white : palette.textSecondary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(
                                Capsule()
                                    .fill(active ? palette.accent : palette.cardNeutral)
                            )
                    }
                    .buttonStyle(SpringPressButtonStyle())
                }
            }
        }
    }

    // MARK: - External APP Card (No audio files)

    private var externalAppGuideCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                ClayIconImage(AppAsset.categoryApp, fallbackSymbol: "ipad.landscape", fallbackColor: cat.accentColor(isNight: palette.isNight))
                    .frame(width: 44, height: 44)
                Text("外部融合 APP")
                    .font(AppTypography.sectionTitle)
                    .foregroundStyle(palette.textPrimary)
            }

            HStack(spacing: 10) {
                Button {
                    Haptics.medium()
                    vm.openCompanionLauncher(seriesId: series.id, initialTab: .timer)
                } label: {
                    Label("开启陪读计时", systemImage: "timer")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(Capsule().fill(palette.accentGradient))
                }
                .buttonStyle(SpringPressButtonStyle())

                Button {
                    Haptics.light()
                    vm.openCompanionLauncher(seriesId: series.id, initialTab: .manual)
                } label: {
                    Label("手动补录", systemImage: "square.and.pencil")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(palette.accent)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(Capsule().fill(palette.accentSoft))
                }
                .buttonStyle(SpringPressButtonStyle())
            }
        }
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                .fill(cat.tileColor(isNight: palette.isNight))
        )
    }

    // MARK: - Flat Track List (28pt UnifiedCheckCircle on Right, Zero Text Pills!)

    private var flatTrackList: some View {
        VStack(spacing: 0) {
            ForEach(Array(filteredTracks.enumerated()), id: \.element.id) { index, track in
                let isPlayingThis = vm.currentTrack?.id == track.id && vm.isPlaying
                let isOfflineUnavailable = vm.networkMode == .offline && !track.isCachedLocally && vm.offlineCacheEntries[track.id] == nil

                HStack(spacing: 12) {
                    Button {
                        Haptics.light()
                        vm.playTrack(track, source: .series, switchToFocus: false)
                    } label: {
                        HStack(spacing: 12) {
                            ZStack {
                                if isPlayingThis {
                                    Image(systemName: "waveform")
                                        .font(.system(size: 13, weight: .bold))
                                        .foregroundStyle(palette.accent)
                                } else {
                                    Text(String(format: "%02d", index + 1))
                                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                                        .monospacedDigit()
                                        .foregroundStyle(palette.textMuted)
                                }
                            }
                            .frame(width: 24)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(track.displayTitle)
                                    .font(AppTypography.bodyCard)
                                    .foregroundStyle(isPlayingThis ? palette.accent : palette.textPrimary)
                                    .lineLimit(1)

                                HStack(spacing: 6) {
                                    Text(formatMMSS(track.durationSec))
                                        .font(AppTypography.bodyMeta)
                                        .monospacedDigit()
                                        .foregroundStyle(palette.textSecondary)

                                    if let sub = track.subLevel, !sub.isEmpty, sub != "全部" {
                                        Text("· \(sub)")
                                            .font(AppTypography.bodyMeta)
                                            .foregroundStyle(palette.textSecondary)
                                    }

                                    if isOfflineUnavailable {
                                        Image(systemName: "icloud")
                                            .font(.system(size: 11))
                                            .foregroundStyle(palette.textMuted)
                                    }
                                }
                            }
                            Spacer(minLength: 4)
                        }
                        .opacity(isOfflineUnavailable ? 0.45 : 1.0)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    UnifiedCheckCircle(
                        isChecked: track.isRead,
                        accentColor: palette.accent,
                        isNight: palette.isNight,
                        size: 28
                    ) {
                        vm.toggleTrackRead(track.id)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(isPlayingThis ? palette.accentSoft.opacity(0.6) : Color.clear)

                if index < filteredTracks.count - 1 {
                    Divider()
                        .overlay(palette.borderHairline)
                        .padding(.leading, 50)
                }
            }
        }
        .background(
            RoundedRectangle(cornerRadius: AppRadius.tile, style: .continuous)
                .fill(palette.cardNeutral)
        )
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.tile, style: .continuous))
    }

    // MARK: - Grouped-by-Folder Track List

    private var groupedFolderTrackList: some View {
        let groups = folderGroups

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "folder.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(palette.accent)
                Text("已开启「按文件夹合并为 1 本」· 共 \(groups.count) 本")
                    .font(AppTypography.bodyMeta)
                    .foregroundStyle(palette.textSecondary)
            }

            VStack(spacing: 0) {
                ForEach(Array(groups.enumerated()), id: \.element.folderPath) { idx, group in
                    let allRead = !group.tracks.isEmpty && group.tracks.allSatisfy(\.isRead)
                    let totalSec = group.tracks.reduce(0) { $0 + $1.durationSec }

                    HStack(spacing: 12) {
                        Button {
                            if let first = group.tracks.first {
                                vm.playTrack(first, source: .series, switchToFocus: false)
                            }
                        } label: {
                            HStack(spacing: 12) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(cat.tileColor(isNight: palette.isNight))
                                    Image(systemName: "folder.fill")
                                        .font(.system(size: 15))
                                        .foregroundStyle(cat.accentColor(isNight: palette.isNight))
                                }
                                .frame(width: 36, height: 36)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(group.folderName)
                                        .font(AppTypography.bodyCard)
                                        .foregroundStyle(palette.textPrimary)
                                        .lineLimit(1)
                                    Text("\(group.tracks.count) 个音频 · 共 \(formatMMSS(totalSec))")
                                        .font(AppTypography.bodyMeta)
                                        .monospacedDigit()
                                        .foregroundStyle(palette.textSecondary)
                                }
                                Spacer(minLength: 4)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        UnifiedCheckCircle(
                            isChecked: allRead,
                            accentColor: palette.accent,
                            isNight: palette.isNight,
                            size: 28
                        ) {
                            let targetRead = !allRead
                            for tr in group.tracks where tr.isRead != targetRead {
                                vm.toggleTrackRead(tr.id)
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)

                    if idx < groups.count - 1 {
                        Divider()
                            .overlay(palette.borderHairline)
                            .padding(.leading, 62)
                    }
                }
            }
            .background(
                RoundedRectangle(cornerRadius: AppRadius.tile, style: .continuous)
                    .fill(palette.cardNeutral)
            )
            .clipShape(RoundedRectangle(cornerRadius: AppRadius.tile, style: .continuous))
        }
    }
}

// MARK: - Stage Switcher & Custom Goal Sheet

public struct StageSwitcherSheet: View {
    public let vm: AppViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var editingGoalStageId: String? = nil
    @State private var draftGoalHours: Int = 60

    public init(vm: AppViewModel) {
        self.vm = vm
    }

    private var palette: SkyPalette { vm.palette }

    public var body: some View {
        NavigationStack {
            ZStack {
                palette.canvas.ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 12) {
                        ForEach(vm.orderedStages) { stage in
                            stageCard(stage)
                        }
                    }
                    .padding(AppSpacing.pageHorizontal)
                    .padding(.bottom, 24)
                }
            }
            .navigationTitle("切换阶段与目标")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    if let stageId = editingGoalStageId {
                        Button {
                            Haptics.medium()
                            vm.updateStageGoal(stageId: stageId, targetHoursMin: draftGoalHours)
                            withAnimation(AppSpring.soft) {
                                editingGoalStageId = nil
                            }
                        } label: {
                            Image(systemName: "checkmark")
                        }
                        .tint(palette.accent)
                        .accessibilityLabel("保存目标")
                    } else {
                        Button {
                            Haptics.light()
                            dismiss()
                        } label: {
                            Image(systemName: "xmark")
                        }
                        .tint(palette.textSecondary)
                        .accessibilityLabel("关闭")
                    }
                }
            }
        }
    }

    private func stageCard(_ stage: RoadmapStage) -> some View {
        let style = stage.themeStyle
        let isActive = stage.id == vm.activeStage.id
        let stats = vm.stageProgress(for: stage.id)
        let goal = vm.targetHours(for: stage.id)
        let isEditingThis = editingGoalStageId == stage.id

        return VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Button {
                        Haptics.selection()
                        vm.setActiveStage(stage.id)
                        dismiss()
                    } label: {
                        HStack {
                            HStack(spacing: 8) {
                                Circle()
                                    .fill(style.dot)
                                    .frame(width: 10, height: 10)
                                Text(stage.name)
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundStyle(palette.textPrimary)
                                if isActive {
                                    Text("当前")
                                        .font(.system(size: 10.5, weight: .bold))
                                        .foregroundStyle(style.pillText(isNight: palette.isNight))
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 2)
                                        .background(Capsule().fill(palette.isNight ? Color.white.opacity(0.12) : Color.white.opacity(0.88)))
                                }
                            }

                            Spacer()

                            if stage.isBrowseOnly {
                                Text("拓展分类")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(palette.textSecondary)
                            } else {
                                Text("\(formatHours(stats.totalHours)) / \(goal)H")
                                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(palette.textPrimary)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if !stage.isBrowseOnly && !isEditingThis {
                        Button {
                            Haptics.light()
                            draftGoalHours = goal
                            withAnimation(AppSpring.soft) {
                                editingGoalStageId = stage.id
                            }
                        } label: {
                            Image(systemName: "pencil")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(palette.accent)
                                .frame(width: 30, height: 30)
                                .background(
                                    Circle()
                                        .fill(palette.isNight ? Color.white.opacity(0.08) : Color.white.opacity(0.88))
                                )
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(SpringPressButtonStyle())
                        .accessibilityLabel("自定义目标")
                    }
                }

                Button {
                    Haptics.selection()
                    vm.setActiveStage(stage.id)
                    dismiss()
                } label: {
                    VStack(alignment: .leading, spacing: 8) {
                        if !stage.isBrowseOnly {
                            GeometryReader { geo in
                                let ratio = min(1.0, stats.progressRatio)
                                ZStack(alignment: .leading) {
                                    Capsule().fill(palette.isNight ? Color.white.opacity(0.10) : Color.black.opacity(0.06))
                                    Capsule()
                                        .fill(LinearGradient(colors: [style.gradientFrom, style.gradientTo], startPoint: .leading, endPoint: .trailing))
                                        .frame(width: max(ratio > 0 ? 6 : 0, geo.size.width * ratio))
                                }
                            }
                            .frame(height: 6)
                        }

                        HStack {
                            Text("\(stage.vocabRange) · \(stage.phaseTarget)")
                                .font(AppTypography.bodyMeta)
                                .foregroundStyle(palette.textSecondary)
                            Spacer()
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            if !stage.isBrowseOnly && isEditingThis {
                Divider().overlay(palette.borderHairline)

                HStack(spacing: 10) {
                    Text("目标小时")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(palette.textSecondary)

                    Stepper(value: $draftGoalHours, in: 10...300, step: 5) {
                        Text("\(draftGoalHours) H")
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(palette.textPrimary)
                    }

                    Button("保存") {
                        Haptics.medium()
                        vm.updateStageGoal(stageId: stage.id, targetHoursMin: draftGoalHours)
                        withAnimation(AppSpring.soft) {
                            editingGoalStageId = nil
                        }
                    }
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(palette.accent))
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: AppRadius.row, style: .continuous)
                .fill(isActive ? style.pillBackground(isNight: palette.isNight) : palette.cardNeutral)
                .overlay(
                    RoundedRectangle(cornerRadius: AppRadius.row, style: .continuous)
                        .strokeBorder(isActive ? style.dot : palette.borderHairline, lineWidth: isActive ? 1.5 : 1)
                )
        )
    }
}

// MARK: - Series Settings Sheet (按文件夹合并为 1 本 + 手动绑定目录 + 隐藏)

private struct SeriesSettingsSheet: View {
    let vm: AppViewModel
    let series: RoadmapSeries
    let onOpenFolderBinding: () -> Void
    let onHideSeries: () -> Void

    @Environment(\.dismiss) private var dismiss

    private var palette: SkyPalette { vm.palette }

    var body: some View {
        NavigationStack {
            ZStack {
                palette.canvas.ignoresSafeArea()

                VStack(spacing: 14) {
                    VStack(spacing: 0) {
                        Toggle(isOn: Binding(
                            get: { vm.isSeriesGroupedByFolder(series.id) },
                            set: { vm.setSeriesGroupedByFolder(series.id, grouped: $0) }
                        )) {
                            Text("按文件夹合并为 1 本")
                                .font(AppTypography.bodyCard)
                                .foregroundStyle(palette.textPrimary)
                        }
                        .tint(palette.accent)
                        .padding(16)

                        Divider().overlay(palette.borderHairline)

                        Button {
                            Haptics.light()
                            onOpenFolderBinding()
                        } label: {
                            HStack {
                                Text("手动绑定目录")
                                    .font(AppTypography.bodyCard)
                                    .foregroundStyle(palette.textPrimary)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(palette.textSecondary)
                            }
                            .padding(16)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .background(
                        RoundedRectangle(cornerRadius: AppRadius.tile, style: .continuous)
                            .fill(palette.cardNeutral)
                    )

                    Button(role: .destructive) {
                        Haptics.medium()
                        onHideSeries()
                    } label: {
                        HStack {
                            Image(systemName: "eye.slash")
                            Text("隐藏此系列")
                                .font(.system(size: 14, weight: .semibold))
                        }
                        .foregroundStyle(palette.destructive)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(
                            RoundedRectangle(cornerRadius: AppRadius.row, style: .continuous)
                                .fill(palette.destructive.opacity(palette.isNight ? 0.16 : 0.10))
                        )
                    }
                    .buttonStyle(SpringPressButtonStyle())

                    Spacer()
                }
                .padding(AppSpacing.pageHorizontal)
                .padding(.top, 8)
            }
            .navigationTitle(series.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Haptics.light()
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .tint(palette.textSecondary)
                    .accessibilityLabel("关闭")
                }
            }
        }
    }
}

// MARK: - Folder Binding Sheet (Manual NAS Folder -> Stage & Series)

public struct FolderBindingSheet: View {
    public let vm: AppViewModel
    public var preselectedSeries: RoadmapSeries? = nil

    @Environment(\.dismiss) private var dismiss
    @State private var folderPath: String = ""
    @State private var selectedStageId: String = "stage-1"
    @State private var selectedSeriesId: String = ""
    @State private var selectedCategory: CategoryKey = .storybook

    public init(vm: AppViewModel, preselectedSeries: RoadmapSeries? = nil) {
        self.vm = vm
        self.preselectedSeries = preselectedSeries
    }

    private var palette: SkyPalette { vm.palette }

    private var candidateFolders: [String] {
        var paths = Set(vm.tracks.map(\.folderPath))
        if let ser = preselectedSeries {
            for p in vm.folderPaths(forSeries: ser.id) {
                paths.insert(p)
            }
        }
        return Array(paths).sorted()
    }

    private var selectedStageSeries: [RoadmapSeries] {
        vm.stage(id: selectedStageId)?.series ?? []
    }

    public var body: some View {
        NavigationStack {
            ZStack {
                palette.canvas.ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 18) {
                        if !vm.folderBindings.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("已绑定目录（\(vm.folderBindings.count)）")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(palette.textSecondary)

                                VStack(spacing: 6) {
                                    ForEach(vm.folderBindings) { binding in
                                        Button {
                                            Haptics.selection()
                                            folderPath = binding.folderPath
                                            selectedStageId = binding.stageId
                                            selectedSeriesId = binding.seriesId
                                            selectedCategory = binding.categoryKey
                                        } label: {
                                            HStack(spacing: 8) {
                                                Image(systemName: "folder.fill")
                                                    .font(.system(size: 13))
                                                    .foregroundStyle(palette.accent)
                                                VStack(alignment: .leading, spacing: 2) {
                                                    Text(binding.folderPath)
                                                        .font(.system(size: 13, weight: .semibold))
                                                        .foregroundStyle(palette.textPrimary)
                                                        .lineLimit(1)
                                                    Text("\(vm.stage(id: binding.stageId)?.name ?? binding.stageId) · \(vm.seriesName(for: binding.seriesId))")
                                                        .font(.system(size: 11.5, weight: .medium))
                                                        .foregroundStyle(palette.textSecondary)
                                                        .lineLimit(1)
                                                }
                                                Spacer()
                                                Text("修改")
                                                    .font(.system(size: 11.5, weight: .semibold))
                                                    .foregroundStyle(palette.accent)
                                            }
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 10)
                                            .background(
                                                RoundedRectangle(cornerRadius: 13, style: .continuous)
                                                    .fill(palette.cardNeutral)
                                            )
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }

                        VStack(alignment: .leading, spacing: 8) {
                            Text("音频文件夹路径")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(palette.textSecondary)

                            TextField("例如：/本地导入/小猪佩奇 或 /常规1/Wow English", text: $folderPath)
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(palette.textPrimary)
                                .padding(13)
                                .background(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .fill(palette.cardNeutral)
                                )
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()

                            if !candidateFolders.isEmpty {
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 6) {
                                        ForEach(candidateFolders.prefix(8), id: \.self) { path in
                                            Button {
                                                Haptics.selection()
                                                folderPath = path
                                            } label: {
                                                Text(path)
                                                    .font(.system(size: 11.5, weight: .medium))
                                                    .foregroundStyle(folderPath == path ? .white : palette.textSecondary)
                                                    .padding(.horizontal, 10)
                                                    .padding(.vertical, 6)
                                                    .background(
                                                        Capsule().fill(folderPath == path ? palette.accent : palette.cardNeutral)
                                                    )
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                }
                            }
                        }

                        VStack(alignment: .leading, spacing: 8) {
                            Text("绑定到目标阶段")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(palette.textSecondary)

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(vm.orderedStages) { st in
                                        let active = selectedStageId == st.id
                                        Button {
                                            Haptics.selection()
                                            selectedStageId = st.id
                                            if let first = st.series.first {
                                                selectedSeriesId = first.id
                                                selectedCategory = first.categoryKey
                                            }
                                        } label: {
                                            HStack(spacing: 5) {
                                                Circle().fill(st.themeStyle.dot).frame(width: 7, height: 7)
                                                Text(st.name)
                                                    .font(.system(size: 12.5, weight: .semibold))
                                            }
                                            .foregroundStyle(active ? .white : palette.textPrimary)
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 7)
                                            .background(Capsule().fill(active ? palette.accent : palette.cardNeutral))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }

                        VStack(alignment: .leading, spacing: 8) {
                            Text("绑定到目标系列")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(palette.textSecondary)

                            VStack(spacing: 6) {
                                ForEach(selectedStageSeries) { ser in
                                    let active = selectedSeriesId == ser.id
                                    Button {
                                        Haptics.selection()
                                        selectedSeriesId = ser.id
                                        selectedCategory = ser.categoryKey
                                    } label: {
                                        HStack {
                                            Text(ser.name)
                                                .font(AppTypography.bodyCard)
                                                .foregroundStyle(palette.textPrimary)
                                                .lineLimit(1)
                                            Spacer()
                                            Text(ser.categoryLabel)
                                                .font(AppTypography.labelMicro)
                                                .foregroundStyle(ser.categoryKey.accentColor(isNight: palette.isNight))
                                            if active {
                                                Image(systemName: "checkmark.circle.fill")
                                                    .foregroundStyle(palette.accent)
                                            }
                                        }
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 11)
                                        .background(
                                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                                .fill(active ? palette.accentSoft : palette.cardNeutral)
                                        )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }

                    }
                    .padding(AppSpacing.pageHorizontal)
                    .padding(.bottom, 28)
                }
            }
            .navigationTitle("手动调整归类")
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
                    let cleaned = folderPath.trimmingCharacters(in: .whitespacesAndNewlines)
                    Button {
                        guard !cleaned.isEmpty, !selectedSeriesId.isEmpty else {
                            vm.showToast("请先选择目录路径与目标系列")
                            return
                        }
                        Haptics.success()
                        vm.bindFolder(
                            folderPath: cleaned,
                            stageId: selectedStageId,
                            seriesId: selectedSeriesId,
                            categoryKey: selectedCategory
                        )
                        dismiss()
                    } label: {
                        Image(systemName: "checkmark")
                    }
                    .tint(palette.accent)
                    .disabled(cleaned.isEmpty || selectedSeriesId.isEmpty)
                    .accessibilityLabel("保存目录绑定")
                }
            }
            .onAppear {
                if let pre = preselectedSeries {
                    selectedStageId = vm.roadmap.stageForSeries(id: pre.id)?.id ?? vm.activeStage.id
                    selectedSeriesId = pre.id
                    selectedCategory = pre.categoryKey
                    folderPath = vm.folderPaths(forSeries: pre.id).first ?? ""
                } else {
                    selectedStageId = vm.activeStage.id
                    if let first = vm.activeStage.series.first {
                        selectedSeriesId = first.id
                        selectedCategory = first.categoryKey
                    }
                    folderPath = candidateFolders.first ?? ""
                }
            }
        }
    }
}

// MARK: - Hidden Series Manager Sheet

public struct HiddenSeriesManagerSheet: View {
    public let vm: AppViewModel
    @Environment(\.dismiss) private var dismiss

    public init(vm: AppViewModel) {
        self.vm = vm
    }

    private var palette: SkyPalette { vm.palette }

    public var body: some View {
        NavigationStack {
            ZStack {
                palette.canvas.ignoresSafeArea()

                if vm.hiddenSeriesList.isEmpty {
                    EmptyStateCard(
                        title: "没有已隐藏系列",
                        mood: vm.currentMood
                    )
                    .padding(AppSpacing.pageHorizontal)
                } else {
                    ScrollView(showsIndicators: false) {
                        VStack(spacing: 10) {
                            ForEach(vm.hiddenSeriesList) { series in
                                HStack(spacing: 12) {
                                    CategoryIconBadge(categoryKey: series.categoryKey, isNight: palette.isNight, size: 40, cornerRadius: 12)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(series.name)
                                            .font(AppTypography.bodyCard)
                                            .foregroundStyle(palette.textPrimary)
                                        Text(series.categoryLabel)
                                            .font(AppTypography.bodyMeta)
                                            .foregroundStyle(palette.textSecondary)
                                    }
                                    Spacer()
                                    Button {
                                        Haptics.light()
                                        withAnimation(AppSpring.soft) {
                                            vm.setSeriesHidden(series.id, hidden: false)
                                        }
                                    } label: {
                                        Text("恢复")
                                            .font(.system(size: 12.5, weight: .semibold))
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 14)
                                            .padding(.vertical, 7)
                                            .background(Capsule().fill(palette.accent))
                                    }
                                    .buttonStyle(SpringPressButtonStyle())
                                }
                                .padding(14)
                                .background(
                                    RoundedRectangle(cornerRadius: AppRadius.row, style: .continuous)
                                        .fill(palette.cardNeutral)
                                )
                            }
                        }
                        .padding(AppSpacing.pageHorizontal)
                    }
                }
            }
            .navigationTitle("已隐藏系列")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Haptics.light()
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .tint(palette.textSecondary)
                    .accessibilityLabel("关闭")
                }
            }
        }
    }
}
