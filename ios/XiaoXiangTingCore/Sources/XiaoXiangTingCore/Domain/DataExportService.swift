import Foundation

// MARK: - Data Export & Generic CSV Import Service (Pure Swift, Zero External Dependencies)

public enum DataExportService {

    /// Exports all active listening summaries, companion logs, and historical baseline records
    /// as a UTF-8 with BOM CSV string so Excel / WPS / Numbers open Chinese text cleanly.
    public static func exportCSV(
        audioSummaries: [AudioListeningSummary],
        companionLogs: [CompanionLogRecord],
        baselineLogs: [BaselineLogRecord],
        tracksById: [String: TrackRecord],
        roadmap: RoadmapSeed
    ) -> String {
        var lines: [String] = []
        // UTF-8 BOM + Header
        lines.append("\u{FEFF}类型,日期,阶段,分类,系列,标题,时长(分钟),时长(小时),来源")

        // 1. Audio listening summaries
        for item in audioSummaries.sorted(by: { $0.logicalDate > $1.logicalDate }) {
            let stageName = roadmap.stage(id: item.stageId)?.name ?? item.stageId
            let series = roadmap.series(id: item.seriesId)
            let catName = series?.categoryKey.displayName ?? CategoryKey.explore.displayName
            let seriesName = series?.name ?? item.seriesId
            let title = tracksById[item.trackId]?.displayTitle ?? seriesName
            let minutes = item.roundedMinutes
            let hoursStr = String(format: "%.2f", Double(item.totalEffectiveSec) / 3600.0)
            lines.append(csvRow([
                "音频熏听", item.logicalDate, stageName, catName, seriesName, title, "\(minutes)", hoursStr, "小象听"
            ]))
        }

        // 2. Companion reading/watching logs
        for log in companionLogs where !log.isDeleted {
            let stageName = roadmap.stage(id: log.stageId)?.name ?? log.stageId
            let seriesName = log.seriesId.flatMap { roadmap.series(id: $0)?.name } ?? ""
            let hoursStr = String(format: "%.2f", Double(log.durationMin) / 60.0)
            lines.append(csvRow([
                "陪读记录", log.logicalDate, stageName, log.categoryKey.displayName, seriesName, log.title, "\(log.durationMin)", hoursStr, "小象听"
            ]))
        }

        // 3. Historical baseline carry-over logs
        for base in baselineLogs where !base.isDeleted {
            let stageName = roadmap.stage(id: base.stageId)?.name ?? base.stageId
            let seriesName = base.seriesId.flatMap { roadmap.series(id: $0)?.name } ?? ""
            let hoursStr = String(format: "%.2f", Double(base.durationMin) / 60.0)
            lines.append(csvRow([
                "历史结转", "", stageName, base.categoryKey.displayName, seriesName, base.title, "\(base.durationMin)", hoursStr, base.source.displayName
            ]))
        }

        return lines.joined(separator: "\n")
    }

    /// Exports the complete append-only Event Sourcing log as lossless JSONL.
    public static func exportEventsJSONL(_ events: [EventRecord]) throws -> String {
        try EventJSONLCodec.encodeLines(events)
    }

    /// Parses a generic CSV (including XiaoXiangTing exported CSV or custom spreadsheets)
    /// into reviewable `IHourParseResult` sections ready for baseline import.
    public static func parseCSVForBaselineImport(
        _ csvText: String,
        roadmap: RoadmapSeed,
        defaultStageId: String = "stage-1"
    ) -> IHourParseResult {
        let strippedBOM = csvText.hasPrefix("\u{FEFF}") ? String(csvText.dropFirst()) : csvText
        let rows = parseCSVRows(strippedBOM)
        guard rows.count >= 2 else {
            return IHourParseResult(warnings: ["表格为空或缺少数据行"])
        }

        let header = rows[0].map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }

        let titleCol = header.firstIndex(where: {
            $0.contains("标题") || $0.contains("项目") || $0.contains("名称") || $0.contains("书名") || $0 == "title" || $0 == "name" || $0 == "project"
        })
        let stageCol = header.firstIndex(where: { $0.contains("阶段") || $0 == "stage" })
        let minutesCol = header.firstIndex(where: {
            $0.contains("分钟") || $0 == "minutes" || $0 == "duration_min"
        })
        let hoursCol = header.firstIndex(where: {
            $0.contains("小时") || $0 == "hours" || $0 == "duration_hours"
        })
        let durationCol = header.firstIndex(where: {
            $0 == "时长" || $0 == "duration"
        })

        guard let resolvedTitleCol = titleCol, (minutesCol != nil || hoursCol != nil || durationCol != nil) else {
            return IHourParseResult(warnings: ["未找到标题或时长列"])
        }

        var groupedByStage: [String: [IHourParsedItem]] = [:]
        var stageOrder: [String] = []

