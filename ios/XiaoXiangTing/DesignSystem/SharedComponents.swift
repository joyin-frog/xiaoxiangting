import SwiftUI
import UIKit
import XiaoXiangTingCore

// MARK: - 1. UnifiedCheckCircle (Minimal 28pt Circle + SVG Trim Checkmark + Pop)

public struct CheckmarkStrokeShape: Shape {
    public init() {}
    public func path(in rect: CGRect) -> Path {
        var path = Path()
        let w = rect.width
        let h = rect.height
        path.move(to: CGPoint(x: w * 0.22, y: h * 0.52))
        path.addLine(to: CGPoint(x: w * 0.42, y: h * 0.72))
        path.addLine(to: CGPoint(x: w * 0.78, y: h * 0.30))
        return path
    }
}

/// Pure visual check circle indicator (safe inside a whole-row Button without nested-gesture conflicts).
public struct CheckCircleIndicator: View {
    public let isChecked: Bool
    public let accentColor: Color
    public let isNight: Bool
    public var size: CGFloat = 28

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var trimProgress: CGFloat = 0
    @State private var popScale: CGFloat = 1.0

    public init(isChecked: Bool, accentColor: Color, isNight: Bool, size: CGFloat = 28) {
        self.isChecked = isChecked
        self.accentColor = accentColor
        self.isNight = isNight
        self.size = size
    }

    public var body: some View {
        ZStack {
            Circle()
                .fill(isChecked ? accentColor : Color.clear)
                .overlay(
                    Circle()
                        .strokeBorder(
                            isChecked
                                ? Color.clear
                                : (isNight ? Color.white.opacity(0.24) : Color.black.opacity(0.16)),
                            lineWidth: 2
                        )
                )

            CheckmarkStrokeShape()
                .trim(from: 0, to: isChecked ? trimProgress : 0)
                .stroke(Color.white, style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                .frame(width: size * 0.56, height: size * 0.56)
        }
        .frame(width: size, height: size)
        .scaleEffect(popScale)
        .onAppear {
            trimProgress = isChecked ? 1 : 0
        }
        .onChange(of: isChecked) { _, newValue in
            if reduceMotion {
                trimProgress = newValue ? 1 : 0
                popScale = 1.0
                return
            }
            if newValue {
                trimProgress = 0
                withAnimation(.easeOut(duration: 0.20)) {
                    trimProgress = 1
                }
                withAnimation(AppSpring.pop) {
                    popScale = 1.14
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) {
                    withAnimation(AppSpring.settle) {
                        popScale = 1.0
                    }
                }
            } else {
                withAnimation(AppSpring.xswap) {
                    trimProgress = 0
                    popScale = 1.0
                }
            }
        }
    }
}

public struct UnifiedCheckCircle: View {
    public let isChecked: Bool
    public let accentColor: Color
    public let isNight: Bool
    public var size: CGFloat = 28
    public var accessibilityLabelText: String? = nil
    public let onTap: () -> Void

    public init(
        isChecked: Bool,
        accentColor: Color,
        isNight: Bool,
        size: CGFloat = 28,
        accessibilityLabelText: String? = nil,
        onTap: @escaping () -> Void
    ) {
        self.isChecked = isChecked
        self.accentColor = accentColor
        self.isNight = isNight
        self.size = size
        self.accessibilityLabelText = accessibilityLabelText
        self.onTap = onTap
    }

    public var body: some View {
        Button {
            Haptics.light()
            onTap()
        } label: {
            CheckCircleIndicator(isChecked: isChecked, accentColor: accentColor, isNight: isNight, size: size)
                .frame(minWidth: max(44, size), minHeight: max(44, size))
                .contentShape(Rectangle())
        }
        .buttonStyle(SpringPressButtonStyle(pressedScale: 0.88))
        .accessibilityLabel(accessibilityLabelText ?? (isChecked ? "已完成" : "标为已读"))
    }
}

// MARK: - 2. JellyAudioScrubber (Physics Stretch + Effective Playback Visualization)

public struct JellyAudioScrubber: View {
    @Binding public var currentSec: Double
    public let durationSec: Double
    public let accentColor: Color
    public let isNight: Bool
    public var effectiveRanges: [ClosedRange<Double>] = []
    public let onSeek: (Double) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isScrubbing = false
    @State private var previewSec: Double = 0
    @State private var initialSecOnDrag: Double = 0
    @State private var lastDragX: CGFloat = 0
    @State private var lastDragTime: Date = Date()
    @State private var jellyScaleX: CGFloat = 1.0
    @State private var jellyScaleY: CGFloat = 1.0
    @State private var hitBoundary = false
    @State private var isCancelledVertically = false

    public init(
        currentSec: Binding<Double>,
        durationSec: Double,
        accentColor: Color,
        isNight: Bool,
        effectiveRanges: [ClosedRange<Double>] = [],
        onSeek: @escaping (Double) -> Void
    ) {
        self._currentSec = currentSec
        self.durationSec = max(1, durationSec)
        self.accentColor = accentColor
        self.isNight = isNight
        self.effectiveRanges = effectiveRanges
        self.onSeek = onSeek
    }

    private var displayedSec: Double {
        isScrubbing ? previewSec : currentSec
    }

    private var progress: Double {
        min(1, max(0, displayedSec / max(1, durationSec)))
    }

    public var body: some View {
        VStack(spacing: 6) {
            GeometryReader { geo in
                let width = max(1, geo.size.width)
                let trackHeight: CGFloat = isScrubbing ? 9 : 5
                let thumbX = width * progress

                ZStack(alignment: .leading) {
                    // Base Rail
                    Capsule()
                        .fill(isNight ? Color.white.opacity(0.14) : accentColor.opacity(0.14))
                        .frame(height: trackHeight)

                    // Effective Listened Ranges Overlay (makes 80% rule visible)
                    ForEach(Array(effectiveRanges.enumerated()), id: \.offset) { _, range in
                        let startFrac = min(1, max(0, range.lowerBound / max(1, durationSec)))
                        let endFrac = min(1, max(startFrac, range.upperBound / max(1, durationSec)))
                        let segWidth = max(2, width * (endFrac - startFrac))
                        Capsule()
                            .fill(accentColor.opacity(isNight ? 0.34 : 0.28))
                            .frame(width: segWidth, height: trackHeight)
                            .offset(x: width * startFrac)
                    }

                    // Active Progress Fill
                    Capsule()
                        .fill(accentColor)
                        .frame(width: max(trackHeight, thumbX), height: trackHeight)

                    // Thumb with Jelly Stretch
                    Circle()
                        .fill(isNight ? Color(hex: "#93C5FD") : accentColor)
                        .overlay(
                            Circle()
                                .strokeBorder(isNight ? Color(hex: "#0D1426") : Color.white, lineWidth: 2.5)
                        )
                        .shadow(color: accentColor.opacity(0.4), radius: isScrubbing ? 6 : 3, y: 2)
                        .frame(width: isScrubbing ? 18 : 15, height: isScrubbing ? 18 : 15)
                        .scaleEffect(x: reduceMotion ? 1.0 : jellyScaleX, y: reduceMotion ? 1.0 : jellyScaleY)
                        .position(x: min(max(8, thumbX), width - 8), y: geo.size.height / 2)

                    // Floating Time Preview Bubble while Scrubbing
                    if isScrubbing {
                        Text(isCancelledVertically ? "松手取消" : formatMMSS(previewSec))
                            .font(AppTypography.labelMicro)
                            .monospacedDigit()
                            .foregroundStyle(.white)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(
                                Capsule().fill(isCancelledVertically ? Color(hex: "#EF4444") : Color(hex: "#111216").opacity(0.88))
                            )
                            .position(
                                x: min(max(32, thumbX), width - 32),
                                y: -12
                            )
                            .transition(.opacity.combined(with: .scale(scale: 0.9)))
                    }
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle().inset(by: -12))
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            if !isScrubbing {
                                isScrubbing = true
                                initialSecOnDrag = currentSec
                                previewSec = currentSec
                                lastDragX = value.location.x
                                lastDragTime = Date()
                                hitBoundary = false
                                isCancelledVertically = false
                                Haptics.light()
                            }

                            let verticalDistance = abs(value.location.y - geo.size.height / 2)
                            if verticalDistance > 80 {
                                if !isCancelledVertically {
                                    isCancelledVertically = true
                                    previewSec = initialSecOnDrag
                                    Haptics.light()
                                }
                                return
                            } else {
                                isCancelledVertically = false
                            }

                            let clampedFrac = min(1, max(0, value.location.x / width))
                            let target = clampedFrac * durationSec
                            withAnimation(AppSpring.follow) {
                                previewSec = target
                            }

                            // Velocity-driven volume-preserving jelly stretch
                            if !reduceMotion {
                                let now = Date()
                                let dt = max(0.008, now.timeIntervalSince(lastDragTime))
                                let vx = abs((value.location.x - lastDragX) / dt)
                                let sx = 1.0 + min(0.14, max(0, vx * 0.00025))
                                let sy = 1.0 - (sx - 1.0) * 0.45
                                withAnimation(AppSpring.follow) {
                                    jellyScaleX = sx
                                    jellyScaleY = sy
                                }
                                lastDragX = value.location.x
                                lastDragTime = now
                            }

                            let atEdge = clampedFrac <= 0.001 || clampedFrac >= 0.999
                            if atEdge && !hitBoundary {
                                hitBoundary = true
                                Haptics.rigid()
                            } else if !atEdge {
                                hitBoundary = false
                            }
                        }
                        .onEnded { _ in
                            let commitSec = isCancelledVertically ? initialSecOnDrag : previewSec
                            withAnimation(AppSpring.settle) {
                                isScrubbing = false
                                jellyScaleX = 1.0
                                jellyScaleY = 1.0
                                isCancelledVertically = false
                            }
                            if abs(commitSec - initialSecOnDrag) > 0.25 {
                                currentSec = commitSec
                                onSeek(commitSec)
                            }
                        }
                )
                .animation(AppSpring.follow, value: isScrubbing)
            }
            .frame(height: 26)

