import Foundation

// MARK: - Core Enums

public enum CategoryKey: String, Codable, Sendable, CaseIterable, Identifiable, Hashable {
    case animation
    case storybook
    case graded
    case app
    case explore

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .animation: return "动画"
        case .storybook: return "绘本"
        case .graded: return "分级"
        case .app: return "融合 APP"
        case .explore: return "趣味拓展"
        }
    }
}

public enum SkyMood: String, Codable, Sendable, CaseIterable, Identifiable, Hashable {
    case morning
    case afternoon
    case night

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .morning: return "早安晴空"
        case .afternoon: return "午后暖阳"
        case .night: return "晚安星空"
        }
    }

    /// 05:00-13:59 morning, 14:00-18:59 afternoon, 19:00-04:59 night
    public static func forDate(_ date: Date, calendar: Calendar = .current) -> SkyMood {
        let hour = calendar.component(.hour, from: date)
        switch hour {
        case 5..<14:
            return .morning
        case 14..<19:
            return .afternoon
        default:
            return .night
        }
    }
}

public enum AppearancePreference: String, Codable, Sendable, CaseIterable, Identifiable, Hashable {
    case auto
    case morning
    case afternoon
    case night

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .auto: return "自动"
        case .morning: return "晴空"
        case .afternoon: return "暖阳"
        case .night: return "星空"
        }
    }

    public func resolvedMood(at date: Date = Date(), calendar: Calendar = .current) -> SkyMood {
        switch self {
        case .auto:
            return SkyMood.forDate(date, calendar: calendar)
        case .morning:
            return .morning
        case .afternoon:
            return .afternoon
        case .night:
            return .night
        }
    }
}

public enum PlaybackSourceType: String, Codable, Sendable, CaseIterable, Hashable {
    case daily
    case series
    case free
}

public enum DeviceMode: String, Codable, Sendable, CaseIterable, Hashable {
    case local
    case xiaomusic
}

public enum SleepTimerOption: String, Codable, Sendable, CaseIterable, Identifiable, Hashable {
    case off
    case min15
    case min30
    case endOfTrack

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .off: return "关闭"
        case .min15: return "15 分钟"
        case .min30: return "30 分钟"
        case .endOfTrack: return "播完本首"
        }
    }

    public var durationSeconds: TimeInterval? {
        switch self {
        case .off, .endOfTrack: return nil
        case .min15: return 15 * 60
        case .min30: return 30 * 60
        }
    }
}

public enum LoopMode: String, Codable, Sendable, CaseIterable, Identifiable, Hashable {
    case order
    case repeat3
    case repeat1

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .order: return "顺序播放"
        case .repeat3: return "单曲 3 遍"
        case .repeat1: return "单曲循环"
        }
    }

    public var next: LoopMode {
        switch self {
        case .order: return .repeat3
        case .repeat3: return .repeat1
        case .repeat1: return .order
        }
    }
}

public enum PlaybackRateOption: Double, Codable, Sendable, CaseIterable, Identifiable, Hashable {
    case slow = 0.8
    case normal = 1.0
    case fast = 1.2

    public var id: Double { rawValue }

    public var displayName: String {
        String(format: "%.1fx", rawValue)
    }
}

public enum CachePinLevel: String, Codable, Sendable, CaseIterable, Comparable, Hashable {
    case auto
    case queue
    case series

    public var priority: Int {
        switch self {
        case .auto: return 0
        case .queue: return 1
        case .series: return 2
        }
    }

    public static func < (lhs: CachePinLevel, rhs: CachePinLevel) -> Bool {
        lhs.priority < rhs.priority
    }
}

public enum CacheQuotaOption: Int64, Codable, Sendable, CaseIterable, Identifiable, Hashable {
    case mb500 = 524_288_000
    case gb1 = 1_073_741_824
    case gb2 = 2_147_483_648
    case gb5 = 5_368_709_120

    public var id: Int64 { rawValue }

    public var displayName: String {
        switch self {
        case .mb500: return "500MB"
        case .gb1: return "1GB"
        case .gb2: return "2GB"
        case .gb5: return "5GB"
        }
    }
}

public enum NetworkEndpointMode: String, Codable, Sendable, CaseIterable, Hashable {
    case lan
    case wan
    case offline

