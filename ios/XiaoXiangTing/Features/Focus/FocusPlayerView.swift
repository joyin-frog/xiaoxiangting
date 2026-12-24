import SwiftUI
import XiaoXiangTingCore

public struct FocusPlayerView: View {
    @Bindable public var vm: AppViewModel

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var outputModeNamespace
    @State private var showMoreSheet = false
    @State private var showQueueSheet = false
    @State private var haloBreath = false
    @State private var ripplePhase = false
    @State private var mascotBounce = false

    public init(vm: AppViewModel) {
        self.vm = vm
    }

    private var palette: SkyPalette { vm.palette }

    private enum ElephantMoodState: Equatable {
        case normal
        case sleepy
        case celebrate
    }

    private var activeMascotState: ElephantMoodState {
        if vm.sleepTimer != .off { return .sleepy }
        if !vm.todayQueue.isEmpty && vm.todayQueuePendingCount == 0 { return .celebrate }
        return .normal
    }

    public var body: some View {
        LivingSkyStage(mood: vm.currentMood, fullScreen: true) {
            VStack(spacing: 0) {
                topBar
                Spacer(minLength: 8)
                centerElephantStage
                Spacer(minLength: 12)
                bottomControlsDeck
            }
            .padding(.horizontal, AppSpacing.pageHorizontal)
            .padding(.bottom, vm.companionTimer.isActive ? 168 : 102)
            .animation(reduceMotion ? AppSpring.xswap : AppSpring.soft, value: vm.companionTimer.isActive)
        }
        .sheet(isPresented: $showMoreSheet) {
            focusMoreSheet
                .presentationDetents([.height(256)])
                .presentationCornerRadius(28)
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showQueueSheet) {
            upNextQueueSheet
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 3.4).repeatForever(autoreverses: true)) {
                haloBreath = true
            }
            withAnimation(.easeOut(duration: 2.4).repeatForever(autoreverses: false)) {
                ripplePhase = true
            }
            withAnimation(.easeInOut(duration: 1.45).repeatForever(autoreverses: true)) {
                mascotBounce = true
            }
        }
    }

    // MARK: - Top Bar (Conditional Local/XiaoMusic Switcher + Right ··· Button)

    private var topBar: some View {
        let hasActiveMod = vm.sleepTimer != .off || vm.playbackRate != .normal
        return ZStack {
            if vm.settings.xiaoMusicEnabled {
                HStack(spacing: 2) {
                    outputModePill(mode: .local, icon: "iphone", label: "本机")
                    outputModePill(mode: .xiaomusic, icon: "hifispeaker.fill", label: "小爱")
                }
                .padding(3)
                .appLiquidGlass(in: Capsule(), interactive: true, isNight: palette.isNight)
            }

            HStack {
                Button {
                    Haptics.light()
                    withAnimation(reduceMotion ? AppSpring.xswap : AppSpring.soft) {
                        vm.selectedTab = vm.previousNonFocusTab
                        vm.isDockCollapsed = false
                    }
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(palette.textSecondary)
                        .frame(width: 36, height: 36)
                        .appLiquidGlass(in: Circle(), interactive: true, isNight: palette.isNight)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(SpringPressButtonStyle())
                .accessibilityLabel("收起播放器")

                Spacer()

                Button {
                    Haptics.light()
                    showMoreSheet = true
                } label: {
                    ZStack(alignment: .topTrailing) {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(palette.textSecondary)
                            .frame(width: 36, height: 36)
                            .appLiquidGlass(in: Circle(), interactive: true, isNight: palette.isNight)

                        if hasActiveMod {
                            Circle()
                                .fill(palette.accent)
                                .frame(width: 7, height: 7)
                                .offset(x: -5, y: 5)
                        }
                    }
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(SpringPressButtonStyle())
                .accessibilityLabel("定时关闭与语速设置")
            }
        }
        .frame(minHeight: 44)
        .padding(.top, 8)
    }

    private func outputModePill(mode: DeviceMode, icon: String, label: String) -> some View {
        let active = vm.deviceMode == mode
        return Button {
            withAnimation(reduceMotion ? AppSpring.xswap : AppSpring.settle) {
                vm.setDeviceMode(mode)
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 11.5, weight: .semibold))
                Text(label)
                    .font(.system(size: 12.5, weight: .bold))
            }
            .foregroundStyle(active ? .white : palette.textSecondary)
            .padding(.horizontal, 14)
            .frame(minHeight: 34)
            .background {
                if active {
                    Capsule()
                        .fill(palette.isNight ? palette.accent : Color(hex: "#111216"))
                        .matchedGeometryEffect(id: "outputModePill", in: outputModeNamespace)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Center xswap 3-State Blue Elephant Soundfield Stage & Rolling Title

    private var centerElephantStage: some View {
        let track = vm.currentTrack
        let queueItem = vm.currentQueueItem
        let queueDone = !vm.todayQueue.isEmpty && vm.todayQueuePendingCount == 0

        return VStack(spacing: 16) {
            ZStack {
                // Diffuse Ambient Halo (Mood-aware)
                Circle()
                    .fill(
                        RadialGradient(
                            colors: palette.isNight
                                ? [Color(hex: "#FDE09B", alpha: 0.24), Color(hex: "#3B82F6", alpha: 0.22), .clear]
                                : (palette.isAfternoon
                                    ? [Color(hex: "#FDBA74", alpha: 0.52), Color(hex: "#FED7AA", alpha: 0.28), .clear]
                                    : [Color(hex: "#93C5FD", alpha: 0.68), Color(hex: "#BFDBFE", alpha: 0.30), .clear]),
                            center: .center,
                            startRadius: 10,
                            endRadius: 120
                        )
                    )
                    .frame(width: 240, height: 240)
                    .blur(radius: 18)
                    .scaleEffect(reduceMotion ? 1.0 : (haloBreath ? (vm.isPlaying ? 1.12 : 1.05) : 0.98))

                // Concentric Soundwave Ripples & Floating Notes (Visible while Playing)
                ZStack {
                    ForEach(0..<3, id: \.self) { idx in
                        Circle()
                            .strokeBorder(
                                (palette.isNight ? Color(hex: "#93C5FD") : palette.accent).opacity(0.24),
                                lineWidth: idx == 2 ? 1.2 : 2.0
                            )
                            .frame(width: 190, height: 190)
                            .scaleEffect(reduceMotion ? 1.0 : (ripplePhase ? 1.42 : 0.78))
                            .opacity(reduceMotion ? 0.22 : (ripplePhase ? 0.0 : 0.55))
                            .animation(
                                reduceMotion ? nil : .easeOut(duration: 2.4).repeatForever(autoreverses: false).delay(Double(idx) * 0.8),
                                value: ripplePhase
                            )
                    }

                    if !reduceMotion {
                        Text("♪")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(palette.isNight ? Color(hex: "#FDE68A") : palette.accent)
                            .offset(x: 78, y: mascotBounce ? -76 : -58)
                            .opacity(mascotBounce ? 0.85 : 0.25)

                        Text("✦")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(palette.isNight ? Color(hex: "#93C5FD") : palette.accent.opacity(0.75))
                            .offset(x: -74, y: mascotBounce ? -52 : -36)
                            .opacity(mascotBounce ? 0.30 : 0.85)

                        Text("♫")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(palette.isNight ? Color(hex: "#BFDBFE") : palette.accent)
                            .offset(x: -44, y: mascotBounce ? -86 : -70)
                            .opacity(mascotBounce ? 0.80 : 0.20)
                    }
                }
                .opacity(vm.isPlaying ? 1.0 : 0.0)
                .scaleEffect(vm.isPlaying ? 1.0 : 0.72)
                .animation(AppSpring.soft, value: vm.isPlaying)
                .allowsHitTesting(false)

                // xswap 3-State Blue Elephant Stack (Zero hard cut!)
                ZStack {
                    mascotLayer(asset: AppAsset.mascot, isVisible: activeMascotState == .normal)
                    mascotLayer(asset: AppAsset.mascotSleepy, isVisible: activeMascotState == .sleepy)
                    mascotLayer(asset: AppAsset.mascotCelebrate, isVisible: activeMascotState == .celebrate)
                }
                .frame(width: 196, height: 196)
                .shadow(color: palette.accent.opacity(0.20), radius: 18, y: 12)
                .offset(y: reduceMotion ? 0 : (vm.isPlaying ? (mascotBounce ? -7 : 1) : (haloBreath ? -4 : 0)))
                .rotationEffect(.degrees(reduceMotion || !vm.isPlaying ? 0 : (mascotBounce ? -1.6 : 1.4)))
                .animation(AppSpring.xswap, value: activeMascotState)
            }
            .frame(width: 244, height: 244)

            // Local Rolling Track Title + Series & Curve Pill
            VStack(spacing: 6) {
                ZStack {
                    Text(track?.displayTitle ?? (queueDone ? "今日复习已完成 ✓" : "先去路线页挑本书"))
                        .font(AppTypography.trackTitle)
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(1)
                        .id(track?.id ?? "empty-title")
                        .transition(
                            reduceMotion
                                ? .opacity
                                : .asymmetric(
                                    insertion: .move(edge: .bottom).combined(with: .opacity),
                                    removal: .move(edge: .top).combined(with: .opacity)
                                )
                        )
                }
                .frame(maxWidth: .infinity)
                .clipped()
                .animation(AppSpring.soft, value: track?.id)

                HStack(spacing: 6) {
                    Text(vm.currentSeriesName.isEmpty ? vm.activeStage.name : vm.currentSeriesName)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(palette.accent)
                        .lineLimit(1)

                    if let queueItem {
                        Text(queueItem.curveLabel)
                            .font(AppTypography.labelMicro)
                            .foregroundStyle(palette.accent)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(palette.accentSoft))
                    } else if vm.playbackSource == .free {
                        Text("自由熏听")
                            .font(AppTypography.labelMicro)
                            .foregroundStyle(palette.qualifiedText)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(palette.qualifiedBg))
                    }
                }
                .animation(AppSpring.xswap, value: track?.id)
            }
            .padding(.horizontal, 8)
        }
    }

    private func mascotLayer(asset: String, isVisible: Bool) -> some View {
        ClayIconImage(asset, fallbackSymbol: "headphones.circle.fill", fallbackColor: palette.accent)
            .opacity(isVisible ? 1.0 : 0.0)
            .scaleEffect(isVisible ? 1.0 : 0.96)
    }

    // MARK: - Bottom Control Deck (Status/Like + Jelly Scrubber + Golden 5-Button Row)

    private var bottomControlsDeck: some View {
        let track = vm.currentTrack
        let loopActive = vm.loopMode != .order

        return VStack(spacing: 14) {
            // Left: Active Sleep/Speed Pills; Right: LikeBurstButton
            HStack {
                HStack(spacing: 6) {
                    if vm.sleepTimer != .off {
                        Button {
                            Haptics.light()
                            showMoreSheet = true
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "moon.fill")
                                    .font(.system(size: 10))
                                Text(vm.sleepTimer.displayName)
                                    .font(.system(size: 11, weight: .bold))
                            }
                            .foregroundStyle(palette.accent)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Capsule().fill(palette.accentSoft))
                        }
                        .buttonStyle(SpringPressButtonStyle())
                    }

                    if vm.playbackRate != .normal {
                        Button {
                            Haptics.light()
                            showMoreSheet = true
                        } label: {
                            Text(vm.playbackRate.displayName)
                                .font(.system(size: 11, weight: .bold))
                                .monospacedDigit()
                                .foregroundStyle(palette.accent)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Capsule().fill(palette.accentSoft))
                        }
                        .buttonStyle(SpringPressButtonStyle())
                    }
                }

                Spacer()

                if let track {
                    LikeBurstButton(
                        isFavorite: track.isFavorite,
                        isNight: palette.isNight
                    ) {
                        vm.toggleTrackFavorite(track.id)
                    }
                }
            }
            .frame(minHeight: 34)

            // Jelly Physics Audio Scrubber with Effective Playback Segments
            JellyAudioScrubber(
                currentSec: $vm.currentSec,
                durationSec: vm.durationSec,
                accentColor: palette.accent,
                isNight: palette.isNight,
                effectiveRanges: vm.effectiveRanges
            ) { targetSec in
                vm.seekAudio(to: targetSec)
            }

            // Golden 5-Button Row: Loop · Prev · Play/Pause · Next · Up-Next Queue
            HStack {
                // 1. Loop Mode (Apple Music style: muted repeat -> accent repeat 3x -> accent repeat.1)
                Button {
                    withAnimation(reduceMotion ? AppSpring.xswap : AppSpring.settle) {
                        vm.cycleLoopMode()
                    }
                } label: {
                    ZStack {
                        Circle()
                            .fill(loopActive ? palette.accentSoft : Color.clear)
                            .frame(width: 42, height: 42)

                        ZStack(alignment: .topTrailing) {
                            Image(systemName: loopSymbolName)
                                .font(.system(size: 19, weight: .semibold))
                                .foregroundStyle(loopActive ? palette.accent : palette.textSecondary)
                                .contentTransition(.symbolEffect(.replace))

                            if vm.loopMode == .repeat3 {
                                Text("3")
                                    .font(.system(size: 8.5, weight: .heavy, design: .rounded))
                                    .foregroundStyle(.white)
                                    .frame(width: 13, height: 13)
                                    .background(
                                        Circle()
                                            .fill(palette.accent)
                                            .overlay(
                                                Circle().strokeBorder(palette.accentSoft, lineWidth: 1.5)
                                            )
                                    )
                                    .offset(x: 5, y: -5)
                                    .transition(.scale(scale: 0.4).combined(with: .opacity))
                            }
                        }
                    }
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
                    .animation(reduceMotion ? AppSpring.xswap : AppSpring.settle, value: vm.loopMode)
                }
                .buttonStyle(SpringPressButtonStyle())
                .accessibilityLabel("循环模式：\(vm.loopMode.displayName)")

                Spacer()

                // 2. Previous Track
                Button {
                    Haptics.light()
                    vm.skipTrack(delta: -1)
                } label: {
                    Image(systemName: "backward.end.fill")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(palette.textPrimary)
                        .frame(width: 46, height: 46)
                }
                .buttonStyle(SpringPressButtonStyle())
                .accessibilityLabel("上一首")

                Spacer()

                // 3. Play / Pause Hero Circle (60pt + smooth SF Symbol replace)
                Button {
                    Haptics.medium()
                    withAnimation(reduceMotion ? AppSpring.xswap : AppSpring.settle) {
                        vm.togglePlayPause()
                    }
                } label: {
                    Image(systemName: vm.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 24, weight: .bold))
                        .contentTransition(.symbolEffect(.replace))
                        .offset(x: vm.isPlaying ? 0 : 2)
                        .foregroundStyle(palette.isNight ? Color(hex: "#0D1426") : .white)
                        .frame(width: 60, height: 60)
                        .background(
                            Circle()
                                .fill(palette.isNight ? AnyShapeStyle(Color.white) : AnyShapeStyle(palette.accentGradient))
                                .shadow(
                                    color: palette.isNight ? Color.white.opacity(0.20) : palette.accent.opacity(0.32),
                                    radius: 14,
                                    y: 6
                                )
                        )
                }
                .buttonStyle(SpringPressButtonStyle(pressedScale: 0.92))
                .accessibilityLabel(vm.isPlaying ? "暂停" : "播放")

                Spacer()

                // 4. Next Track
                Button {
                    Haptics.light()
                    vm.skipTrack(delta: 1)
                } label: {
                    Image(systemName: "forward.end.fill")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(palette.textPrimary)
                        .frame(width: 46, height: 46)
                }
                .buttonStyle(SpringPressButtonStyle())
                .accessibilityLabel("下一首")

                Spacer()

                // 5. Up-Next Queue
                Button {
                    Haptics.light()
                    showQueueSheet = true
                } label: {
                    ZStack(alignment: .topTrailing) {
                        Image(systemName: "list.bullet")
                            .font(.system(size: 19, weight: .semibold))
                            .foregroundStyle(palette.textSecondary)
                            .frame(width: 42, height: 42)

                        if vm.todayQueuePendingCount > 0 {
                            Text("\(vm.todayQueuePendingCount)")
                                .font(.system(size: 8.5, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(palette.isNight ? Color(hex: "#0D1426") : .white)
                                .padding(.horizontal, 4)
                                .frame(minWidth: 15, minHeight: 15)
                                .background(
                                    Capsule().fill(palette.isNight ? Color(hex: "#60A5FA") : Color(hex: "#111216"))
                                )
                                .offset(x: -1, y: 2)
                        }
                    }
                }
                .buttonStyle(SpringPressButtonStyle())
                .accessibilityLabel("待播队列")
            }
            .padding(.horizontal, 4)
        }
    }

    private var loopSymbolName: String {
        switch vm.loopMode {
        case .order: return "repeat"
        case .repeat3: return "repeat"
        case .repeat1: return "repeat.1"
        }
    }

    // MARK: - Sleep Timer & Playback Speed Sheet

    private var focusMoreSheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("定时关闭")
                        .font(AppTypography.sectionTitle)
                        .foregroundStyle(palette.textPrimary)

                    HStack(spacing: 8) {
                        ForEach(SleepTimerOption.allCases) { opt in
                            let selected = vm.sleepTimer == opt
                            Button {
                                vm.setSleepTimer(opt)
                            } label: {
                                Text(opt.displayName)
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(selected ? .white : palette.textPrimary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 11)
                                    .background(
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .fill(selected ? palette.accent : palette.cardNeutral)
                                    )
                            }
                            .buttonStyle(SpringPressButtonStyle())
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text("播放语速")
                        .font(AppTypography.sectionTitle)
                        .foregroundStyle(palette.textPrimary)

                    HStack(spacing: 8) {
                        ForEach(PlaybackRateOption.allCases) { rate in
                            let selected = vm.playbackRate == rate
                            Button {
                                vm.setPlaybackRate(rate)
                            } label: {
                                Text(rate.displayName)
                                    .font(.system(size: 14, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(selected ? .white : palette.textPrimary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                    .background(
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .fill(selected ? palette.accent : palette.cardNeutral)
                                    )
                            }
                            .buttonStyle(SpringPressButtonStyle())
                        }
                    }
                }
            }
            .padding(AppSpacing.pageHorizontal)
            .padding(.top, 4)
            .padding(.bottom, 16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle("播放选项")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Haptics.light()
                        showMoreSheet = false
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .tint(palette.textSecondary)
                    .accessibilityLabel("关闭")
                }
            }
        }
    }

    // MARK: - Up-Next Queue Sheet

    private var upNextQueueSheet: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 8) {
                    if vm.todayQueue.isEmpty {
                        EmptyStateCard(
                            title: "今日队列已完成",
                            subtitle: "可点击自由熏听顺序播放当前阶段素材",
                            mood: vm.currentMood
                        )
                    } else {
                        ForEach(vm.todayQueue) { item in
                            let isCur = vm.currentTrack?.id == item.id
                            HStack(spacing: 12) {
                                Button {
                                    Haptics.light()
                                    vm.playTrack(item.track, source: .daily, switchToFocus: false)
                                    showQueueSheet = false
                                } label: {
                                    HStack(spacing: 12) {
                                        CategoryIconBadge(
                                            categoryKey: item.track.categoryKey,
                                            isNight: palette.isNight,
                                            size: 40,
                                            cornerRadius: 11
                                        )
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(item.track.displayTitle)
                                                .font(AppTypography.bodyCard)
                                                .foregroundStyle(item.isDone ? palette.textSecondary : palette.textPrimary)
                                                .lineLimit(1)
                                            Text("\(item.seriesName) · \(item.curveLabel) · \(formatMMSS(item.track.durationSec))")
                                                .font(.system(size: 11, weight: .medium))
                                                .monospacedDigit()
                                                .foregroundStyle(palette.textSecondary)
                                                .lineLimit(1)
                                        }
                                        Spacer()
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)

                                UnifiedCheckCircle(
                                    isChecked: item.isDone,
                                    accentColor: palette.accent,
                                    isNight: palette.isNight,
                                    size: 26
                                ) {
                                    vm.toggleQueueItemDone(item.id)
                                }
                            }
                            .padding(12)
                            .background(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .fill(isCur ? palette.accentSoft : palette.cardNeutral)
                            )
                        }
                    }
                }
                .padding(AppSpacing.pageHorizontal)
            }
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle("待播队列（\(vm.todayQueuePendingCount)/\(vm.todayQueue.count)）")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Haptics.light()
                        showQueueSheet = false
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