            // Monospaced Time Labels
            HStack {
                Text(formatMMSS(displayedSec))
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(isNight ? Color.white.opacity(0.55) : Color(hex: "#64748B"))
                Spacer()
                Text(formatMMSS(durationSec))
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(isNight ? Color.white.opacity(0.55) : Color(hex: "#64748B"))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("播放进度")
        .accessibilityValue("\(formatMMSS(displayedSec)) / \(formatMMSS(durationSec))")
        .accessibilityAdjustableAction { direction in
            let step: Double = 15
            let target: Double
            switch direction {
            case .increment:
                target = min(durationSec, currentSec + step)
            case .decrement:
                target = max(0, currentSec - step)
            @unknown default:
                return
            }
            currentSec = target
            onSeek(target)
        }
    }
}

// MARK: - 3. LikeBurstButton (6-Particle Canvas Burst + Pop Spring)

public struct LikeBurstButton: View {
    public let isFavorite: Bool
    public let isNight: Bool
    public let onToggle: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var heartScale: CGFloat = 1.0
    @State private var burstStart: Date? = nil

    public init(isFavorite: Bool, isNight: Bool, onToggle: @escaping () -> Void) {
        self.isFavorite = isFavorite
        self.isNight = isNight
        self.onToggle = onToggle
    }

    public var body: some View {
        Button {
            Haptics.light()
            let becomingFavorite = !isFavorite
            onToggle()
            if becomingFavorite && !reduceMotion {
                burstStart = Date()
                withAnimation(.easeOut(duration: 0.08)) {
                    heartScale = 0.78
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                    withAnimation(AppSpring.pop) {
                        heartScale = 1.24
                    }
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) {
                    withAnimation(AppSpring.settle) {
                        heartScale = 1.0
                    }
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.42) {
                    burstStart = nil
                }
            }
        } label: {
            ZStack {
                if let start = burstStart, !reduceMotion {
                    TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { timeline in
                        let elapsed = timeline.date.timeIntervalSince(start)
                        let t = min(1.0, max(0.0, elapsed / 0.36))
                        Canvas { ctx, size in
                            guard t < 1.0 else { return }
                            let center = CGPoint(x: size.width / 2, y: size.height / 2)
                            let easeOut = 1.0 - pow(1.0 - t, 3)
                            let radius = 18.0 * easeOut
                            let dotRadius = max(0.5, 3.2 * (1.0 - t * 0.75))
                            let opacity = max(0, 1.0 - t)
                            let colors: [Color] = [
                                Color(hex: "#F43F5E"),
                                Color(hex: "#FB7185"),
                                Color(hex: "#F59E0B"),
                                Color(hex: "#F43F5E"),
                                Color(hex: "#EC4899"),
                                Color(hex: "#FB923C")
                            ]
                            for idx in 0..<6 {
                                let angle = Double(idx) * (.pi / 3.0) - .pi / 6.0
                                let pt = CGPoint(
                                    x: center.x + CGFloat(cos(angle) * radius),
                                    y: center.y + CGFloat(sin(angle) * radius)
                                )
                                let rect = CGRect(
                                    x: pt.x - dotRadius,
                                    y: pt.y - dotRadius,
                                    width: dotRadius * 2,
                                    height: dotRadius * 2
                                )
                                ctx.opacity = opacity
                                ctx.fill(Path(ellipseIn: rect), with: .color(colors[idx % colors.count]))
                            }
                        }
                        .frame(width: 52, height: 52)
                        .allowsHitTesting(false)
                    }
                }

                Image(systemName: isFavorite ? "heart.fill" : "heart")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(
                        isFavorite
                            ? Color(hex: "#F43F5E")
                            : (isNight ? Color.white.opacity(0.62) : Color(hex: "#64748B"))
                    )
                    .scaleEffect(heartScale)
                    .animation(AppSpring.xswap, value: isFavorite)
            }
            .frame(width: 36, height: 36)
            .background(
                Circle()
                    .fill(
                        isFavorite
                            ? Color(hex: "#F43F5E", alpha: isNight ? 0.18 : 0.10)
                            : Color.clear
                    )
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isFavorite ? "取消收藏" : "收藏绘本")
    }
}

// MARK: - 4. HoldToDiscardButton (Native 36pt Icon-Only Circle + 0.8s Ring Fill Hold if >=60s)

public struct HoldToDiscardButton: View {
    public let requiresHold: Bool
    public let isNight: Bool
    public var holdDuration: Double = 0.8
    public var label: String = "取消"
    public var iconName: String = "xmark"
    public let onDiscard: () -> Void
    public var onShortTapHint: (() -> Void)? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var holdProgress: CGFloat = 0
    @State private var isPressing = false
    @State private var holdTask: Task<Void, Never>? = nil
    @State private var completedHold = false
    @State private var wiggleOffset: CGFloat = 0
    @State private var warnRingOpacity: Double = 0

    public init(
        requiresHold: Bool,
        isNight: Bool,
        holdDuration: Double = 0.8,
        label: String = "取消",
        iconName: String = "xmark",
        onDiscard: @escaping () -> Void,
        onShortTapHint: (() -> Void)? = nil
    ) {
        self.requiresHold = requiresHold
        self.isNight = isNight
        self.holdDuration = holdDuration
        self.label = label
        self.iconName = iconName
        self.onDiscard = onDiscard
        self.onShortTapHint = onShortTapHint
    }

