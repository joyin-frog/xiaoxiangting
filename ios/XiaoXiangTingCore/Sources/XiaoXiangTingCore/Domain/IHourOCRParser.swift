import Foundation

// MARK: - OCR Input & Structured Parse Output Models

public struct OCRTextBlock: Codable, Sendable, Equatable, Hashable {
    public var text: String
    /// Normalized bounding box in top-left origin [0, 1].
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double
    public var confidence: Double

    public var centerX: Double { x + width * 0.5 }
    public var centerY: Double { y + height * 0.5 }
    public var maxX: Double { x + width }
    public var maxY: Double { y + height }

    public init(
        text: String,
        x: Double,
        y: Double,
        width: Double,
        height: Double,
        confidence: Double = 1.0
    ) {
        self.text = text
        self.x = x
        self.y = y
        self.width = width
        self.height = height
        self.confidence = confidence
    }
}

public struct IHourParsedItem: Identifiable, Codable, Sendable, Equatable, Hashable {
    public var id: String
    public var rawTitle: String
    public var resolvedTitle: String
    public var durationMin: Int
    public var parsedHours: Double
    public var percentageHint: Int?
    public var stageId: String
    public var matchedSeriesId: String?
    public var categoryKey: CategoryKey
    public var confidenceWarning: String?
    public var isSelected: Bool
    public var externalFingerprint: String

    public init(
        id: String = UUID().uuidString,
        rawTitle: String,
        resolvedTitle: String,
        durationMin: Int,
        parsedHours: Double,
        percentageHint: Int? = nil,
        stageId: String,
        matchedSeriesId: String? = nil,
        categoryKey: CategoryKey,
        confidenceWarning: String? = nil,
        isSelected: Bool = true,
        externalFingerprint: String
    ) {
        self.id = id
        self.rawTitle = rawTitle
        self.resolvedTitle = resolvedTitle
        self.durationMin = max(1, durationMin)
        self.parsedHours = parsedHours
        self.percentageHint = percentageHint
        self.stageId = stageId
        self.matchedSeriesId = matchedSeriesId
        self.categoryKey = categoryKey
        self.confidenceWarning = confidenceWarning
        self.isSelected = isSelected
        self.externalFingerprint = externalFingerprint
    }
}

public struct IHourParsedStageSection: Identifiable, Codable, Sendable, Equatable, Hashable {
    public var id: String
    public var rawHeaderTitle: String
    public var stageId: String
    public var headerHours: Double?
    public var items: [IHourParsedItem]

    public var totalMinutes: Int {
        items.filter(\.isSelected).reduce(0) { $0 + $1.durationMin }
    }

    public var totalHours: Double {
        Double(totalMinutes) / 60.0
    }

    public init(
        id: String = UUID().uuidString,
        rawHeaderTitle: String,
        stageId: String,
        headerHours: Double? = nil,
        items: [IHourParsedItem]
    ) {
        self.id = id
        self.rawHeaderTitle = rawHeaderTitle
        self.stageId = stageId
        self.headerHours = headerHours
        self.items = items
    }
}

public struct IHourParseResult: Codable, Sendable, Equatable {
    public var overallTotalHours: Double?
    public var recordedDaysHint: Int?
    public var sections: [IHourParsedStageSection]
    public var warnings: [String]

    public var allItems: [IHourParsedItem] {
        sections.flatMap(\.items)
    }

    public var selectedItems: [IHourParsedItem] {
        allItems.filter(\.isSelected)
    }

    public var selectedTotalMinutes: Int {
        selectedItems.reduce(0) { $0 + $1.durationMin }
    }

    public var selectedTotalHours: Double {
        Double(selectedTotalMinutes) / 60.0
    }

    public init(
        overallTotalHours: Double? = nil,
        recordedDaysHint: Int? = nil,
        sections: [IHourParsedStageSection] = [],
        warnings: [String] = []
    ) {
        self.overallTotalHours = overallTotalHours
        self.recordedDaysHint = recordedDaysHint
        self.sections = sections
        self.warnings = warnings
    }
}

// MARK: - Pure Swift Structural Parser for iHour Statistics Screenshots

public enum IHourOCRParser {

    // MARK: Custom Words for Apple Vision

    /// Returns domain-specific vocabulary from the roadmap seed to boost Apple Vision OCR accuracy
    /// on mixed Chinese/English children's reading titles.
    public static func customVisionWords(for roadmap: RoadmapSeed) -> [String] {
        var words: Set<String> = [
            "iHour", "RAZ", "Qplay", "Q-PLAY", "W-PLAY", "Super Hammy", "Wow English",
            "Big Muzzy", "Buddy Readers", "SSS", "TPR", "GK", "Phase", "PLUS",
            "古力小超人", "小小优趣", "培生启明星", "培生词汇妙趣屋", "海尼曼",
            "牛津树", "牛津阅读树", "大猫分级", "小书虫", "巴塔木", "彩虹兔",
            "动物王国大冒险", "小猪佩奇", "丽声冒险岛", "准桥梁", "庆爸常规路线"
        ]
        for stage in roadmap.stages {
            words.insert(stage.name)
            for series in stage.series {
                words.insert(series.name)
                let tokens = series.name
                    .components(separatedBy: CharacterSet(charactersIn: " /（()）—–-·"))
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { $0.count >= 2 }
                for t in tokens {
                    words.insert(t)
                }
            }
        }
        return Array(words).sorted()
    }