    public var displayName: String {
        switch self {
        case .lan: return "内网"
        case .wan: return "外网"
        case .offline: return "离线"
        }
    }
}

public enum AudioSourceKind: String, Codable, Sendable, CaseIterable, Identifiable, Hashable {
    case local
    case baiduPan
    case webdav
    case demo

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .local: return "手机本地"
        case .baiduPan: return "百度网盘"
        case .webdav: return "家庭云盘"
        case .demo: return "示例体验"
        }
    }
}

public enum SyncMode: String, Codable, Sendable, CaseIterable, Identifiable, Hashable {
    case localOnly
    case iCloud
    case webdav

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .localOnly: return "仅本机"
        case .iCloud: return "iCloud"
        case .webdav: return "家庭云盘"
        }
    }

    public var shortDescription: String {
        switch self {
        case .localOnly: return "保存在这台设备，无需配置"
        case .iCloud: return "同 Apple ID 设备自动同步"
        case .webdav: return "通过家庭云盘跨设备同步"
        }
    }
}

// MARK: - Roadmap Seed Models (Matches shared/roadmap_seed.json 100%)

public struct RoadmapSeed: Codable, Sendable, Equatable, Hashable {
    public var schemaVersion: String
    public var roadmapName: String
    public var updatedAt: String
    public var matchingContract: MatchingContract
    public var globalScannerRules: GlobalScannerRules
    public var categoryStyles: [String: CategoryStyle]
    public var stages: [RoadmapStage]

    public init(
        schemaVersion: String,
        roadmapName: String,
        updatedAt: String,
        matchingContract: MatchingContract,
        globalScannerRules: GlobalScannerRules,
        categoryStyles: [String: CategoryStyle],
        stages: [RoadmapStage]
    ) {
        self.schemaVersion = schemaVersion
        self.roadmapName = roadmapName
        self.updatedAt = updatedAt
        self.matchingContract = matchingContract
        self.globalScannerRules = globalScannerRules
        self.categoryStyles = categoryStyles
        self.stages = stages
    }

    public static func decode(from data: Data) throws -> RoadmapSeed {
        try JSONDecoder().decode(RoadmapSeed.self, from: data)
    }

    public static func load(from url: URL) throws -> RoadmapSeed {
        let data = try Data(contentsOf: url)
        return try decode(from: data)
    }

    public var orderedStages: [RoadmapStage] {
        stages.sorted { $0.order < $1.order }
    }

    public var allSeries: [RoadmapSeries] {
        orderedStages.flatMap(\.series)
    }

    public func stage(id: String) -> RoadmapStage? {
        stages.first { $0.id == id }
    }

    public func series(id: String) -> RoadmapSeries? {
        for stage in stages {
            if let found = stage.series.first(where: { $0.id == id }) {
                return found
            }
        }
        return nil
    }

    public func stageForSeries(id: String) -> RoadmapStage? {
        stages.first { stage in
            stage.series.contains { $0.id == id }
        }
    }

    public func categoryStyle(for key: CategoryKey) -> CategoryStyle? {
        categoryStyles[key.rawValue]
    }
}

public struct MatchingContract: Codable, Sendable, Equatable, Hashable {
    public var matchScope: String
    public var wordBoundaryRequiredForLatin: Bool
    public var conflictResolutionOrder: [String]
    public var filenameLeadingLevelPrefixRegex: String

    public init(
        matchScope: String,
        wordBoundaryRequiredForLatin: Bool,
        conflictResolutionOrder: [String],
        filenameLeadingLevelPrefixRegex: String
    ) {
        self.matchScope = matchScope
        self.wordBoundaryRequiredForLatin = wordBoundaryRequiredForLatin
        self.conflictResolutionOrder = conflictResolutionOrder
        self.filenameLeadingLevelPrefixRegex = filenameLeadingLevelPrefixRegex
    }
}

public struct GlobalScannerRules: Codable, Sendable, Equatable, Hashable {
    public var supportedAudioExtensions: [String]
    public var ignoreDirectoryWithAudioExt: Bool
    public var normalizeUnicodeDashes: [String]
    public var excludeFilenameKeywords: [String]
    public var ignoreHiddenPrefixes: [String]