    public var body: some View {
        ZStack {
            if requiresHold && holdProgress > 0 {
                Circle()
                    .trim(from: 0, to: holdProgress)
                    .stroke(Color(hex: "#EF4444"), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }

            if warnRingOpacity > 0.01 {
                Circle()
                    .strokeBorder(Color(hex: "#EF4444").opacity(warnRingOpacity), lineWidth: 2.2)
                    .scaleEffect(1.10)
                    .allowsHitTesting(false)
            }

            Image(systemName: iconName)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(
                    requiresHold && (isPressing || warnRingOpacity > 0.2)
                        ? Color(hex: "#EF4444")
                        : (isNight ? Color.white.opacity(0.88) : Color(hex: "#475569"))
                )
        }
        .frame(width: 40, height: 40)
        .appLiquidGlass(in: Circle(), isNight: isNight)
        .offset(x: wiggleOffset)
        .scaleEffect(isPressing ? 0.90 : 1.0)
        .animation(AppSpring.follow, value: isPressing)
        .contentShape(Circle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    guard !isPressing else { return }
                    isPressing = true
                    completedHold = false
                    if !requiresHold {
                        return
                    }
                    Haptics.light()
                    withAnimation(.linear(duration: holdDuration)) {
                        holdProgress = 1.0
                    }
                    holdTask?.cancel()
                    holdTask = Task { @MainActor in
                        let halfNs = UInt64(holdDuration * 0.5 * 1_000_000_000)
                        try? await Task.sleep(nanoseconds: halfNs)
                        guard !Task.isCancelled else { return }
                        Haptics.medium()
                        try? await Task.sleep(nanoseconds: halfNs)
                        guard !Task.isCancelled else { return }
                        completedHold = true
                        Haptics.heavy()
                        isPressing = false
                        holdProgress = 0
                        onDiscard()
                    }
                }
                .onEnded { value in
                    holdTask?.cancel()
                    holdTask = nil
                    let wasCompleted = completedHold
                    isPressing = false
                    if !requiresHold {
                        let dist = hypot(value.location.x - 20, value.location.y - 20)
                        if dist <= 28 {
                            Haptics.light()
                            onDiscard()
                        }
                    } else if !wasCompleted {
                        withAnimation(AppSpring.settle) {
                            holdProgress = 0
                        }
                        triggerHoldWarningFeedback()
                        onShortTapHint?()
                    }
                }
        )
        .onDisappear {
            holdTask?.cancel()
            holdTask = nil
            isPressing = false
            holdProgress = 0
        }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(requiresHold ? "长按\(label)" : label)
        .accessibilityAction {
            onDiscard()
        }
    }

    private func triggerHoldWarningFeedback() {
        Haptics.warning()
        withAnimation(.easeOut(duration: 0.12)) {
            warnRingOpacity = 0.92
        }
        if !reduceMotion {
            withAnimation(AppSpring.pop) { wiggleOffset = -5 }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
                withAnimation(AppSpring.pop) { wiggleOffset = 5 }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                withAnimation(AppSpring.pop) { wiggleOffset = -3 }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                withAnimation(AppSpring.settle) { wiggleOffset = 0 }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) {
            withAnimation(.easeOut(duration: 0.28)) {
                warnRingOpacity = 0
            }
        }
    }
}

// MARK: - 5. DualFloatingDock (Apple Music Dual Capsules + 5-Slot 3D Stopwatch + Collapse)

public struct DualFloatingDock: View {
    @Binding public var selectedTab: AppTab
    public let mood: SkyMood
    public let reduceTransparency: Bool

    public let hasActiveTrack: Bool
    public let isPlayingAudio: Bool
    public let isTimerActive: Bool
    public let isTimerRunning: Bool
    public let isCollapsed: Bool

    public let miniTrackTitle: String
    public let miniSeriesName: String
    public let miniCategoryKey: CategoryKey
    public let miniCurrentSec: Double
    public let miniDurationSec: Double

    public let timerTitle: String
    public let timerElapsedSec: Int

    public let onSelectTab: (AppTab) -> Void
    public let onTapCenterStopwatch: () -> Void
    public let onTapMiniPlayer: () -> Void
    public let onTogglePlay: () -> Void
    public let onNextTrack: () -> Void
    public let onPreviousTrack: (() -> Void)?
    public let onExpandCollapsed: () -> Void
    public let onTapTimerBar: () -> Void
    public let onToggleTimerPause: () -> Void
    public let onFinishTimer: () -> Void

    @Environment(\.accessibilityReduceTransparency) private var sysReduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var dockNamespace
    @State private var timerHaloPulse = false
    @State private var pillStartSlot: CGFloat = 0
    @State private var pillEndSlot: CGFloat = 1
    @State private var lastTabSlot: CGFloat = 0
    @State private var isScrubbingDock = false
    @State private var scrubHoverTab: AppTab? = nil
    @State private var dockInnerWidth: CGFloat = 320
    @State private var miniBarDragOffsetX: CGFloat = 0
    @State private var isSwipingMiniBar = false

    public init(
        selectedTab: Binding<AppTab>,
        mood: SkyMood,
        reduceTransparency: Bool,
        hasActiveTrack: Bool = false,
        isPlayingAudio: Bool,
        isTimerActive: Bool,
        isTimerRunning: Bool,
        isCollapsed: Bool,
        miniTrackTitle: String,
        miniSeriesName: String,
        miniCategoryKey: CategoryKey,
        miniCurrentSec: Double,
        miniDurationSec: Double,
        timerTitle: String,
        timerElapsedSec: Int,
        onSelectTab: @escaping (AppTab) -> Void,
        onTapCenterStopwatch: @escaping () -> Void,
        onTapMiniPlayer: @escaping () -> Void,
        onTogglePlay: @escaping () -> Void,
        onNextTrack: @escaping () -> Void,
        onPreviousTrack: (() -> Void)? = nil,
        onExpandCollapsed: @escaping () -> Void,
        onTapTimerBar: @escaping () -> Void,
        onToggleTimerPause: @escaping () -> Void,
        onFinishTimer: @escaping () -> Void
    ) {
        self._selectedTab = selectedTab
        self.mood = mood
        self.reduceTransparency = reduceTransparency
        self.hasActiveTrack = hasActiveTrack || isPlayingAudio
        self.isPlayingAudio = isPlayingAudio
        self.isTimerActive = isTimerActive
        self.isTimerRunning = isTimerRunning
        self.isCollapsed = isCollapsed
        self.miniTrackTitle = miniTrackTitle
        self.miniSeriesName = miniSeriesName
        self.miniCategoryKey = miniCategoryKey
        self.miniCurrentSec = miniCurrentSec
        self.miniDurationSec = miniDurationSec
        self.timerTitle = timerTitle
        self.timerElapsedSec = timerElapsedSec
        self.onSelectTab = onSelectTab
        self.onTapCenterStopwatch = onTapCenterStopwatch
        self.onTapMiniPlayer = onTapMiniPlayer
        self.onTogglePlay = onTogglePlay
        self.onNextTrack = onNextTrack
        self.onPreviousTrack = onPreviousTrack
        self.onExpandCollapsed = onExpandCollapsed
        self.onTapTimerBar = onTapTimerBar
        self.onToggleTimerPause = onToggleTimerPause
        self.onFinishTimer = onFinishTimer
    }

    private var palette: SkyPalette { mood.palette }
    private var useSolidDock: Bool { reduceTransparency || sysReduceTransparency }
    private var usesLiquidGlassLens: Bool {
        if #available(iOS 26.0, *) {
            return !useSolidDock
        }
        return false
    }
    private var showMiniStrip: Bool { !isTimerActive && selectedTab != .focus && hasActiveTrack }
    private var hasUpperFloatingBar: Bool { isTimerActive || showMiniStrip }
    private var shouldCollapse: Bool { hasUpperFloatingBar && isCollapsed }

    public var body: some View {
        AdaptiveGlassContainer(spacing: 8) {
            VStack(spacing: 8) {
                if shouldCollapse {
                    collapsedThreePieceDock
                        .transition(.asymmetric(
                            insertion: .opacity.combined(with: .scale(scale: 0.96, anchor: .bottom)),
                            removal: .opacity
                        ))
                } else {
                    // Single Exclusive Upper Floating Slot (Timer Bar OR Mini Player — NEVER both!)
                    if isTimerActive {
                        floatingTimerBar
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    } else if showMiniStrip {
                        floatingMiniPlayerBar
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }

                    // Independent 5-Slot Floating Navigation Capsule
                    fiveSlotNavBar
                        .transition(.opacity)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 6)
        .animation(reduceMotion ? AppSpring.xswap : AppSpring.soft, value: shouldCollapse)
        .animation(reduceMotion ? AppSpring.xswap : AppSpring.soft, value: isTimerActive)
        .animation(reduceMotion ? AppSpring.xswap : AppSpring.soft, value: showMiniStrip)
        .onAppear { syncTimerHaloPulse() }
        .onChange(of: isTimerActive) { _, _ in syncTimerHaloPulse() }
        .onChange(of: isTimerRunning) { _, _ in syncTimerHaloPulse() }
        .onChange(of: reduceMotion) { _, _ in syncTimerHaloPulse() }
    }

    private func syncTimerHaloPulse() {
        if isTimerActive && isTimerRunning && !reduceMotion {
            timerHaloPulse = false
            withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true)) {
                timerHaloPulse = true
            }
        } else {
            withAnimation(.easeOut(duration: 0.2)) {
                timerHaloPulse = false
            }
        }
    }



