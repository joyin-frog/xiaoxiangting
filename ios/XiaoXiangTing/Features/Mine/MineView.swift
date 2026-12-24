import SwiftUI
import XiaoXiangTingCore

// MARK: - MineView (Seamless Sky Band + Growth Hero + Clean Assets + Quick Controls + Settings Link)

public struct MineView: View {
    public let vm: AppViewModel

    @State private var showStageSwitcher: Bool = false
    @State private var showXiaoMusicSheet: Bool = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(vm: AppViewModel) {
        self.vm = vm
    }

    private var palette: SkyPalette { vm.palette }

    public var body: some View {
        NavigationStack {
            GeometryReader { outerGeo in
                let topInset = outerGeo.safeAreaInsets.top
                ZStack(alignment: .top) {
                    palette.canvas.ignoresSafeArea()

                    FixedSkyGradientBackdrop(mood: vm.currentMood, height: topInset + 220)

                    ScrollView(showsIndicators: false) {
                        ZStack(alignment: .top) {
                            ScrollingSkyDecorations(mood: vm.currentMood, height: topInset + 175)

                            VStack(alignment: .leading, spacing: 20) {
                                // Clean Header — NO standalone top-right gear button!
                                Text("我的")
                                    .font(AppTypography.pageTitle)
                                    .foregroundStyle(palette.textPrimary)

                                growthHeroCard
                                myAssetsSection
                                quickControlsSection
                                settingsLinkRow
                            }
                            .padding(.horizontal, AppSpacing.pageHorizontal)
                            .padding(.top, topInset + 10)
                            .padding(.bottom, AppSpacing.bottomScrollClearance)
                        }
                        .trackScrollOffset(coordinateSpaceName: "mineScroll") { offset in
                            withAnimation(reduceMotion ? AppSpring.xswap : AppSpring.soft) {
                                vm.handleScrollOffset(offset)
                            }
                        }
                    }
                    .coordinateSpace(name: "mineScroll")
                    .trackAppScrollOffset { offset in
                        withAnimation(reduceMotion ? AppSpring.xswap : AppSpring.soft) {
                            vm.handleScrollOffset(offset)
                        }
                    }
                    .ignoresSafeArea(edges: .top)

                    StatusBarFadeOverlay(mood: vm.currentMood, topInset: topInset)
                }
            }
            .navigationBarHidden(true)
            .sheet(isPresented: $showStageSwitcher) {
                StageSwitcherSheet(vm: vm)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showXiaoMusicSheet) {
                XiaoMusicConfigSheet(vm: vm)
                    .presentationDetents([.medium])
                    .presentationDragIndicator(.visible)
            }
        }
    }

    // MARK: - Zone 1: Mood-Harmonized Growth Hero Card (Taps into Unified CalendarStatsView)

