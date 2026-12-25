import SwiftUI
import UIKit
import UniformTypeIdentifiers
import AuthenticationServices
import XiaoXiangTingCore

// MARK: - MineView (Seamless Sky Band + Growth Hero + Clean Assets + Preferences & Settings)

public struct MineView: View {
    public let vm: AppViewModel

    @State private var showStageSwitcher: Bool = false
    @State private var showReviewRuleSheet: Bool = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var appearanceNamespace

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
                                Text("我的")
                                    .font(AppTypography.pageTitle)
                                    .foregroundStyle(palette.textPrimary)

                                growthHeroCard
                                myAssetsSection
                                preferencesAndSettingsSection
                            }
                            .padding(.horizontal, AppSpacing.pageHorizontal)
                            .padding(.top, topInset + 10)
                            .padding(.bottom, AppSpacing.bottomScrollClearance)
                        }
                        .trackScrollOffset(coordinateSpaceName: "mineScroll") { offset in
                            vm.handleScrollOffset(offset)
                        }
                    }
                    .coordinateSpace(name: "mineScroll")
                    .trackAppScrollOffset { offset in
                        vm.handleScrollOffset(offset)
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
            .sheet(isPresented: $showReviewRuleSheet) {
                ReviewRuleSheet(vm: vm)
                    .presentationDetents([.large])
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

        return ZStack(alignment: .topTrailing) {
            Circle()
                .fill(palette.isNight ? Color(hex: "#3B82F6", alpha: 0.22) : (palette.isAfternoon ? Color(hex: "#FDBA74", alpha: 0.28) : Color(hex: "#93C5FD", alpha: 0.34)))
                .frame(width: 140, height: 140)
                .blur(radius: 26)
                .offset(x: 36, y: -42)
                .allowsHitTesting(false)

            VStack(spacing: 16) {
                HStack(spacing: 12) {
                    Button {
                        Haptics.light()
                        vm.openCalendarStats(initialTab: .calendar)
                    } label: {
                        ZStack {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(palette.isNight ? Color.white.opacity(0.10) : Color.white)
                                .shadow(color: palette.shadowColor, radius: 8, y: 4)
                            ClayIconImage(AppAsset.mascot, fallbackSymbol: "sparkles", fallbackColor: palette.accent)
                                .padding(6)
                        }
                        .frame(width: 54, height: 54)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("查看成长统计")

                    VStack(alignment: .leading, spacing: 5) {
                        Button {
                            Haptics.light()
                            vm.openCalendarStats(initialTab: .calendar)
                        } label: {
                            Text("宝贝的小象听")
                                .font(.system(size: 18, weight: .bold, design: .rounded))
                                .foregroundStyle(palette.textPrimary)
                        }
                        .buttonStyle(.plain)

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
                }

                Button {
                    Haptics.light()
                    vm.openCalendarStats(initialTab: .calendar)
                } label: {
                    VStack(spacing: 16) {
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
                            heroMetric(value: "\(readBooksCount)", unit: "本", label: "已阅读")
                        }

                        // Dual-Tone Stage Progress Hairline
                        GeometryReader { geo in
                            let aRatio = stageGoal > 0 ? min(1.0, (Double(stageStats.audioSec) / 3600.0) / Double(stageGoal)) : 0
                            let mRatio = stageGoal > 0 ? min(max(0, 1.0 - aRatio), (Double(stageStats.manualMin) / 60.0) / Double(stageGoal)) : 0
                            let gap: CGFloat = (aRatio > 0 && mRatio > 0) ? 1 : 0
                            let usableW = max(0, geo.size.width - gap)
                            ZStack(alignment: .leading) {
                                Capsule().fill(palette.isNight ? Color.white.opacity(0.10) : Color.black.opacity(0.06))
                                HStack(spacing: 1) {
                                    if aRatio > 0 {
                                        Capsule()
                                            .fill(palette.accent)
                                            .frame(width: max(4, usableW * aRatio))
                                    }
                                    if mRatio > 0 {
                                        Capsule()
                                            .fill(palette.accent.opacity(0.45))
                                            .frame(width: max(4, usableW * mRatio))
                                    }
                                }
                            }
                            .clipShape(Capsule())
                        }
                        .frame(height: 6)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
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
                            if vm.favoriteTracks.count > 0 {
                                Text("\(vm.favoriteTracks.count)")
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .monospacedDigit()
                            }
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

                Divider()
                    .overlay(palette.borderHairline)
                    .padding(.leading, 52)

                NavigationLink {
                    DataTransferView(vm: vm)
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "arrow.up.arrow.down.circle")
                            .font(.system(size: 16.5, weight: .medium))
                            .foregroundStyle(palette.textSecondary)
                            .frame(width: 24)

                        Text("导入与导出")
                            .font(AppTypography.bodyCard)
                            .foregroundStyle(palette.textPrimary)

                        Spacer()

                        HStack(spacing: 4) {
                            if vm.totalBaselineHours > 0.05 {
                                Text("\(formatHours(vm.totalBaselineHours))h")
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .monospacedDigit()
                            }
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

    // MARK: - Zone 3: 偏好与设置 (氛围 4 选 1 + 设置入口与实时连接状态)

    private var preferencesAndSettingsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("偏好与设置")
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
                                withAnimation(reduceMotion ? AppSpring.xswap : AppSpring.settle) {
                                    vm.setAppearancePreference(pref)
                                }
                            } label: {
                                Text(pref.displayName)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(active ? .white : palette.textSecondary)
                                    .padding(.horizontal, 10)
                                    .frame(minHeight: 32)
                                    .background {
                                        if active {
                                            Capsule()
                                                .fill(palette.accent)
                                                .matchedGeometryEffect(id: "appearancePill", in: appearanceNamespace)
                                        }
                                    }
                                    .contentShape(Capsule())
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

                // Row 2: 每日复习 (Promoted to top-level MineView for quick access)
                Button {
                    Haptics.light()
                    showReviewRuleSheet = true
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "calendar.badge.clock")
                            .font(.system(size: 16.5, weight: .medium))
                            .foregroundStyle(palette.textSecondary)
                            .frame(width: 24)

                        Text("每日复习")
                            .font(AppTypography.bodyCard)
                            .foregroundStyle(palette.textPrimary)

                        Spacer()

                        HStack(spacing: 4) {
                            Text("\(vm.settings.maxDailyReviewMinutes)m · \(vm.settings.maxDailyReviewBooks)本 · \(String(format: "%02d:00", vm.settings.rolloverHour))")
                                .font(.system(size: 12.5, weight: .medium))
                                .monospacedDigit()
                                .foregroundStyle(palette.textSecondary)
                                .lineLimit(1)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(palette.textSecondary)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Divider()
                    .overlay(palette.borderHairline)
                    .padding(.leading, 52)

                // Row 3: 设置 (音频来源、同步、设备与维护统一归入)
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

                        HStack(spacing: 5) {
                            if let label = vm.mineSettingsStatusLabel {
                                Text(label)
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(palette.textSecondary)
                            }
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(palette.textSecondary)
                        }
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
}

// MARK: - SettingsView (Mom-Friendly Unified Settings: Audio Library + Sources + Preferences + Sync + Collapsible Maintenance)

public struct SettingsView: View {
    public let vm: AppViewModel

    @Environment(\.dismiss) private var dismiss
    @State private var showAudioSourcesSheet: Bool = false
    @State private var showSyncSettingsSheet: Bool = false
    @State private var showFolderBindingSheet: Bool = false
    @State private var showHiddenSeriesSheet: Bool = false
    @State private var showXiaoMusicSheet: Bool = false
    @State private var showDiagnosticsSheet: Bool = false
    @State private var showAboutSheet: Bool = false
    @State private var activeLegalDoc: LegalDocumentKind? = nil
    @State private var showAdvancedMaintenance: Bool = false
    @State private var showRebuildIndexAlert: Bool = false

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

                ScrollingSkyDecorations(mood: vm.currentMood, height: topInset + 160)

                VStack(spacing: 0) {
                    topBar
                        .padding(.horizontal, AppSpacing.pageHorizontal)
                        .padding(.top, 8)
                        .padding(.bottom, 8)

                    ScrollView(showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 20) {
                            audioLibraryCard
                            libraryAndClassificationSection
                            preferencesSection
                            syncAndMaintenanceSection
                            aboutSection
                        }
                        .padding(.horizontal, AppSpacing.pageHorizontal)
                        .padding(.top, 8)
                        .padding(.bottom, AppSpacing.bottomScrollClearance)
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
                }
            }
        }
        .navigationBarHidden(true)
        .enableInteractivePopGesture()
        .onAppear {
            vm.refreshICloudAvailability()
        }
        .sheet(isPresented: $showAudioSourcesSheet) {
            AudioSourcesManagerSheet(vm: vm)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showSyncSettingsSheet) {
            SyncSettingsSheet(vm: vm)
                .presentationDetents([.medium, .large])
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
        .sheet(isPresented: $showXiaoMusicSheet) {
            XiaoMusicConfigSheet(vm: vm)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showDiagnosticsSheet) {
            DiagnosticsLogSheet(vm: vm)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showAboutSheet) {
            AboutAppSheet(vm: vm)
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
        }
        .sheet(item: $activeLegalDoc) { kind in
            LegalDocumentSheet(vm: vm, kind: kind)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .alert("重建本地统计索引？", isPresented: $showRebuildIndexAlert) {
            Button("取消", role: .cancel) {}
            Button("立即重建") {
                Haptics.medium()
                vm.rebuildLocalIndexFromEvents()
            }
        } message: {
            Text("将根据本地事件日志重新计算听读时长与复习进度，不会删除任何已有记录。")
        }
    }

    // MARK: - Top Bar

    private var topBar: some View {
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

            Text("设置")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(palette.textPrimary)

            Spacer()

            Color.clear.frame(width: 40, height: 40)
        }
    }

    // MARK: - Top Card: 我的音频库 (Jargon-Free Multi-Source Overview)

    private var audioLibraryCard: some View {
        let cardGradientColors: [Color] = {
            if palette.isNight {
                return [Color(hex: "#1B2E52"), Color(hex: "#14213B")]
            } else if palette.isAfternoon {
                return [Color(hex: "#FFEBD2"), Color(hex: "#FFF6EC")]
            } else {
                return [Color(hex: "#E5F2FF"), Color(hex: "#F3F8FF")]
            }
        }()

        let isBusy = vm.isImportingLocalAudio || vm.isScanningLibrary || vm.isScanningBaiduPan

        return VStack(alignment: .leading, spacing: 14) {
            Button {
                Haptics.light()
                showAudioSourcesSheet = true
            } label: {
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(palette.isNight ? Color.white.opacity(0.10) : Color.white.opacity(0.92))
                        Image(systemName: "music.note.house.fill")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(palette.accent)
                    }
                    .frame(width: 44, height: 44)

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 7) {
                            Text("我的音频库")
                                .font(.system(size: 16, weight: .bold, design: .rounded))
                                .foregroundStyle(palette.textPrimary)

                            Text(libraryCountPillText)
                                .font(.system(size: 11, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(palette.accent)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Capsule().fill(palette.accent.opacity(palette.isNight ? 0.22 : 0.12)))
                        }

                        Text(libraryCardSubtitle)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(palette.textSecondary)
                            .lineLimit(2)
                    }

                    Spacer(minLength: 4)

                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(palette.textSecondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            HStack(spacing: 10) {
                Button {
                    Haptics.medium()
                    showAudioSourcesSheet = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "plus.circle.fill")
                            .font(.system(size: 13.5, weight: .bold))
                        Text("添加音频")
                            .font(.system(size: 13.5, weight: .bold))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 40)
                    .background(Capsule().fill(palette.accentGradient))
                }
                .buttonStyle(SpringPressButtonStyle())

                if vm.hasAnyCloudSource {
                    Button {
                        Haptics.light()
                        Task { await vm.refreshAllAudioSources() }
                    } label: {
                        HStack(spacing: 6) {
                            if isBusy {
                                ProgressView().controlSize(.mini).tint(palette.accent)
                            } else {
                                Image(systemName: "arrow.triangle.2.circlepath")
                                    .font(.system(size: 13, weight: .semibold))
                            }
                            Text(isBusy ? "更新中" : "刷新")
                                .font(.system(size: 13.5, weight: .semibold))
                        }
                        .foregroundStyle(palette.textPrimary)
                        .padding(.horizontal, 18)
                        .frame(height: 40)
                        .background(
                            Capsule()
                                .fill(palette.isNight ? Color.white.opacity(0.10) : Color.white.opacity(0.92))
                        )
                    }
                    .disabled(isBusy)
                    .buttonStyle(SpringPressButtonStyle())
                }
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: AppRadius.bridge, style: .continuous)
                .fill(LinearGradient(colors: cardGradientColors, startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(
                    RoundedRectangle(cornerRadius: AppRadius.bridge, style: .continuous)
                        .strokeBorder(palette.borderHairline, lineWidth: 1)
                )
        )
    }

    private var libraryCountPillText: String {
        if vm.tracks.isEmpty && vm.settings.companionOnlyMode {
            return "阅读模式"
        }
        return "\(vm.tracks.count) 首"
    }

    private var libraryCardSubtitle: String {
        if vm.isImportingLocalAudio && !vm.localImportStatusText.isEmpty {
            return vm.localImportStatusText
        }
        if vm.isScanningBaiduPan && !vm.baiduPanScanStatusText.isEmpty {
            return vm.baiduPanScanStatusText
        }
        if vm.isScanningLibrary && !vm.scanStatusText.isEmpty {
            return vm.scanStatusText
        }
        return vm.activeSourcesSummary
    }

    // MARK: - Group 1: 曲库

    private var libraryAndClassificationSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader("曲库")

            VStack(spacing: 0) {
                Button {
                    Haptics.light()
                    showFolderBindingSheet = true
                } label: {
                    settingsSimpleRow(
                        icon: "folder.badge.gearshape",
                        title: "调整归类",
                        trailingText: vm.folderBindings.isEmpty ? nil : "\(vm.folderBindings.count) 项"
                    )
                }
                .buttonStyle(.plain)

                rowDivider

                Button {
                    Haptics.light()
                    showHiddenSeriesSheet = true
                } label: {
                    settingsSimpleRow(
                        icon: "eye.slash",
                        title: "已隐藏系列",
                        trailingText: "\(vm.hiddenSeriesList.count) 个"
                    )
                }
                .buttonStyle(.plain)
            }
            .background(
                RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                    .fill(palette.cardNeutral)
            )
        }
    }

    // MARK: - Group 2: 设备

    private var preferencesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader("设备")

            VStack(spacing: 0) {
                VStack(spacing: 0) {
                    HStack(spacing: 12) {
                        settingsRowIcon("hifispeaker")

                        Text("小爱音箱")
                            .font(AppTypography.bodyCard)
                            .foregroundStyle(palette.textPrimary)

                        Spacer()

                        Toggle("小爱音箱", isOn: Binding(
                            get: { vm.settings.xiaoMusicEnabled },
                            set: { enabled in
                                Haptics.selection()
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
                    .padding(.horizontal, 16)
                    .padding(.vertical, 11)

                    if vm.settings.xiaoMusicEnabled {
                        rowDivider

                        Button {
                            Haptics.light()
                            showXiaoMusicSheet = true
                        } label: {
                            HStack(spacing: 8) {
                                Text("音箱配置")
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .foregroundStyle(palette.accent)
                                Spacer()
                                Text(xiaoMusicConfigHint)
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(palette.textSecondary)
                                    .lineLimit(1)
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(palette.textSecondary)
                            }
                            .padding(.leading, 52)
                            .padding(.trailing, 16)
                            .padding(.vertical, 12)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }
            }
            .background(
                RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                    .fill(palette.cardNeutral)
            )
        }
    }

    private var xiaoMusicConfigHint: String {
        if let url = vm.settings.xiaoMusicBaseURL, !url.isEmpty {
            if let host = URLComponents(string: url)?.host {
                return host
            }
            return "已填写"
        }
        return "去填写"
    }

    // MARK: - Group 3: 同步与维护 (Compact & Collapsible Maintenance)

    private var syncAndMaintenanceSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader("同步与维护")

            VStack(spacing: 0) {
                Button {
                    Haptics.light()
                    vm.refreshICloudAvailability()
                    showSyncSettingsSheet = true
                } label: {
                    settingsSimpleRow(
                        icon: AppViewModel.isICloudSyncFeatureEnabled ? "icloud" : "arrow.triangle.2.circlepath",
                        title: "多端同步",
                        trailingText: vm.effectiveSyncMode.displayName
                    )
                }
                .buttonStyle(.plain)

                rowDivider

                Button {
                    Haptics.selection()
                    withAnimation(AppSpring.soft) {
                        showAdvancedMaintenance.toggle()
                    }
                } label: {
                    HStack(spacing: 12) {
                        settingsRowIcon("wrench.and.screwdriver")

                        Text("高级与维护")
                            .font(AppTypography.bodyCard)
                            .foregroundStyle(palette.textPrimary)

                        Spacer()

                        Image(systemName: "chevron.down")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(palette.textSecondary)
                            .rotationEffect(.degrees(showAdvancedMaintenance ? 180 : 0))
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if showAdvancedMaintenance {
                    VStack(spacing: 0) {
                        rowDivider

                        Button {
                            Haptics.light()
                            showRebuildIndexAlert = true
                        } label: {
                            settingsSimpleRow(
                                icon: "arrow.clockwise",
                                title: "重建统计索引",
                                trailingText: nil
                            )
                        }
                        .buttonStyle(.plain)

                        rowDivider

                        Button {
                            Haptics.light()
                            showDiagnosticsSheet = true
                        } label: {
                            settingsSimpleRow(
                                icon: "doc.text.magnifyingglass",
                                title: "诊断日志",
                                trailingText: vm.syncErrorLog.isEmpty ? nil : "\(vm.syncErrorLog.count) 条异常"
                            )
                        }
                        .buttonStyle(.plain)

                        rowDivider

                        Button {
                            Haptics.light()
                            vm.reopenOnboarding()
                        } label: {
                            settingsSimpleRow(
                                icon: "wand.and.stars",
                                title: "重新运行引导",
                                trailingText: nil
                            )
                        }
                        .buttonStyle(.plain)
                    }
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
            .background(
                RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                    .fill(palette.cardNeutral)
            )
            .clipShape(RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous))
        }
    }

    // MARK: - Group 4: 关于 (关于小象听 / 用户协议 / 隐私政策)

    private var aboutSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader("关于")

            VStack(spacing: 0) {
                Button {
                    Haptics.light()
                    showAboutSheet = true
                } label: {
                    settingsSimpleRow(
                        icon: "info.circle",
                        title: "关于小象听",
                        trailingText: vm.appVersionDisplay
                    )
                }
                .buttonStyle(.plain)

                rowDivider

                Button {
                    Haptics.light()
                    activeLegalDoc = .terms
                } label: {
                    settingsSimpleRow(
                        icon: "doc.text",
                        title: "用户协议",
                        trailingText: nil
                    )
                }
                .buttonStyle(.plain)

                rowDivider

                Button {
                    Haptics.light()
                    activeLegalDoc = .privacy
                } label: {
                    settingsSimpleRow(
                        icon: "hand.raised",
                        title: "隐私政策",
                        trailingText: nil
                    )
                }
                .buttonStyle(.plain)
            }
            .background(
                RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                    .fill(palette.cardNeutral)
            )
        }
    }

    // MARK: - Shared Row Helpers

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundStyle(palette.textSecondary)
            .padding(.horizontal, 4)
    }

    private func settingsRowIcon(_ systemName: String) -> some View {
        Image(systemName: systemName)
            .font(.system(size: 16, weight: .medium))
            .foregroundStyle(palette.textSecondary)
            .frame(width: 24)
    }

    private var rowDivider: some View {
        Divider()
            .overlay(palette.borderHairline)
            .padding(.leading, 52)
    }

    private func settingsSimpleRow(
        icon: String,
        title: String,
        trailingText: String?
    ) -> some View {
        HStack(spacing: 12) {
            settingsRowIcon(icon)

            Text(title)
                .font(AppTypography.bodyCard)
                .foregroundStyle(palette.textPrimary)

            Spacer(minLength: 8)

            HStack(spacing: 4) {
                if let trailingText {
                    Text(trailingText)
                        .font(.system(size: 12.5, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(palette.textSecondary)
                        .lineLimit(1)
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(palette.textSecondary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .contentShape(Rectangle())
    }
}

// MARK: - Audio Sources Manager Sheet (手机本地导入 + 百度网盘 + 家庭云盘 + 陪读/示例)

public struct AudioSourcesManagerSheet: View {
    public let vm: AppViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var activePickerMode: DocumentImportMode? = nil
    @State private var showBaiduPanSheet: Bool = false
    @State private var showWebDAVSheet: Bool = false
    @State private var showClearLocalAlert: Bool = false

    public init(vm: AppViewModel) {
        self.vm = vm
    }

    private var palette: SkyPalette { vm.palette }

    public var body: some View {
        NavigationStack {
            ZStack {
                palette.canvas.ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 14) {
                        // 1. 手机本地导入（推荐）
                        VStack(alignment: .leading, spacing: 12) {
                            HStack(spacing: 10) {
                                Image(systemName: "iphone.and.arrow.forward")
                                    .font(.system(size: 17, weight: .semibold))
                                    .foregroundStyle(palette.accent)
                                    .frame(width: 34, height: 34)
                                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(palette.accentSoft))

                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text("从手机导入")
                                            .font(.system(size: 15, weight: .bold))
                                            .foregroundStyle(palette.textPrimary)
                                        Text("推荐")
                                            .font(.system(size: 10, weight: .bold))
                                            .foregroundStyle(palette.qualifiedText)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Capsule().fill(palette.qualifiedBg))
                                    }
                                    if vm.localTrackCount > 0 {
                                        Text("已导入 \(vm.localTrackCount) 首 · \(formatBytes(vm.localLibraryBytes))")
                                            .font(.system(size: 12, weight: .medium))
                                            .foregroundStyle(palette.textSecondary)
                                            .lineLimit(1)
                                    }
                                }

                                Spacer()

                                if vm.localTrackCount > 0 {
                                    Button("清空") {
                                        Haptics.light()
                                        showClearLocalAlert = true
                                    }
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(palette.destructive)
                                    .buttonStyle(.plain)
                                }
                            }

                            if vm.isImportingLocalAudio {
                                HStack(spacing: 8) {
                                    ProgressView().controlSize(.small).tint(palette.accent)
                                    Text("正在导入…")
                                        .font(.system(size: 12.5, weight: .semibold))
                                        .foregroundStyle(palette.accent)
                                }
                            }

                            HStack(spacing: 10) {
                                Button {
                                    Haptics.medium()
                                    activePickerMode = .folders
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: "folder.badge.plus")
                                            .font(.system(size: 13.5, weight: .bold))
                                        Text("导入文件夹")
                                            .font(.system(size: 13.5, weight: .bold))
                                    }
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(palette.accentGradient))
                                }
                                .disabled(vm.isImportingLocalAudio)
                                .buttonStyle(SpringPressButtonStyle())

                                Button {
                                    Haptics.light()
                                    activePickerMode = .audioFiles
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: "waveform.badge.plus")
                                            .font(.system(size: 13.5, weight: .semibold))
                                        Text("选音频文件")
                                            .font(.system(size: 13.5, weight: .semibold))
                                    }
                                    .foregroundStyle(palette.accent)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(palette.accentSoft))
                                }
                                .disabled(vm.isImportingLocalAudio)
                                .buttonStyle(SpringPressButtonStyle())
                            }
                        }
                        .padding(16)
                        .background(
                            RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                                .fill(palette.cardNeutral)
                        )

                        // 2. 百度网盘
                        Button {
                            Haptics.light()
                            showBaiduPanSheet = true
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "cloud.fill")
                                    .font(.system(size: 17, weight: .semibold))
                                    .foregroundStyle(Color(hex: "#2563EB"))
                                    .frame(width: 34, height: 34)
                                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(hex: "#2563EB", alpha: palette.isNight ? 0.22 : 0.12)))

                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text("百度网盘")
                                            .font(.system(size: 15, weight: .bold))
                                            .foregroundStyle(palette.textPrimary)
                                        if vm.settings.baiduPanConnected {
                                            Text("已连接")
                                                .font(.system(size: 10, weight: .bold))
                                                .foregroundStyle(palette.qualifiedText)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(Capsule().fill(palette.qualifiedBg))
                                        }
                                    }
                                    if vm.settings.baiduPanConnected {
                                        Text("\(vm.settings.baiduPanUserName ?? "已登录") · \(vm.baiduPanTrackCount) 首")
                                            .font(.system(size: 12, weight: .medium))
                                            .foregroundStyle(palette.textSecondary)
                                            .lineLimit(1)
                                    }
                                }

                                Spacer()

                                Image(systemName: "chevron.right")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(palette.textSecondary)
                            }
                            .padding(16)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .background(
                            RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                                .fill(palette.cardNeutral)
                        )

                        // 3. 家庭云盘
                        Button {
                            Haptics.light()
                            showWebDAVSheet = true
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "externaldrive.connected.to.line.below")
                                    .font(.system(size: 16.5, weight: .semibold))
                                    .foregroundStyle(palette.textSecondary)
                                    .frame(width: 34, height: 34)
                                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(palette.isNight ? Color.white.opacity(0.08) : Color.black.opacity(0.05)))

                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text("家庭云盘")
                                            .font(.system(size: 15, weight: .bold))
                                            .foregroundStyle(palette.textPrimary)
                                        Text(vm.hasNASConfigured ? vm.networkMode.displayName : "WebDAV")
                                            .font(.system(size: 10, weight: .semibold))
                                            .foregroundStyle(vm.hasNASConfigured ? palette.accent : palette.textSecondary)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Capsule().fill(vm.hasNASConfigured ? palette.accentSoft : (palette.isNight ? Color.white.opacity(0.08) : Color.black.opacity(0.05))))
                                    }
                                    if vm.hasNASConfigured {
                                        Text("\(vm.configuredNASHostDisplay ?? "") · \(vm.webdavTrackCount) 首")
                                            .font(.system(size: 12, weight: .medium))
                                            .foregroundStyle(palette.textSecondary)
                                            .lineLimit(1)
                                    }
                                }

                                Spacer()

                                Image(systemName: "chevron.right")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(palette.textSecondary)
                            }
                            .padding(16)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .background(
                            RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                                .fill(palette.cardNeutral)
                        )

                        // 4. 阅读 / 示例轻选项
                        if !vm.hasRealAudioLibrary {
                            Button {
                                if vm.demoTrackCount == 0 {
                                    vm.restoreDemoLibrary()
                                } else {
                                    vm.enterCompanionOnlyMode()
                                    dismiss()
                                }
                            } label: {
                                HStack {
                                    Text(vm.demoTrackCount == 0 ? "恢复示例音频" : "只记阅读，隐藏示例音频")
                                        .font(.system(size: 13.5, weight: .semibold))
                                        .foregroundStyle(vm.demoTrackCount == 0 ? palette.accent : palette.textSecondary)
                                    Spacer()
                                    Image(systemName: vm.demoTrackCount == 0 ? "arrow.counterclockwise" : "chevron.right")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(vm.demoTrackCount == 0 ? palette.accent : palette.textSecondary)
                                }
                                .padding(15)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .background(
                                RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                                    .fill(palette.cardNeutral)
                            )
                        }
                    }
                    .padding(AppSpacing.pageHorizontal)
                    .padding(.top, 8)
                    .padding(.bottom, 28)
                }
            }
            .navigationTitle("添加音频")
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
            .sheet(item: $activePickerMode) { mode in
                DocumentImportPicker(mode: mode) { urls in
                    Task {
                        await vm.importLocalAudioURLs(urls)
                    }
                }
            }
            .sheet(isPresented: $showBaiduPanSheet) {
                BaiduPanConfigSheet(vm: vm)
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showWebDAVSheet) {
                WebDAVConfigSheet(vm: vm)
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
            }
            .alert("清空本机导入音频？", isPresented: $showClearLocalAlert) {
                Button("取消", role: .cancel) {}
                Button("确认清空", role: .destructive) {
                    vm.clearLocalImportedAudio()
                }
            } message: {
                Text("将删除拷贝到小象听内的本机音频文件并释放 \(formatBytes(vm.localLibraryBytes))，历史听读统计与阅读记录会完整保留。")
            }
        }
    }
}