    // MARK: Primary Parse Entry

    public static func parse(
        blocks rawBlocks: [OCRTextBlock],
        roadmap: RoadmapSeed,
        defaultStageId: String = "stage-1"
    ) -> IHourParseResult {
        let cleanedBlocks = rawBlocks
            .map { block -> OCRTextBlock in
                var b = block
                b.text = normalizeSpaces(block.text)
                return b
            }
            .filter { !$0.text.isEmpty }

        guard !cleanedBlocks.isEmpty else {
            return IHourParseResult(warnings: ["未识别到文字"])
        }

        // Ignore system status bar (< 0.04) and bottom iHour tab bar (> 0.925)
        let contentBlocks = cleanedBlocks.filter { $0.centerY >= 0.04 && $0.centerY <= 0.925 }

        // 1. Extract overall total hours & recorded days hint
        let recordedDaysHint = extractRecordedDays(from: contentBlocks)
        let overallTotalHours = extractOverallTotalHours(from: contentBlocks)

        // 2. Detect full-width stage headers in the lower statistics area
        let stageHeaders = detectStageHeaders(in: contentBlocks, roadmap: roadmap, defaultStageId: defaultStageId)

        // 3. Extract donut chart callout candidates (above first stage header, or y < 0.44)
        let donutCutoffY = stageHeaders.first?.y ?? 0.44
        let donutCandidates = extractDonutCandidates(
            from: contentBlocks.filter { $0.centerY < donutCutoffY - 0.008 }
        )

        var sections: [IHourParsedStageSection] = []
        var warnings: [String] = []

        if stageHeaders.isEmpty {
            // Fallback: flat 2-column list without explicit stage headers
            let gridBlocks = contentBlocks.filter { $0.centerY >= 0.35 }
            let items = parseTwoColumnGrid(
                blocks: gridBlocks,
                stageId: defaultStageId,
                stageHeaderHours: overallTotalHours,
                donutCandidates: donutCandidates,
                roadmap: roadmap
            )
            if !items.isEmpty {
                let stageName = roadmap.stage(id: defaultStageId)?.name ?? "常规 1"
                sections.append(
                    IHourParsedStageSection(
                        rawHeaderTitle: stageName,
                        stageId: defaultStageId,
                        headerHours: overallTotalHours,
                        items: items
                    )
                )
            }
        } else {
            for idx in 0..<stageHeaders.count {
                let header = stageHeaders[idx]
                let minY = header.maxY + 0.006
                let maxY = (idx + 1 < stageHeaders.count) ? (stageHeaders[idx + 1].y - 0.006) : 0.925
                let regionBlocks = contentBlocks.filter { $0.centerY >= minY && $0.centerY <= maxY }

                let items = parseTwoColumnGrid(
                    blocks: regionBlocks,
                    stageId: header.stageId,
                    stageHeaderHours: header.hours ?? overallTotalHours,
                    donutCandidates: donutCandidates,
                    roadmap: roadmap
                )

                if !items.isEmpty {
                    sections.append(
                        IHourParsedStageSection(
                            rawHeaderTitle: header.title,
                            stageId: header.stageId,
                            headerHours: header.hours,
                            items: items
                        )
                    )
                } else if let hrs = header.hours, hrs > 0 {
                    // Header-only stage (e.g., parent only tracks top-level stage without sub-projects)
                    let mins = max(1, Int((hrs * 60.0).rounded()))
                    let fp = makeFingerprint(stageId: header.stageId, title: header.title, durationMin: mins)
                    let item = IHourParsedItem(
                        rawTitle: header.title,
                        resolvedTitle: header.title,
                        durationMin: mins,
                        parsedHours: hrs,
                        percentageHint: nil,
                        stageId: header.stageId,
                        matchedSeriesId: nil,
                        categoryKey: .storybook,
                        confidenceWarning: nil,
                        isSelected: true,
                        externalFingerprint: fp
                    )
                    sections.append(
                        IHourParsedStageSection(
                            rawHeaderTitle: header.title,
                            stageId: header.stageId,
                            headerHours: header.hours,
                            items: [item]
                        )
                    )
                }
            }
        }

        // Cross-check total against header/overall checksum
        for section in sections {
            if let expected = section.headerHours, expected > 0 {
                let sumHours = section.items.reduce(0.0) { $0 + $1.parsedHours }
                // Allow tolerance for integer rounding on >= 10h items and scrolled-off rows
                let roundedCount = section.items.filter { $0.parsedHours >= 10 && abs($0.parsedHours - $0.parsedHours.rounded()) < 0.001 }.count
                let tolerance = max(1.0, Double(roundedCount) * 0.55 + expected * 0.04)
                if sumHours > expected + tolerance {
                    warnings.append("\(section.rawHeaderTitle) 明细合计 \(formatCompactHours(sumHours))h 高于阶段总计 \(formatCompactHours(expected))h，请核对")
                }
            }
        }

        return IHourParseResult(
            overallTotalHours: overallTotalHours,
            recordedDaysHint: recordedDaysHint,
            sections: sections,
            warnings: warnings
        )
    }

    // MARK: Multi-Screenshot Merge & Deduplication

