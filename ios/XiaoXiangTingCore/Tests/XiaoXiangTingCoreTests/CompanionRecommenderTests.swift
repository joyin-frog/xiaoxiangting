import Foundation
import XCTest
@testable import XiaoXiangTingCore

final class CompanionRecommenderTests: XCTestCase {
    private var seed: RoadmapSeed!

    override func setUpWithError() throws {
        seed = try TestFixtures.loadRoadmapSeed()
    }

    func testColdStartReturnsBalancedFourCategories() {
        let recs = CompanionRecommender.recommend(
            seed: seed,
            activeStageId: "stage-1",
            hiddenSeriesIds: [],
            tracks: [],
            companionLogs: [],
            limit: 4
        )

        XCTAssertEqual(recs.count, 4)
        let categories = recs.map(\.series.categoryKey)
        XCTAssertEqual(categories, [.animation, .storybook, .app, .graded])
        XCTAssertTrue(recs.allSatisfy { $0.stageId == "stage-1" })
    }

    func testScoringFormulaWeightsAndTimeSlotAffinity() {
        // Evening 18:00 prefers animation/app over storybook
        let eveningAnim = CompanionRecommender.computeScore(
            daysSinceLastUsed: 1,
            category: .animation,
            hour: 18,
            recent14dCount: 4,
            maxRecent14dCount: 4,
            isActiveStage: true,
            allBooksRead: false
        )
        let eveningStory = CompanionRecommender.computeScore(
            daysSinceLastUsed: 1,
            category: .storybook,
            hour: 18,
            recent14dCount: 4,
            maxRecent14dCount: 4,
            isActiveStage: true,
            allBooksRead: false
        )
        XCTAssertEqual(eveningAnim, 100.0, accuracy: 0.001)
        XCTAssertGreaterThan(eveningAnim, eveningStory)

        // Bedtime 21:00 prefers storybook/graded over animation
        let bedtimeStory = CompanionRecommender.computeScore(
            daysSinceLastUsed: 1,
            category: .storybook,
            hour: 21,
            recent14dCount: 4,
            maxRecent14dCount: 4,
            isActiveStage: true,
            allBooksRead: false
        )
        let bedtimeAnim = CompanionRecommender.computeScore(
            daysSinceLastUsed: 1,
            category: .animation,
            hour: 21,
            recent14dCount: 4,
            maxRecent14dCount: 4,
            isActiveStage: true,
            allBooksRead: false
        )
        XCTAssertGreaterThan(bedtimeStory, bedtimeAnim)

        // All books read applies -25 penalty
        let penalized = CompanionRecommender.computeScore(
            daysSinceLastUsed: 1,
            category: .storybook,
            hour: 21,
            recent14dCount: 4,
            maxRecent14dCount: 4,
            isActiveStage: true,
            allBooksRead: true
        )
        XCTAssertEqual(bedtimeStory - penalized, 25.0, accuracy: 0.001)
    }

    func testRecommendationRespectsHistoryAndHiddenSeries() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
        let now = try XCTUnwrap(cal.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 21, minute: 0)))

        let stage1 = try XCTUnwrap(seed.stage(id: "stage-1"))
        let storybook = try XCTUnwrap(stage1.series.first { $0.categoryKey == .storybook })
        let animation = try XCTUnwrap(stage1.series.first { $0.categoryKey == .animation })

        let logs = [
            CompanionLogRecord(
                eventId: "c1",
                logicalDate: "2026-12-22",
                stageId: "stage-1",
                seriesId: storybook.id,
                categoryKey: .storybook,
                durationMin: 15,
                isCustom: false,
                title: storybook.name
            )
        ]

        let recs = CompanionRecommender.recommend(
            seed: seed,
            activeStageId: "stage-1",
            hiddenSeriesIds: [animation.id],
            tracks: [],
            companionLogs: logs,
            now: now,
            calendar: cal,
            limit: 4
        )

        XCTAssertEqual(recs.first?.series.id, storybook.id, "Recently read bedtime storybook in active stage should rank #1")
        XCTAssertFalse(recs.contains { $0.series.id == animation.id }, "Hidden series must be excluded")
    }
}
