import Foundation

// MARK: - Companion Recommender Types

public struct CompanionRecommendation: Identifiable, Sendable, Equatable, Hashable {
    public var id: String { series.id }
    public var series: RoadmapSeries
    public var stageId: String
    public var score: Double
    public var reasonTag: String

    public init(series: RoadmapSeries, stageId: String, score: Double, reasonTag: String) {
        self.series = series
        self.stageId = stageId
        self.score = score
        self.reasonTag = reasonTag
    }
}

/// Local recommendation scorer for "猜你今晚想读":
/// `score = 40 * recencyDecay(1-3d) + 25 * timeSlotAffinity(17-20 animation/app, 20+ storybook/graded)
///        + 20 * recent14dFreq + 15 * activeStageBonus - 25 * allBooksReadPenalty`
/// Cold start returns a balanced 4-category selection from the active stage:
/// 1 animation + 1 storybook + 1 app + 1 graded.
public enum CompanionRecommender: Sendable {
    public static func recommend(
        seed: RoadmapSeed,
        activeStageId: String,
        hiddenSeriesIds: Set<String> = [],
        tracks: [TrackRecord] = [],
        companionLogs: [CompanionLogRecord] = [],
        now: Date = Date(),
        calendar: Calendar = .current,
        rolloverHour: Int = LogicalClock.rolloverHour,
        limit: Int = 4
    ) -> [CompanionRecommendation] {
        let activeLogs = companionLogs.filter { !$0.isDeleted }
        let visibleCandidates: [(stageId: String, stageOrder: Int, series: RoadmapSeries)] = seed.orderedStages.flatMap { stage in
            stage.series
                .filter { !hiddenSeriesIds.contains($0.id) }
                .map { (stage.id, stage.order, $0) }
        }

        guard !visibleCandidates.isEmpty else { return [] }

        // Cold start: no companion history yet -> balanced 4 categories from active stage
        if activeLogs.isEmpty {
            return coldStartRecommendations(
                candidates: visibleCandidates,
                activeStageId: activeStageId,
                limit: limit
            )
        }

        let todayLogical = LogicalClock.logicalDate(from: now, timeZone: calendar.timeZone, rolloverHour: rolloverHour)
        let hour = calendar.component(.hour, from: now)

        // Precompute track completion stats per series
        let activeTracks = tracks.filter { !$0.isMissing }
        let tracksBySeries = Dictionary(grouping: activeTracks, by: \.seriesId)

        // Precompute recent companion usage per series
        var lastDaysAgoBySeries: [String: Int] = [:]
        var recent14dCountBySeries: [String: Int] = [:]

        for log in activeLogs {
            guard let seriesId = log.seriesId else { continue }
            let daysAgo = max(0, LogicalClock.daysBetween(log.logicalDate, and: todayLogical))
            if let existing = lastDaysAgoBySeries[seriesId] {
                lastDaysAgoBySeries[seriesId] = min(existing, daysAgo)
            } else {
                lastDaysAgoBySeries[seriesId] = daysAgo
            }
            if daysAgo <= 14 {
                recent14dCountBySeries[seriesId, default: 0] += 1
            }
        }

        let maxRecent14d = max(1, recent14dCountBySeries.values.max() ?? 1)

        var scored: [(rec: CompanionRecommendation, stageOrder: Int)] = []

        for item in visibleCandidates {
            let sid = item.series.id
            let recency = recencyDecay(daysAgo: lastDaysAgoBySeries[sid])
            let slotAffinity = timeSlotAffinity(category: item.series.categoryKey, hour: hour)
            let freq14d = Double(recent14dCountBySeries[sid] ?? 0) / Double(maxRecent14d)
            let activeBonus = (item.stageId == activeStageId) ? 1.0 : 0.0

            let seriesTracks = tracksBySeries[sid] ?? []
            let allReadPenalty: Double
            if !seriesTracks.isEmpty && seriesTracks.allSatisfy(\.isRead) {
                allReadPenalty = 1.0
            } else {
                allReadPenalty = 0.0
            }

            let score = 40.0 * recency
                + 25.0 * slotAffinity
                + 20.0 * freq14d
                + 15.0 * activeBonus
                - 25.0 * allReadPenalty

            let reason: String
            if recency >= 0.7 {
                reason = "近期在读"
            } else if slotAffinity >= 0.9 {
                reason = (hour >= 20 || hour < 5) ? "睡前推荐" : "傍晚片单"
            } else if freq14d >= 0.5 {
                reason = "高频常读"
            } else if activeBonus > 0 {
                reason = "当前阶段"
            } else {
                reason = "推荐拓展"
            }

            let rec = CompanionRecommendation(
                series: item.series,
                stageId: item.stageId,
                score: score,
                reasonTag: reason
            )
            scored.append((rec, item.stageOrder))
        }

        scored.sort { lhs, rhs in
            if abs(lhs.rec.score - rhs.rec.score) > 0.0001 {
                return lhs.rec.score > rhs.rec.score
            }
            if lhs.stageOrder != rhs.stageOrder {
                return lhs.stageOrder < rhs.stageOrder
            }
            return lhs.rec.series.id < rhs.rec.series.id
        }

        return Array(scored.prefix(limit).map(\.rec))
    }