    public static func mergeResults(_ results: [IHourParseResult]) -> IHourParseResult {
        var stageOrder: [String] = []
        var sectionByStage: [String: IHourParsedStageSection] = [:]
        var warnings: [String] = []
        var overallTotal: Double? = nil
        var recordedDays: Int? = nil

        for res in results {
            if overallTotal == nil, let total = res.overallTotalHours {
                overallTotal = total
            }
            if let days = res.recordedDaysHint {
                recordedDays = max(recordedDays ?? 0, days)
            }
            for w in res.warnings where !warnings.contains(w) {
                warnings.append(w)
            }
            for sec in res.sections {
                if var existing = sectionByStage[sec.stageId] {
                    if existing.headerHours == nil {
                        existing.headerHours = sec.headerHours
                    }
                    for item in sec.items {
                        if let dupIdx = findDuplicateIndex(item, in: existing.items) {
                            // Prefer the fuller title and non-warning version
                            let old = existing.items[dupIdx]
                            let preferNew =
                                (old.confidenceWarning != nil && item.confidenceWarning == nil) ||
                                (item.resolvedTitle.count > old.resolvedTitle.count && !item.resolvedTitle.hasSuffix("..."))
                            if preferNew {
                                existing.items[dupIdx] = item
                            }
                        } else {
                            existing.items.append(item)
                        }
                    }
                    sectionByStage[sec.stageId] = existing
                } else {
                    stageOrder.append(sec.stageId)
                    sectionByStage[sec.stageId] = sec
                }
            }
        }

        let mergedSections = stageOrder.compactMap { sectionByStage[$0] }
        return IHourParseResult(
            overallTotalHours: overallTotal,
            recordedDaysHint: recordedDays,
            sections: mergedSections,
            warnings: warnings
        )
    }

    // MARK: Stage Detection & Mapping

    private struct StageHeaderCandidate {
        let title: String
        let stageId: String
        let hours: Double?
        let y: Double
        let maxY: Double
    }

    public static func inferStageId(from text: String, roadmap: RoadmapSeed, fallback: String? = nil) -> String? {
        let cleaned = normalizeSpaces(text)
        let lower = cleaned.lowercased()

        if lower.contains("准桥梁") || lower.contains("桥梁") {
            return roadmap.stage(id: "stage-bridge")?.id ?? "stage-bridge"
        }
        if lower.contains("拓展") || lower.contains("其他拓展") {
            return roadmap.stage(id: "stage-extra")?.id ?? "stage-extra"
        }

        // Match 常规1 / 常规 1 / 庆爸常规路线2 / 常规一 / 常规① / 路线3
        let pattern = #"(?:常规(?:路线)?|路线)\s*([1-6一二三四五六①②③④⑤⑥])"#
        if let match = firstRegexMatch(pattern, in: cleaned), match.count > 1 {
            let token = match[1]
            let numMap: [String: Int] = [
                "1": 1, "一": 1, "①": 1,
                "2": 2, "二": 2, "②": 2,
                "3": 3, "三": 3, "③": 3,
                "4": 4, "四": 4, "④": 4,
                "5": 5, "五": 5, "⑤": 5,
                "6": 6, "六": 6, "⑥": 6
            ]
            if let num = numMap[token] {
                let candidateId = "stage-\(num)"
                if roadmap.stage(id: candidateId) != nil {
                    return candidateId
                }
            }
        }

        return fallback
    }

    private static func detectStageHeaders(
        in blocks: [OCRTextBlock],
        roadmap: RoadmapSeed,
        defaultStageId: String
    ) -> [StageHeaderCandidate] {
        // Cluster blocks in the list zone (y >= 0.30) into full-width horizontal lines
        let listBlocks = blocks.filter { $0.centerY >= 0.30 }.sorted { $0.centerY < $1.centerY }
        let rows = clusterIntoRows(listBlocks, yTolerance: 0.018)

        var headers: [StageHeaderCandidate] = []
        for row in rows {
            let sorted = row.sorted { $0.x < $1.x }
            let joined = sorted.map(\.text).joined(separator: " ")

            // Skip header/nav rows or pure percentage rows
            if joined.contains("我的统计") || joined.contains("累计总投入") || joined.contains("记录时间") || isPurePercentage(joined) {
                continue
            }

            // Rightmost duration token on the far right edge (x >= 0.65)
            let rightDurationBlocks = sorted.filter { $0.x >= 0.65 }
            let rightJoined = rightDurationBlocks.map(\.text).joined(separator: " ")
            let rightHours = parseTrailingHours(from: rightJoined)

            // Left title blocks (exclude right duration blocks)
            let leftBlocks = sorted.filter { $0.maxX < 0.72 }
            let leftTitle = stripTrailingDuration(from: leftBlocks.map(\.text).joined(separator: " "))

            guard !leftTitle.isEmpty else { continue }

            // Check if row has a middle-left duration (which indicates a 2-column sub-item row, NOT a stage header!)
            let middleLeftBlocks = sorted.filter { $0.centerX >= 0.33 && $0.centerX <= 0.52 }
            let hasLeftColumnDuration = middleLeftBlocks.contains { parseTrailingHours(from: $0.text) != nil }
            if hasLeftColumnDuration {
                continue
            }

            let explicitStageId = inferStageId(from: leftTitle, roadmap: roadmap, fallback: nil)
            let isExplicitStage = explicitStageId != nil

            // A full-width stage header either matches a stage keyword OR sits on a single-item wide row with a far-right hour total and larger font
            let maxBlockHeight = sorted.map(\.height).max() ?? 0
            let isWideSingleHeader = (rightHours != nil) && (sorted.first?.x ?? 1.0) < 0.35 && maxBlockHeight >= 0.018

            if isExplicitStage || (isWideSingleHeader && headers.isEmpty) {
                let stageId = explicitStageId ?? defaultStageId
                let minY = sorted.map(\.y).min() ?? 0
                let maxY = sorted.map(\.maxY).max() ?? minY
                headers.append(
                    StageHeaderCandidate(
                        title: leftTitle,
                        stageId: stageId,
                        hours: rightHours,
                        y: minY,
                        maxY: maxY
                    )
                )
            }
        }

        return headers.sorted { $0.y < $1.y }
    }

