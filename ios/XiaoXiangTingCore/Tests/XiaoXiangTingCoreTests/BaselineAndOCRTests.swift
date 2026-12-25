import Foundation
import XCTest
@testable import XiaoXiangTingCore

final class BaselineAndOCRTests: XCTestCase {

    // MARK: - EventStore Baseline Projection & Isolation Tests

    func testBaselineEventsUpdateStageAndAllTimeSeriesWithoutTouchingDailyStats() throws {
        let store = try EventStore.inMemory()
        let batchId = "batch-ihour-001"

        let e1 = EventRecord(
            deviceId: "dev-1",
            logicalDate: "2026-12-25",
            createdAt: 1_700_000_001_000,
            payload: .baselineLogged(
                BaselineLoggedPayload(
                    batchId: batchId,
                    source: .ihourOCR,
                    stageId: "stage-1",
                    seriesId: "r1-wow-s1-3",
                    categoryKey: .animation,
                    durationMin: 120,
                    title: "Wow English",
                    externalFingerprint: "ihour:stage-1:wowenglish:120"
                )
            )
        )
        let e2 = EventRecord(
            deviceId: "dev-1",
            logicalDate: "2026-12-25",
            createdAt: 1_700_000_002_000,
            payload: .baselineLogged(
                BaselineLoggedPayload(
                    batchId: batchId,
                    source: .ihourOCR,
                    stageId: "stage-1",
                    seriesId: nil,
                    categoryKey: .storybook,
                    durationMin: 30,
                    title: "彩虹兔欢唱童谣",
                    externalFingerprint: "ihour:stage-1:彩虹兔欢唱童谣:30"
                )
            )
        )

        try store.appendEvent(e1)
        try store.appendEvent(e2)

        // Daily stats must remain completely untouched (zero pollution of daily calendar/streak!)
        XCTAssertTrue(try store.allDailyStats().isEmpty)

        // Stage accumulated seconds must include both baseline items (150 min = 9000 sec)
        XCTAssertEqual(try store.stageAccumulatedSeconds(stageId: "stage-1"), 9000)
        XCTAssertEqual(try store.allStageAccumulatedSeconds()["stage-1"], 9000)

        // Unbounded series stats include matched series; date-bounded queries exclude baselines
        XCTAssertEqual(try store.seriesAccumulatedSeconds()["r1-wow-s1-3"], 7200)
        XCTAssertNil(try store.seriesAccumulatedSeconds(from: "2026-12-01", to: "2026-12-31")["r1-wow-s1-3"])

        // Batch summary & fingerprints
        let batches = try store.baselineBatches()
        XCTAssertEqual(batches.count, 1)
        XCTAssertEqual(batches[0].itemCount, 2)
        XCTAssertEqual(batches[0].totalMinutes, 150)
        XCTAssertEqual(try store.existingBaselineFingerprints().count, 2)

        // Update single baseline item
        let eUpdate = EventRecord(
            deviceId: "dev-1",
            logicalDate: "2026-12-25",
            createdAt: 1_700_000_003_000,
            payload: .baselineUpdated(
                BaselineUpdatedPayload(
                    targetEventId: e1.eventId,
                    stageId: "stage-2",
                    seriesId: "r1-wow-s1-3",
                    categoryKey: .animation,
                    durationMin: 180,
                    title: "Wow English Updated"
                )
            )
        )
        try store.appendEvent(eUpdate)
        XCTAssertEqual(try store.stageAccumulatedSeconds(stageId: "stage-1"), 1800)
        XCTAssertEqual(try store.stageAccumulatedSeconds(stageId: "stage-2"), 10800)

        // Full rebuild from event log must preserve exact state
        try store.rebuildProjectionsFromEvents()
        XCTAssertEqual(try store.stageAccumulatedSeconds(stageId: "stage-1"), 1800)
        XCTAssertEqual(try store.stageAccumulatedSeconds(stageId: "stage-2"), 10800)
        XCTAssertTrue(try store.allDailyStats().isEmpty)

        // One-tap batch undo via baselineDeleted
        let eDelete = EventRecord(
            deviceId: "dev-1",
            logicalDate: "2026-12-25",
            createdAt: 1_700_000_004_000,
            payload: .baselineDeleted(BaselineDeletedPayload(targetEventIds: [e1.eventId, e2.eventId]))
        )
        try store.appendEvent(eDelete)
        XCTAssertTrue(try store.baselineLogs().isEmpty)
        XCTAssertTrue(try store.baselineBatches().isEmpty)
        XCTAssertEqual(try store.stageAccumulatedSeconds(stageId: "stage-1"), 0)
        XCTAssertEqual(try store.stageAccumulatedSeconds(stageId: "stage-2"), 0)
    }

    // MARK: - iHour OCR Structural Parser Golden Tests

