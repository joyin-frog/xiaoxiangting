import SwiftUI
import XiaoXiangTingCore

// MARK: - Ambient Sky Decoration Layer (Glow + Feathered Clouds + Night Stars)

public struct SkyDecorationsLayer: View {
    public let mood: SkyMood
    public var compact: Bool = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var glowBreathing = false
    @State private var cloudDrift = false
    @State private var starTwinkle = false

    public init(mood: SkyMood, compact: Bool = false) {
        self.mood = mood
        self.compact = compact
    }

    private var palette: SkyPalette { mood.palette }

    public var body: some View {
        GeometryReader { geo in
            ZStack {
                // Soft top-right Sun / Moon Ambient Glow
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [palette.sunGlow, palette.sunGlow.opacity(0.0)],
                            center: .center,
                            startRadius: 4,
                            endRadius: compact ? 110 : 140
                        )
                    )
                    .frame(width: compact ? 210 : 260, height: compact ? 210 : 260)
                    .blur(radius: 14)
                    .scaleEffect(glowBreathing && !reduceMotion ? 1.08 : 1.0)
                    .opacity(glowBreathing && !reduceMotion ? 1.0 : 0.86)
                    .position(x: geo.size.width - 36, y: compact ? 16 : 36)

                // High-feather blurred cloud wisps (never hard pills, never obscure text)
                Capsule()
                    .fill(palette.cloud)
                    .frame(width: 132, height: 34)
                    .blur(radius: 16)
                    .opacity(0.52)
                    .offset(x: cloudDrift && !reduceMotion ? 18 : 0)
                    .position(x: geo.size.width * 0.34, y: compact ? 26 : 32)

                Capsule()
                    .fill(palette.cloud)
                    .frame(width: 108, height: 28)
                    .blur(radius: 16)
                    .opacity(0.42)
                    .offset(x: cloudDrift && !reduceMotion ? -14 : 0)
                    .position(x: geo.size.width * 0.80, y: compact ? 68 : 88)

                if !compact {
                    Capsule()
                        .fill(palette.cloud)
                        .frame(width: 144, height: 30)
                        .blur(radius: 18)
                        .opacity(0.30)
                        .offset(x: cloudDrift && !reduceMotion ? 15 : 0)
                        .position(x: geo.size.width * 0.24, y: 136)
                }

                // Night Twinkling Starfield (cross-dissolves in night mood)
                if mood == .night {
                    starfield(in: geo.size)
                        .transition(.opacity)
                }
            }
            .animation(AppSpring.xswap, value: mood)
        }
        .allowsHitTesting(false)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 5.5).repeatForever(autoreverses: true)) {
                glowBreathing = true
            }
            withAnimation(.easeInOut(duration: 22.0).repeatForever(autoreverses: true)) {
                cloudDrift = true
            }
            withAnimation(.easeInOut(duration: 3.2).repeatForever(autoreverses: true)) {
                starTwinkle = true
            }
        }
    }

    @ViewBuilder
    private func starfield(in size: CGSize) -> some View {
        let coords: [(CGFloat, CGFloat, CGFloat, Bool)] = [
            (0.14, 0.16, 2.5, false),
            (0.28, 0.30, 2.0, true),
            (0.48, 0.14, 3.0, false),
            (0.65, 0.26, 2.0, true),
            (0.84, 0.18, 2.5, false),
            (0.22, 0.56, 2.0, true),
            (0.76, 0.48, 2.5, false),
            (0.56, 0.40, 1.8, true),
            (0.90, 0.36, 2.0, false)
        ]
        ZStack {
            ForEach(0..<coords.count, id: \.self) { i in
                let star = coords[i]
                let active = star.3 ? !starTwinkle : starTwinkle
                Circle()
                    .fill(Color(hex: "#FEF3C7"))
                    .frame(width: star.2, height: star.2)
                    .opacity(reduceMotion ? 0.65 : (active ? 0.92 : 0.28))
                    .scaleEffect(reduceMotion ? 1.0 : (active ? 1.18 : 0.82))
                    .position(
                        x: size.width * star.0,
                        y: min(size.height * star.1, compact ? 118 : size.height * 0.75)
                    )
            }
        }
    }
}

// MARK: - Full-Bleed Living Sky Stage (Today Hero / Focus Player / Fullscreen Timer)

public struct LivingSkyStage<Content: View>: View {
    public let mood: SkyMood
    public var fullScreen: Bool = false
    public var showGradient: Bool = true
    private let content: Content

    public init(
        mood: SkyMood,
        fullScreen: Bool = false,
        showGradient: Bool = true,
        @ViewBuilder content: () -> Content
    ) {
        self.mood = mood
        self.fullScreen = fullScreen
        self.showGradient = showGradient
        self.content = content()
    }