    // MARK: Donut Chart Helpers (Checksum + Full-Name Recovery + Decimal Refinement)

    private struct DonutCandidate {
        let title: String
        let hours: Double
    }

    private static func extractRecordedDays(from blocks: [OCRTextBlock]) -> Int? {
        for block in blocks where block.centerY < 0.35 {
            if let m = firstRegexMatch(#"记录时间的\s*(\d+)\s*天"#, in: block.text), m.count > 1, let d = Int(m[1]) {
                return d
            }
        }
        return nil
    }

    private static func extractOverallTotalHours(from blocks: [OCRTextBlock]) -> Double? {
        guard let anchor = blocks.first(where: { $0.text.contains("累计总投入") }) else {
            return nil
        }
        // Look for the large numeric block directly beneath `累计总投入`
        let nearby = blocks.filter {
            $0.centerY > anchor.centerY &&
            $0.centerY < anchor.centerY + 0.12 &&
            abs($0.centerX - anchor.centerX) < 0.18
        }.sorted { $0.centerY < $1.centerY }

        for candidate in nearby {
            let trimmed = candidate.text.replacingOccurrences(of: " ", with: "")
            if let val = Double(trimmed), val > 0 {
                return val
            }
            if let h = parseTrailingHours(from: candidate.text), h > 0 {
                return h
            }
        }
        return nil
    }

    private static func extractDonutCandidates(from blocks: [OCRTextBlock]) -> [DonutCandidate] {
        var result: [DonutCandidate] = []
        let filtered = blocks.filter {
            !$0.text.contains("累计总投入") &&
            !$0.text.contains("我的统计") &&
            !$0.text.contains("成绩单") &&
            !$0.text.contains("记录时间") &&
            !$0.text.contains("投入时间分布") &&
            $0.text != "小时"
        }

        // Single-block labels like "古力小超人全系列 6.0h" or "海尼曼GK1全景PLUS 10.8h"
        for b in filtered {
            if let (title, hours) = splitDonutLabel(b.text), !title.isEmpty {
                result.append(DonutCandidate(title: title, hours: hours))
            }
        }

        // Multi-line donut callout pills: a block ending with "2.3h" whose preceding vertically adjacent block has no duration
        let sorted = filtered.sorted { $0.centerY < $1.centerY }
        for idx in 0..<sorted.count {
            let cur = sorted[idx]
            guard let hours = parsePureHoursToken(cur.text) else { continue }
            // Look up to 2 lines directly above within same horizontal band
            let above = sorted[0..<idx].filter {
                abs($0.centerX - cur.centerX) < 0.16 &&
                cur.y - $0.maxY >= -0.008 &&
                cur.y - $0.maxY <= 0.055 &&
                parseTrailingHours(from: $0.text) == nil
            }
            if !above.isEmpty {
                let mergedTitle = above.map(\.text).joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
                if !mergedTitle.isEmpty {
                    result.append(DonutCandidate(title: mergedTitle, hours: hours))
                }
            }
        }

        return result
    }

    private static func splitDonutLabel(_ text: String) -> (String, Double)? {
        let pattern = #"^(.+?)\s*(\d+(?:\.\d+)?)\s*(?:h|H|小时)$"#
        guard let m = firstRegexMatch(pattern, in: text), m.count > 2,
              let hrs = Double(m[2]), hrs > 0 else {
            return nil
        }
        let title = m[1].trimmingCharacters(in: .whitespacesAndNewlines)
        return title.isEmpty ? nil : (title, hrs)
    }

    // MARK: 2-Column Grid Parser + Percentage Anti-Adhesion Checksum

    private static func parseTwoColumnGrid(
        blocks: [OCRTextBlock],
        stageId: String,
        stageHeaderHours: Double?,
        donutCandidates: [DonutCandidate],
        roadmap: RoadmapSeed
    ) -> [IHourParsedItem] {
        guard !blocks.isEmpty else { return [] }

        // Split strictly into left column (< 0.50) and right column (>= 0.50)
        // Skip header-bar percentage row right beneath stage progress bar (x > 0.80, pure %, at very top of region)
        let leftBlocks = blocks.filter { $0.centerX < 0.50 }
        let rightBlocks = blocks.filter { $0.centerX >= 0.50 }

        let leftItems = parseSingleColumn(
            blocks: leftBlocks,
            stageId: stageId,
            stageHeaderHours: stageHeaderHours,
            donutCandidates: donutCandidates,
            roadmap: roadmap
        )
        let rightItems = parseSingleColumn(
            blocks: rightBlocks,
            stageId: stageId,
            stageHeaderHours: stageHeaderHours,
            donutCandidates: donutCandidates,
            roadmap: roadmap
        )

        // Interleave row-by-row (top-to-bottom, left then right) to preserve natural visual order
        let combined = (leftItems + rightItems).sorted { a, b in
            if abs(a.rowY - b.rowY) > 0.02 {
                return a.rowY < b.rowY
            }
            return a.isLeftColumn && !b.isLeftColumn
        }
        return combined.map(\.item)
    }