    func testIHourParserExtractsTwoColumnStageWithDonutRecoveryAndSeriesMatching() throws {
        let roadmap = try TestFixtures.loadRoadmapSeed()
        let blocks: [OCRTextBlock] = [
            // Donut region
            OCRTextBlock(text: "在 iHour 记录时间的 22 天", x: 0.25, y: 0.20, width: 0.50, height: 0.02),
            OCRTextBlock(text: "累计总投入", x: 0.40, y: 0.32, width: 0.20, height: 0.02),
            OCRTextBlock(text: "14.9", x: 0.40, y: 0.35, width: 0.20, height: 0.04),
            OCRTextBlock(text: "小小优趣成长计划Phase1-4", x: 0.05, y: 0.30, width: 0.25, height: 0.03),
            OCRTextBlock(text: "3.9h", x: 0.12, y: 0.34, width: 0.10, height: 0.02),
            // Stage header
            OCRTextBlock(text: "常规 1", x: 0.16, y: 0.56, width: 0.18, height: 0.025),
            OCRTextBlock(text: "15 小时", x: 0.80, y: 0.56, width: 0.14, height: 0.022),
            OCRTextBlock(text: "100%", x: 0.85, y: 0.59, width: 0.08, height: 0.015),
            // Row 1
            OCRTextBlock(text: "古力小超人全系列", x: 0.15, y: 0.62, width: 0.23, height: 0.018),
            OCRTextBlock(text: "6 小时", x: 0.39, y: 0.62, width: 0.09, height: 0.018),
            OCRTextBlock(text: "40%", x: 0.42, y: 0.645, width: 0.06, height: 0.013),
            OCRTextBlock(text: "小小优趣成长...", x: 0.60, y: 0.62, width: 0.20, height: 0.018),
            OCRTextBlock(text: "3.9 小时", x: 0.82, y: 0.62, width: 0.10, height: 0.018),
            OCRTextBlock(text: "26%", x: 0.85, y: 0.645, width: 0.06, height: 0.013),
            // Row 2
            OCRTextBlock(text: "Wow English", x: 0.60, y: 0.68, width: 0.18, height: 0.018),
            OCRTextBlock(text: "0.8 小时", x: 0.82, y: 0.68, width: 0.10, height: 0.018),
            OCRTextBlock(text: "6%", x: 0.85, y: 0.705, width: 0.06, height: 0.013),
            OCRTextBlock(text: "彩虹兔欢唱童谣", x: 0.15, y: 0.68, width: 0.22, height: 0.018),
            OCRTextBlock(text: "0.5 小时", x: 0.39, y: 0.68, width: 0.09, height: 0.018),
            OCRTextBlock(text: "3%", x: 0.42, y: 0.705, width: 0.06, height: 0.013)
        ]

        let result = IHourOCRParser.parse(blocks: blocks, roadmap: roadmap)
        XCTAssertEqual(result.recordedDaysHint, 22)
        XCTAssertEqual(result.overallTotalHours ?? 0, 14.9, accuracy: 0.01)
        XCTAssertEqual(result.sections.count, 1)
        XCTAssertEqual(result.sections[0].stageId, "stage-1")
        XCTAssertEqual(result.sections[0].items.count, 4)

        let youqu = result.sections[0].items.first(where: { $0.rawTitle.contains("小小优趣") })
        XCTAssertNotNil(youqu)
        XCTAssertTrue(youqu?.resolvedTitle.contains("Phase1-4") == true)
        XCTAssertNotNil(youqu?.matchedSeriesId)

        let wow = result.sections[0].items.first(where: { $0.rawTitle.contains("Wow") })
        XCTAssertEqual(wow?.durationMin, 48)
        XCTAssertNotNil(wow?.matchedSeriesId)

        let custom = result.sections[0].items.first(where: { $0.rawTitle.contains("彩虹兔") })
        XCTAssertNil(custom?.matchedSeriesId)
        XCTAssertEqual(custom?.categoryKey, .storybook)
    }