    private var growthHeroCard: some View {
        let stage = vm.activeStage
        let stageStyle = stage.themeStyle
        let stageStats = vm.stageProgress(for: stage.id)
        let stageGoal = vm.targetHours(for: stage.id)
        let totalHoursAll = vm.totalAudioHours(range: .all) + vm.totalManualHours(range: .all)
        let readBooksCount = vm.tracks.filter { $0.isRead && !$0.isMissing }.count

        let heroGradientColors: [Color] = {
            if palette.isNight {
                return [Color(hex: "#1B2E52"), Color(hex: "#162238"), Color(hex: "#121D32")]
            } else if palette.isAfternoon {
                return [Color(hex: "#FFF0DD"), Color(hex: "#FFF6EC"), Color(hex: "#FFFDF9")]
            } else {
                return [Color(hex: "#E2F0FF"), Color(hex: "#EFF6FF"), Color(hex: "#F7FAFF")]
            }
        }()

        return Button {
            Haptics.light()
            vm.openCalendarStats(initialTab: .calendar)
        } label: {
            ZStack(alignment: .topTrailing) {
                Circle()
                    .fill(palette.isNight ? Color(hex: "#3B82F6", alpha: 0.22) : (palette.isAfternoon ? Color(hex: "#FDBA74", alpha: 0.28) : Color(hex: "#93C5FD", alpha: 0.34)))
                    .frame(width: 140, height: 140)
                    .blur(radius: 26)
                    .offset(x: 36, y: -42)
                    .allowsHitTesting(false)

                VStack(spacing: 16) {
                    HStack(spacing: 12) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(palette.isNight ? Color.white.opacity(0.10) : Color.white)
                                .shadow(color: palette.shadowColor, radius: 8, y: 4)
                            ClayIconImage(AppAsset.mascot, fallbackSymbol: "sparkles", fallbackColor: palette.accent)
                                .padding(6)
                        }
                        .frame(width: 54, height: 54)

                        VStack(alignment: .leading, spacing: 5) {
                            Text("宝贝的小象听")
                                .font(.system(size: 18, weight: .bold, design: .rounded))
                                .foregroundStyle(palette.textPrimary)

                            Button {
                                Haptics.selection()
                                showStageSwitcher = true
                            } label: {
                                HStack(spacing: 5) {
                                    Circle().fill(stageStyle.dot).frame(width: 6.5, height: 6.5)
                                    Text(stage.name)
                                        .font(.system(size: 11.5, weight: .semibold))
                                    Image(systemName: "chevron.down")
                                        .font(.system(size: 9, weight: .bold))
                                }
                                .foregroundStyle(stageStyle.pillText(isNight: palette.isNight))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4.5)
                                .background(
                                    Capsule()
                                        .fill(palette.isNight ? stageStyle.pillDark : Color.white.opacity(0.92))
                                )
                            }
                            .buttonStyle(SpringPressButtonStyle())
                        }

                        Spacer()

                        HStack(spacing: 2) {
                            Text("日历统计")
                                .font(.system(size: 12, weight: .semibold))
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11, weight: .bold))
                        }
                        .foregroundStyle(palette.accent)
                    }

                    // 3-Column Metrics
                    HStack(spacing: 0) {
                        heroMetric(value: formatHours(totalHoursAll), unit: "H", label: "累计输入")
                        Divider()
                            .frame(height: 28)
                            .overlay(palette.borderHairline)
                        heroMetric(value: "\(vm.streakDays)", unit: "天", label: "连续熏听")
                        Divider()
                            .frame(height: 28)
                            .overlay(palette.borderHairline)
                        heroMetric(value: "\(readBooksCount)", unit: "本", label: "已陪读")
                    }

                    // Dual-Tone Stage Progress Hairline
                    GeometryReader { geo in
                        let aRatio = stageGoal > 0 ? min(1.0, (Double(stageStats.audioSec) / 3600.0) / Double(stageGoal)) : 0
                        let mRatio = stageGoal > 0 ? min(max(0, 1.0 - aRatio), (Double(stageStats.manualMin) / 60.0) / Double(stageGoal)) : 0
                        ZStack(alignment: .leading) {
                            Capsule().fill(palette.isNight ? Color.white.opacity(0.10) : Color.black.opacity(0.06))
                            HStack(spacing: 1) {
                                if aRatio > 0 {
                                    Capsule()
                                        .fill(palette.accent)
                                        .frame(width: max(4, geo.size.width * aRatio))
                                }
                                if mRatio > 0 {
                                    Capsule()
                                        .fill(palette.accent.opacity(0.45))
                                        .frame(width: max(4, geo.size.width * mRatio))
                                }
                            }
                        }
                    }
                    .frame(height: 6)
                }
                .padding(18)
            }
            .background(
                RoundedRectangle(cornerRadius: AppRadius.hero, style: .continuous)
                    .fill(LinearGradient(colors: heroGradientColors, startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay(
                        RoundedRectangle(cornerRadius: AppRadius.hero, style: .continuous)
                            .strokeBorder(palette.borderHairline, lineWidth: 1)
                    )
                    .shadow(color: palette.shadowColor, radius: 14, y: 6)
            )
            .clipShape(RoundedRectangle(cornerRadius: AppRadius.hero, style: .continuous))
        }
        .buttonStyle(SpringPressButtonStyle(pressedScale: 0.98))
    }

    private func heroMetric(value: String, unit: String, label: String) -> some View {
        VStack(spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value)
                    .font(.system(size: 21, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(palette.textPrimary)
                Text(unit)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(palette.textSecondary)
            }
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(palette.textSecondary)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Zone 2: 我的资产 (Clean Minimal Monochrome Icons)

    private var myAssetsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("我的资产")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(palette.textSecondary)
                .padding(.horizontal, 4)

            VStack(spacing: 0) {
                NavigationLink {
                    FavoritesSubView(vm: vm)
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "heart")
                            .font(.system(size: 16.5, weight: .medium))
                            .foregroundStyle(palette.textSecondary)
                            .frame(width: 24)

                        Text("宝贝最爱")
                            .font(AppTypography.bodyCard)
                            .foregroundStyle(palette.textPrimary)

                        Spacer()

                        HStack(spacing: 4) {
                            Text("\(vm.favoriteTracks.count) 本")
                                .font(.system(size: 12.5, weight: .semibold))
                                .monospacedDigit()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11.5, weight: .semibold))
                        }
                        .foregroundStyle(palette.textSecondary)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Divider()
                    .overlay(palette.borderHairline)
                    .padding(.leading, 52)

                NavigationLink {
                    OfflineCacheView(vm: vm)
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "arrow.down.circle")
                            .font(.system(size: 16.5, weight: .medium))
                            .foregroundStyle(palette.textSecondary)
                            .frame(width: 24)

                        Text("离线缓存")
                            .font(AppTypography.bodyCard)
                            .foregroundStyle(palette.textPrimary)

                        Spacer()

                        HStack(spacing: 4) {
                            Text(formatBytes(vm.cacheStorageBreakdown.totalBytes))
                                .font(.system(size: 12.5, weight: .semibold))
                                .monospacedDigit()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11.5, weight: .semibold))
                        }
                        .foregroundStyle(palette.textSecondary)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .background(
                RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                    .fill(palette.cardNeutral)
            )
        }
    }

    // MARK: - Zone 3: 常用开关 (Clean Monochrome Icons)

    private var quickControlsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("常用开关")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(palette.textSecondary)
                .padding(.horizontal, 4)

            VStack(spacing: 0) {
                // Row 1: 氛围 4-way (自动 / 晴空 / 暖阳 / 星空)
                HStack(spacing: 12) {
                    Image(systemName: palette.isNight ? "moon.stars" : "sun.max")
                        .font(.system(size: 16.5, weight: .medium))
                        .foregroundStyle(palette.textSecondary)
                        .frame(width: 24)

                    Text("氛围")
                        .font(AppTypography.bodyCard)
                        .foregroundStyle(palette.textPrimary)

                    Spacer(minLength: 4)

                    HStack(spacing: 2) {
                        ForEach(AppearancePreference.allCases) { pref in
                            let active = vm.settings.appearancePreference == pref
                            Button {
                                withAnimation(AppSpring.xswap) {
                                    vm.setAppearancePreference(pref)
                                }
                            } label: {
                                Text(pref.displayName)
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(active ? .white : palette.textSecondary)
                                    .padding(.horizontal, 8.5)
                                    .padding(.vertical, 5)
                                    .background(Capsule().fill(active ? palette.accent : Color.clear))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(3)
                    .background(Capsule().fill(palette.isNight ? Color.white.opacity(0.10) : Color.black.opacity(0.05)))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 13)

                Divider()
                    .overlay(palette.borderHairline)
                    .padding(.leading, 52)

                // Row 2: 小爱音箱 (Master toggle + inline auto-sync & XiaoMusic config)
                VStack(spacing: 10) {
                    HStack(spacing: 12) {
                        Image(systemName: "hifispeaker")
                            .font(.system(size: 16.5, weight: .medium))
                            .foregroundStyle(palette.textSecondary)
                            .frame(width: 24)

                        Text("小爱音箱")
                            .font(AppTypography.bodyCard)
                            .foregroundStyle(palette.textPrimary)

                        Spacer()

                        Toggle("", isOn: Binding(
                            get: { vm.settings.xiaoMusicEnabled },
                            set: { enabled in
                                withAnimation(AppSpring.soft) {
                                    vm.setXiaoMusicConfig(
                                        enabled: enabled,
                                        baseURL: vm.settings.xiaoMusicBaseURL ?? "",
                                        deviceId: vm.settings.xiaoMusicDeviceId ?? "",
                                        autoSyncQueue: vm.settings.xiaoMusicAutoSyncQueue
                                    )
                                }
                            }
                        ))
                        .labelsHidden()
                        .tint(palette.accent)
                    }

                    if vm.settings.xiaoMusicEnabled {
                        VStack(spacing: 10) {
                            Divider().overlay(palette.borderHairline)

                            HStack {
                                Text("自动同步今日歌单")
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(palette.textSecondary)
                                Spacer()
                                Toggle("", isOn: Binding(
                                    get: { vm.settings.xiaoMusicAutoSyncQueue },
                                    set: { autoSync in
                                        vm.setXiaoMusicConfig(
                                            enabled: true,
                                            baseURL: vm.settings.xiaoMusicBaseURL ?? "",
                                            deviceId: vm.settings.xiaoMusicDeviceId ?? "",
                                            autoSyncQueue: autoSync
                                        )
                                    }
                                ))
                                .labelsHidden()
                                .tint(palette.accent)
                            }

                            Button {
                                Haptics.light()
                                showXiaoMusicSheet = true
                            } label: {
                                HStack {
                                    Text("XiaoMusic 服务配置")
                                        .font(.system(size: 12.5, weight: .semibold))
                                        .foregroundStyle(palette.accent)
                                    Spacer()
                                    Text(vm.settings.xiaoMusicBaseURL ?? "未填写地址")
                                        .font(.system(size: 11.5, weight: .medium))
                                        .foregroundStyle(palette.textSecondary)
                                        .lineLimit(1)
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(palette.textSecondary)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.leading, 36)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 13)

                Divider()
                    .overlay(palette.borderHairline)
                    .padding(.leading, 52)

                // Row 3: WebDAV 同步
                HStack(spacing: 12) {
                    Image(systemName: "icloud")
                        .font(.system(size: 16.5, weight: .medium))
                        .foregroundStyle(palette.textSecondary)
                        .frame(width: 24)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("WebDAV 同步")
                            .font(AppTypography.bodyCard)
                            .foregroundStyle(palette.textPrimary)
                        Text(syncSubtitleText)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(palette.textSecondary)
                    }

                    Spacer()

                    Button {
                        Haptics.light()
                        if !vm.settings.webdavSyncEnabled {
                            vm.setWebDAVSyncEnabled(true)
                        }
                        Task { await vm.syncEventsNow() }
                    } label: {
                        HStack(spacing: 5) {
                            if vm.isSyncing {
                                ProgressView().controlSize(.mini)
                            }
                            Text(vm.isSyncing ? "同步中" : "同步")
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .foregroundStyle(palette.textPrimary)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 7)
                        .background(
                            Capsule()
                                .fill(palette.isNight ? Color.white.opacity(0.10) : Color.white)
                                .shadow(color: Color.black.opacity(0.05), radius: 3, y: 1)
                        )
                    }
                    .disabled(vm.isSyncing)
                    .buttonStyle(SpringPressButtonStyle())
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 13)
            }
            .background(
                RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                    .fill(palette.cardNeutral)
            )
        }
    }

    private var syncSubtitleText: String {
        if !vm.settings.webdavSyncEnabled { return "已暂停多端同步" }
        if let last = vm.lastSyncAt {
            let f = DateFormatter()
            f.dateFormat = "HH:mm"
            return "最近同步 \(f.string(from: last))"
        }
        return vm.isDemoMode ? "体验模式 · 可配置家庭 NAS" : "多端 JSONL 零冲突同步"
    }

    // MARK: - Zone 4: Dedicated「设置」NavigationLink Row (Opens SettingsView)

    private var settingsLinkRow: some View {
        NavigationLink {
            SettingsView(vm: vm)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "gearshape")
                    .font(.system(size: 16.5, weight: .medium))
                    .foregroundStyle(palette.textSecondary)
                    .frame(width: 24)

                Text("设置")
                    .font(AppTypography.bodyCard)
                    .foregroundStyle(palette.textPrimary)

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(palette.textSecondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 15)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(
            RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                .fill(palette.cardNeutral)
        )
    }
}

// MARK: - SettingsView (Dedicated Push Page with Full-Bleed Sky Header)

public struct SettingsView: View {
    public let vm: AppViewModel

    @Environment(\.dismiss) private var dismiss
    @State private var showWebDAVConfigSheet: Bool = false
    @State private var showFolderBindingSheet: Bool = false
    @State private var showHiddenSeriesSheet: Bool = false
    @State private var showDiagnosticsSheet: Bool = false

    public init(vm: AppViewModel) {
        self.vm = vm
    }

    private var palette: SkyPalette { vm.palette }

    public var body: some View {
        GeometryReader { outerGeo in
            let topInset = outerGeo.safeAreaInsets.top
            ZStack(alignment: .top) {
                palette.canvas.ignoresSafeArea()

                FixedSkyGradientBackdrop(mood: vm.currentMood, height: topInset + 220)

                ScrollView(showsIndicators: false) {
                    ZStack(alignment: .top) {
                        ScrollingSkyDecorations(mood: vm.currentMood, height: topInset + 168)

                        VStack(alignment: .leading, spacing: 18) {
                            // Top Bar
                            HStack {
                                Button {
                                    Haptics.light()
                                    dismiss()
                                } label: {
                                    Image(systemName: "chevron.left")
                                        .font(.system(size: 14.5, weight: .semibold))
                                        .foregroundStyle(palette.textSecondary)
                                        .frame(width: 36, height: 36)
                                        .appLiquidGlass(in: Circle(), interactive: true, isNight: palette.isNight)
                                }
                                .buttonStyle(SpringPressButtonStyle())
                                .accessibilityLabel("返回")

                                Spacer()

                                Text("设置")
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundStyle(palette.textPrimary)

                                Spacer()

                                Color.clear.frame(width: 36, height: 36)
                            }

                            // Group 1: 连接与曲库
                            VStack(alignment: .leading, spacing: 8) {
                                Text("连接与曲库")
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(palette.textSecondary)
                                    .padding(.horizontal, 4)

                                VStack(spacing: 0) {
                                    Button {
                                        Haptics.light()
                                        showWebDAVConfigSheet = true
                                    } label: {
                                        HStack {
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text("WebDAV 内外网地址")
                                                    .font(.system(size: 14, weight: .medium))
                                                    .foregroundStyle(palette.textPrimary)
                                                Text("局域网 1.5s 优先 · 外网自动切换")
                                                    .font(.system(size: 11, weight: .medium))
                                                    .foregroundStyle(palette.textSecondary)
                                            }
                                            Spacer()
                                            networkStatusBadge
                                            Image(systemName: "chevron.right")
                                                .font(.system(size: 11.5, weight: .semibold))
                                                .foregroundStyle(palette.textSecondary)
                                        }
                                        .padding(.horizontal, 16)
                                        .padding(.vertical, 13)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)

                                    Divider().overlay(palette.borderHairline).padding(.leading, 16)

                                    HStack(spacing: 10) {
                                        Button {
                                            Haptics.light()
                                            Task { await vm.scanNASLibrary() }
                                        } label: {
                                            HStack(spacing: 6) {
                                                if vm.isScanningLibrary {
                                                    ProgressView().controlSize(.mini)
                                                }
                                                Text(vm.isScanningLibrary ? "正在扫库…" : "重新扫库")
                                                    .font(.system(size: 14, weight: .medium))
                                                    .foregroundStyle(palette.textPrimary)
                                            }
                                        }
                                        .disabled(vm.isScanningLibrary)
                                        .buttonStyle(.plain)

                                        Spacer()

                                        Button {
                                            Haptics.light()
                                            showFolderBindingSheet = true
                                        } label: {
                                            Text("目录绑定（\(vm.folderBindings.count)）›")
                                                .font(.system(size: 12.5, weight: .semibold))
                                                .foregroundStyle(palette.accent)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 13)

                                    Divider().overlay(palette.borderHairline).padding(.leading, 16)

                                    Button {
                                        Haptics.light()
                                        showHiddenSeriesSheet = true
                                    } label: {
                                        HStack {
                                            Text("已隐藏系列")
                                                .font(.system(size: 14, weight: .medium))
                                                .foregroundStyle(palette.textPrimary)
                                            Spacer()
                                            Text("\(vm.hiddenSeriesList.count) 个")
                                                .font(.system(size: 12.5, weight: .semibold))
                                                .monospacedDigit()
                                                .foregroundStyle(palette.textSecondary)
                                            Image(systemName: "chevron.right")
                                                .font(.system(size: 11.5, weight: .semibold))
                                                .foregroundStyle(palette.textSecondary)
                                        }
                                        .padding(.horizontal, 16)
                                        .padding(.vertical, 13)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                }
                                .background(
                                    RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                                        .fill(palette.cardNeutral)
                                )
                            }

                            // Group 2: 规则与外观
                            VStack(alignment: .leading, spacing: 8) {
                                Text("规则与外观")
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(palette.textSecondary)
                                    .padding(.horizontal, 4)

                                VStack(spacing: 0) {
                                    HStack {
                                        Text("复习上限与日切")
                                            .font(.system(size: 14, weight: .medium))
                                            .foregroundStyle(palette.textPrimary)
                                        Spacer()
                                        Text("\(vm.settings.maxDailyReviewMinutes)m / \(vm.settings.maxDailyReviewBooks)本 · 0\(vm.settings.rolloverHour):00")
                                            .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                                            .monospacedDigit()
                                            .foregroundStyle(palette.textSecondary)
                                    }
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 13)

                                    Divider().overlay(palette.borderHairline).padding(.leading, 16)

                                    Toggle(isOn: Binding(
                                        get: { vm.settings.reduceTransparency },
                                        set: { vm.setReduceTransparency($0) }
                                    )) {
                                        Text("减少底栏透明效果")
                                            .font(.system(size: 14, weight: .medium))
                                            .foregroundStyle(palette.textPrimary)
                                    }
                                    .tint(palette.accent)
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 10)
                                }
                                .background(
                                    RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                                        .fill(palette.cardNeutral)
                                )
                            }

                            // Group 3: 数据与诊断
                            VStack(alignment: .leading, spacing: 8) {
                                Text("数据与诊断")
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(palette.textSecondary)
                                    .padding(.horizontal, 4)

                                VStack(spacing: 0) {
                                    Button {
                                        Haptics.medium()
                                        vm.rebuildLocalIndexFromEvents()
                                    } label: {
                                        HStack {
                                            Text("重建本地统计索引")
                                                .font(.system(size: 14, weight: .medium))
                                                .foregroundStyle(palette.textPrimary)
                                            Spacer()
                                            Image(systemName: "arrow.clockwise")
                                                .font(.system(size: 13.5, weight: .semibold))
                                                .foregroundStyle(palette.accent)
                                        }
                                        .padding(.horizontal, 16)
                                        .padding(.vertical, 13)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)

                                    Divider().overlay(palette.borderHairline).padding(.leading, 16)

                                    Button {
                                        Haptics.light()
                                        showDiagnosticsSheet = true
                                    } label: {
                                        HStack {
                                            Text("导出诊断日志")
                                                .font(.system(size: 14, weight: .medium))
                                                .foregroundStyle(palette.textPrimary)
                                            Spacer()
                                            Image(systemName: "square.and.arrow.up")
                                                .font(.system(size: 13.5, weight: .semibold))
                                                .foregroundStyle(palette.textSecondary)
                                        }
                                        .padding(.horizontal, 16)
                                        .padding(.vertical, 13)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)

                                    Divider().overlay(palette.borderHairline).padding(.leading, 16)

                                    Button {
                                        Haptics.light()
                                        vm.reopenOnboarding()
                                    } label: {
                                        HStack {
                                            Text("重新进入 NAS 配置向导")
                                                .font(.system(size: 14, weight: .semibold))
                                                .foregroundStyle(palette.accent)
                                            Spacer()
                                            Image(systemName: "arrow.up.right.square")
                                                .font(.system(size: 13.5, weight: .semibold))
                                                .foregroundStyle(palette.accent)
                                        }
                                        .padding(.horizontal, 16)
                                        .padding(.vertical, 13)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                }
                                .background(
                                    RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                                        .fill(palette.cardNeutral)
                                )
                            }
                        }
                        .padding(.horizontal, AppSpacing.pageHorizontal)
                        .padding(.top, topInset + 10)
                        .padding(.bottom, AppSpacing.bottomScrollClearance)
                    }
                    .trackScrollOffset(coordinateSpaceName: "settingsScroll") { offset in
                        withAnimation(AppSpring.soft) {
                            vm.handleScrollOffset(offset)
                        }
                    }
                }
                .coordinateSpace(name: "settingsScroll")
                .trackAppScrollOffset { offset in
                    withAnimation(AppSpring.soft) {
                        vm.handleScrollOffset(offset)
                    }
                }
                .ignoresSafeArea(edges: .top)

                StatusBarFadeOverlay(mood: vm.currentMood, topInset: topInset)
            }
        }
        .navigationBarHidden(true)
        .enableInteractivePopGesture()
        .sheet(isPresented: $showWebDAVConfigSheet) {
            WebDAVConfigSheet(vm: vm)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showFolderBindingSheet) {
            FolderBindingSheet(vm: vm)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showHiddenSeriesSheet) {
            HiddenSeriesManagerSheet(vm: vm)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showDiagnosticsSheet) {
            DiagnosticsLogSheet(vm: vm)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
    }

    private var networkStatusBadge: some View {
        let dotColor: Color = {
            switch vm.networkMode {
            case .lan: return Color(hex: "#22C55E")
            case .wan: return Color(hex: "#3B82F6")
            case .offline: return Color(hex: "#94A3B8")
            }
        }()
        return HStack(spacing: 5) {
            Circle().fill(dotColor).frame(width: 7, height: 7)
            Text(vm.networkMode.displayName)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(dotColor)
        }
    }
}

// MARK: - Favorites Sub-View (宝贝最爱)

private struct FavoritesSubView: View {
    let vm: AppViewModel
    @Environment(\.dismiss) private var dismiss

    private var palette: SkyPalette { vm.palette }

    var body: some View {
        GeometryReader { outerGeo in
            let topInset = outerGeo.safeAreaInsets.top
            ZStack(alignment: .top) {
                palette.canvas.ignoresSafeArea()

                FixedSkyGradientBackdrop(mood: vm.currentMood, height: topInset + 220)

                ScrollView(showsIndicators: false) {
                    ZStack(alignment: .top) {
                        ScrollingSkyDecorations(mood: vm.currentMood, height: topInset + 160)

                        VStack(alignment: .leading, spacing: 16) {
                            HStack {
                                Button {
                                    Haptics.light()
                                    dismiss()
                                } label: {
                                    Image(systemName: "chevron.left")
                                        .font(.system(size: 14.5, weight: .semibold))
                                        .foregroundStyle(palette.textSecondary)
                                        .frame(width: 36, height: 36)
                                        .appLiquidGlass(in: Circle(), interactive: true, isNight: palette.isNight)
                                }
                                .buttonStyle(SpringPressButtonStyle())
                                .accessibilityLabel("返回")
                                Spacer()
                            }

                        Text("宝贝最爱（\(vm.favoriteTracks.count)）")
                            .font(AppTypography.pageTitle)
                            .foregroundStyle(palette.textPrimary)

                        if vm.favoriteTracks.isEmpty {
                            EmptyStateCard(
                                title: "还没有收藏的绘本",
                                subtitle: "在「熏听」播放页点亮红心 ♡，宝贝最爱听的曲目会汇总在这里",
                                mood: vm.currentMood
                            )
                            .background(
                                RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                                    .fill(palette.cardNeutral)
                            )
                        } else {
                            VStack(spacing: 0) {
                                ForEach(Array(vm.favoriteTracks.enumerated()), id: \.element.id) { idx, track in
                                    HStack(spacing: 12) {
                                        Button {
                                            Haptics.light()
                                            vm.playTrack(track, source: .series, switchToFocus: true)
                                        } label: {
                                            HStack(spacing: 12) {
                                                CategoryIconBadge(categoryKey: track.categoryKey, isNight: palette.isNight, size: 42, cornerRadius: 13)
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
                                            .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)

                                        LikeBurstButton(
                                            isFavorite: track.isFavorite,
                                            isNight: palette.isNight
                                        ) {
                                            vm.toggleTrackFavorite(track.id)
                                        }
                                    }
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 11)

                                    if idx < vm.favoriteTracks.count - 1 {
                                        Divider()
                                            .overlay(palette.borderHairline)
                                            .padding(.leading, 68)
                                    }
                                }
                            }
                            .background(
                                RoundedRectangle(cornerRadius: AppRadius.tile, style: .continuous)
                                    .fill(palette.cardNeutral)
                            )
                        }
                    }
                        .padding(.horizontal, AppSpacing.pageHorizontal)
                        .padding(.top, topInset + 10)
                        .padding(.bottom, AppSpacing.bottomScrollClearance)
                    }
                    .trackScrollOffset(coordinateSpaceName: "favoritesScroll") { offset in
                        withAnimation(AppSpring.soft) {
                            vm.handleScrollOffset(offset)
                        }
                    }
                }
                .coordinateSpace(name: "favoritesScroll")
                .trackAppScrollOffset { offset in
                    withAnimation(AppSpring.soft) {
                        vm.handleScrollOffset(offset)
                    }
                }
                .ignoresSafeArea(edges: .top)

                StatusBarFadeOverlay(mood: vm.currentMood, topInset: topInset)
            }
        }
        .navigationBarHidden(true)
        .enableInteractivePopGesture()
    }
}

// MARK: - WebDAV LAN/WAN Config Sheet

private struct WebDAVConfigSheet: View {
    let vm: AppViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var lanURL: String
    @State private var wanURL: String
    @State private var rootPath: String
    @State private var username: String
    @State private var password: String

    init(vm: AppViewModel) {
        self.vm = vm
        self._lanURL = State(initialValue: vm.settings.webdavLanBaseURL ?? "")
        self._wanURL = State(initialValue: vm.settings.webdavWanBaseURL ?? "")
        self._rootPath = State(initialValue: vm.settings.webdavRootPath)
        self._username = State(initialValue: vm.settings.webdavUsername ?? "")
        self._password = State(initialValue: vm.webdavPassword)
    }

    private var palette: SkyPalette { vm.palette }

    var body: some View {
        NavigationStack {
            ZStack {
                palette.canvas.ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 14) {
                        fieldRow("局域网 WebDAV 地址（LAN 优先）", placeholder: "http://192.168.1.10:5005", text: $lanURL)
                        fieldRow("外网 WebDAV 地址（可选，自动回退）", placeholder: "https://nas.example.com:5006", text: $wanURL)
                        fieldRow("音频根目录路径", placeholder: "/英语启蒙", text: $rootPath)
                        fieldRow("账号", placeholder: "webdav_user", text: $username)

                        VStack(alignment: .leading, spacing: 6) {
                            Text("密码（安全存入系统 Keychain）")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(palette.textSecondary)
                            SecureField("输入密码", text: $password)
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(palette.textPrimary)
                                .padding(13)
                                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(palette.cardNeutral))
                        }

                        if let msg = vm.connectionTestMessage {
                            HStack(spacing: 8) {
                                Image(systemName: vm.connectionTestSucceeded == true ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                Text(msg)
                                    .font(.system(size: 12.5, weight: .semibold))
                            }
                            .foregroundStyle(vm.connectionTestSucceeded == true ? palette.qualifiedText : palette.destructive)
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(vm.connectionTestSucceeded == true ? palette.qualifiedBg : palette.destructive.opacity(0.12))
                            )
                        }

                        HStack(spacing: 10) {
                            Button {
                                Haptics.light()
                                Task {
                                    _ = await vm.testWebDAVConnection(
                                        lanURL: lanURL,
                                        wanURL: wanURL,
                                        rootPath: rootPath,
                                        username: username,
                                        password: password
                                    )
                                }
                            } label: {
                                HStack(spacing: 6) {
                                    if vm.isTestingConnection { ProgressView().controlSize(.mini) }
                                    Text("测试连接")
                                        .font(.system(size: 14, weight: .bold))
                                }
                                .foregroundStyle(palette.accent)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(RoundedRectangle(cornerRadius: AppRadius.strip, style: .continuous).fill(palette.accentSoft))
                            }
                            .disabled(vm.isTestingConnection)
                            .buttonStyle(SpringPressButtonStyle())
                        }
                        .padding(.top, 6)
                    }
                    .padding(AppSpacing.pageHorizontal)
                    .padding(.bottom, 24)
                }
            }
            .navigationTitle("WebDAV 内外网配置")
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
                    .accessibilityLabel("关闭")
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Haptics.success()
                        vm.saveWebDAVConfig(
                            lanURL: lanURL,
                            wanURL: wanURL,
                            rootPath: rootPath,
                            username: username,
                            password: password
                        )
                        dismiss()
                    } label: {
                        Image(systemName: "checkmark")
                    }
                    .tint(palette.accent)
                    .accessibilityLabel("保存配置")
                }
            }
        }
    }

    private func fieldRow(_ title: String, placeholder: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(palette.textSecondary)
            TextField(placeholder, text: text)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(palette.textPrimary)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(13)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(palette.cardNeutral))
        }
    }
}

