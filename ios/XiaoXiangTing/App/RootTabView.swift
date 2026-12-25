import SwiftUI
import XiaoXiangTingCore

public struct RootTabView: View {
    @Bindable public var vm: AppViewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(vm: AppViewModel) {
        self.vm = vm
    }

    public var body: some View {
        let palette = vm.palette

        ZStack {
            // Canvas background
            palette.canvas
                .ignoresSafeArea()
                .animation(AppSpring.xswap, value: vm.currentMood)

            // Active Tab Content (4 Tabs; Cold start defaults to .today)
            Group {
                switch vm.selectedTab {
                case .today:
                    TodayView(vm: vm)
                case .focus:
                    FocusPlayerView(vm: vm)
                case .route:
                    RouteView(vm: vm)
                case .mine:
                    MineView(vm: vm)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Top Single Exclusive Safe-Area Capsule (Dynamic Island / Notch / SE adaptive!)
            VStack {
                if let toast = vm.currentToast {
                    UndoSnackbarView(
                        message: toast.message,
                        undoTitle: toast.undoTitle,
                        mood: vm.currentMood,
                        onUndo: {
                            let action = toast.undoAction
                            withAnimation(AppSpring.xswap) {
                                vm.currentToast = nil
                            }
                            action?()
                        },
                        onDismiss: {
                            withAnimation(AppSpring.soft) {
                                vm.currentToast = nil
                            }
                        }
                    )
                    .padding(.horizontal, 18)
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
                } else if vm.networkMode == .offline {
                    OfflineBannerPill(mood: vm.currentMood)
                        .padding(.top, 8)
                        .transition(.move(edge: .top).combined(with: .opacity))
                        .allowsHitTesting(false)
                }
                Spacer()
            }
            .zIndex(70)

            // Bottom Dual Liquid Glass Floating Dock (Zero Toast Clutter!)
            VStack(spacing: 10) {
                Spacer(minLength: 0)

                DualFloatingDock(
                    selectedTab: $vm.selectedTab,
                    mood: vm.currentMood,
                    reduceTransparency: vm.settings.reduceTransparency,
                    hasActiveTrack: vm.currentTrack != nil,
                    isPlayingAudio: vm.isPlaying,
                    isTimerActive: vm.companionTimer.isActive,
                    isTimerRunning: vm.companionTimer.isRunning,
                    isCollapsed: vm.isDockCollapsed,
                    miniTrackTitle: vm.currentTrack?.displayTitle ?? "未在播放",
                    miniSeriesName: vm.currentSeriesName,
                    miniCategoryKey: vm.currentTrack?.categoryKey ?? .animation,
                    miniCurrentSec: vm.currentSec,
                    miniDurationSec: vm.durationSec,
                    timerTitle: vm.companionTimer.title,
                    timerElapsedSec: vm.companionTimerElapsedSec,
                    onSelectTab: { tab in
                        withAnimation(reduceMotion ? AppSpring.xswap : AppSpring.soft) {
                            vm.selectedTab = tab
                            vm.isDockCollapsed = false
                        }
                    },
                    onTapCenterStopwatch: {
                        vm.openCompanionLauncher(seriesId: nil, initialTab: .timer)
                    },
                    onTapMiniPlayer: {
                        withAnimation(reduceMotion ? AppSpring.xswap : AppSpring.soft) {
                            vm.selectedTab = .focus
                            vm.isDockCollapsed = false
                        }
                    },
                    onTogglePlay: {
                        vm.togglePlayPause()
                    },
                    onNextTrack: {
                        vm.skipTrack(delta: 1)
                    },
                    onPreviousTrack: {
                        vm.skipTrack(delta: -1)
                    },
                    onExpandCollapsed: {
                        withAnimation(reduceMotion ? AppSpring.xswap : AppSpring.soft) {
                            vm.expandDock()
                        }
                    },
                    onTapTimerBar: {
                        withAnimation(reduceMotion ? AppSpring.xswap : AppSpring.soft) {
                            vm.companionOverlayMode = .running
                        }
                    },
                    onToggleTimerPause: {
                        vm.toggleCompanionTimerPause()
                    },
                    onFinishTimer: {
                        withAnimation(reduceMotion ? AppSpring.xswap : AppSpring.soft) {
                            vm.openCompanionTimerFinish()
                        }
                    }
                )
            }
            .zIndex(30)

            // Full-Screen Companion Timer & Quick Record Overlay
            if vm.companionOverlayMode != nil {
                CompanionTimerSheet(vm: vm)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .zIndex(60)
            }
        }
        .animation(reduceMotion ? AppSpring.xswap : AppSpring.soft, value: vm.companionOverlayMode != nil)
        .animation(AppSpring.xswap, value: vm.currentToast?.id)
        .sheet(isPresented: $vm.showCalendarStatsSheet) {
            CalendarStatsView(vm: vm)
                .preferredColorScheme(vm.currentMood == .night ? .dark : .light)
        }
        .fullScreenCover(isPresented: $vm.showOnboarding) {
            OnboardingView(vm: vm)
                .preferredColorScheme(vm.currentMood == .night ? .dark : .light)
        }
        .alert(
            "当前有进行中的陪读计时",
            isPresented: Binding(
                get: { vm.pendingPlayConflict != nil },
                set: { if !$0 { vm.pendingPlayConflict = nil } }
            )
        ) {
            Button("去结算陪读", role: .none) {
                vm.resolveConflictSettleTimer()
            }
            Button("继续陪读", role: .cancel) {
                vm.resolveConflictContinueTimer()
            }
        } message: {
            Text("熏听音频与陪读计时互斥，避免重复累计今日时长。是否先结算当前陪读计时后再开始熏听？")
        }
    }
}