// MARK: - Baidu Pan OAuth & Folder Browser Sheet

public struct BaiduPanConfigSheet: View {
    public let vm: AppViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var appKey: String
    @State private var manualToken: String = ""
    @State private var showDeveloperOptions: Bool = false
    @State private var showDisconnectAlert: Bool = false
    @State private var authSessionHelper = WebAuthPresentationContext()
    @State private var activeAuthSession: ASWebAuthenticationSession? = nil

    public init(vm: AppViewModel) {
        self.vm = vm
        self._appKey = State(initialValue: vm.settings.baiduPanAppKey ?? "")
    }

    private var palette: SkyPalette { vm.palette }

    public var body: some View {
        NavigationStack {
            ZStack {
                palette.canvas.ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 16) {
                        if vm.settings.baiduPanConnected {
                            connectedView
                        } else {
                            disconnectedView
                        }

                        if let err = vm.baiduPanErrorMessage, !err.isEmpty {
                            HStack(spacing: 8) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                Text(err)
                                    .font(.system(size: 12.5, weight: .semibold))
                            }
                            .foregroundStyle(palette.destructive)
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(palette.destructive.opacity(0.12))
                            )
                        }
                    }
                    .padding(AppSpacing.pageHorizontal)
                    .padding(.top, 8)
                    .padding(.bottom, 28)
                }
            }
            .navigationTitle("百度网盘")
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
            .alert("断开百度网盘？", isPresented: $showDisconnectAlert) {
                Button("取消", role: .cancel) {}
                Button("断开并移除网盘曲目", role: .destructive) {
                    vm.disconnectBaiduPan(removeTracks: true)
                }
            } message: {
                Text("断开后将清除本地授权凭证与百度网盘曲目索引，历史听读统计与阅读记录会保留。")
            }
        }
    }

    private var disconnectedView: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Image(systemName: "cloud.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(Color(hex: "#2563EB"))
                    Text("连接百度网盘")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(palette.textPrimary)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("AppKey")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(palette.textSecondary)
                    TextField("百度开放平台 AppKey", text: $appKey)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(palette.textPrimary)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(12)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(palette.isNight ? Color.white.opacity(0.08) : Color.white)
                        )
                    Text("回调地址：\(BaiduPanClient.defaultRedirectURI)")
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(palette.textSecondary)
                }

                Button {
                    Haptics.medium()
                    vm.saveBaiduPanAppKey(appKey)
                    startBaiduOAuthFlow()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "person.badge.key.fill")
                        Text("授权登录")
                            .font(.system(size: 14.5, weight: .bold))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(RoundedRectangle(cornerRadius: AppRadius.strip, style: .continuous).fill(palette.accentGradient))
                }
                .disabled(appKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .opacity(appKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.5 : 1.0)
                .buttonStyle(SpringPressButtonStyle())
            }
            .padding(16)
            .background(RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous).fill(palette.cardNeutral))

            // Optional direct Access Token entry for testing
            VStack(alignment: .leading, spacing: 10) {
                Button {
                    withAnimation(AppSpring.soft) {
                        showDeveloperOptions.toggle()
                    }
                } label: {
                    HStack {
                        Text("使用 Access Token")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(palette.textSecondary)
                        Spacer()
                        Image(systemName: "chevron.down")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(palette.textSecondary)
                            .rotationEffect(.degrees(showDeveloperOptions ? 180 : 0))
                    }
                }
                .buttonStyle(.plain)

                if showDeveloperOptions {
                    SecureField("Access Token", text: $manualToken)
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(palette.textPrimary)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(12)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(palette.isNight ? Color.white.opacity(0.08) : Color.white)
                        )

                    Button {
                        Haptics.light()
                        Task {
                            _ = await vm.connectBaiduPanWithToken(manualToken)
                        }
                    } label: {
                        Text("连接")
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundStyle(palette.accent)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(palette.accentSoft))
                    }
                    .disabled(manualToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .buttonStyle(SpringPressButtonStyle())
                }
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous).fill(palette.cardNeutral))
        }
    }

    private var connectedView: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Account card
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.icloud.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(palette.qualifiedText)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(vm.settings.baiduPanUserName ?? "百度网盘已连接")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(palette.textPrimary)
                        Text("\(vm.settings.baiduPanRootPath) · \(vm.baiduPanTrackCount) 首")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(palette.textSecondary)
                    }
                    Spacer()
                }

                Button {
                    Haptics.medium()
                    Task { await vm.scanBaiduPanLibrary() }
                } label: {
                    HStack(spacing: 6) {
                        if vm.isScanningBaiduPan {
                            ProgressView().controlSize(.mini).tint(.white)
                        } else {
                            Image(systemName: "arrow.triangle.2.circlepath")
                        }
                        Text(vm.isScanningBaiduPan ? (vm.baiduPanScanStatusText.isEmpty ? "正在扫描…" : vm.baiduPanScanStatusText) : "扫描所选目录音频")
                            .font(.system(size: 14, weight: .bold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(RoundedRectangle(cornerRadius: AppRadius.strip, style: .continuous).fill(palette.accentGradient))
                }
                .disabled(vm.isScanningBaiduPan)
                .buttonStyle(SpringPressButtonStyle())
            }
            .padding(16)
            .background(RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous).fill(palette.cardNeutral))

            // Folder Browser Card
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("音频目录")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(palette.textPrimary)
                    Spacer()
                    if vm.baiduPanBrowsingPath != "/" {
                        Button {
                            let parent = (vm.baiduPanBrowsingPath as NSString).deletingLastPathComponent
                            Task { await vm.browseBaiduPanDirectory(parent.isEmpty ? "/" : parent) }
                        } label: {
                            HStack(spacing: 3) {
                                Image(systemName: "chevron.left")
                                Text("上一级")
                            }
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(palette.accent)
                        }
                        .buttonStyle(.plain)
                    }
                }

                HStack {
                    Text(vm.baiduPanBrowsingPath)
                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                        .foregroundStyle(palette.textSecondary)
                        .lineLimit(1)
                    Spacer()
                    Button {
                        vm.selectBaiduPanRootPath(vm.baiduPanBrowsingPath)
                    } label: {
                        Text(vm.settings.baiduPanRootPath == vm.baiduPanBrowsingPath ? "已选中" : "设为音频目录")
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(vm.settings.baiduPanRootPath == vm.baiduPanBrowsingPath ? palette.qualifiedText : .white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(
                                Capsule().fill(vm.settings.baiduPanRootPath == vm.baiduPanBrowsingPath ? palette.qualifiedBg : palette.accent)
                            )
                    }
                    .buttonStyle(.plain)
                }

                if vm.isLoadingBaiduPanDir {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("正在读取目录…")
                            .font(.system(size: 12.5))
                            .foregroundStyle(palette.textSecondary)
                    }
                    .padding(.vertical, 12)
                } else {
                    let folders = vm.baiduPanBrowsingItems.filter(\.isDir)
                    if folders.isEmpty {
                        Text("无子文件夹")
                            .font(.system(size: 12))
                            .foregroundStyle(palette.textSecondary)
                            .padding(.vertical, 8)
                    } else {
                        VStack(spacing: 0) {
                            ForEach(Array(folders.enumerated()), id: \.element.id) { idx, item in
                                Button {
                                    Haptics.selection()
                                    Task { await vm.browseBaiduPanDirectory(item.path) }
                                } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: "folder.fill")
                                            .foregroundStyle(Color(hex: "#F59E0B"))
                                        Text(item.serverFilename)
                                            .font(.system(size: 13.5, weight: .medium))
                                            .foregroundStyle(palette.textPrimary)
                                            .lineLimit(1)
                                        Spacer()
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundStyle(palette.textSecondary)
                                    }
                                    .padding(.vertical, 10)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)

                                if idx < folders.count - 1 {
                                    Divider().overlay(palette.borderHairline)
                                }
                            }
                        }
                    }
                }
            }
            .padding(16)
            .background(RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous).fill(palette.cardNeutral))
            .onAppear {
                if vm.baiduPanBrowsingItems.isEmpty {
                    Task { await vm.browseBaiduPanDirectory(vm.settings.baiduPanRootPath) }
                }
            }

            Button {
                showDisconnectAlert = true
            } label: {
                Text("退出并断开百度网盘")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(palette.destructive)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
            .buttonStyle(.plain)
        }
    }

    private func startBaiduOAuthFlow() {
        guard let url = BaiduPanClient.authorizationURL(appKey: appKey) else {
            vm.baiduPanErrorMessage = BaiduPanError.missingAppKey.localizedDescription
            return
        }
        let session = ASWebAuthenticationSession(
            url: url,
            callbackURLScheme: "xiaoxiangting"
        ) { callbackURL, error in
            Task { @MainActor in
                activeAuthSession = nil
                if let error {
                    if (error as NSError).code != ASWebAuthenticationSessionError.canceledLogin.rawValue {
                        vm.baiduPanErrorMessage = "授权未完成：\(error.localizedDescription)"
                    }
                    return
                }
                if let callbackURL {
                    await vm.completeBaiduPanOAuth(callbackURL: callbackURL)
                }
            }
        }
        session.presentationContextProvider = authSessionHelper
        session.prefersEphemeralWebBrowserSession = false
        activeAuthSession = session
        session.start()
    }
}