    private struct PositionedItem {
        let rowY: Double
        let isLeftColumn: Bool
        let item: IHourParsedItem
    }

    private static func parseSingleColumn(
        blocks: [OCRTextBlock],
        stageId: String,
        stageHeaderHours: Double?,
        donutCandidates: [DonutCandidate],
        roadmap: RoadmapSeed
    ) -> [PositionedItem] {
        guard !blocks.isEmpty else { return [] }

        let isLeft = (blocks.first?.centerX ?? 0) < 0.50
        let rows = clusterIntoRows(blocks.sorted { $0.centerY < $1.centerY }, yTolerance: 0.015)

        // Pre-classify each row as percentage-only vs content row
        struct ParsedRow {
            let centerY: Double
            let maxY: Double
            let blocks: [OCRTextBlock]
            let purePercentage: Int?
        }

        let classified: [ParsedRow] = rows.map { row in
            let sorted = row.sorted { $0.x < $1.x }
            let joined = sorted.map(\.text).joined(separator: " ")
            let cy = sorted.map(\.centerY).reduce(0, +) / Double(sorted.count)
            let my = sorted.map(\.maxY).max() ?? cy
            return ParsedRow(
                centerY: cy,
                maxY: my,
                blocks: sorted,
                purePercentage: parsePurePercentage(joined)
            )
        }

        var results: [PositionedItem] = []

        for idx in 0..<classified.count {
            let row = classified[idx]
            // Skip pure percentage rows (they attach to the item row directly above)
            if row.purePercentage != nil {
                continue
            }

            // Look ahead for percentage row directly below (dy <= 0.045)
            var pctHint: Int? = nil
            if idx + 1 < classified.count,
               let nextPct = classified[idx + 1].purePercentage,
               classified[idx + 1].centerY - row.centerY <= 0.048 {
                pctHint = nextPct
            }

            guard let extracted = extractNameAndHours(from: row.blocks) else {
                continue
            }
            var rawTitle = extracted.0
            var parsedHours = extracted.1

            var warning: String? = nil

            // Guard against clipped bottom row (near footer and missing percentage line)
            if row.maxY > 0.895 && pctHint == nil {
                warning = "底边疑似裁切，请核对"
            }

            // Anti-adhesion checksum using percentageHint × stageHeaderHours!
            // Catches cases like "词汇妙趣屋1" + "3.1 小时" merged by OCR into "词汇妙趣屋" + "13.1 小时".
            if let pct = pctHint, pct > 0, let stageTotal = stageHeaderHours, stageTotal >= 5.0 {
                let expected = stageTotal * (Double(pct) / 100.0)
                let tolerance = max(0.75, stageTotal * 0.018)
                if abs(parsedHours - expected) > tolerance {
                    if let corrected = attemptSplitAdheredDigit(
                        title: rawTitle,
                        hours: parsedHours,
                        expectedHours: expected,
                        tolerance: tolerance
                    ) {
                        rawTitle = corrected.title
                        parsedHours = corrected.hours
                        warning = "已校正数字粘连，请核对"
                    } else if parsedHours > expected * 2.0 && abs(parsedHours - expected) > 1.5 {
                        warning = "时长与占比偏差较大，请核对"
                    }
                }
            }

            // Donut recovery: back-fill truncated `...` titles AND refine integer-rounded >= 10h values
            var resolvedTitle = rawTitle
            if let matchedDonut = matchDonutCandidate(
                rawTitle: rawTitle,
                parsedHours: parsedHours,
                candidates: donutCandidates
            ) {
                if rawTitle.hasSuffix("...") || rawTitle.hasSuffix("…") || matchedDonut.title.count > rawTitle.count {
                    resolvedTitle = matchedDonut.title
                }
                if parsedHours >= 10.0,
                   abs(parsedHours - parsedHours.rounded()) < 0.001,
                   abs(matchedDonut.hours - parsedHours) <= 0.55 {
                    parsedHours = matchedDonut.hours
                }
            }

            // Stage-context series & category matching
            let match = matchSeriesAndCategory(title: resolvedTitle, stageId: stageId, roadmap: roadmap)
            let durationMin = max(1, Int((parsedHours * 60.0).rounded()))
            let fingerprint = makeFingerprint(stageId: stageId, title: resolvedTitle, durationMin: durationMin)

            let item = IHourParsedItem(
                rawTitle: rawTitle,
                resolvedTitle: resolvedTitle,
                durationMin: durationMin,
                parsedHours: parsedHours,
                percentageHint: pctHint,
                stageId: stageId,
                matchedSeriesId: match.seriesId,
                categoryKey: match.categoryKey,
                confidenceWarning: warning,
                isSelected: true,
                externalFingerprint: fingerprint
            )
            results.append(PositionedItem(rowY: row.centerY, isLeftColumn: isLeft, item: item))
        }

        return results
    }

