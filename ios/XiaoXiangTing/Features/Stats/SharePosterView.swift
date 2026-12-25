import SwiftUI
import UIKit
import XiaoXiangTingCore

// MARK: - SharePosterView (3x HD Theme-Synced Growth Poster with ImageRenderer + ShareLink + Save Photo)

public struct SharePosterView: View {
    public let vm: AppViewModel
    public var timeRange: StatsTimeRange = .all

    @Environment(\.dismiss) private var dismiss
    @State private var renderedImage: UIImage? = nil
    @State private var isSaving: Bool = false
    @State private var saveSuccess: Bool = false
    @State private var saveErrorMessage: String? = nil

    public init(vm: AppViewModel, timeRange: StatsTimeRange = .all) {
        self.vm = vm
        self.timeRange = timeRange
    }

    private var appPalette: SkyPalette { vm.palette }

    private var posterSnapshot: PosterDataSnapshot {
        let audioH = vm.totalAudioHours(range: timeRange)
        let manualH = vm.totalManualHours(range: timeRange)
        let totalH = audioH + manualH
        let safeTotal = max(0.001, totalH)
        let audioPct = Int((audioH / safeTotal * 100).rounded())
        let manualPct = max(0, 100 - audioPct)
        let avgDailyMin = vm.averageDailyMinutes(range: timeRange)
        let stage = vm.activeStage
        let stageStats = vm.stageProgress(for: stage.id)
        let stageGoal = vm.targetHours(for: stage.id)
        let stagePct = Int((stageStats.progressRatio * 100).rounded())
        let remainingHours = max(0, Double(stageGoal) - stageStats.totalHours)
        let readBooks = vm.tracks.filter { $0.isRead && !$0.isMissing }.count
        let allSeries = vm.seriesBreakdown(range: timeRange)
        let otherHours = allSeries.dropFirst(5).reduce(0.0) { $0 + $1.totalHours }
        let otherCount = max(0, allSeries.count - 5)

        let rangeLabel: String = {
            switch timeRange {
            case .thisWeek: return "本周成长报告"
            case .thisMonth: return "本月成长报告"
            case .all: return "阶段成长总览"
            }
        }()

        return PosterDataSnapshot(
            rangeLabel: rangeLabel,
            dateText: vm.todayLogicalDate,
            stageName: stage.name,
            stageStyle: stage.themeStyle,
            stageHours: stageStats.totalHours,
            stageGoal: stageGoal,
            stagePct: stagePct,
            remainingHours: remainingHours,
            streakDays: vm.streakDays,
            avgDailyMin: avgDailyMin,
            readBooksCount: readBooks,
            totalHours: totalH,
            audioHours: audioH,
            manualHours: manualH,
            audioPct: audioPct,
            manualPct: manualPct,
            topSeries: Array(allSeries.prefix(6)),
            otherSeriesHours: otherHours,
            otherSeriesCount: otherCount
        )
    }