private final class WebAuthPresentationContext: NSObject, ASWebAuthenticationPresentationContextProviding {
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow) ?? ASPresentationAnchor()
    }
}

// MARK: - Sync Settings Sheet (仅本机 / iCloud 自动同步 / 家庭云盘同步)

private struct SyncSettingsSheet: View {
    let vm: AppViewModel
    @Environment(\.dismiss) private var dismiss

    private var palette: SkyPalette { vm.palette }

    var body: some View {
        NavigationStack {
            ZStack {
                palette.canvas.ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 12) {
                        VStack(spacing: 10) {
                            ForEach(vm.availableSyncModes) { mode in
                                let active = vm.effectiveSyncMode == mode
                                Button {
                                    withAnimation(AppSpring.settle) {
                                        vm.setSyncMode(mode)
                                    }
                                } label: {
                                    HStack(alignment: .center, spacing: 12) {
                                        Image(systemName: iconName(for: mode))
                                            .font(.system(size: 17, weight: .semibold))
                                            .foregroundStyle(active ? palette.accent : palette.textSecondary)
                                            .frame(width: 24)

                                        VStack(alignment: .leading, spacing: 4) {
                                            HStack(spacing: 6) {
                                                Text(mode.displayName)
                                                    .font(AppTypography.bodyCard)
                                                    .foregroundStyle(palette.textPrimary)
                                                if mode == .iCloud {
                                                    Text("推荐")
                                                        .font(.system(size: 10, weight: .bold))
                                                        .foregroundStyle(palette.qualifiedText)
                                                        .padding(.horizontal, 6)
                                                        .padding(.vertical, 2)
                                                        .background(Capsule().fill(palette.qualifiedBg))
                                                }
                                            }

                                            if mode == .iCloud {
                                                iCloudStatusHint
                                            } else if mode == .webdav && !vm.hasNASConfigured {
                                                Text("需先配置家庭云盘")
                                                    .font(.system(size: 11, weight: .semibold))
                                                    .foregroundStyle(Color(hex: "#F59E0B"))
                                            }
                                        }

                                        Spacer(minLength: 4)

                                        Image(systemName: active ? "checkmark.circle.fill" : "circle")
                                            .font(.system(size: 20))
                                            .foregroundStyle(active ? palette.accent : palette.textMuted)
                                    }
                                    .padding(14)
                                    .background(
                                        RoundedRectangle(cornerRadius: AppRadius.row, style: .continuous)
                                            .fill(active ? palette.accentSoft : palette.cardNeutral)
                                            .overlay(
                                                RoundedRectangle(cornerRadius: AppRadius.row, style: .continuous)
                                                    .strokeBorder(active ? palette.accent.opacity(0.45) : palette.borderHairline, lineWidth: 1)
                                            )
                                    )
                                }
                                .buttonStyle(SpringPressButtonStyle(pressedScale: 0.99))
                            }
                        }

                        if vm.effectiveSyncMode != .localOnly {
                            Button {
                                Haptics.light()
                                Task { await vm.syncEventsNow() }
                            } label: {
                                HStack(spacing: 6) {
                                    if vm.isSyncing {
                                        ProgressView().controlSize(.mini).tint(.white)
                                    } else {
                                        Image(systemName: "arrow.triangle.2.circlepath")
                                    }
                                    Text(vm.isSyncing ? "正在同步…" : "立即同步")
                                        .font(.system(size: 14.5, weight: .bold))
                                }
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(RoundedRectangle(cornerRadius: AppRadius.strip, style: .continuous).fill(palette.accentGradient))
                            }
                            .disabled(vm.isSyncing)
                            .buttonStyle(SpringPressButtonStyle())
                            .padding(.top, 4)
                        }
                    }
                    .padding(AppSpacing.pageHorizontal)
                    .padding(.top, 8)
                    .padding(.bottom, 24)
                }
            }
            .navigationTitle("多端记录同步")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                vm.refreshICloudAvailability()
            }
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

    @ViewBuilder
    private var iCloudStatusHint: some View {
        switch vm.iCloudAvailability {
        case .available:
            Text("✓ 当前设备 iCloud 已就绪")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(palette.qualifiedText)
        case .unavailable(let reason):
            Text(reason)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Color(hex: "#F59E0B"))
        }
    }

    private func iconName(for mode: SyncMode) -> String {
        switch mode {
        case .localOnly: return "iphone"
        case .iCloud: return "icloud.fill"
        case .webdav: return "externaldrive.connected.to.line.below"
        }
    }
}