    public init(
        supportedAudioExtensions: [String],
        ignoreDirectoryWithAudioExt: Bool,
        normalizeUnicodeDashes: [String],
        excludeFilenameKeywords: [String],
        ignoreHiddenPrefixes: [String]
    ) {
        self.supportedAudioExtensions = supportedAudioExtensions
        self.ignoreDirectoryWithAudioExt = ignoreDirectoryWithAudioExt
        self.normalizeUnicodeDashes = normalizeUnicodeDashes
        self.excludeFilenameKeywords = excludeFilenameKeywords
        self.ignoreHiddenPrefixes = ignoreHiddenPrefixes
    }
}

public struct CategoryStyle: Codable, Sendable, Equatable, Hashable {
    public var label: String
    public var iconKey: String
    public var iconAsset: String
    public var lightTile: String
    public var darkTile: String
    public var lightText: String
    public var darkText: String
    public var gradientFrom: String
    public var gradientTo: String

    public init(
        label: String,
        iconKey: String,
        iconAsset: String,
        lightTile: String,
        darkTile: String,
        lightText: String,
        darkText: String,
        gradientFrom: String,
        gradientTo: String
    ) {
        self.label = label
        self.iconKey = iconKey
        self.iconAsset = iconAsset
        self.lightTile = lightTile
        self.darkTile = darkTile
        self.lightText = lightText
        self.darkText = darkText
        self.gradientFrom = gradientFrom
        self.gradientTo = gradientTo
    }
}

public struct StageTheme: Codable, Sendable, Equatable, Hashable {
    public var name: String
    public var dot: String
    public var lightBg: String
    public var lightText: String
    public var darkBg: String
    public var darkText: String
    public var from: String
    public var to: String

    public init(
        name: String,
        dot: String,
        lightBg: String,
        lightText: String,
        darkBg: String,
        darkText: String,
        from: String,
        to: String
    ) {
        self.name = name
        self.dot = dot
        self.lightBg = lightBg
        self.lightText = lightText
        self.darkBg = darkBg
        self.darkText = darkText
        self.from = from
        self.to = to
    }
}

public struct SeriesMatchRule: Codable, Sendable, Equatable, Hashable {
    public var dirRegex: String
    public var levelRegex: String?

    public init(dirRegex: String, levelRegex: String? = nil) {
        self.dirRegex = dirRegex
        self.levelRegex = levelRegex
    }
}

public struct RoadmapSeries: Codable, Sendable, Equatable, Hashable, Identifiable {
    public var id: String
    public var name: String
    public var categoryKey: CategoryKey
    public var categoryLabel: String
    public var externalOnly: Bool
    public var subLevels: [String]
    public var matchRule: SeriesMatchRule

    public init(
        id: String,
        name: String,
        categoryKey: CategoryKey,
        categoryLabel: String,
        externalOnly: Bool,
        subLevels: [String],
        matchRule: SeriesMatchRule
    ) {
        self.id = id
        self.name = name
        self.categoryKey = categoryKey
        self.categoryLabel = categoryLabel
        self.externalOnly = externalOnly
        self.subLevels = subLevels
        self.matchRule = matchRule
    }
}

public struct RoadmapStage: Codable, Sendable, Equatable, Hashable, Identifiable {
    public var id: String
    public var order: Int
    public var name: String
    public var vocabRange: String
    public var targetHoursMin: Int?
    public var targetHoursMax: Int?
    public var phaseTarget: String
    public var isBrowseOnly: Bool
    public var theme: StageTheme
    public var series: [RoadmapSeries]

    public init(
        id: String,
        order: Int,
        name: String,
        vocabRange: String,
        targetHoursMin: Int?,
        targetHoursMax: Int?,
        phaseTarget: String,
        isBrowseOnly: Bool,
        theme: StageTheme,
        series: [RoadmapSeries]
    ) {
        self.id = id
        self.order = order
        self.name = name
        self.vocabRange = vocabRange
        self.targetHoursMin = targetHoursMin
        self.targetHoursMax = targetHoursMax
        self.phaseTarget = phaseTarget
        self.isBrowseOnly = isBrowseOnly
        self.theme = theme
        self.series = series
    }
}

// MARK: - Projection & Application Domain Models