    func testIHourParserStageInferenceVariantsAndGoalInTitleIgnored() throws {
        let roadmap = try TestFixtures.loadRoadmapSeed()
        XCTAssertEqual(IHourOCRParser.inferStageId(from: "庆爸常规路线1", roadmap: roadmap), "stage-1")
        XCTAssertEqual(IHourOCRParser.inferStageId(from: "庆爸常规路线2", roadmap: roadmap), "stage-2")
        XCTAssertEqual(IHourOCRParser.inferStageId(from: "常规①计划100H", roadmap: roadmap), "stage-1")
        XCTAssertEqual(IHourOCRParser.inferStageId(from: "常规②计划100H", roadmap: roadmap), "stage-2")
        XCTAssertEqual(IHourOCRParser.inferStageId(from: "常规一 100h", roadmap: roadmap), "stage-1")
        XCTAssertEqual(IHourOCRParser.inferStageId(from: "常规1（9.16- ）80h", roadmap: roadmap), "stage-1")
        XCTAssertEqual(IHourOCRParser.inferStageId(from: "庆爸常规路线 准桥梁", roadmap: roadmap), "stage-bridge")

        // Verify 100H inside stage header title is NOT confused with right-side 79.8 小时
        let blocks: [OCRTextBlock] = [
            OCRTextBlock(text: "常规一 100h", x: 0.16, y: 0.45, width: 0.30, height: 0.025),
            OCRTextBlock(text: "79.8 小时", x: 0.78, y: 0.45, width: 0.16, height: 0.022),
            OCRTextBlock(text: "100%", x: 0.86, y: 0.48, width: 0.08, height: 0.014),
            // Adhered digit bug: "词汇妙趣屋1" + "3.1 小时" merged by OCR into "词汇妙趣屋13.1 小时" with 4% below!
            OCRTextBlock(text: "词汇妙趣屋13.1 小时", x: 0.58, y: 0.52, width: 0.34, height: 0.018),
            OCRTextBlock(text: "4%", x: 0.86, y: 0.545, width: 0.06, height: 0.013)
        ]

        let parsed = IHourOCRParser.parse(blocks: blocks, roadmap: roadmap)
        XCTAssertEqual(parsed.sections.count, 1)
        XCTAssertEqual(parsed.sections[0].headerHours ?? 0, 79.8, accuracy: 0.01)
        XCTAssertEqual(parsed.sections[0].items.count, 1)

        let item = parsed.sections[0].items[0]
        XCTAssertEqual(item.parsedHours, 3.1, accuracy: 0.05)
        XCTAssertEqual(item.rawTitle, "词汇妙趣屋1")
        XCTAssertNotNil(item.confidenceWarning)
    }

    func testIHourParserMergeDeduplicatesAcrossScreenshots() throws {
        let itemA = IHourParsedItem(
            rawTitle: "古力小超人",
            resolvedTitle: "古力小超人",
            durationMin: 360,
            parsedHours: 6.0,
            stageId: "stage-1",
            matchedSeriesId: nil,
            categoryKey: .animation,
            externalFingerprint: "fp1"
        )
        let itemB = IHourParsedItem(
            rawTitle: "古力小超...",
            resolvedTitle: "古力小超...",
            durationMin: 360,
            parsedHours: 6.0,
            stageId: "stage-1",
            matchedSeriesId: nil,
            categoryKey: .animation,
            confidenceWarning: "底边疑似裁切，请核对",
            externalFingerprint: "fp2"
        )
        let r1 = IHourParseResult(sections: [IHourParsedStageSection(rawHeaderTitle: "常规 1", stageId: "stage-1", headerHours: 15, items: [itemB])])
        let r2 = IHourParseResult(sections: [IHourParsedStageSection(rawHeaderTitle: "常规 1", stageId: "stage-1", headerHours: 15, items: [itemA])])

        let merged = IHourOCRParser.mergeResults([r1, r2])
        XCTAssertEqual(merged.sections.count, 1)
        XCTAssertEqual(merged.sections[0].items.count, 1)
        XCTAssertEqual(merged.sections[0].items[0].resolvedTitle, "古力小超人")
        XCTAssertNil(merged.sections[0].items[0].confidenceWarning)
    }

    // MARK: - DataExportService CSV & JSONL Tests

    func testCSVExportAndBaselineCSVImportRoundTrip() throws {
        let roadmap = try TestFixtures.loadRoadmapSeed()
        let base = BaselineLogRecord(
            eventId: "ev-1",
            batchId: "b-1",
            source: .ihourOCR,
            stageId: "stage-1",
            seriesId: nil,
            categoryKey: .storybook,
            durationMin: 90,
            title: "彩虹兔,童谣"
        )

        let csv = DataExportService.exportCSV(
            audioSummaries: [],
            companionLogs: [],
            baselineLogs: [base],
            tracksById: [:],
            roadmap: roadmap
        )
        XCTAssertTrue(csv.hasPrefix("\u{FEFF}类型,日期,阶段"))
        XCTAssertTrue(csv.contains("\"彩虹兔,童谣\""))

        let imported = DataExportService.parseCSVForBaselineImport(csv, roadmap: roadmap)
        XCTAssertEqual(imported.sections.count, 1)
        XCTAssertEqual(imported.sections[0].stageId, "stage-1")
        XCTAssertEqual(imported.sections[0].items.count, 1)
        XCTAssertEqual(imported.sections[0].items[0].resolvedTitle, "彩虹兔,童谣")
        XCTAssertEqual(imported.sections[0].items[0].durationMin, 90)
    }
}