// MARK: - Native Document Picker Wrapper (Folder & Audio Files)

public enum DocumentImportMode: String, Identifiable {
    case folders
    case audioFiles

    public var id: String { rawValue }
}

public struct DocumentImportPicker: UIViewControllerRepresentable {
    public let mode: DocumentImportMode
    public let onPick: ([URL]) -> Void

    public init(mode: DocumentImportMode, onPick: @escaping ([URL]) -> Void) {
        self.mode = mode
        self.onPick = onPick
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(onPick: onPick)
    }

    public func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let types: [UTType] = (mode == .folders) ? [.folder] : [.audio]
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: false)
        picker.allowsMultipleSelection = (mode == .audioFiles)
        picker.delegate = context.coordinator
        return picker
    }

    public func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    public final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: ([URL]) -> Void

        init(onPick: @escaping ([URL]) -> Void) {
            self.onPick = onPick
        }

        public func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            onPick(urls)
        }
    }
}

// MARK: - About App Sheet (关于小象听)

private struct AboutAppSheet: View {
    let vm: AppViewModel
    @Environment(\.dismiss) private var dismiss

    private var palette: SkyPalette { vm.palette }

    var body: some View {
        NavigationStack {
            ZStack {
                palette.canvas.ignoresSafeArea()

                VStack(spacing: 20) {
                    VStack(spacing: 10) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 24, style: .continuous)
                                .fill(palette.cardNeutral)
                                .shadow(color: palette.shadowColor, radius: 12, y: 5)
                            ClayIconImage(AppAsset.mascot, fallbackSymbol: "headphones.circle.fill", fallbackColor: palette.accent)
                                .padding(10)
                        }
                        .frame(width: 84, height: 84)

                        Text("小象听")
                            .font(.system(size: 22, weight: .bold, design: .rounded))
                            .foregroundStyle(palette.textPrimary)

                        Text("版本 \(vm.appVersionDisplay)")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(palette.textSecondary)
                    }
                    .padding(.top, 16)

                    VStack(spacing: 0) {
                        infoRow("定位", value: "儿童英文熏听与亲子阅读")
                        Divider().overlay(palette.borderHairline).padding(.leading, 16)
                        infoRow("数据存储", value: "本机与自选私有云，无第三方账号")
                        Divider().overlay(palette.borderHairline).padding(.leading, 16)
                        infoRow("开源许可", value: "MIT License")
                    }
                    .background(
                        RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                            .fill(palette.cardNeutral)
                    )

                    Spacer()
                }
                .padding(AppSpacing.pageHorizontal)
            }
            .navigationTitle("关于小象听")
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

    private func infoRow(_ label: String, value: String) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(palette.textSecondary)
            Spacer()
            Text(value)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(palette.textPrimary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
    }
}