public struct TrackRecord: Codable, Sendable, Equatable, Hashable, Identifiable {
    public var id: String
    public var relativePath: String
    public var fileFingerprint: String
    public var fileSizeBytes: Int64
    public var displayTitle: String
    public var stageId: String
    public var seriesId: String
    public var categoryKey: CategoryKey
    public var subLevel: String?
    public var durationSec: Int
    public var isFavorite: Bool
    public var isRead: Bool
    public var isMissing: Bool
    public var cachedLocalPath: String?
    public var sourceKind: AudioSourceKind
    public var localLibraryPath: String?
    public var remoteFileId: String?
    public var updatedAt: Int64

    public init(
        id: String,
        relativePath: String,
        fileFingerprint: String,
        fileSizeBytes: Int64,
        displayTitle: String,
        stageId: String,
        seriesId: String,
        categoryKey: CategoryKey,
        subLevel: String? = nil,
        durationSec: Int = 0,
        isFavorite: Bool = false,
        isRead: Bool = false,
        isMissing: Bool = false,
        cachedLocalPath: String? = nil,
        sourceKind: AudioSourceKind = .webdav,
        localLibraryPath: String? = nil,
        remoteFileId: String? = nil,
        updatedAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) {
        self.id = id
        self.relativePath = relativePath
        self.fileFingerprint = fileFingerprint
        self.fileSizeBytes = fileSizeBytes
        self.displayTitle = displayTitle
        self.stageId = stageId
        self.seriesId = seriesId
        self.categoryKey = categoryKey
        self.subLevel = subLevel
        self.durationSec = durationSec
        self.isFavorite = isFavorite
        self.isRead = isRead
        self.isMissing = isMissing
        self.cachedLocalPath = cachedLocalPath
        self.sourceKind = sourceKind
        self.localLibraryPath = localLibraryPath
        self.remoteFileId = remoteFileId
        self.updatedAt = updatedAt
    }

    public var folderPath: String {
        let normalized = relativePath.hasSuffix("/") ? String(relativePath.dropLast()) : relativePath
        guard let slashIdx = normalized.lastIndex(of: "/") else {
            return "/"
        }
        let parent = String(normalized[..<slashIdx])
        return parent.isEmpty ? "/" : parent
    }

    public var isCachedLocally: Bool {
        if let path = localLibraryPath, !path.isEmpty { return true }
        guard let path = cachedLocalPath, !path.isEmpty else { return false }
        return true
    }
}

public struct ReviewSchedule: Codable, Sendable, Equatable, Hashable, Identifiable {
    public var id: String { trackId }
    public var trackId: String
    public var profileId: String
    public var stepIndex: Int
    public var nextDueDate: String
    public var lastCompletedDate: String?
    public var lastReviewEventId: String?
    public var updatedAt: Int64

    public init(
        trackId: String,
        profileId: String = "default",
        stepIndex: Int,
        nextDueDate: String,
        lastCompletedDate: String? = nil,
        lastReviewEventId: String? = nil,
        updatedAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) {
        self.trackId = trackId
        self.profileId = profileId
        self.stepIndex = stepIndex
        self.nextDueDate = nextDueDate
        self.lastCompletedDate = lastCompletedDate
        self.lastReviewEventId = lastReviewEventId
        self.updatedAt = updatedAt
    }
}

public struct CompanionLogRecord: Codable, Sendable, Equatable, Hashable, Identifiable {
    public var id: String { eventId }
    public var eventId: String
    public var profileId: String
    public var logicalDate: String
    public var stageId: String
    public var seriesId: String?
    public var categoryKey: CategoryKey
    public var durationMin: Int
    public var isCustom: Bool
    public var title: String
    public var linkedTrackIds: [String]
    public var enqueueD1: Bool
    public var isDeleted: Bool
    public var updatedAt: Int64

    public init(
        eventId: String,
        profileId: String = "default",
        logicalDate: String,
        stageId: String,
        seriesId: String? = nil,
        categoryKey: CategoryKey,
        durationMin: Int,
        isCustom: Bool,
        title: String,
        linkedTrackIds: [String] = [],
        enqueueD1: Bool = false,
        isDeleted: Bool = false,
        updatedAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) {
        self.eventId = eventId
        self.profileId = profileId
        self.logicalDate = logicalDate
        self.stageId = stageId
        self.seriesId = seriesId
        self.categoryKey = categoryKey
        self.durationMin = durationMin
        self.isCustom = isCustom
        self.title = title
        self.linkedTrackIds = linkedTrackIds
        self.enqueueD1 = enqueueD1
        self.isDeleted = isDeleted
        self.updatedAt = updatedAt
    }
}