// MARK: - XiaoMusic Config Sheet

private struct XiaoMusicConfigSheet: View {
    let vm: AppViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var baseURL: String
    @State private var deviceId: String
    @State private var isTesting: Bool = false

    init(vm: AppViewModel) {
        self.vm = vm
        self._baseURL = State(initialValue: vm.settings.xiaoMusicBaseURL ?? "")
        self._deviceId = State(initialValue: vm.settings.xiaoMusicDeviceId ?? "")
    }

    private var palette: SkyPalette { vm.palette }

    var body: some View {
        NavigationStack {
            ZStack {
                palette.canvas.ignoresSafeArea()

                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("XiaoMusic 服务地址")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(palette.textSecondary)
                        TextField("http://192.168.1.10:8090", text: $baseURL)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(palette.textPrimary)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .padding(13)
                            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(palette.cardNeutral))
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("小爱音箱设备 ID（可选）")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(palette.textSecondary)
                        TextField("默认主卧/儿童房音箱", text: $deviceId)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(palette.textPrimary)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .padding(13)
                            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(palette.cardNeutral))
                    }

                    Spacer()

                    Button {
                        Haptics.light()
                        vm.setXiaoMusicConfig(
                            enabled: true,
                            baseURL: baseURL,
                            deviceId: deviceId,
                            autoSyncQueue: vm.settings.xiaoMusicAutoSyncQueue
                        )
                        isTesting = true
                        Task {
                            _ = await vm.testXiaoMusicConnection()
                            isTesting = false
                        }
                    } label: {
                        HStack(spacing: 6) {
                            if isTesting { ProgressView().controlSize(.mini) }
                            Text("测试连通")
                                .font(.system(size: 14, weight: .bold))
                        }
                        .foregroundStyle(palette.accent)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(RoundedRectangle(cornerRadius: AppRadius.strip, style: .continuous).fill(palette.accentSoft))
                    }
                    .disabled(isTesting)
                    .buttonStyle(SpringPressButtonStyle())
                }
                .padding(AppSpacing.pageHorizontal)
                .padding(.top, 10)
            }
            .navigationTitle("小爱音箱配置")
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
                    .accessibilityLabel("关闭")
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Haptics.success()
                        vm.setXiaoMusicConfig(
                            enabled: true,
                            baseURL: baseURL,
                            deviceId: deviceId,
                            autoSyncQueue: vm.settings.xiaoMusicAutoSyncQueue
                        )
                        dismiss()
                    } label: {
                        Image(systemName: "checkmark")
                    }
                    .tint(palette.accent)
                    .accessibilityLabel("保存")
                }
            }
        }
    }
}

// MARK: - Diagnostics Export Sheet

private struct DiagnosticsLogSheet: View {
    let vm: AppViewModel
    @Environment(\.dismiss) private var dismiss

    private var palette: SkyPalette { vm.palette }

    var body: some View {
        let report = vm.exportDiagnosticsText()

        NavigationStack {
            ZStack {
                palette.canvas.ignoresSafeArea()

                VStack(alignment: .leading, spacing: 14) {
                    ScrollView {
                        Text(report)
                            .font(.system(size: 12.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(palette.textPrimary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(14)
                            .background(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .fill(palette.cardNeutral)
                            )
                    }

                    ShareLink(item: report) {
                        HStack(spacing: 6) {
                            Image(systemName: "square.and.arrow.up")
                            Text("导出并分享诊断日志")
                                .font(.system(size: 14.5, weight: .bold))
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(
                            RoundedRectangle(cornerRadius: AppRadius.strip, style: .continuous)
                                .fill(palette.accentGradient)
                        )
                    }
                    .buttonStyle(SpringPressButtonStyle())
                }
                .padding(AppSpacing.pageHorizontal)
                .padding(.top, 10)
            }
            .navigationTitle("诊断日志")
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