    private static func extractNameAndHours(from rowBlocks: [OCRTextBlock]) -> (String, Double)? {
        guard !rowBlocks.isEmpty else { return nil }

        // Case A: Separate blocks — rightmost block(s) contain the duration (e.g. ["6", "小时"] or ["3.9 小时"])
        if rowBlocks.count >= 2 {
            // Try last 2 blocks combined (e.g., "3.9" + "小时")
            if rowBlocks.count >= 3 {
                let tail2 = "\(rowBlocks[rowBlocks.count - 2].text) \(rowBlocks[rowBlocks.count - 1].text)"
                if let hrs = parsePureHoursToken(tail2) {
                    let title = rowBlocks.dropLast(2).map(\.text).joined(separator: " ")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if !title.isEmpty {
                        return (title, hrs)
                    }
                }
            }
            // Try last 1 block (e.g., "3.9 小时" or "21.9小时")
            let lastText = rowBlocks[rowBlocks.count - 1].text
            if let hrs = parsePureHoursToken(lastText) {
                let title = rowBlocks.dropLast(1).map(\.text).joined(separator: " ")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !title.isEmpty {
                    return (title, hrs)
                }
            }
            // Sometimes "小时" is alone at the end and the number is adhered to the title block!
            if lastText == "小时" || lastText == "分钟" || lastText == "h" || lastText == "H" {
                let merged = rowBlocks.map(\.text).joined(separator: " ")
                if let pair = splitMergedTitleAndDuration(merged) {
                    return pair
                }
            }
        }

        // Case B: Everything merged into a single string (e.g., "巴塔木口语14.4 小时" or "词汇妙趣屋1 3.1 小时")
        let joined = rowBlocks.map(\.text).joined(separator: " ")
        return splitMergedTitleAndDuration(joined)
    }

    private static func splitMergedTitleAndDuration(_ text: String) -> (String, Double)? {
        // 1. Combined hours + minutes: e.g. "古力小超人 1小时20分"
        if let m = firstRegexMatch(#"^(.+?)\s*(\d+)\s*小时\s*(\d+)\s*分(?:钟)?$"#, in: text),
           m.count > 3, let h = Double(m[2]), let mins = Double(m[3]) {
            let title = cleanExtractedTitle(m[1])
            let total = h + mins / 60.0
            if !title.isEmpty && total > 0 {
                return (title, total)
            }
        }

        // 2. Trailing hours: e.g. "TPR 0.5h ...6.2 小时" or "词汇妙趣屋1 3.1 小时"
        // Anchored to end of string so embedded "0.5h" in title is preserved!
        if let m = firstRegexMatch(#"^(.+?)\s*(\d+(?:\.\d+)?)\s*(?:小时|h|H)$"#, in: text),
           m.count > 2, let hrs = Double(m[2]), hrs > 0 {
            let title = cleanExtractedTitle(m[1])
            if !title.isEmpty {
                return (title, hrs)
            }
        }

        // 3. Trailing minutes: e.g. "培生分级 30 分钟"
        if let m = firstRegexMatch(#"^(.+?)\s*(\d+)\s*(?:分钟|分|min|m)$"#, in: text),
           m.count > 2, let mins = Double(m[2]), mins > 0 {
            let title = cleanExtractedTitle(m[1])
            if !title.isEmpty {
                return (title, mins / 60.0)
            }
        }

        return nil
    }

    /// If OCR adhered a trailing series level digit (1-9) to the duration (e.g., `词汇妙趣屋` + `13.1` when expected is `3.1`),
    /// try moving the leading digit back onto the title and verify against percentage checksum.
    private static func attemptSplitAdheredDigit(
        title: String,
        hours: Double,
        expectedHours: Double,
        tolerance: Double
    ) -> (title: String, hours: Double)? {
        // Format hours string cleanly (e.g. 13.1 -> "13.1", 12 -> "12")
        let str = abs(hours - hours.rounded()) < 0.001
            ? String(Int(hours.rounded()))
            : String(format: "%.1f", hours)

        guard str.count >= 2, let firstChar = str.first, firstChar.isNumber else { return nil }
        let remainder = String(str.dropFirst())
        guard let candidate = Double(remainder), candidate > 0 else { return nil }

        if abs(candidate - expectedHours) <= tolerance {
            return (title + String(firstChar), candidate)
        }
        return nil
    }

    private static func matchDonutCandidate(
        rawTitle: String,
        parsedHours: Double,
        candidates: [DonutCandidate]
    ) -> DonutCandidate? {
        let stripped = rawTitle
            .replacingOccurrences(of: "...", with: "")
            .replacingOccurrences(of: "…", with: "")
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "（(")))
            .lowercased()
        guard stripped.count >= 2 else { return nil }

        var best: (DonutCandidate, Int)? = nil
        for cand in candidates {
            let candLower = cand.title.lowercased()
            let hoursDiff = abs(cand.hours - parsedHours)
            guard hoursDiff <= 0.65 else { continue }

            var score = 0
            if candLower == stripped {
                score = 100
            } else if candLower.hasPrefix(stripped) {
                score = 80 + min(15, stripped.count)
            } else if stripped.count >= 4 && candLower.contains(stripped.prefix(4)) {
                score = 60
            }

            if score > 0 {
                if best == nil || score > best!.1 {
                    best = (cand, score)
                }
            }
        }
        return best?.0
    }

    // MARK: Series & Category Matching (Stage-Context Disambiguation + Parent Aliases)