    /// Evaluates the exact scoring formula directly for unit tests or custom inputs.
    public static func computeScore(
        daysSinceLastUsed: Int?,
        category: CategoryKey,
        hour: Int,
        recent14dCount: Int,
        maxRecent14dCount: Int,
        isActiveStage: Bool,
        allBooksRead: Bool
    ) -> Double {
        let recency = recencyDecay(daysAgo: daysSinceLastUsed)
        let slot = timeSlotAffinity(category: category, hour: hour)
        let denom = max(1, maxRecent14dCount)
        let freq = min(1.0, Double(max(0, recent14dCount)) / Double(denom))
        let stageBonus = isActiveStage ? 1.0 : 0.0
        let readPenalty = allBooksRead ? 1.0 : 0.0

        return 40.0 * recency
            + 25.0 * slot
            + 20.0 * freq
            + 15.0 * stageBonus
            - 25.0 * readPenalty
    }

    // MARK: - Private Scoring Components

    private static func recencyDecay(daysAgo: Int?) -> Double {
        guard let d = daysAgo else { return 0.0 }
        switch d {
        case 1: return 1.0
        case 2: return 0.85
        case 3: return 0.70
        case 0: return 0.60
        case 4...7: return 0.40
        case 8...14: return 0.20
        default: return 0.0
        }
    }

    private static func timeSlotAffinity(category: CategoryKey, hour: Int) -> Double {
        switch hour {
        case 17..<20:
            // Evening pre-dinner: prefer animation & fusion APP
            switch category {
            case .animation, .app: return 1.0
            case .explore: return 0.5
            case .storybook, .graded: return 0.2
            }
        case 20..<24, 0..<5:
            // Bedtime: prefer storybooks & graded readers
            switch category {
            case .storybook, .graded: return 1.0
            case .explore: return 0.4
            case .animation, .app: return 0.2
            }
        default:
            // Daytime: balanced
            switch category {
            case .graded, .storybook: return 0.7
            case .animation, .app, .explore: return 0.6
            }
        }
    }

    private static func coldStartRecommendations(
        candidates: [(stageId: String, stageOrder: Int, series: RoadmapSeries)],
        activeStageId: String,
        limit: Int
    ) -> [CompanionRecommendation] {
        let stageCandidates = candidates.filter { $0.stageId == activeStageId }
        let pool = stageCandidates.isEmpty ? candidates : stageCandidates

        // Target balanced 4 categories: 1 animation + 1 storybook + 1 app + 1 graded
        let desiredOrder: [CategoryKey] = [.animation, .storybook, .app, .graded]
        var picked: [CompanionRecommendation] = []
        var pickedIds = Set<String>()

        for category in desiredOrder {
            if let match = pool.first(where: { $0.series.categoryKey == category && !pickedIds.contains($0.series.id) }) {
                pickedIds.insert(match.series.id)
                picked.append(
                    CompanionRecommendation(
                        series: match.series,
                        stageId: match.stageId,
                        score: 15.0,
                        reasonTag: "均衡推荐"
                    )
                )
            }
        }

        // Fill remaining slots up to limit if any category was missing or hidden
        if picked.count < limit {
            for item in pool where !pickedIds.contains(item.series.id) {
                pickedIds.insert(item.series.id)
                picked.append(
                    CompanionRecommendation(
                        series: item.series,
                        stageId: item.stageId,
                        score: 15.0,
                        reasonTag: "当前阶段"
                    )
                )
                if picked.count >= limit { break }
            }
        }

        return Array(picked.prefix(limit))
    }
}