// MARK: - Legal Documents Sheet (用户协议 & 隐私政策)

private enum LegalDocumentKind: String, Identifiable {
    case terms
    case privacy

    var id: String { rawValue }

    var title: String {
        switch self {
        case .terms: return "用户协议"
        case .privacy: return "隐私政策"
        }
    }

    var sections: [(heading: String, body: String)] {
        switch self {
        case .terms:
            return [
                ("1. 服务说明", "「小象听」是一款面向家庭的儿童英文音频管理、艾宾浩斯复习排程与亲子阅读记录工具。本应用本身不提供任何受版权保护的第三方音频内容，所有音频均由用户自行从本机、个人网盘或家庭私有云导入使用。"),
                ("2. 合规使用", "请确保您导入、播放或同步的音频资源均为合法取得的个人学习资料，仅限家庭个人非商业用途。"),
                ("3. 数据与同步", "您的听读记录、阅读日志与设置默认保存在本机。开启 iCloud 或家庭云盘同步后，数据仅在您本人的云端空间内流转。"),
                ("4. 免责声明", "因设备损坏、误删本机数据或第三方网盘服务变更导致的数据异常，本应用不承担连带责任；建议定期开启 iCloud 或家庭云盘同步进行备份。")
            ]
        case .privacy:
            return [
                ("1. 本地优先，零追踪", "我们高度重视家长与儿童隐私。「小象听」无需注册账号，不接入广告 SDK，不采集设备广告标识符（IDFA），也不会将您的任何听读记录或音频上传至开发者服务器。"),
                ("2. 敏感凭证保护", "您填写的家庭云盘密码、百度网盘授权凭证均加密存储于系统钥匙串（Keychain），随时可在「设置」中断开并彻底清除。"),
                ("3. 系统权限说明", "• 本地网络权限：仅在您主动配置家庭云盘（WebDAV）或小爱音箱时用于局域网通信。\n• 相册写入权限：仅在您点击「保存海报」时用于将成长海报保存到系统相册。\n• iCloud 云盘：仅在您主动开启「iCloud 同步」时用于在您本人名下设备间同步记录。"),
                ("4. 数据控制权", "您对本机所有导入音频、离线缓存与记录拥有完全控制权，可随时在应用内清空或卸载应用彻底移除。")
            ]
        }
    }
}