public enum BaselineSource: String, Codable, Sendable, CaseIterable, Identifiable, Hashable {
    case ihourOCR = "ihour_ocr"
    case manual = "manual"
    case csv = "csv"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .ihourOCR: return "iHour 截图"
        case .manual: return "手动结转"
        case .csv: return "表格导入"
        }
    }
}

public struct BaselineLogRecord: Codable, Sendable, Equatable, Hashable, Identifiable {
    public var id: String { eventId }
    public var eventId: String
    public var profileId: String
    public var batchId: String
    public var source: BaselineSource
    public var stageId: String
    public var seriesId: String?
    public var categoryKey: CategoryKey
    public var durationMin: Int
    public var title: String
    public var externalFingerprint: String?
    public var isDeleted: Bool
    public var createdAt: Int64
    public var updatedAt: Int64

    public var durationHours: Double {
        Double(durationMin) / 60.0
    }

    public init(
        eventId: String,
        profileId: String = "default",
        batchId: String,
        source: BaselineSource = .manual,
        stageId: String,
        seriesId: String? = nil,
        categoryKey: CategoryKey = .storybook,
        durationMin: Int,
        title: String,
        externalFingerprint: String? = nil,
        isDeleted: Bool = false,
        createdAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000),
        updatedAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) {
        self.eventId = eventId
        self.profileId = profileId
        self.batchId = batchId
        self.source = source
        self.stageId = stageId
        self.seriesId = seriesId
        self.categoryKey = categoryKey
        self.durationMin = max(1, durationMin)
        self.title = title
        self.externalFingerprint = externalFingerprint
        self.isDeleted = isDeleted
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public struct BaselineBatchSummary: Codable, Sendable, Equatable, Hashable, Identifiable {
    public var id: String { batchId }
    public var batchId: String
    public var source: BaselineSource
    public var itemCount: Int
    public var totalMinutes: Int
    public var createdAt: Int64
    public var eventIds: [String]

    public var totalHours: Double {
        Double(totalMinutes) / 60.0
    }

    public init(
        batchId: String,
        source: BaselineSource,
        itemCount: Int,
        totalMinutes: Int,
        createdAt: Int64,
        eventIds: [String]
    ) {
        self.batchId = batchId
        self.source = source
        self.itemCount = itemCount
        self.totalMinutes = totalMinutes
        self.createdAt = createdAt
        self.eventIds = eventIds
    }
}

/// Aggregated per-track audio listening summary for a given logical date (collapsing
/// 30-second incremental checkpoints into one clean row with exact underlying `eventIds`).
public struct AudioListeningSummary: Codable, Sendable, Equatable, Hashable, Identifiable {
    public var id: String { "\(logicalDate)|\(trackId)|\(stageId)|\(seriesId)" }
    public var profileId: String
    public var logicalDate: String
    public var trackId: String
    public var stageId: String
    public var seriesId: String
    public var totalEffectiveSec: Int
    public var eventIds: [String]
    public var latestCreatedAt: Int64

    public var roundedMinutes: Int {
        max(1, Int((Double(totalEffectiveSec) / 60.0).rounded()))
    }

    public init(
        profileId: String = "default",
        logicalDate: String,
        trackId: String,
        stageId: String,
        seriesId: String,
        totalEffectiveSec: Int,
        eventIds: [String],
        latestCreatedAt: Int64
    ) {
        self.profileId = profileId
        self.logicalDate = logicalDate
        self.trackId = trackId
        self.stageId = stageId
        self.seriesId = seriesId
        self.totalEffectiveSec = max(0, totalEffectiveSec)
        self.eventIds = eventIds
        self.latestCreatedAt = latestCreatedAt
    }
}

public struct FolderBinding: Codable, Sendable, Equatable, Hashable, Identifiable {
    public var id: String { folderPath }
    public var folderPath: String
    public var stageId: String
    public var seriesId: String
    public var categoryKey: CategoryKey
    public var updatedAt: Int64

    public init(
        folderPath: String,
        stageId: String,
        seriesId: String,
        categoryKey: CategoryKey,
        updatedAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) {
        self.folderPath = folderPath
        self.stageId = stageId
        self.seriesId = seriesId
        self.categoryKey = categoryKey
        self.updatedAt = updatedAt
    }

    enum CodingKeys: String, CodingKey {
        case folderPath = "folder_path"
        case stageId = "stage_id"
        case seriesId = "series_id"
        case categoryKey = "category_key"
        case updatedAt = "updated_at"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.folderPath = try container.decode(String.self, forKey: .folderPath)
        self.stageId = try container.decode(String.self, forKey: .stageId)
        self.seriesId = try container.decode(String.self, forKey: .seriesId)
        self.categoryKey = try container.decode(CategoryKey.self, forKey: .categoryKey)
        self.updatedAt = try container.decodeIfPresent(Int64.self, forKey: .updatedAt) ?? 0
    }
}

public struct SeriesPreference: Codable, Sendable, Equatable, Hashable, Identifiable {
    public var id: String { seriesId }
    public var seriesId: String
    public var hidden: Bool
    public var groupByFolder: Bool
    public var updatedAt: Int64

    public init(
        seriesId: String,
        hidden: Bool = false,
        groupByFolder: Bool = false,
        updatedAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) {
        self.seriesId = seriesId
        self.hidden = hidden
        self.groupByFolder = groupByFolder
        self.updatedAt = updatedAt
    }
}

public struct DailyStats: Codable, Sendable, Equatable, Hashable, Identifiable {
    public var id: String { "\(profileId):\(logicalDate)" }
    public var logicalDate: String
    public var profileId: String
    public var audioSec: Int
    public var manualMin: Int
    public var qualified: Bool

    public init(
        logicalDate: String,
        profileId: String = "default",
        audioSec: Int = 0,
        manualMin: Int = 0,
        qualified: Bool? = nil
    ) {
        self.logicalDate = logicalDate
        self.profileId = profileId
        self.audioSec = audioSec
        self.manualMin = manualMin
        self.qualified = qualified ?? LogicalClock.isQualified(audioSec: audioSec, manualMin: manualMin)
    }

    public var audioMinutes: Double {
        Double(audioSec) / 60.0
    }

    public var totalMinutes: Double {
        Double(audioSec) / 60.0 + Double(manualMin)
    }

    public var totalMinutesRounded: Int {
        Int((totalMinutes).rounded())
    }
}

public struct StageProgressStats: Codable, Sendable, Equatable, Hashable, Identifiable {
    public var id: String { stageId }
    public var stageId: String
    public var audioSec: Int
    public var manualMin: Int
    public var targetHoursMin: Int?

    public init(stageId: String, audioSec: Int, manualMin: Int, targetHoursMin: Int?) {
        self.stageId = stageId
        self.audioSec = audioSec
        self.manualMin = manualMin
        self.targetHoursMin = targetHoursMin
    }

    public var totalSec: Int {
        audioSec + manualMin * 60
    }

    public var totalHours: Double {
        Double(totalSec) / 3600.0
    }

    public var progressRatio: Double {
        guard let target = targetHoursMin, target > 0 else { return 0 }
        return min(1.0, totalHours / Double(target))
    }
}

public struct OfflineCacheEntry: Codable, Sendable, Equatable, Hashable, Identifiable {
    public var id: String { trackId }
    public var trackId: String
    public var localFilename: String
    public var sizeBytes: Int64
    public var pinLevel: CachePinLevel
    public var lastAccessedAt: Int64
    public var createdAt: Int64

    public init(
        trackId: String,
        localFilename: String,
        sizeBytes: Int64,
        pinLevel: CachePinLevel = .auto,
        lastAccessedAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000),
        createdAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) {
        self.trackId = trackId
        self.localFilename = localFilename
        self.sizeBytes = sizeBytes
        self.pinLevel = pinLevel
        self.lastAccessedAt = lastAccessedAt
        self.createdAt = createdAt
    }
}