    // MARK: - 5-Slot Bottom Capsule with Dual-Edge Lead/Trail Elastic Pill

    private func slotIndex(for tab: AppTab) -> CGFloat {
        switch tab {
        case .today: return 0
        case .focus: return 1
        case .route: return 3
        case .mine: return 4
        }
    }

    private func animateElasticPill(to tab: AppTab) {
        let target = slotIndex(for: tab)
        let movingRight = target > lastTabSlot
        lastTabSlot = target
        if reduceMotion {
            withAnimation(AppSpring.xswap) {
                pillStartSlot = target
                pillEndSlot = target + 1
            }
            return
        }
        if movingRight {
            withAnimation(AppSpring.lead) { pillEndSlot = target + 1 }
            withAnimation(AppSpring.trail) { pillStartSlot = target }
        } else {
            withAnimation(AppSpring.lead) { pillStartSlot = target }
            withAnimation(AppSpring.trail) { pillEndSlot = target + 1 }
        }
    }

    private func nearestSelectableTab(forSlotCenter center: CGFloat) -> AppTab {
        let candidates: [(AppTab, CGFloat)] = [
            (.today, 0.5),
            (.focus, 1.5),
            (.route, 3.5),
            (.mine, 4.5)
        ]
        return candidates.min(by: { abs($0.1 - center) < abs($1.1 - center) })?.0 ?? selectedTab
    }