private struct LegalDocumentSheet: View {
    let vm: AppViewModel
    let kind: LegalDocumentKind
    @Environment(\.dismiss) private var dismiss

    private var palette: SkyPalette { vm.palette }

    var body: some View {
        NavigationStack {
            ZStack {
                palette.canvas.ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 16) {
                        ForEach(Array(kind.sections.enumerated()), id: \.offset) { _, sec in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(sec.heading)
                                    .font(.system(size: 14.5, weight: .bold))
                                    .foregroundStyle(palette.textPrimary)
                                Text(sec.body)
                                    .font(.system(size: 13.5, weight: .regular))
                                    .foregroundStyle(palette.textSecondary)
                                    .lineSpacing(4)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(16)
                            .background(
                                RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                                    .fill(palette.cardNeutral)
                            )
                        }

                        Text("更新日期：2026 年 12 月")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(palette.textSecondary.opacity(0.7))
                            .frame(maxWidth: .infinity)
                            .padding(.top, 4)
                    }
                    .padding(AppSpacing.pageHorizontal)
                    .padding(.top, 8)
                    .padding(.bottom, 28)
                }
            }
            .navigationTitle(kind.title)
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

// MARK: - Favorites Sub-View (宝贝最爱)

private struct FavoritesSubView: View {
    let vm: AppViewModel
    @Environment(\.dismiss) private var dismiss