public struct CustomSeriesHistory: Codable, Sendable, Equatable, Hashable, Identifiable {
    public var id: String
    public var title: String
    public var categoryKey: CategoryKey
    public var stageId: String
    public var totalMinutes: Int
    public var lastUsedAt: Int64

    public init(
        id: String,
        title: String,
        categoryKey: CategoryKey,
        stageId: String,
        totalMinutes: Int,
        lastUsedAt: Int64
    ) {
        self.id = id
        self.title = title
        self.categoryKey = categoryKey
        self.stageId = stageId
        self.totalMinutes = totalMinutes
        self.lastUsedAt = lastUsedAt
    }
}

public struct AppSettings: Codable, Sendable, Equatable, Hashable {
    public var activeStageId: String
    public var appearancePreference: AppearancePreference
    public var webdavLanBaseURL: String?
    public var webdavWanBaseURL: String?
    public var webdavRootPath: String
    public var webdavUsername: String?
    public var webdavSyncEnabled: Bool
    public var syncMode: SyncMode
    public var companionOnlyMode: Bool
    public var baiduPanAppKey: String?
    public var baiduPanRootPath: String
    public var baiduPanUserName: String?
    public var baiduPanIsVIP: Bool
    public var baiduPanConnected: Bool
    public var cacheQuotaBytes: Int64
    public var autoCacheWhilePlaying: Bool
    public var xiaoMusicEnabled: Bool
    public var xiaoMusicBaseURL: String?
    public var xiaoMusicDeviceId: String?
    public var xiaoMusicAutoSyncQueue: Bool
    public var reduceTransparency: Bool
    public var deviceId: String
    public var profileId: String
    public var onboardingCompleted: Bool
    public var maxDailyReviewBooks: Int
    public var maxDailyReviewMinutes: Int
    public var rolloverHour: Int
    public var freeListenLastTrackId: String?