    public var body: some View {
        let snapshot = posterSnapshot

        ZStack {
            appPalette.canvas.ignoresSafeArea()

            VStack(spacing: 0) {
                // Header
                HStack {
                    Text("分享成长海报")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(appPalette.textPrimary)

                    Spacer()

                    Button {
                        Haptics.light()
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(appPalette.textSecondary)
                            .frame(width: 40, height: 40)
                            .appLiquidGlass(in: Circle(), interactive: true, isNight: appPalette.isNight)
                    }
                    .appGlassButtonStyle()
                    .accessibilityLabel("关闭")
                }
                .padding(.horizontal, AppSpacing.pageHorizontal)
                .padding(.top, 14)
                .padding(.bottom, 8)

                // Live Preview Synced to Active Sky Mood
                ScrollView(showsIndicators: false) {
                    PosterCardContent(snapshot: snapshot, palette: appPalette)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                }

                // Bottom Save to Photos (Morphs to ✓ 已保存) + ShareLink Actions
                HStack(spacing: 12) {
                    Button {
                        guard !saveSuccess, !isSaving else { return }
                        Haptics.medium()
                        savePosterToPhotos(snapshot: snapshot)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: saveSuccess ? "checkmark" : "arrow.down.to.line")
                                .font(.system(size: 14, weight: .bold))
                            Text(saveSuccess ? "已保存" : (isSaving ? "保存中…" : "保存相册"))
                                .font(.system(size: 14.5, weight: .bold))
                        }
                        .foregroundStyle(saveSuccess ? .white : appPalette.textPrimary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(
                            RoundedRectangle(cornerRadius: AppRadius.strip, style: .continuous)
                                .fill(saveSuccess ? Color(hex: "#16A34A") : appPalette.cardNeutral)
                        )
                    }
                    .disabled(isSaving)
                    .animation(AppSpring.pop, value: saveSuccess)
                    .buttonStyle(SpringPressButtonStyle())

                    if let img = renderedImage {
                        ShareLink(
                            item: Image(uiImage: img),
                            preview: SharePreview("小象听 · \(snapshot.rangeLabel)", image: Image(uiImage: img))
                        ) {
                            HStack(spacing: 6) {
                                Image(systemName: "square.and.arrow.up")
                                    .font(.system(size: 14, weight: .bold))
                                Text("立即分享")
                                    .font(.system(size: 14.5, weight: .bold))
                            }
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(
                                RoundedRectangle(cornerRadius: AppRadius.strip, style: .continuous)
                                    .fill(appPalette.accentGradient)
                                    .shadow(color: appPalette.accent.opacity(0.28), radius: 12, y: 5)
                            )
                        }
                        .buttonStyle(SpringPressButtonStyle())
                    } else {
                        Button {
                            renderPosterImage(snapshot: snapshot)
                        } label: {
                            HStack(spacing: 6) {
                                ProgressView().tint(.white)
                                Text("准备海报中")
                                    .font(.system(size: 14.5, weight: .bold))
                            }
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(
                                RoundedRectangle(cornerRadius: AppRadius.strip, style: .continuous)
                                    .fill(appPalette.accentGradient)
                            )
                        }
                        .disabled(true)
                    }
                }
                .padding(.horizontal, AppSpacing.pageHorizontal)
                .padding(.top, 8)
                .padding(.bottom, 22)
            }
        }
        .onAppear {
            renderPosterImage(snapshot: snapshot)
        }
        .onChange(of: vm.currentMood) { _, _ in
            renderPosterImage(snapshot: snapshot)
        }
        .alert(
            "保存失败",
            isPresented: Binding(
                get: { saveErrorMessage != nil },
                set: { if !$0 { saveErrorMessage = nil } }
            )
        ) {
            Button("好", role: .cancel) { saveErrorMessage = nil }
        } message: {
            Text(saveErrorMessage ?? "请检查系统相册写入权限")
        }
    }

    @MainActor
    private func renderPosterImage(snapshot: PosterDataSnapshot) {
        let exportBg: Color = appPalette.isNight
            ? Color(hex: "#0D1426")
            : (appPalette.isAfternoon ? Color(hex: "#FFF4E8") : Color(hex: "#EEF5FC"))

        let renderView = PosterCardContent(snapshot: snapshot, palette: appPalette)
            .frame(width: 375)
            .padding(16)
            .background(exportBg)

        let renderer = ImageRenderer(content: renderView)
        renderer.scale = 3.0
        renderedImage = renderer.uiImage
    }

    @MainActor
    private func savePosterToPhotos(snapshot: PosterDataSnapshot) {
        if renderedImage == nil {
            renderPosterImage(snapshot: snapshot)
        }
        guard let image = renderedImage else {
            saveErrorMessage = "海报渲染失败，请重试"
            return
        }
        isSaving = true
        PosterPhotoSaver.shared.save(image: image) { error in
            Task { @MainActor in
                isSaving = false
                if let error {
                    saveErrorMessage = error.localizedDescription
                } else {
                    Haptics.success()
                    withAnimation(AppSpring.pop) {
                        saveSuccess = true
                    }
                    try? await Task.sleep(nanoseconds: 1_800_000_000)
                    withAnimation(AppSpring.soft) {
                        saveSuccess = false
                    }
                }
            }
        }
    }
}