    private var palette: SkyPalette { vm.palette }

    var body: some View {
        let favorites = vm.favoriteTracks

        GeometryReader { outerGeo in
            let topInset = outerGeo.safeAreaInsets.top
            ZStack(alignment: .top) {
                palette.canvas.ignoresSafeArea()

                FixedSkyGradientBackdrop(mood: vm.currentMood, height: topInset + 220)

                ScrollingSkyDecorations(mood: vm.currentMood, height: topInset + 160)

                VStack(spacing: 0) {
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

                        Text("宝贝最爱")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(palette.textPrimary)

                        Spacer()

                        Color.clear.frame(width: 40, height: 40)
                    }
                    .padding(.horizontal, AppSpacing.pageHorizontal)
                    .padding(.top, 8)
                    .padding(.bottom, 8)

                    ScrollView(showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 16) {
                                if favorites.isEmpty {
                                    EmptyStateCard(
                                        title: "还没有收藏的内容",
                                        mood: vm.currentMood
                                    )
                                    .background(
                                        RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                                            .fill(palette.cardNeutral)
                                    )
                                } else {
                                    VStack(spacing: 0) {
                                        ForEach(Array(favorites.enumerated()), id: \.element.id) { idx, track in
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

                                            if idx < favorites.count - 1 {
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
                            .padding(.top, 8)
                            .padding(.bottom, AppSpacing.bottomScrollClearance)
                        .trackScrollOffset(coordinateSpaceName: "favoritesScroll") { offset in
                            vm.handleScrollOffset(offset)
                        }
                    }
                    .coordinateSpace(name: "favoritesScroll")
                    .trackAppScrollOffset { offset in
                        vm.handleScrollOffset(offset)
                    }
                }
            }
        }
        .navigationBarHidden(true)
        .enableInteractivePopGesture()
    }
}

// MARK: - Review Rule Editor Sheet (每日复习规则：时长上限 / 本数上限 / 凌晨日切)

private struct ReviewRuleSheet: View {
    let vm: AppViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var maxMinutes: Int
    @State private var maxBooks: Int
    @State private var rolloverHour: Int

    private let minutePresets = [15, 25, 30, 45, 60]
    private let bookPresets = [4, 6, 8, 12, 15]
    private let rolloverPresets = [0, 2, 3, 4, 5]

    init(vm: AppViewModel) {
        self.vm = vm
        self._maxMinutes = State(initialValue: vm.settings.maxDailyReviewMinutes)
        self._maxBooks = State(initialValue: vm.settings.maxDailyReviewBooks)
        self._rolloverHour = State(initialValue: vm.settings.rolloverHour)
    }

    private var palette: SkyPalette { vm.palette }
    private var isDefault: Bool {
        maxMinutes == 25 && maxBooks == 8 && rolloverHour == 4
    }

    var body: some View {
        NavigationStack {
            ZStack {
                palette.canvas.ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 14) {
                        // Card 1: Max Daily Review Minutes
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Text("每日时长上限")
                                    .font(AppTypography.bodyCard)
                                    .foregroundStyle(palette.textPrimary)
                                Spacer()
                                stepperControl(
                                    label: "每日时长上限",
                                    valueText: "\(maxMinutes) 分钟",
                                    canDecrement: maxMinutes > 5,
                                    canIncrement: maxMinutes < 90,
                                    onDecrement: { maxMinutes = max(5, maxMinutes - 5) },
                                    onIncrement: { maxMinutes = min(90, maxMinutes + 5) }
                                )
                            }

                            presetRow(values: minutePresets, selected: maxMinutes, label: { "\($0)m" }) { val in
                                maxMinutes = val
                            }
                        }
                        .padding(16)
                        .background(
                            RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                                .fill(palette.cardNeutral)
                        )

                        // Card 2: Max Daily Review Books
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Text("每日最多本数")
                                    .font(AppTypography.bodyCard)
                                    .foregroundStyle(palette.textPrimary)
                                Spacer()
                                stepperControl(
                                    label: "每日最多本数",
                                    valueText: "\(maxBooks) 本",
                                    canDecrement: maxBooks > 1,
                                    canIncrement: maxBooks < 20,
                                    onDecrement: { maxBooks = max(1, maxBooks - 1) },
                                    onIncrement: { maxBooks = min(20, maxBooks + 1) }
                                )
                            }

                            presetRow(values: bookPresets, selected: maxBooks, label: { "\($0) 本" }) { val in
                                maxBooks = val
                            }
                        }
                        .padding(16)
                        .background(
                            RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                                .fill(palette.cardNeutral)
                        )

                        // Card 3: Logical Day Rollover Hour
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Text("凌晨日切时间")
                                    .font(AppTypography.bodyCard)
                                    .foregroundStyle(palette.textPrimary)
                                Spacer()
                                Text(String(format: "%02d:00", rolloverHour))
                                    .font(.system(size: 15, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(palette.accent)
                            }

                            presetRow(values: rolloverPresets, selected: rolloverHour, label: { String(format: "%02d:00", $0) }) { val in
                                rolloverHour = val
                            }
                        }
                        .padding(16)
                        .background(
                            RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                                .fill(palette.cardNeutral)
                        )

                        // Reset to Defaults
                        Button {
                            Haptics.selection()
                            withAnimation(AppSpring.settle) {
                                maxMinutes = 25
                                maxBooks = 8
                                rolloverHour = 4
                            }
                        } label: {
                            Text("恢复默认")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(isDefault ? palette.textMuted : palette.accent)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                        }
                        .disabled(isDefault)
                        .buttonStyle(.plain)
                    }
                    .padding(AppSpacing.pageHorizontal)
                    .padding(.top, 8)
                    .padding(.bottom, 28)
                }
            }
            .navigationTitle("每日复习规则")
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
                    Button {
                        vm.updateReviewRules(
                            maxMinutes: maxMinutes,
                            maxBooks: maxBooks,
                            rolloverHour: rolloverHour
                        )
                        dismiss()
                    } label: {
                        Image(systemName: "checkmark")
                    }
                    .tint(palette.accent)
                    .accessibilityLabel("保存规则")
                }
            }
        }
    }

    private func stepperControl(
        label: String,
        valueText: String,
        canDecrement: Bool,
        canIncrement: Bool,
        onDecrement: @escaping () -> Void,
        onIncrement: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 2) {
            Button {
                Haptics.selection()
                onDecrement()
            } label: {
                Image(systemName: "minus")
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(canDecrement ? palette.textPrimary : palette.textMuted)
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(palette.isNight ? Color.white.opacity(0.08) : Color.white))
                    .frame(width: 42, height: 42)
                    .contentShape(Rectangle())
            }
            .disabled(!canDecrement)
            .buttonStyle(SpringPressButtonStyle())
            .accessibilityLabel("减少\(label)")

            Text(valueText)
                .font(.system(size: 14, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(palette.accent)
                .frame(minWidth: 52)

            Button {
                Haptics.selection()
                onIncrement()
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(canIncrement ? palette.textPrimary : palette.textMuted)
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(palette.isNight ? Color.white.opacity(0.08) : Color.white))
                    .frame(width: 42, height: 42)
                    .contentShape(Rectangle())
            }
            .disabled(!canIncrement)
            .buttonStyle(SpringPressButtonStyle())
            .accessibilityLabel("增加\(label)")
        }
    }

    private func presetRow(
        values: [Int],
        selected: Int,
        label: @escaping (Int) -> String,
        onSelect: @escaping (Int) -> Void
    ) -> some View {
        HStack(spacing: 6) {
            ForEach(values, id: \.self) { val in
                let active = selected == val
                Button {
                    Haptics.selection()
                    withAnimation(AppSpring.settle) {
                        onSelect(val)
                    }
                } label: {
                    Text(label(val))
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(active ? .white : palette.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(
                            Capsule()
                                .fill(active ? palette.accent : (palette.isNight ? Color.white.opacity(0.08) : Color.white))
                        )
                }
                .buttonStyle(.plain)
            }
        }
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
    private var hasAnyURL: Bool {
        !lanURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
        !wanURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            ZStack {
                palette.canvas.ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 18) {
                        // Section 1: Server Addresses
                        VStack(alignment: .leading, spacing: 12) {
                            Text("服务器地址")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(palette.textSecondary)
                                .padding(.horizontal, 4)

                            VStack(alignment: .leading, spacing: 12) {
                                fieldRow("局域网地址", placeholder: "http://192.168.1.10:5005", text: $lanURL, keyboard: .URL)
                                fieldRow("外网地址（可选）", placeholder: "https://nas.example.com:5006", text: $wanURL, keyboard: .URL)
                                fieldRow("音频根目录", placeholder: "/英语启蒙", text: $rootPath, keyboard: .default)
                            }
                            .padding(14)
                            .background(
                                RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                                    .fill(palette.cardNeutral)
                            )
                        }

                        // Section 2: Credentials
                        VStack(alignment: .leading, spacing: 12) {
                            Text("访问凭证")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(palette.textSecondary)
                                .padding(.horizontal, 4)

                            VStack(alignment: .leading, spacing: 12) {
                                fieldRow("WebDAV 账号", placeholder: "webdav_user", text: $username, keyboard: .default)

                                VStack(alignment: .leading, spacing: 6) {
                                    Text("密码")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(palette.textSecondary)
                                    SecureField("输入密码", text: $password)
                                        .font(.system(size: 14, weight: .medium))
                                        .foregroundStyle(palette.textPrimary)
                                        .padding(12)
                                        .background(
                                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                .fill(palette.isNight ? Color.white.opacity(0.08) : Color.white)
                                        )
                                }
                            }
                            .padding(14)
                            .background(
                                RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                                    .fill(palette.cardNeutral)
                            )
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
                                    Text(vm.isTestingConnection ? "测试中…" : "测试连接")
                                        .font(.system(size: 14, weight: .bold))
                                }
                                .foregroundStyle(palette.accent)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(RoundedRectangle(cornerRadius: AppRadius.strip, style: .continuous).fill(palette.accentSoft))
                            }
                            .disabled(vm.isTestingConnection || !hasAnyURL)
                            .opacity(hasAnyURL ? 1.0 : 0.5)
                            .buttonStyle(SpringPressButtonStyle())

                            Button {
                                Haptics.medium()
                                vm.saveWebDAVConfig(
                                    lanURL: lanURL,
                                    wanURL: wanURL,
                                    rootPath: rootPath,
                                    username: username,
                                    password: password
                                )
                                dismiss()
                                Task { await vm.scanNASLibrary() }
                            } label: {
                                Text("保存并扫库")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 14)
                                    .background(RoundedRectangle(cornerRadius: AppRadius.strip, style: .continuous).fill(palette.accentGradient))
                            }
                            .disabled(!hasAnyURL)
                            .opacity(hasAnyURL ? 1.0 : 0.5)
                            .buttonStyle(SpringPressButtonStyle())
                        }
                    }
                    .padding(AppSpacing.pageHorizontal)
                    .padding(.top, 6)
                    .padding(.bottom, 28)
                }
            }
            .navigationTitle("家庭云盘配置")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                vm.clearConnectionTestState()
            }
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

    private func fieldRow(_ title: String, placeholder: String, text: Binding<String>, keyboard: UIKeyboardType) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(palette.textSecondary)
            TextField(placeholder, text: text)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(palette.textPrimary)
                .keyboardType(keyboard)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(palette.isNight ? Color.white.opacity(0.08) : Color.white)
                )
        }
    }
}