    private var fiveSlotNavBar: some View {
        HStack(spacing: 2) {
            navTabButton(.today)
            navTabButton(.focus)
            centerStopwatchButton
            navTabButton(.route)
            navTabButton(.mine)
        }
        .background {
            GeometryReader { geo in
                let slotW = max(1, geo.size.width / 5.0)
                let leftX = pillStartSlot * slotW
                let width = max(slotW * 0.72, (pillEndSlot - pillStartSlot) * slotW)
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .fill(isScrubbingDock ? palette.accentSoft.opacity(0.85) : palette.accentSoft)
                        .frame(width: width, height: geo.size.height)
                        .offset(x: leftX)
                        .opacity(isScrubbingDock && usesLiquidGlassLens ? 0.0 : 1.0)
                }
                .onAppear {
                    dockInnerWidth = max(1, geo.size.width)
                }
                .onChange(of: geo.size.width) { _, newW in
                    dockInnerWidth = max(1, newW)
                }
            }
            .allowsHitTesting(false)
        }
        .overlay {
            if isScrubbingDock && usesLiquidGlassLens {
                GeometryReader { geo in
                    let slotW = max(1, geo.size.width / 5.0)
                    let leftX = pillStartSlot * slotW
                    let width = max(slotW * 0.96, (pillEndSlot - pillStartSlot) * slotW)
                    Capsule()
                        .fill(Color.clear)
                        .frame(width: width, height: geo.size.height + 6)
                        .appLiquidGlass(
                            in: Capsule(),
                            interactive: true,
                            tint: palette.accent.opacity(0.10),
                            isNight: palette.isNight,
                            useSolid: false,
                            solidColor: palette.accentSoft
                        )
                        .shadow(color: palette.shadowColor.opacity(1.2), radius: 12, y: 4)
                        .scaleEffect(x: reduceMotion ? 1.0 : 1.08, y: reduceMotion ? 1.0 : 1.14)
                        .offset(x: leftX, y: -3)
                }
                .allowsHitTesting(false)
                .transition(.opacity.combined(with: .scale(scale: 0.92)))
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .appLiquidGlass(
            in: RoundedRectangle(cornerRadius: AppRadius.hero, style: .continuous),
            isNight: palette.isNight,
            useSolid: useSolidDock,
            solidColor: palette.glassDockSolid
        )
        .shadow(color: palette.shadowColor.opacity(0.9), radius: 14, y: 6)
        .contentShape(RoundedRectangle(cornerRadius: AppRadius.hero, style: .continuous))
        .simultaneousGesture(
            DragGesture(minimumDistance: 8, coordinateSpace: .local)
                .onChanged { value in
                    // Only engage horizontal scrub when drag is predominantly sideways
                    if !isScrubbingDock {
                        guard abs(value.translation.width) >= abs(value.translation.height) * 0.7 else { return }
                        withAnimation(reduceMotion ? AppSpring.xswap : AppSpring.pop) {
                            isScrubbingDock = true
                        }
                        Haptics.light()
                    }
                    let slotW = max(1, dockInnerWidth / 5.0)
                    let localX = value.location.x - 8
                    let centerSlot = min(4.5, max(0.5, localX / slotW))
                    let start = min(4.0, max(0.0, centerSlot - 0.5))
                    withAnimation(AppSpring.follow) {
                        pillStartSlot = start
                        pillEndSlot = start + 1.0
                    }
                    let candidate = nearestSelectableTab(forSlotCenter: centerSlot)
                    if candidate != scrubHoverTab {
                        scrubHoverTab = candidate
                        Haptics.selection()
                    }
                }
                .onEnded { value in
                    guard isScrubbingDock else { return }
                    let slotW = max(1, dockInnerWidth / 5.0)
                    let localX = value.location.x - 8
                    let centerSlot = min(4.5, max(0.5, localX / slotW))
                    let finalTab = nearestSelectableTab(forSlotCenter: centerSlot)
                    let targetSlot = slotIndex(for: finalTab)
                    lastTabSlot = targetSlot
                    withAnimation(reduceMotion ? AppSpring.xswap : AppSpring.settle) {
                        isScrubbingDock = false
                        scrubHoverTab = nil
                        pillStartSlot = targetSlot
                        pillEndSlot = targetSlot + 1.0
                    }
                    if finalTab != selectedTab {
                        onSelectTab(finalTab)
                    }
                }
        )
        .onAppear {
            let idx = slotIndex(for: selectedTab)
            pillStartSlot = idx
            pillEndSlot = idx + 1
            lastTabSlot = idx
        }
        .onChange(of: selectedTab) { _, newTab in
            if !isScrubbingDock {
                animateElasticPill(to: newTab)
            }
        }
    }

    @ViewBuilder
    private func navTabButton(_ tab: AppTab) -> some View {
        let active = (scrubHoverTab ?? selectedTab) == tab
        Button {
            guard !isScrubbingDock else { return }
            Haptics.selection()
            onSelectTab(tab)
        } label: {
            VStack(spacing: 2) {
                Image(systemName: tab.systemImage)
                    .font(.system(size: 18, weight: active ? .semibold : .medium))
                Text(tab.title)
                    .font(.system(size: 10, weight: .semibold))
            }
            .foregroundStyle(active ? palette.accent : palette.textSecondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .contentShape(Rectangle())
        }
        .buttonStyle(SpringPressButtonStyle(pressedScale: 0.94))
    }

    private var centerStopwatchButton: some View {
        Button {
            guard !isScrubbingDock else { return }
            Haptics.medium()
            onTapCenterStopwatch()
        } label: {
            ZStack(alignment: .topTrailing) {
                if isTimerActive {
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [Color(hex: "#F59E0B", alpha: 0.42), Color.clear],
                                center: .center,
                                startRadius: 6,
                                endRadius: 28
                            )
                        )
                        .frame(width: 60, height: 60)
                        .scaleEffect(isTimerRunning && timerHaloPulse && !reduceMotion ? 1.12 : 0.96)
                }

                ClayIconImage(AppAsset.timer, fallbackSymbol: "timer", fallbackColor: isTimerActive ? Color(hex: "#F59E0B") : palette.accent)
                    .frame(width: 52, height: 52)
                    .shadow(
                        color: isTimerActive ? Color(hex: "#F59E0B", alpha: 0.35) : Color.black.opacity(palette.isNight ? 0.30 : 0.14),
                        radius: isTimerActive ? 8 : 5,
                        y: 3
                    )

                if isTimerActive {
                    Circle()
                        .fill(isTimerRunning ? Color(hex: "#F59E0B") : Color(hex: "#94A3B8"))
                        .overlay(Circle().strokeBorder(Color.white, lineWidth: 1.5))
                        .frame(width: 10, height: 10)
                        .offset(x: 2, y: 2)
                }
            }
            .appGlassEffectID("stopwatchAnchor", in: dockNamespace)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(SpringPressButtonStyle(pressedScale: 0.88))
        .accessibilityLabel(isTimerActive ? "查看进行中的计时" : "开启计时")
    }

    // MARK: - Independent Floating Mini Player Capsule (8pt above 5-slot dock)

    private var floatingMiniPlayerBar: some View {
        let cat = miniCategoryKey
        let pct = miniDurationSec > 0 ? min(1, max(0, miniCurrentSec / miniDurationSec)) : 0
        return ZStack(alignment: .bottom) {
            HStack(spacing: 10) {
                Button {
                    guard !isSwipingMiniBar else { return }
                    Haptics.light()
                    onTapMiniPlayer()
                } label: {
                    HStack(spacing: 10) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(palette.isNight ? Color.white.opacity(0.10) : Color.white)
                                .shadow(color: Color.black.opacity(0.05), radius: 2, y: 1)
                            ClayIconImage(cat.assetName, fallbackSymbol: cat.fallbackSymbol, fallbackColor: cat.accentColor(isNight: palette.isNight))
                                .padding(4)
                        }
                        .frame(width: 34, height: 34)

                        VStack(alignment: .leading, spacing: 1) {
                            Text(miniTrackTitle)
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(palette.textPrimary)
                                .lineLimit(1)
                            Text("\(miniSeriesName) · \(formatMMSS(miniCurrentSec)) / \(formatMMSS(miniDurationSec))")
                                .font(.system(size: 10.5, weight: .medium))
                                .monospacedDigit()
                                .foregroundStyle(palette.textSecondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                HStack(spacing: 2) {
                    Button {
                        Haptics.light()
                        onTogglePlay()
                    } label: {
                        Image(systemName: isPlayingAudio ? "pause.fill" : "play.fill")
                            .font(.system(size: 12, weight: .bold))
                            .contentTransition(.symbolEffect(.replace))
                            .foregroundStyle(palette.isNight ? Color(hex: "#0D1426") : .white)
                            .frame(width: 30, height: 30)
                            .background(Circle().fill(palette.isNight ? Color.white : palette.accent))
                            .frame(minWidth: 40, minHeight: 40)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(SpringPressButtonStyle())
                    .accessibilityLabel(isPlayingAudio ? "暂停" : "播放")

                    Button {
                        Haptics.light()
                        onNextTrack()
                    } label: {
                        Image(systemName: "forward.end.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(palette.textSecondary)
                            .frame(width: 28, height: 28)
                            .frame(minWidth: 40, minHeight: 40)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(SpringPressButtonStyle())
                    .accessibilityLabel("下一首")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            // 2pt Progress Hairline at Bottom
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(palette.isNight ? Color.white.opacity(0.10) : Color.black.opacity(0.06))
                    Capsule().fill(palette.accent)
                        .frame(width: max(2, geo.size.width * pct))
                }
            }
            .frame(height: 2)
            .padding(.horizontal, 16)
        }
        .appLiquidGlass(
            in: RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous),
            isNight: palette.isNight,
            useSolid: useSolidDock,
            solidColor: palette.glassDockSolid
        )
        .shadow(color: palette.shadowColor.opacity(0.9), radius: 12, y: 5)
        .offset(x: miniBarDragOffsetX)
        .simultaneousGesture(
            DragGesture(minimumDistance: 14, coordinateSpace: .local)
                .onChanged { value in
                    guard abs(value.translation.width) > abs(value.translation.height) * 1.3 else { return }
                    isSwipingMiniBar = true
                    miniBarDragOffsetX = max(-28, min(28, value.translation.width * 0.35))
                }
                .onEnded { value in
                    let dx = value.translation.width
                    let predX = value.predictedEndTranslation.width
                    let isHorizontal = abs(dx) > abs(value.translation.height) * 1.15
                    if isHorizontal {
                        if dx < -42 || predX < -90 {
                            Haptics.light()
                            onNextTrack()
                        } else if dx > 42 || predX > 90 {
                            Haptics.light()
                            onPreviousTrack?()
                        }
                    }
                    withAnimation(AppSpring.settle) {
                        miniBarDragOffsetX = 0
                    }
                    DispatchQueue.main.async {
                        isSwipingMiniBar = false
                    }
                }
        )
        .appGlassEffectID("upperCapsuleAnchor", in: dockNamespace)
    }

    // MARK: - Independent Companion Timer Capsule (Clean Borderless Frosted Glass)

    private var floatingTimerBar: some View {
        HStack(spacing: 10) {
            Button {
                Haptics.light()
                onTapTimerBar()
            } label: {
                HStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(palette.isNight ? Color(hex: "#F59E0B", alpha: 0.16) : Color(hex: "#FEF3C7", alpha: 0.72))
                        Circle()
                            .fill(isTimerRunning ? Color(hex: "#F59E0B") : Color(hex: "#94A3B8"))
                            .frame(width: 9, height: 9)
                            .scaleEffect(isTimerRunning && timerHaloPulse && !reduceMotion ? 0.80 : 1.12)
                    }
                    .frame(width: 34, height: 34)

                    VStack(alignment: .leading, spacing: 1) {
                        Text(timerTitle.isEmpty ? "阅读计时" : timerTitle)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(palette.textPrimary)
                            .lineLimit(1)
                        Text("\(formatMMSS(timerElapsedSec)) · \(isTimerRunning ? "计时中" : "已暂停")")
                            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(palette.isNight ? Color(hex: "#FCD34D") : Color(hex: "#D97706"))
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            HStack(spacing: 2) {
                Button {
                    Haptics.light()
                    onToggleTimerPause()
                } label: {
                    Image(systemName: isTimerRunning ? "pause.fill" : "play.fill")
                        .font(.system(size: 11.5, weight: .bold))
                        .contentTransition(.symbolEffect(.replace))
                        .foregroundStyle(palette.textPrimary)
                        .frame(width: 30, height: 30)
                        .background(
                            Circle()
                                .fill(palette.isNight ? Color.white.opacity(0.12) : Color.black.opacity(0.05))
                        )
                        .frame(minWidth: 40, minHeight: 40)
                        .contentShape(Rectangle())
                }
                .buttonStyle(SpringPressButtonStyle())
                .accessibilityLabel(isTimerRunning ? "暂停计时" : "继续计时")

                Button {
                    Haptics.medium()
                    onFinishTimer()
                } label: {
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(Color(hex: "#F59E0B")))
                        .frame(minWidth: 40, minHeight: 40)
                        .contentShape(Rectangle())
                }
                .buttonStyle(SpringPressButtonStyle())
                .accessibilityLabel("完成并结算")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .appLiquidGlass(
            in: RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous),
            isNight: palette.isNight,
            useSolid: useSolidDock,
            solidColor: palette.glassDockSolid
        )
        .shadow(color: palette.shadowColor.opacity(0.9), radius: 12, y: 5)
        .appGlassEffectID("upperCapsuleAnchor", in: dockNamespace)
    }

    // MARK: - Apple Music 3-Piece Ultra-Thin 48pt Collapsed Dock (Supports Both Audio & Timer)

    private var collapsedThreePieceDock: some View {
        let cat = miniCategoryKey
        let pct = miniDurationSec > 0 ? min(1, max(0, miniCurrentSec / miniDurationSec)) : 0
        return HStack(spacing: 8) {
            // Left 48pt Current Tab Orb
            Button {
                Haptics.selection()
                onExpandCollapsed()
            } label: {
                Image(systemName: selectedTab.systemImage)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(palette.accent)
                    .frame(width: AppSpacing.collapsedDockHeight, height: AppSpacing.collapsedDockHeight)
                    .appLiquidGlass(
                        in: Circle(),
                        interactive: true,
                        isNight: palette.isNight,
                        useSolid: useSolidDock,
                        solidColor: palette.glassDockSolid
                    )
                    .shadow(color: palette.shadowColor.opacity(0.9), radius: 10, y: 4)
            }
            .appGlassButtonStyle(useSolid: useSolidDock)
            .accessibilityLabel("展开底栏")

            // Center 48pt Ultra-Thin Pill (Timer OR Audio)
            if isTimerActive {
                HStack(spacing: 8) {
                    Button {
                        Haptics.light()
                        onTapTimerBar()
                    } label: {
                        HStack(spacing: 8) {
                            ZStack {
                                Circle()
                                    .fill(palette.isNight ? Color(hex: "#F59E0B", alpha: 0.16) : Color(hex: "#FEF3C7", alpha: 0.8))
                                Circle()
                                    .fill(isTimerRunning ? Color(hex: "#F59E0B") : Color(hex: "#94A3B8"))
                                    .frame(width: 8, height: 8)
                                    .scaleEffect(isTimerRunning && timerHaloPulse && !reduceMotion ? 0.8 : 1.1)
                            }
                            .frame(width: 28, height: 28)

                            Text(timerTitle.isEmpty ? "阅读计时" : timerTitle)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(palette.textPrimary)
                                .lineLimit(1)

                            Spacer(minLength: 4)

                            Text(formatMMSS(timerElapsedSec))
                                .font(.system(size: 11.5, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(palette.isNight ? Color(hex: "#FCD34D") : Color(hex: "#D97706"))
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Button {
                        Haptics.light()
                        onToggleTimerPause()
                    } label: {
                        Image(systemName: isTimerRunning ? "pause.fill" : "play.fill")
                            .font(.system(size: 10.5, weight: .bold))
                            .contentTransition(.symbolEffect(.replace))
                            .foregroundStyle(palette.textPrimary)
                            .frame(width: 28, height: 28)
                            .background(
                                Circle()
                                    .fill(palette.isNight ? Color.white.opacity(0.12) : Color.black.opacity(0.05))
                            )
                            .frame(minWidth: 36, minHeight: 40)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(SpringPressButtonStyle())
                    .accessibilityLabel(isTimerRunning ? "暂停计时" : "继续计时")

                    Button {
                        Haptics.medium()
                        onFinishTimer()
                    } label: {
                        Image(systemName: "checkmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 28, height: 28)
                            .background(Circle().fill(Color(hex: "#F59E0B")))
                            .frame(minWidth: 36, minHeight: 40)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(SpringPressButtonStyle())
                    .accessibilityLabel("完成并结算")
                }
                .padding(.horizontal, 10)
                .frame(height: AppSpacing.collapsedDockHeight)
                .appLiquidGlass(
                    in: Capsule(),
                    isNight: palette.isNight,
                    useSolid: useSolidDock,
                    solidColor: palette.glassDockSolid
                )
                .shadow(color: palette.shadowColor.opacity(0.9), radius: 10, y: 4)
                .appGlassEffectID("upperCapsuleAnchor", in: dockNamespace)
            } else {
                ZStack(alignment: .bottom) {
                    HStack(spacing: 8) {
                        Button {
                            Haptics.light()
                            onTapMiniPlayer()
                        } label: {
                            HStack(spacing: 8) {
                                ZStack {
                                    Circle().fill(palette.isNight ? Color.white.opacity(0.10) : Color.white)
                                    ClayIconImage(cat.assetName, fallbackSymbol: cat.fallbackSymbol, fallbackColor: cat.accentColor(isNight: palette.isNight))
                                        .padding(4)
                                }
                                .frame(width: 28, height: 28)

                                Text(miniTrackTitle)
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(palette.textPrimary)
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        Button {
                            Haptics.light()
                            onTogglePlay()
                        } label: {
                            Image(systemName: isPlayingAudio ? "pause.fill" : "play.fill")
                                .font(.system(size: 11, weight: .bold))
                                .contentTransition(.symbolEffect(.replace))
                                .foregroundStyle(palette.isNight ? Color(hex: "#0D1426") : .white)
                                .frame(width: 28, height: 28)
                                .background(Circle().fill(palette.isNight ? Color.white : palette.accent))
                                .frame(minWidth: 36, minHeight: 40)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(SpringPressButtonStyle())
                        .accessibilityLabel(isPlayingAudio ? "暂停" : "播放")

                        Button {
                            Haptics.light()
                            onNextTrack()
                        } label: {
                            Image(systemName: "forward.end.fill")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(palette.textSecondary)
                                .frame(width: 26, height: 26)
                                .frame(minWidth: 36, minHeight: 40)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(SpringPressButtonStyle())
                        .accessibilityLabel("下一首")
                    }
                    .padding(.horizontal, 10)
                    .frame(height: AppSpacing.collapsedDockHeight)

                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(palette.isNight ? Color.white.opacity(0.10) : Color.black.opacity(0.06))
                            Capsule().fill(palette.accent)
                                .frame(width: max(2, geo.size.width * pct))
                        }
                    }
                    .frame(height: 2)
                    .padding(.horizontal, 16)
                }
                .appLiquidGlass(
                    in: Capsule(),
                    isNight: palette.isNight,
                    useSolid: useSolidDock,
                    solidColor: palette.glassDockSolid
                )
                .shadow(color: palette.shadowColor.opacity(0.9), radius: 10, y: 4)
                .appGlassEffectID("upperCapsuleAnchor", in: dockNamespace)
            }

            // Right 48pt 3D Stopwatch Orb
            Button {
                Haptics.medium()
                onTapCenterStopwatch()
            } label: {
                ZStack(alignment: .topTrailing) {
                    ClayIconImage(AppAsset.timer, fallbackSymbol: "timer", fallbackColor: palette.accent)
                        .frame(width: 42, height: 42)
                        .shadow(color: Color.black.opacity(palette.isNight ? 0.28 : 0.12), radius: 4, y: 2)

                    if isTimerActive {
                        Circle()
                            .fill(isTimerRunning ? Color(hex: "#F59E0B") : Color(hex: "#94A3B8"))
                            .overlay(Circle().strokeBorder(Color.white, lineWidth: 1.5))
                            .frame(width: 9, height: 9)
                            .offset(x: 2, y: 2)
                    }
                }
                .frame(width: AppSpacing.collapsedDockHeight, height: AppSpacing.collapsedDockHeight)
                .appLiquidGlass(
                    in: Circle(),
                    interactive: true,
                    isNight: palette.isNight,
                    useSolid: useSolidDock,
                    solidColor: palette.glassDockSolid
                )
                .shadow(color: palette.shadowColor.opacity(0.9), radius: 10, y: 4)
                .appGlassEffectID("stopwatchAnchor", in: dockNamespace)
            }
            .appGlassButtonStyle(useSolid: useSolidDock)
            .accessibilityLabel("计时")
        }
    }
}

// MARK: - 6. Reusable Shared Cards & Overlays

public struct CategoryIconBadge: View {
    public let categoryKey: CategoryKey
    public let isNight: Bool
    public var size: CGFloat = 44
    public var cornerRadius: CGFloat = 14

    public init(categoryKey: CategoryKey, isNight: Bool, size: CGFloat = 44, cornerRadius: CGFloat = 14) {
        self.categoryKey = categoryKey
        self.isNight = isNight
        self.size = size
        self.cornerRadius = cornerRadius
    }

    public var body: some View {
        let cat = categoryKey
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(isNight ? Color.white.opacity(0.09) : Color.white)
                .shadow(color: Color.black.opacity(isNight ? 0.2 : 0.04), radius: 3, y: 1)
            ClayIconImage(cat.assetName, fallbackSymbol: cat.fallbackSymbol, fallbackColor: cat.accentColor(isNight: isNight))
                .padding(size * 0.16)
        }
        .frame(width: size, height: size)
    }
}

public struct EmptyStateCard: View {
    public let title: String
    public let subtitle: String?
    public let mood: SkyMood
    public var actionTitle: String? = nil
    public var onAction: (() -> Void)? = nil

    public init(
        title: String,
        subtitle: String? = nil,
        mood: SkyMood,
        actionTitle: String? = nil,
        onAction: (() -> Void)? = nil
    ) {
        self.title = title
        self.subtitle = subtitle
        self.mood = mood
        self.actionTitle = actionTitle
        self.onAction = onAction
    }

    public var body: some View {
        let palette = mood.palette
        VStack(spacing: 12) {
            ClayIconImage(AppAsset.mascotCloud, fallbackSymbol: "cloud.fill", fallbackColor: palette.accent)
                .frame(width: 110, height: 110)

            Text(title)
                .font(AppTypography.sectionTitle)
                .foregroundStyle(palette.textPrimary)

            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(AppTypography.bodyMeta)
                    .foregroundStyle(palette.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 20)
            }

            if let actionTitle, let onAction {
                Button {
                    Haptics.light()
                    onAction()
                } label: {
                    Text(actionTitle)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 10)
                        .background(Capsule().fill(palette.accentGradient))
                }
                .buttonStyle(SpringPressButtonStyle())
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 32)
    }
}

public struct OfflineBannerPill: View {
    public let mood: SkyMood

    public init(mood: SkyMood) {
        self.mood = mood
    }

    public var body: some View {
        let palette = mood.palette
        HStack(spacing: 6) {
            Image(systemName: "wifi.slash")
                .font(.system(size: 11, weight: .semibold))
            Text("离线模式 · 仅可播放已缓存音频")
                .font(.system(size: 11.5, weight: .semibold))
        }
        .foregroundStyle(palette.isNight ? Color(hex: "#FCD34D") : Color(hex: "#B45309"))
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(
            Capsule()
                .fill(palette.isNight ? Color(hex: "#2E251F", alpha: 0.92) : Color(hex: "#FFF5E6", alpha: 0.95))
                .overlay(
                    Capsule().strokeBorder(Color(hex: "#F59E0B", alpha: 0.30), lineWidth: 1)
                )
                .shadow(color: Color.black.opacity(0.08), radius: 8, y: 3)
        )
    }
}

public struct UndoSnackbarView: View {
    public let message: String
    public let undoTitle: String?
    public let mood: SkyMood
    public let onUndo: (() -> Void)?
    public var onDismiss: (() -> Void)? = nil

    @State private var dragOffsetY: CGFloat = 0

    public init(
        message: String,
        undoTitle: String? = nil,
        mood: SkyMood,
        onUndo: (() -> Void)? = nil,
        onDismiss: (() -> Void)? = nil
    ) {
        self.message = message
        self.undoTitle = undoTitle
        self.mood = mood
        self.onUndo = onUndo
        self.onDismiss = onDismiss
    }

    private var isWarningOrError: Bool {
        let lower = message.lowercased()
        return message.contains("失败") || message.contains("不可") || message.contains("请先") || message.contains("离线") || lower.contains("error")
    }

    public var body: some View {
        let palette = mood.palette
        let dotColor: Color = isWarningOrError
            ? Color(hex: "#F59E0B")
            : palette.accent

        HStack(spacing: 8) {
            Circle()
                .fill(dotColor)
                .frame(width: 7, height: 7)

            Text(message)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(palette.textPrimary)
                .lineLimit(1)

            if let undoTitle, let onUndo {
                Button {
                    Haptics.light()
                    onUndo()
                } label: {
                    Text(undoTitle)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(palette.accent)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(palette.accentSoft))
                }
                .buttonStyle(SpringPressButtonStyle())
            }
        }
        .padding(.leading, 13)
        .padding(.trailing, undoTitle != nil ? 7 : 14)
        .padding(.vertical, 7.5)
        .appLiquidGlass(
            in: Capsule(),
            isNight: palette.isNight
        )
        .shadow(color: Color.black.opacity(palette.isNight ? 0.28 : 0.10), radius: 14, y: 6)
        .offset(y: min(0, dragOffsetY))
        .gesture(
            DragGesture(minimumDistance: 6)
                .onChanged { value in
                    if value.translation.height < 0 {
                        dragOffsetY = value.translation.height * 0.7
                    }
                }
                .onEnded { value in
                    if value.translation.height < -24 {
                        onDismiss?()
                    } else {
                        withAnimation(AppSpring.settle) {
                            dragOffsetY = 0
                        }
                    }
                }
        )
    }
}

// MARK: - iOS 26 Native Liquid Glass Helpers (Clean Material Fallback on iOS 17–25)

public struct AdaptiveGlassContainer<Content: View>: View {
    public var spacing: CGFloat = 8
    private let content: Content

    public init(spacing: CGFloat = 8, @ViewBuilder content: () -> Content) {
        self.spacing = spacing
        self.content = content()
    }

    public var body: some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                content
            }
        } else {
            content
        }
    }
}

public extension View {
    /// Applies `.buttonStyle(.plain)` on iOS 26+ when Liquid Glass is active so native
    /// `Glass.interactive()` swell/magnify physics run cleanly without conflicting with
    /// `SpringPressButtonStyle`'s shrink animation; falls back to `SpringPressButtonStyle` on iOS 17–25 or solid mode.
    @ViewBuilder
    func appGlassButtonStyle(pressedScale: CGFloat = 0.95, useSolid: Bool = false) -> some View {
        if #available(iOS 26.0, *), !useSolid {
            self.buttonStyle(.plain)
        } else {
            self.buttonStyle(SpringPressButtonStyle(pressedScale: pressedScale))
        }
    }

    @ViewBuilder
    func appGlassEffectID(_ id: String, in namespace: Namespace.ID) -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffectID(id, in: namespace)
        } else {
            self.matchedGeometryEffect(id: id, in: namespace)
        }
    }

    @ViewBuilder
    func appLiquidGlass<S: InsettableShape>(
        in shape: S,
        interactive: Bool = false,
        tint: Color? = nil,
        isNight: Bool = false,
        useSolid: Bool = false,
        solidColor: Color? = nil
    ) -> some View {
        if useSolid {
            self.background(
                shape
                    .fill(solidColor ?? (isNight ? Color(hex: "#121D33", alpha: 0.94) : Color.white.opacity(0.92)))
                    .overlay(
                        shape.strokeBorder(
                            isNight ? Color.white.opacity(0.12) : Color.black.opacity(0.06),
                            lineWidth: 0.8
                        )
                    )
            )
        } else if #available(iOS 26.0, *) {
            if let tint {
                if interactive {
                    self.glassEffect(Glass.regular.tint(tint).interactive(), in: shape)
                } else {
                    self.glassEffect(Glass.regular.tint(tint), in: shape)
                }
            } else if interactive {
                self.glassEffect(Glass.regular.interactive(), in: shape)
            } else {
                self.glassEffect(Glass.regular, in: shape)
            }
        } else {
            self.background(
                shape
                    .fill(.ultraThinMaterial)
                    .overlay {
                        if let tint {
                            shape.fill(tint.opacity(0.14))
                        }
                    }
                    .overlay(
                        shape.strokeBorder(
                            isNight ? Color.white.opacity(0.16) : Color.white.opacity(0.60),
                            lineWidth: 0.8
                        )
                    )
            )
        }
    }
}

// MARK: - Interactive Edge-Swipe Back Gesture Restorer (for hidden NavigationBars)

public struct InteractivePopGestureRestorer: UIViewControllerRepresentable {
    public init() {}

    public func makeUIViewController(context: Context) -> Controller {
        Controller()
    }

    public func updateUIViewController(_ uiViewController: Controller, context: Context) {
        uiViewController.configureGestureIfNeeded()
    }

    private final class PersistentPopDelegate: NSObject, UIGestureRecognizerDelegate {
        weak var navigationController: UINavigationController?

        init(navigationController: UINavigationController) {
            self.navigationController = navigationController
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let nav = navigationController else { return false }
            return nav.viewControllers.count > 1 && nav.transitionCoordinator == nil
        }
    }

    public final class Controller: UIViewController {
        private static var associatedDelegateKey: UInt8 = 0

        public override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            configureGestureIfNeeded()
        }

        func configureGestureIfNeeded() {
            guard let nav = navigationController, let gesture = nav.interactivePopGestureRecognizer else { return }
            let delegate: PersistentPopDelegate
            if let existing = objc_getAssociatedObject(nav, &Self.associatedDelegateKey) as? PersistentPopDelegate {
                delegate = existing
            } else {
                let created = PersistentPopDelegate(navigationController: nav)
                objc_setAssociatedObject(nav, &Self.associatedDelegateKey, created, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
                delegate = created
            }
            gesture.delegate = delegate
            gesture.isEnabled = true
        }
    }
}

public extension View {
    /// Restores native left-edge swipe back when `.navigationBarHidden(true)` is used.
    func enableInteractivePopGesture() -> some View {
        background(
            InteractivePopGestureRestorer()
                .frame(width: 0, height: 0)
                .allowsHitTesting(false)
        )
    }
}

// MARK: - Scroll Offset Tracking for Apple Music Dock Collapse

public struct ScrollOffsetPreferenceKey: PreferenceKey {
    public static var defaultValue: CGFloat = 0
    public static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

public extension View {
    /// Attach directly to a `ScrollView` so iOS 18+ uses native `onScrollGeometryChange`
    /// (zero dropped frames at 120Hz, immune to `ignoresSafeArea` offset drift),
    /// with a PreferenceKey fallback for iOS 17.
    @ViewBuilder
    func trackAppScrollOffset(onChange: @escaping (CGFloat) -> Void) -> some View {
        if #available(iOS 18.0, *) {
            self.onScrollGeometryChange(for: CGFloat.self) { geo in
                let rawOffset = geo.contentOffset.y + geo.contentInsets.top
                let maxOffset = max(
                    0,
                    geo.contentSize.height + geo.contentInsets.top + geo.contentInsets.bottom - geo.containerSize.height
                )
                return rawOffset > maxOffset ? maxOffset : rawOffset
            } action: { _, newOffset in
                onChange(newOffset)
            }
        } else {
            self
        }
    }

    func trackScrollOffset(coordinateSpaceName: String, onChange: @escaping (CGFloat) -> Void) -> some View {
        Group {
            if #available(iOS 18.0, *) {
                self
            } else {
                self
                    .background(
                        GeometryReader { geo in
                            Color.clear.preference(
                                key: ScrollOffsetPreferenceKey.self,
                                value: -geo.frame(in: .named(coordinateSpaceName)).minY
                            )
                        }
                    )
                    .onPreferenceChange(ScrollOffsetPreferenceKey.self) { offset in
                        onChange(offset)
                    }
            }
        }
    }
}

// MARK: - ScrollView-Friendly Swipe Action Row (Edit / Delete with Safe Confirmation)

public struct SwipeActionRow<Content: View>: View {
    public let cornerRadius: CGFloat
    public let accentColor: Color
    public let destructiveColor: Color
    public let onTap: (() -> Void)?
    public let onEdit: (() -> Void)?
    public let onDelete: () -> Void
    @ViewBuilder public let content: () -> Content

    @State private var offsetX: CGFloat = 0
    @State private var settledOffsetX: CGFloat = 0
    @State private var isHorizontalLocked: Bool? = nil

    public init(
        cornerRadius: CGFloat = 16,
        accentColor: Color,
        destructiveColor: Color,
        onTap: (() -> Void)? = nil,
        onEdit: (() -> Void)? = nil,
        onDelete: @escaping () -> Void,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.cornerRadius = cornerRadius
        self.accentColor = accentColor
        self.destructiveColor = destructiveColor
        self.onTap = onTap
        self.onEdit = onEdit
        self.onDelete = onDelete
        self.content = content
    }

    private var actionWidth: CGFloat {
        onEdit != nil ? 142 : 74
    }

    public var body: some View {
        ZStack(alignment: .trailing) {
            // Trailing revealed actions
            HStack(spacing: 6) {
                if let onEdit {
                    Button {
                        Haptics.light()
                        closeRow()
                        onEdit()
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: "pencil")
                                .font(.system(size: 13.5, weight: .bold))
                            Text("编辑")
                                .font(.system(size: 11, weight: .bold))
                        }
                        .foregroundStyle(.white)
                        .frame(width: 62)
                        .frame(maxHeight: .infinity)
                        .background(
                            RoundedRectangle(cornerRadius: max(10, cornerRadius - 4), style: .continuous)
                                .fill(accentColor)
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("编辑")
                }

                Button {
                    Haptics.medium()
                    closeRow()
                    onDelete()
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: "trash")
                            .font(.system(size: 13.5, weight: .bold))
                        Text("删除")
                            .font(.system(size: 11, weight: .bold))
                    }
                    .foregroundStyle(.white)
                    .frame(width: 66)
                    .frame(maxHeight: .infinity)
                    .background(
                        RoundedRectangle(cornerRadius: max(10, cornerRadius - 4), style: .continuous)
                            .fill(destructiveColor)
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("删除")
            }
            .padding(.vertical, 2)
            .padding(.trailing, 2)
            .frame(width: max(0, -offsetX), alignment: .trailing)
            .clipped()
            .opacity(offsetX < -2 ? 1.0 : 0.0)
            .allowsHitTesting(settledOffsetX < 0)

            // Foreground row content
            content()
                .contentShape(Rectangle())
                .offset(x: offsetX)
                .onTapGesture {
                    if settledOffsetX < 0 {
                        closeRow()
                    } else if let onTap {
                        Haptics.light()
                        onTap()
                    }
                }
                .simultaneousGesture(
                    DragGesture(minimumDistance: 12, coordinateSpace: .local)
                        .onChanged { value in
                            let dx = value.translation.width
                            let dy = value.translation.height

                            if isHorizontalLocked == nil {
                                if abs(dx) > abs(dy) * 1.45 {
                                    isHorizontalLocked = true
                                } else if abs(dy) > 6 {
                                    isHorizontalLocked = false
                                } else {
                                    return
                                }
                            }

                            guard isHorizontalLocked == true else { return }
                            let proposed = settledOffsetX + dx
                            if proposed > 0 {
                                offsetX = min(14, proposed * 0.2)
                            } else {
                                offsetX = max(-(actionWidth + 84), proposed)
                            }
                        }
                        .onEnded { value in
                            let wasHorizontal = isHorizontalLocked == true
                            isHorizontalLocked = nil
                            guard wasHorizontal else { return }

                            let fullSwipeThreshold = -(actionWidth + 60)
                            if offsetX < fullSwipeThreshold {
                                Haptics.medium()
                                closeRow()
                                onDelete()
                                return
                            }

                            let shouldOpen = offsetX < -(actionWidth * 0.45) ||
                                (settledOffsetX == 0 && value.predictedEndTranslation.width < -96)
                            if shouldOpen {
                                if settledOffsetX == 0 {
                                    Haptics.selection()
                                }
                                withAnimation(AppSpring.settle) {
                                    offsetX = -actionWidth
                                    settledOffsetX = -actionWidth
                                }
                            } else {
                                closeRow()
                            }
                        }
                )
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .accessibilityAction(named: "删除") {
            onDelete()
        }
        .modifier(OptionalAccessibilityEditAction(onEdit: onEdit))
    }

    private func closeRow() {
        withAnimation(AppSpring.settle) {
            offsetX = 0
            settledOffsetX = 0
        }
    }
}

private struct OptionalAccessibilityEditAction: ViewModifier {
    let onEdit: (() -> Void)?

    func body(content: Content) -> some View {
        if let onEdit {
            content.accessibilityAction(named: "编辑", onEdit)
        } else {
            content
        }
    }
}