        for row in rows.dropFirst() {
            guard resolvedTitleCol < row.count else { continue }
            let rawTitle = row[resolvedTitleCol].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !rawTitle.isEmpty else { continue }

            var minutes: Int? = nil
            if let mc = minutesCol, mc < row.count, let v = Double(row[mc].trimmingCharacters(in: .whitespacesAndNewlines)), v > 0 {
                minutes = max(1, Int(v.rounded()))
            } else if let hc = hoursCol, hc < row.count, let v = Double(row[hc].trimmingCharacters(in: .whitespacesAndNewlines)), v > 0 {
                minutes = max(1, Int((v * 60.0).rounded()))
            } else if let dc = durationCol, dc < row.count {
                let rawDur = row[dc].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if rawDur.hasSuffix("h") || rawDur.hasSuffix("小时") {
                    let numStr = rawDur.replacingOccurrences(of: "小时", with: "").replacingOccurrences(of: "h", with: "").trimmingCharacters(in: .whitespaces)
                    if let v = Double(numStr), v > 0 { minutes = max(1, Int((v * 60.0).rounded())) }
                } else if let v = Double(rawDur.replacingOccurrences(of: "分钟", with: "").replacingOccurrences(of: "m", with: "").trimmingCharacters(in: .whitespaces)), v > 0 {
                    minutes = max(1, Int(v.rounded()))
                }
            }

            guard let durMin = minutes, durMin > 0 else { continue }

            let stageText = (stageCol != nil && stageCol! < row.count) ? row[stageCol!] : ""
            let stageId = IHourOCRParser.inferStageId(from: stageText, roadmap: roadmap, fallback: nil)
                ?? IHourOCRParser.inferStageId(from: rawTitle, roadmap: roadmap, fallback: defaultStageId)
                ?? defaultStageId

            let match = IHourOCRParser.matchSeriesAndCategory(title: rawTitle, stageId: stageId, roadmap: roadmap)
            let hours = Double(durMin) / 60.0
            let fp = "csv:\(stageId):\(rawTitle.lowercased()):\(durMin)"

            let item = IHourParsedItem(
                rawTitle: rawTitle,
                resolvedTitle: rawTitle,
                durationMin: durMin,
                parsedHours: hours,
                percentageHint: nil,
                stageId: stageId,
                matchedSeriesId: match.seriesId,
                categoryKey: match.categoryKey,
                confidenceWarning: nil,
                isSelected: true,
                externalFingerprint: fp
            )

            if groupedByStage[stageId] == nil {
                stageOrder.append(stageId)
            }
            groupedByStage[stageId, default: []].append(item)
        }

        let sections: [IHourParsedStageSection] = stageOrder.compactMap { sid in
            guard let items = groupedByStage[sid], !items.isEmpty else { return nil }
            let stageName = roadmap.stage(id: sid)?.name ?? sid
            let totalHrs = Double(items.reduce(0) { $0 + $1.durationMin }) / 60.0
            return IHourParsedStageSection(
                rawHeaderTitle: stageName,
                stageId: sid,
                headerHours: totalHrs,
                items: items
            )
        }

        let overall = sections.reduce(0.0) { $0 + $1.totalHours }
        return IHourParseResult(
            overallTotalHours: overall > 0 ? overall : nil,
            recordedDaysHint: nil,
            sections: sections,
            warnings: sections.isEmpty ? ["未解析出有效时长记录"] : []
        )
    }

    // MARK: CSV Encoding / Decoding Helpers (RFC 4180)

    private static func csvRow(_ fields: [String]) -> String {
        fields.map { field in
            if field.contains(",") || field.contains("\"") || field.contains("\n") || field.contains("\r") {
                let escaped = field.replacingOccurrences(of: "\"", with: "\"\"")
                return "\"\(escaped)\""
            }
            return field
        }.joined(separator: ",")
    }

    private static func parseCSVRows(_ input: String) -> [[String]] {
        var rows: [[String]] = []
        var currentRow: [String] = []
        var currentField = ""
        var inQuotes = false
        let chars = Array(input)
        var i = 0

        while i < chars.count {
            let c = chars[i]
            if inQuotes {
                if c == "\"" {
                    if i + 1 < chars.count && chars[i + 1] == "\"" {
                        currentField.append("\"")
                        i += 1
                    } else {
                        inQuotes = false
                    }
                } else {
                    currentField.append(c)
                }
            } else {
                if c == "\"" {
                    inQuotes = true
                } else if c == "," {
                    currentRow.append(currentField)
                    currentField = ""
                } else if c == "\n" || c == "\r" {
                    if c == "\r" && i + 1 < chars.count && chars[i + 1] == "\n" {
                        i += 1
                    }
                    currentRow.append(currentField)
                    currentField = ""
                    if currentRow.contains(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) {
                        rows.append(currentRow)
                    }
                    currentRow = []
                } else {
                    currentField.append(c)
                }
            }
            i += 1
        }

        if !currentField.isEmpty || !currentRow.isEmpty {
            currentRow.append(currentField)
            if currentRow.contains(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) {
                rows.append(currentRow)
            }
        }
        return rows
    }
}