// MARK: - XiaoMusic Config Sheet

private struct XiaoMusicConfigSheet: View {
    let vm: AppViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var baseURL: String
    @State private var deviceId: String
    @State private var autoSyncQueue: Bool
    @State private var isTesting: Bool = false

    init(vm: AppViewModel) {
        self.vm = vm
        self._baseURL = State(initialValue: vm.settings.xiaoMusicBaseURL ?? "")
        self._deviceId = State(initialValue: vm.settings.xiaoMusicDeviceId ?? "")
        self._autoSyncQueue = State(initialValue: vm.settings.xiaoMusicAutoSyncQueue)
    }

    private var palette: SkyPalette { vm.palette }

    var body: some View {
        NavigationStack {
            ZStack {
                palette.canvas.ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 14) {
                        VStack(alignment: .leading, spacing: 12) {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("XiaoMusic 服务地址")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(palette.textSecondary)
                                TextField("http://192.168.1.10:8090", text: $baseURL)
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(palette.textPrimary)
                                    .keyboardType(.URL)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .padding(12)
                                    .background(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .fill(palette.isNight ? Color.white.opacity(0.08) : Color.white)
                                    )
                            }

                            VStack(alignment: .leading, spacing: 6) {
                                Text("小爱音箱设备 ID（可选）")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(palette.textSecondary)
                                TextField("留空使用默认音箱", text: $deviceId)
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(palette.textPrimary)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .padding(12)
                                    .background(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .fill(palette.isNight ? Color.white.opacity(0.08) : Color.white)
                                    )
                            }
                        }
                        .padding(14)
                        .background(
                            RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                                .fill(palette.cardNeutral)
                        )

                        Toggle(isOn: $autoSyncQueue) {
                            Text("自动同步今日歌单")
                                .font(AppTypography.bodyCard)
                                .foregroundStyle(palette.textPrimary)
                        }
                        .tint(palette.accent)
                        .padding(16)
                        .background(
                            RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                                .fill(palette.cardNeutral)
                        )

                        if let msg = vm.xiaoMusicTestMessage {
                            HStack(spacing: 8) {
                                Image(systemName: vm.xiaoMusicTestSucceeded == true ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                Text(msg)
                                    .font(.system(size: 12.5, weight: .semibold))
                            }
                            .foregroundStyle(vm.xiaoMusicTestSucceeded == true ? palette.qualifiedText : palette.destructive)
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(vm.xiaoMusicTestSucceeded == true ? palette.qualifiedBg : palette.destructive.opacity(0.12))
                            )
                        }

                        Button {
                            Haptics.light()
                            vm.setXiaoMusicConfig(
                                enabled: true,
                                baseURL: baseURL,
                                deviceId: deviceId,
                                autoSyncQueue: autoSyncQueue
                            )
                            isTesting = true
                            Task {
                                _ = await vm.testXiaoMusicConnection()
                                isTesting = false
                            }
                        } label: {
                            HStack(spacing: 6) {
                                if isTesting { ProgressView().controlSize(.mini) }
                                Text(isTesting ? "正在测试…" : "测试连通")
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
                    .padding(.top, 8)
                    .padding(.bottom, 24)
                }
            }
            .navigationTitle("小爱音箱配置")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                vm.clearXiaoMusicTestState()
            }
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
                            autoSyncQueue: autoSyncQueue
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
    @State private var report: String = ""
    @State private var copied: Bool = false

    private var palette: SkyPalette { vm.palette }

    var body: some View {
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

                    HStack(spacing: 10) {
                        Button {
                            UIPasteboard.general.string = report
                            Haptics.success()
                            withAnimation(AppSpring.pop) { copied = true }
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
                                withAnimation(AppSpring.soft) { copied = false }
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: copied ? "checkmark" : "doc.on.doc")
                                Text(copied ? "已复制" : "复制日志")
                                    .font(.system(size: 14, weight: .bold))
                            }
                            .foregroundStyle(copied ? .white : palette.accent)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(
                                RoundedRectangle(cornerRadius: AppRadius.strip, style: .continuous)
                                    .fill(copied ? Color(hex: "#16A34A") : palette.accentSoft)
                            )
                        }
                        .buttonStyle(SpringPressButtonStyle())

                        ShareLink(item: report) {
                            HStack(spacing: 6) {
                                Image(systemName: "square.and.arrow.up")
                                Text("分享日志")
                                    .font(.system(size: 14, weight: .bold))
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
                }
                .padding(AppSpacing.pageHorizontal)
                .padding(.top, 10)
                .padding(.bottom, 16)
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
        .onAppear {
            if report.isEmpty {
                report = vm.exportDiagnosticsText()
            }
        }
    }
}