    public init(
        activeStageId: String = "stage-1",
        appearancePreference: AppearancePreference = .auto,
        webdavLanBaseURL: String? = nil,
        webdavWanBaseURL: String? = nil,
        webdavRootPath: String = "/",
        webdavUsername: String? = nil,
        webdavSyncEnabled: Bool = false,
        syncMode: SyncMode = .localOnly,
        companionOnlyMode: Bool = false,
        baiduPanAppKey: String? = nil,
        baiduPanRootPath: String = "/英语启蒙",
        baiduPanUserName: String? = nil,
        baiduPanIsVIP: Bool = false,
        baiduPanConnected: Bool = false,
        cacheQuotaBytes: Int64 = CacheQuotaOption.gb1.rawValue,
        autoCacheWhilePlaying: Bool = true,
        xiaoMusicEnabled: Bool = false,
        xiaoMusicBaseURL: String? = nil,
        xiaoMusicDeviceId: String? = nil,
        xiaoMusicAutoSyncQueue: Bool = false,
        reduceTransparency: Bool = false,
        deviceId: String = "ios-\(UUID().uuidString.prefix(8).lowercased())",
        profileId: String = "default",
        onboardingCompleted: Bool = false,
        maxDailyReviewBooks: Int = 8,
        maxDailyReviewMinutes: Int = 25,
        rolloverHour: Int = 4,
        freeListenLastTrackId: String? = nil
    ) {
        self.activeStageId = activeStageId
        self.appearancePreference = appearancePreference
        self.webdavLanBaseURL = webdavLanBaseURL
        self.webdavWanBaseURL = webdavWanBaseURL
        self.webdavRootPath = webdavRootPath
        self.webdavUsername = webdavUsername
        self.webdavSyncEnabled = webdavSyncEnabled
        self.syncMode = syncMode
        self.companionOnlyMode = companionOnlyMode
        self.baiduPanAppKey = baiduPanAppKey
        self.baiduPanRootPath = baiduPanRootPath
        self.baiduPanUserName = baiduPanUserName
        self.baiduPanIsVIP = baiduPanIsVIP
        self.baiduPanConnected = baiduPanConnected
        self.cacheQuotaBytes = cacheQuotaBytes
        self.autoCacheWhilePlaying = autoCacheWhilePlaying
        self.xiaoMusicEnabled = xiaoMusicEnabled
        self.xiaoMusicBaseURL = xiaoMusicBaseURL
        self.xiaoMusicDeviceId = xiaoMusicDeviceId
        self.xiaoMusicAutoSyncQueue = xiaoMusicAutoSyncQueue
        self.reduceTransparency = reduceTransparency
        self.deviceId = deviceId
        self.profileId = profileId
        self.onboardingCompleted = onboardingCompleted
        self.maxDailyReviewBooks = maxDailyReviewBooks
        self.maxDailyReviewMinutes = maxDailyReviewMinutes
        self.rolloverHour = rolloverHour
        self.freeListenLastTrackId = freeListenLastTrackId
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.activeStageId = try c.decodeIfPresent(String.self, forKey: .activeStageId) ?? "stage-1"
        self.appearancePreference = try c.decodeIfPresent(AppearancePreference.self, forKey: .appearancePreference) ?? .auto
        self.webdavLanBaseURL = try c.decodeIfPresent(String.self, forKey: .webdavLanBaseURL)
        self.webdavWanBaseURL = try c.decodeIfPresent(String.self, forKey: .webdavWanBaseURL)
        self.webdavRootPath = try c.decodeIfPresent(String.self, forKey: .webdavRootPath) ?? "/"
        self.webdavUsername = try c.decodeIfPresent(String.self, forKey: .webdavUsername)
        let legacyWebdavSync = try c.decodeIfPresent(Bool.self, forKey: .webdavSyncEnabled) ?? false
        self.webdavSyncEnabled = legacyWebdavSync
        if let explicitSync = try c.decodeIfPresent(SyncMode.self, forKey: .syncMode) {
            self.syncMode = explicitSync
        } else {
            let hasWebdav = (self.webdavLanBaseURL?.isEmpty == false) || (self.webdavWanBaseURL?.isEmpty == false)
            self.syncMode = (legacyWebdavSync && hasWebdav) ? .webdav : .localOnly
        }
        self.companionOnlyMode = try c.decodeIfPresent(Bool.self, forKey: .companionOnlyMode) ?? false
        self.baiduPanAppKey = try c.decodeIfPresent(String.self, forKey: .baiduPanAppKey)
        self.baiduPanRootPath = try c.decodeIfPresent(String.self, forKey: .baiduPanRootPath) ?? "/英语启蒙"
        self.baiduPanUserName = try c.decodeIfPresent(String.self, forKey: .baiduPanUserName)
        self.baiduPanIsVIP = try c.decodeIfPresent(Bool.self, forKey: .baiduPanIsVIP) ?? false
        self.baiduPanConnected = try c.decodeIfPresent(Bool.self, forKey: .baiduPanConnected) ?? false
        self.cacheQuotaBytes = try c.decodeIfPresent(Int64.self, forKey: .cacheQuotaBytes) ?? CacheQuotaOption.gb1.rawValue
        self.autoCacheWhilePlaying = try c.decodeIfPresent(Bool.self, forKey: .autoCacheWhilePlaying) ?? true
        self.xiaoMusicEnabled = try c.decodeIfPresent(Bool.self, forKey: .xiaoMusicEnabled) ?? false
        self.xiaoMusicBaseURL = try c.decodeIfPresent(String.self, forKey: .xiaoMusicBaseURL)
        self.xiaoMusicDeviceId = try c.decodeIfPresent(String.self, forKey: .xiaoMusicDeviceId)
        self.xiaoMusicAutoSyncQueue = try c.decodeIfPresent(Bool.self, forKey: .xiaoMusicAutoSyncQueue) ?? false
        self.reduceTransparency = try c.decodeIfPresent(Bool.self, forKey: .reduceTransparency) ?? false
        self.deviceId = try c.decodeIfPresent(String.self, forKey: .deviceId) ?? "ios-\(UUID().uuidString.prefix(8).lowercased())"
        self.profileId = try c.decodeIfPresent(String.self, forKey: .profileId) ?? "default"
        self.onboardingCompleted = try c.decodeIfPresent(Bool.self, forKey: .onboardingCompleted) ?? false
        self.maxDailyReviewBooks = try c.decodeIfPresent(Int.self, forKey: .maxDailyReviewBooks) ?? 8
        self.maxDailyReviewMinutes = try c.decodeIfPresent(Int.self, forKey: .maxDailyReviewMinutes) ?? 25
        self.rolloverHour = try c.decodeIfPresent(Int.self, forKey: .rolloverHour) ?? 4
        self.freeListenLastTrackId = try c.decodeIfPresent(String.self, forKey: .freeListenLastTrackId)
    }
}