    public static func matchSeriesAndCategory(
        title: String,
        stageId: String,
        roadmap: RoadmapSeed
    ) -> (seriesId: String?, categoryKey: CategoryKey) {
        let normalized = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = normalized.lowercased()

        // Skip forcing a single series for obvious multi-series bundled buckets (e.g. "大分级 raz 海尼曼全景plus 118")
        if isBundledBucket(lower) {
            return (nil, inferCategory(from: lower))
        }

        // 1. Try matching within the target stage first (best disambiguation for Wow English / Super Hammy / RAZ / 培生 / 小小优趣)
        if let stage = roadmap.stage(id: stageId) {
            if let matched = matchSeriesInList(normalized: normalized, lower: lower, seriesList: stage.series) {
                return (matched.id, matched.categoryKey)
            }
        }

        // 2. Try matching across all stages (for books the parent placed in a different stage, e.g. 动物王国大冒险 in stage-1)
        let allMatched = roadmap.allSeries.filter { seriesMatches(normalized: normalized, lower: lower, series: $0) }
        if allMatched.count == 1, let only = allMatched.first {
            return (only.id, only.categoryKey)
        }
        if let inTargetStage = allMatched.first(where: { s in
            roadmap.stage(id: stageId)?.series.contains(where: { $0.id == s.id }) == true
        }) {
            return (inTargetStage.id, inTargetStage.categoryKey)
        }
        if let first = allMatched.first {
            return (first.id, first.categoryKey)
        }

        return (nil, inferCategory(from: lower))
    }

    private static func isBundledBucket(_ lower: String) -> Bool {
        let keywords = ["raz", "海尼曼", "大猫", "小书虫", "hammy", "培生", "古力", "q-play", "qplay"]
        let hitCount = keywords.filter { lower.contains($0) }.count
        return hitCount >= 2 || lower.contains("大分级") || lower.contains("小分级")
    }

    private static func matchSeriesInList(
        normalized: String,
        lower: String,
        seriesList: [RoadmapSeries]
    ) -> RoadmapSeries? {
        let candidates = seriesList.filter { seriesMatches(normalized: normalized, lower: lower, series: $0) }
        if candidates.count == 1 {
            return candidates.first
        }
        if candidates.count > 1 {
            // Prefer exact sub-level or name containment match
            if let exact = candidates.first(where: {
                let sLower = $0.name.lowercased()
                return lower == sLower || lower.contains(sLower) || sLower.contains(lower)
            }) {
                return exact
            }
            // Prefer animation if title mentions 动画
            if lower.contains("动画"), let anim = candidates.first(where: { $0.categoryKey == .animation }) {
                return anim
            }
            return candidates.first
        }
        return nil
    }