    private var palette: SkyPalette { mood.palette }

    public var body: some View {
        ZStack(alignment: .top) {
            if showGradient {
                LinearGradient(
                    stops: [
                        .init(color: palette.skyTop, location: 0.0),
                        .init(color: palette.skyMid, location: fullScreen ? 0.56 : 0.62),
                        .init(color: palette.skyBottom, location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea(edges: fullScreen ? .all : .top)
                .animation(AppSpring.xswap, value: mood)
            }

            if fullScreen {
                SkyDecorationsLayer(mood: mood, compact: false)
                    .ignoresSafeArea(edges: .top)
            } else {
                SkyDecorationsLayer(mood: mood, compact: false)
                    .mask(
                        LinearGradient(
                            stops: [
                                .init(color: .black, location: 0.0),
                                .init(color: .black, location: 0.62),
                                .init(color: .clear, location: 1.0)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .ignoresSafeArea(edges: .top)
            }

            content
        }
    }
}

// MARK: - Fixed Sky Gradient Backdrop (Stays anchored behind ScrollView, fades cleanly to canvas)

public struct FixedSkyGradientBackdrop: View {
    public let mood: SkyMood
    public var height: CGFloat

    public init(mood: SkyMood, height: CGFloat) {
        self.mood = mood
        self.height = height
    }

    private var palette: SkyPalette { mood.palette }

    public var body: some View {
        LinearGradient(
            stops: [
                .init(color: palette.skyTop, location: 0.0),
                .init(color: palette.skyTop.opacity(0.92), location: 0.22),
                .init(color: palette.skyMid.opacity(0.70), location: 0.48),
                .init(color: palette.skyMid.opacity(0.24), location: 0.76),
                .init(color: palette.skyBottom.opacity(0.0), location: 1.0)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .frame(height: height)
        .ignoresSafeArea(edges: .top)
        .allowsHitTesting(false)
        .animation(AppSpring.xswap, value: mood)
    }
}

// MARK: - Scrolling Sky Decorations (Clouds/Glow/Stars that scroll away with content)

public struct ScrollingSkyDecorations: View {
    public let mood: SkyMood
    public var height: CGFloat = 175
    public var compact: Bool = true

    public init(mood: SkyMood, height: CGFloat = 175, compact: Bool = true) {
        self.mood = mood
        self.height = height
        self.compact = compact
    }

    public var body: some View {
        SkyDecorationsLayer(mood: mood, compact: compact)
            .mask(
                LinearGradient(
                    stops: [
                        .init(color: .black, location: 0.0),
                        .init(color: .black, location: 0.45),
                        .init(color: .clear, location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .frame(height: height)
            .ignoresSafeArea(edges: .top)
            .allowsHitTesting(false)
    }
}

// MARK: - Top Status-Bar Soft Fade (Prevents scrolled text colliding with clock / Dynamic Island)

public struct StatusBarFadeOverlay: View {
    public let mood: SkyMood
    public let topInset: CGFloat

    public init(mood: SkyMood, topInset: CGFloat) {
        self.mood = mood
        self.topInset = topInset
    }

    private var palette: SkyPalette { mood.palette }

    public var body: some View {
        LinearGradient(
            stops: [
                .init(color: palette.skyTop, location: 0.0),
                .init(color: palette.skyTop.opacity(0.92), location: 0.62),
                .init(color: palette.skyTop.opacity(0.0), location: 1.0)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .frame(height: max(0, topInset) + 18)
        .ignoresSafeArea(edges: .top)
        .allowsHitTesting(false)
        .animation(AppSpring.xswap, value: mood)
    }
}

// MARK: - Seamless Sky Band (Secondary Tabs: Route / Mine / CalendarStats — Zero Hard Seam!)

public struct SeamlessSkyBand: View {
    public let mood: SkyMood
    public var height: CGFloat = 175

    public init(mood: SkyMood, height: CGFloat = 175) {
        self.mood = mood
        self.height = height
    }

    private var palette: SkyPalette { mood.palette }

    public var body: some View {
        ZStack(alignment: .top) {
            LinearGradient(
                stops: [
                    .init(color: palette.skyTop, location: 0.0),
                    .init(color: palette.skyMid, location: 0.36),
                    .init(color: palette.skyMid.opacity(0.32), location: 0.68),
                    .init(color: palette.skyBottom.opacity(0.0), location: 1.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )

            SkyDecorationsLayer(mood: mood, compact: true)
                .mask(
                    LinearGradient(
                        stops: [
                            .init(color: .black, location: 0.0),
                            .init(color: .black, location: 0.42),
                            .init(color: .clear, location: 1.0)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
        }
        .frame(height: height)
        .ignoresSafeArea(edges: .top)
        .allowsHitTesting(false)
        .animation(AppSpring.xswap, value: mood)
    }
}