// MARK: - Poster Data Snapshot & Theme-Synced Poster Card View

private struct PosterDataSnapshot {
    let rangeLabel: String
    let dateText: String
    let stageName: String
    let stageStyle: StageThemeStyle
    let stageHours: Double
    let stageGoal: Int
    let stagePct: Int
    let remainingHours: Double
    let streakDays: Int
    let avgDailyMin: Int
    let readBooksCount: Int
    let totalHours: Double
    let audioHours: Double
    let manualHours: Double
    let audioPct: Int
    let manualPct: Int
    let topSeries: [SeriesStatRow]
    let otherSeriesHours: Double
    let otherSeriesCount: Int
}

private struct PosterCardContent: View {
    let snapshot: PosterDataSnapshot
    let palette: SkyPalette

    var body: some View {
        let safeTotal = max(0.001, snapshot.totalHours)

        let seriesPalette: [([Color], Color)] = [
            ([Color(hex: "#5B9BFF"), Color(hex: "#2563EB")], palette.isNight ? Color(hex: "#93C5FD") : Color(hex: "#1D4ED8")),
            ([Color(hex: "#FBC16E"), Color(hex: "#F59E0B")], palette.isNight ? Color(hex: "#FCD34D") : Color(hex: "#B45309")),
            ([Color(hex: "#6BD8B0"), Color(hex: "#10B981")], palette.isNight ? Color(hex: "#6EE7B7") : Color(hex: "#0F766E")),
            ([Color(hex: "#A5B4FC"), Color(hex: "#6366F1")], palette.isNight ? Color(hex: "#C7D2FE") : Color(hex: "#4F46E5")),
            ([Color(hex: "#F9A8D4"), Color(hex: "#EC4899")], palette.isNight ? Color(hex: "#FBCFE8") : Color(hex: "#BE185D")),
            ([Color(hex: "#94A3B8"), Color(hex: "#64748B")], palette.isNight ? Color(hex: "#CBD5E1") : Color(hex: "#475569"))
        ]

        let top5 = Array(snapshot.topSeries.prefix(5))
        let restHours = snapshot.otherSeriesHours
        var chartSegments: [DonutChartSegment] = top5.enumerated().map { idx, row in
            let pair = seriesPalette[idx % seriesPalette.count]
            return DonutChartSegment(
                id: row.id,
                label: row.name,
                hours: row.totalHours,
                percentage: row.totalHours / safeTotal,
                colors: pair.0,
                accentColor: pair.1
            )
        }
        if restHours > 0.01 {
            let pair = seriesPalette[5]
            let otherLabel = snapshot.otherSeriesCount > 0 ? "其他 (\(snapshot.otherSeriesCount))" : "其他"
            chartSegments.append(
                DonutChartSegment(
                    id: "__other__",
                    label: otherLabel,
                    hours: restHours,
                    percentage: restHours / safeTotal,
                    colors: pair.0,
                    accentColor: pair.1
                )
            )
        }

        let cardGradientColors: [Color] = {
            if palette.isNight {
                return [Color(hex: "#1B3159"), Color(hex: "#142340"), Color(hex: "#101B33")]
            } else if palette.isAfternoon {
                return [Color(hex: "#FFEEDB"), Color(hex: "#FFF6EB"), Color(hex: "#FFFCF8")]
            } else {
                return [Color(hex: "#E2F0FF"), Color(hex: "#EEF6FF"), Color(hex: "#F8FBFF")]
            }
        }()

        let surfaceFill = palette.isNight ? Color.white.opacity(0.07) : Color.white.opacity(0.84)

        return VStack(spacing: 14) {
            // Brand Header
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(palette.isNight ? Color.white.opacity(0.10) : Color.white)
                        .shadow(color: palette.accent.opacity(0.10), radius: 5, y: 2)
                    ClayIconImage(AppAsset.mascot, fallbackSymbol: "sparkles", fallbackColor: palette.accent)
                        .padding(5)
                }
                .frame(width: 48, height: 48)

                VStack(alignment: .leading, spacing: 2) {
                    Text("宝贝的小象听")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(palette.textPrimary)
                    Text("\(snapshot.rangeLabel) · \(snapshot.dateText)")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(palette.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }

                Spacer(minLength: 4)

                HStack(spacing: 5) {
                    Circle()
                        .fill(snapshot.stageStyle.dot)
                        .frame(width: 7, height: 7)
                    Text("\(snapshot.stageName) · \(snapshot.stagePct)%")
                        .font(.system(size: 11, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(snapshot.stageStyle.pillText(isNight: palette.isNight))
                        .lineLimit(1)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(palette.isNight ? Color.white.opacity(0.10) : Color.white.opacity(0.92)))
            }

            // Theme-Synced Series Donut with Radial Floating Callout Pills
            SegmentedDonutChartView(
                segments: chartSegments,
                totalHours: snapshot.totalHours,
                selectedId: nil,
                palette: palette,
                onSelect: { _ in }
            )
            .allowsHitTesting(false)

            // Audio / Companion Dual Strip (Clean dots — zero missing emoji boxes!)
            VStack(spacing: 7) {
                HStack(spacing: 8) {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(palette.accent)
                            .frame(width: 7, height: 7)
                        Text("音频 \(formatHours(snapshot.audioHours))h (\(snapshot.audioPct)%)")
                            .font(.system(size: 11, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(palette.accent)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                    Spacer(minLength: 4)
                    HStack(spacing: 5) {
                        Circle()
                            .fill(palette.companionColor)
                            .frame(width: 7, height: 7)
                        Text("陪读 \(formatHours(snapshot.manualHours))h (\(snapshot.manualPct)%)")
                            .font(.system(size: 11, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(palette.companionText)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                }

                GeometryReader { geo in
                    let aW = snapshot.totalHours > 0 ? max(snapshot.audioHours > 0 ? 6 : 0, geo.size.width * (snapshot.audioHours / safeTotal)) : geo.size.width * 0.5
                    let mW = max(0, geo.size.width - aW - (snapshot.audioHours > 0 && snapshot.manualHours > 0 ? 3 : 0))
                    ZStack(alignment: .leading) {
                        Capsule().fill(palette.isNight ? Color.white.opacity(0.10) : palette.accent.opacity(0.12))
                        HStack(spacing: 3) {
                            if snapshot.audioHours > 0 {
                                Capsule()
                                    .fill(palette.accentGradient)
                                    .frame(width: aW)
                            }
                            if snapshot.manualHours > 0 {
                                Capsule()
                                    .fill(
                                        LinearGradient(
                                            colors: palette.companionGradientColors,
                                            startPoint: .leading,
                                            endPoint: .trailing
                                        )
                                    )
                                    .frame(width: mW)
                            }
                        }
                    }
                    .clipShape(Capsule())
                }
                .frame(height: 8)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(surfaceFill)
            )

            // 3-Column Theme-Synced KPIs
            HStack(spacing: 8) {
                posterKPI(
                    value: "\(snapshot.streakDays) 天",
                    label: "连续打卡",
                    bg: palette.isNight ? Color(hex: "#1B2E4E") : palette.accentSoft,
                    fg: palette.accent
                )
                posterKPI(
                    value: "\(snapshot.avgDailyMin) 分钟",
                    label: "日均投入",
                    bg: palette.isNight ? Color(hex: "#162F2B") : Color(hex: "#EBF9F2"),
                    fg: palette.isNight ? Color(hex: "#6EE7B7") : Color(hex: "#0F766E")
                )
                posterKPI(
                    value: "\(snapshot.readBooksCount) 本",
                    label: "已陪读",
                    bg: palette.isNight ? Color(hex: "#2E251F") : Color(hex: "#FFF4E8"),
                    fg: palette.isNight ? Color(hex: "#FCD34D") : Color(hex: "#B45309")
                )
            }

            // Stage Sprint Bar (SF Symbol flag — zero emoji tofu!)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "flag.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(snapshot.stageStyle.pillText(isNight: palette.isNight))
                    Text("\(snapshot.stageName) 路线冲刺")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(snapshot.stageStyle.pillText(isNight: palette.isNight))
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text("\(formatHours(snapshot.stageHours)) / \(snapshot.stageGoal)H · 差 \(formatHours(snapshot.remainingHours))H")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }

                GeometryReader { geo in
                    let ratio = min(1.0, snapshot.stageHours / Double(max(1, snapshot.stageGoal)))
                    ZStack(alignment: .leading) {
                        Capsule().fill(palette.isNight ? Color.white.opacity(0.10) : Color.white.opacity(0.75))
                        Capsule()
                            .fill(LinearGradient(colors: [snapshot.stageStyle.gradientFrom, snapshot.stageStyle.gradientTo], startPoint: .leading, endPoint: .trailing))
                            .frame(width: max(ratio > 0 ? 8 : 0, geo.size.width * ratio))
                    }
                }
                .frame(height: 8)
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(snapshot.stageStyle.pillBackground(isNight: palette.isNight))
            )

            // 2-Column Top 6 Series Mini-Tiles
            if !snapshot.topSeries.isEmpty {
                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), spacing: 8),
                        GridItem(.flexible(), spacing: 8)
                    ],
                    spacing: 8
                ) {
                    ForEach(snapshot.topSeries) { row in
                        let cat = row.categoryKey
                        let pct = max(1, Int((row.totalHours / safeTotal * 100).rounded()))
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 7) {
                                CategoryIconBadge(categoryKey: cat, isNight: palette.isNight, size: 28, cornerRadius: 9)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(row.name)
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundStyle(palette.textPrimary)
                                        .lineLimit(1)
                                    Text("\(formatHours(row.totalHours))h · \(pct)%")
                                        .font(.system(size: 10, weight: .bold, design: .rounded))
                                        .monospacedDigit()
                                        .foregroundStyle(cat.accentColor(isNight: palette.isNight))
                                }
                                Spacer(minLength: 0)
                            }
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(palette.isNight ? Color.white.opacity(0.10) : Color.white.opacity(0.85))
                                    Capsule()
                                        .fill(LinearGradient(colors: cat.gradientColors, startPoint: .leading, endPoint: .trailing))
                                        .frame(width: max(8, geo.size.width * min(1.0, Double(pct) / 100.0)))
                                }
                            }
                            .frame(height: 5)
                        }
                        .padding(10)
                        .background(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(cat.tileColor(isNight: palette.isNight))
                        )
                    }
                }
            }

            // Minimal Brand Footer
            Divider().overlay(palette.accent.opacity(0.16))
            HStack {
                Spacer()
                Text("小象听")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(palette.accent)
            }
        }
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: AppRadius.hero, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: cardGradientColors,
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: AppRadius.hero, style: .continuous)
                        .strokeBorder(palette.isNight ? Color.white.opacity(0.10) : Color.white.opacity(0.95), lineWidth: 1.5)
                )
                .shadow(color: palette.accent.opacity(palette.isNight ? 0.20 : 0.10), radius: 18, y: 8)
        )
    }

    private func posterKPI(value: String, label: String, bg: Color, fg: Color) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.system(size: 14, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(fg)
            Text(label)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(palette.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(bg))
    }
}

// MARK: - UIImageWriteToSavedPhotosAlbum Bridge

private final class PosterPhotoSaver: NSObject {
    static let shared = PosterPhotoSaver()
    private var completion: ((Error?) -> Void)?

    func save(image: UIImage, completion: @escaping (Error?) -> Void) {
        self.completion = completion
        UIImageWriteToSavedPhotosAlbum(image, self, #selector(didFinishSaving(_:withError:contextInfo:)), nil)
    }

    @objc private func didFinishSaving(_ image: UIImage, withError error: Error?, contextInfo: UnsafeMutableRawPointer?) {
        completion?(error)
        completion = nil
    }
}