    private static func seriesMatches(normalized: String, lower: String, series: RoadmapSeries) -> Bool {
        // 1. Official roadmap dirRegex
        if let regex = try? NSRegularExpression(pattern: series.matchRule.dirRegex, options: [.caseInsensitive]) {
            let range = NSRange(normalized.startIndex..<normalized.endIndex, in: normalized)
            if regex.firstMatch(in: normalized, options: [], range: range) != nil {
                return true
            }
        }

        // 2. Direct name containment (stripped of punctuation)
        let sCompact = compactKey(series.name)
        let tCompact = compactKey(normalized)
        if tCompact.count >= 3 && (sCompact.contains(tCompact) || tCompact.contains(sCompact)) {
            return true
        }

        // 3. Curated parent shorthand & common typo aliases
        let aliases: [(pattern: String, seriesKeyword: String)] = [
            (#"super\s*h[au]m"#, "super hammy"),
            (#"buddy\s*read"#, "buddy readers"),
            (#"妙趣屋"#, "培生词汇妙趣屋"),
            (#"启明星"#, "培生启明星"),
            (#"牛津(?:阅读)?树"#, "牛津"),
            (#"大猫"#, "大猫"),
            (#"海尼曼"#, "海尼曼"),
            (#"小书虫"#, "小书虫"),
            (#"巴塔木"#, "巴塔木"),
            (#"big\s*muzzy"#, "big muzzy"),
            (#"wow\s*english"#, "wow english"),
            (#"q[\-\s]?play|奇闻妙想国|奇问妙想国"#, "qplay"),
            (#"佩奇|peppa"#, "佩奇"),
            (#"丽声冒险岛"#, "丽声冒险岛"),
            (#"女巫温迪"#, "女巫温迪"),
            (#"青蛙蟾蜍|青蛙和蟾蜍"#, "青蛙")
        ]

        let seriesLower = series.name.lowercased()
        for alias in aliases {
            if seriesLower.contains(alias.seriesKeyword),
               firstRegexMatch(alias.pattern, in: lower) != nil {
                return true
            }
        }

        return false
    }

    public static func inferCategory(from lowerTitle: String) -> CategoryKey {
        if lowerTitle.contains("动画") || lowerTitle.contains("佩奇") || lowerTitle.contains("peppa") ||
            lowerTitle.contains("wow") || lowerTitle.contains("muzzy") || lowerTitle.contains("动物王国") {
            return .animation
        }
        if lowerTitle.contains("分级") || lowerTitle.contains("raz") || lowerTitle.contains("海尼曼") ||
            lowerTitle.contains("培生") || lowerTitle.contains("妙趣屋") || lowerTitle.contains("启明星") ||
            lowerTitle.contains("牛津") || lowerTitle.contains("大猫") || lowerTitle.contains("小书虫") ||
            lowerTitle.contains("hammy") || lowerTitle.contains("hummy") || lowerTitle.contains("buddy") ||
            lowerTitle.contains("高频词") || lowerTitle.contains("阅读") {
            return .graded
        }
        if lowerTitle.contains("app") || lowerTitle.contains("优趣") || lowerTitle.contains("斑马") ||
            lowerTitle.contains("口语") || lowerTitle.contains("苹果英语") {
            return .app
        }
        if lowerTitle.contains("童谣") || lowerTitle.contains("tpr") || lowerTitle.contains("百科") ||
            lowerTitle.contains("绘本") || lowerTitle.contains("拉玛") {
            return .storybook
        }
        return .explore
    }

    // MARK: Utilities

    private static func clusterIntoRows(_ blocks: [OCRTextBlock], yTolerance: Double) -> [[OCRTextBlock]] {
        var rows: [[OCRTextBlock]] = []
        for block in blocks {
            if let idx = rows.firstIndex(where: { row in
                let avgY = row.map(\.centerY).reduce(0, +) / Double(row.count)
                return abs(block.centerY - avgY) <= yTolerance
            }) {
                rows[idx].append(block)
            } else {
                rows.append([block])
            }
        }
        return rows.sorted { lhs, rhs in
            let ly = lhs.map(\.centerY).reduce(0, +) / Double(lhs.count)
            let ry = rhs.map(\.centerY).reduce(0, +) / Double(rhs.count)
            return ly < ry
        }
    }

    private static func parsePurePercentage(_ text: String) -> Int? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let m = firstRegexMatch(#"^(\d{1,3})\s*%$"#, in: trimmed), m.count > 1 else {
            return nil
        }
        return Int(m[1])
    }

    private static func isPurePercentage(_ text: String) -> Bool {
        parsePurePercentage(text) != nil
    }

    private static func parsePureHoursToken(_ text: String) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let m = firstRegexMatch(#"^(\d+)\s*小时\s*(\d+)\s*分(?:钟)?$"#, in: trimmed),
           m.count > 2, let h = Double(m[1]), let mins = Double(m[2]) {
            return h + mins / 60.0
        }
        if let m = firstRegexMatch(#"^(\d+(?:\.\d+)?)\s*(?:小时|h|H)$"#, in: trimmed),
           m.count > 1, let h = Double(m[1]), h > 0 {
            return h
        }
        if let m = firstRegexMatch(#"^(\d+)\s*(?:分钟|分|min|m)$"#, in: trimmed),
           m.count > 1, let mins = Double(m[1]), mins > 0 {
            return mins / 60.0
        }
        return nil
    }

    private static func parseTrailingHours(from text: String) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let m = firstRegexMatch(#"(\d+(?:\.\d+)?)\s*(?:小时|h|H)$"#, in: trimmed),
           m.count > 1, let h = Double(m[1]), h > 0 {
            return h
        }
        if let m = firstRegexMatch(#"(\d+)\s*(?:分钟|分|min|m)$"#, in: trimmed),
           m.count > 1, let mins = Double(m[1]), mins > 0 {
            return mins / 60.0
        }
        return nil
    }

    private static func stripTrailingDuration(from text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let regex = try? NSRegularExpression(pattern: #"\s*\d+(?:\.\d+)?\s*(?:小时|分钟)$"#, options: []) else {
            return trimmed
        }
        let range = NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)
        return regex.stringByReplacingMatches(in: trimmed, options: [], range: range, withTemplate: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func cleanExtractedTitle(_ raw: String) -> String {
        raw.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "·|:：")))
    }

    private static func normalizeSpaces(_ text: String) -> String {
        text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func compactKey(_ text: String) -> String {
        text.lowercased()
            .replacingOccurrences(of: #"[\s\.\…\-\–\—\_\/\(\)（）]+"#, with: "", options: .regularExpression)
    }

    private static func findDuplicateIndex(_ item: IHourParsedItem, in list: [IHourParsedItem]) -> Int? {
        let keyA = compactKey(item.resolvedTitle)
        let prefixA = String(keyA.prefix(4))
        for (idx, existing) in list.enumerated() {
            guard existing.stageId == item.stageId else { continue }
            if abs(existing.durationMin - item.durationMin) > 3 { continue }
            let keyB = compactKey(existing.resolvedTitle)
            if keyA == keyB { return idx }
            if prefixA.count >= 3 && (keyB.hasPrefix(prefixA) || keyA.hasPrefix(String(keyB.prefix(4)))) {
                return idx
            }
        }
        return nil
    }

    public static func makeFingerprint(stageId: String, title: String, durationMin: Int) -> String {
        "ihour:\(stageId):\(compactKey(title)):\(durationMin)"
    }

    private static func formatCompactHours(_ hours: Double) -> String {
        abs(hours - hours.rounded()) < 0.05
            ? String(format: "%.0f", hours)
            : String(format: "%.1f", hours)
    }

    private static func firstRegexMatch(_ pattern: String, in text: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return nil
        }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, options: [], range: range) else {
            return nil
        }
        var groups: [String] = []
        for idx in 0..<match.numberOfRanges {
            let r = match.range(at: idx)
            if let swiftRange = Range(r, in: text) {
                groups.append(String(text[swiftRange]))
            } else {
                groups.append("")
            }
        }
        return groups
    }
}
