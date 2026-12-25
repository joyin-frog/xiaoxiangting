import Foundation
import SwiftUI
import UIKit
import Observation
import XiaoXiangTingCore

// MARK: - UI View-Model Auxiliary Types (Shared with ui-features)

public enum QueueFilter: String, CaseIterable, Identifiable, Sendable {
    case all
    case new
    case review

    public var id: String { rawValue }
}

public enum CompanionLauncherTab: String, CaseIterable, Identifiable, Sendable {
    case timer
    case manual

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .timer: return "计时"
        case .manual: return "补录"
        }
    }
}

public enum CompanionOverlayMode: Equatable, Sendable {
    case launcher(prefillSeriesId: String?, initialTab: CompanionLauncherTab)
    case running
    case finish
}

public enum StatsSubTab: String, CaseIterable, Identifiable, Sendable {
    case calendar
    case distribution

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .calendar: return "日历"
        case .distribution: return "统计"
        }
    }
}

public enum StatsTimeRange: String, CaseIterable, Identifiable, Sendable {
    case all
    case thisMonth
    case thisWeek

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all: return "全部"
        case .thisMonth: return "本月"
        case .thisWeek: return "本周"
        }
    }
}

public struct TodayQueueItem: Identifiable, Equatable, Sendable {
    public var id: String { track.id }
    public let track: TrackRecord
    public let seriesName: String
    public let stepIndex: Int
    public let curveLabel: String
    public let isNew: Bool
    public let isDone: Bool
    public let overdueDays: Int

    public init(
        track: TrackRecord,
        seriesName: String,
        stepIndex: Int,
        curveLabel: String,
        isNew: Bool,
        isDone: Bool,
        overdueDays: Int = 0
    ) {
        self.track = track
        self.seriesName = seriesName
        self.stepIndex = stepIndex
        self.curveLabel = curveLabel
        self.isNew = isNew
        self.isDone = isDone
        self.overdueDays = overdueDays
    }
}

public struct DayBarEntry: Identifiable, Equatable, Sendable {
    public var id: String { logicalDate }
    public let logicalDate: String
    public let weekdayLabel: String
    public let dayNumber: Int
    public let audioMin: Int
    public let manualMin: Int
    public let isToday: Bool
    public let isFuture: Bool

    public var totalMin: Int { audioMin + manualMin }
    public var qualified: Bool { totalMin >= 10 }
}

public struct CompanionTimerState: Equatable, Sendable {
    public var sessionId: String = UUID().uuidString
    public var isActive: Bool = false
    public var isRunning: Bool = false
    public var startedAt: Date? = nil
    public var accumulatedSec: TimeInterval = 0
    public var selectedStageId: String = "stage-1"
    public var selectedSeriesId: String? = nil
    public var categoryKey: CategoryKey = .storybook
    public var title: String = ""
    public var isCustom: Bool = false
    public var countdownTargetSec: Int? = nil
    public var checkedTrackIds: Set<String> = []
    public var sessionCreatedAt: Date = Date()

    public init() {}

    public var isCountdown: Bool {
        if let t = countdownTargetSec, t > 0 { return true }
        return false
    }

    /// Single-clock truth derived purely from wall-clock timestamps (zero drift across lock screen or app kill).
    public func elapsedSeconds(at now: Date = Date()) -> Int {
        var total = accumulatedSec
        if isRunning, let start = startedAt {
            total += max(0, now.timeIntervalSince(start))
        }
        let raw = Int(total.rounded(.down))
        if let target = countdownTargetSec, target > 0 {
            return min(target, raw)
        }
        return raw
    }

    public func remainingSeconds(at now: Date = Date()) -> Int {
        guard let target = countdownTargetSec, target > 0 else { return 0 }
        return max(0, target - elapsedSeconds(at: now))
    }

    public func countdownProgress(at now: Date = Date()) -> Double {
        guard let target = countdownTargetSec, target > 0 else { return 0 }
        return min(1.0, max(0.0, Double(elapsedSeconds(at: now)) / Double(target)))
    }

    public func isCountdownCompleted(at now: Date = Date()) -> Bool {
        guard let target = countdownTargetSec, target > 0 else { return false }
        return elapsedSeconds(at: now) >= target
    }

    public func isOvertimeWarningEligible(at now: Date = Date()) -> Bool {
        guard isActive else { return false }
        return elapsedSeconds(at: now) >= PersistedCompanionTimerState.defaultOvertimeWarningThresholdSec
    }

    public func toPersisted(now: Date = Date()) -> PersistedCompanionTimerState {
        PersistedCompanionTimerState(
            sessionId: sessionId,
            isActive: isActive,
            isRunning: isRunning,
            startedAt: startedAt,
            accumulatedSec: accumulatedSec,
            selectedStageId: selectedStageId,
            selectedSeriesId: selectedSeriesId,
            categoryKey: categoryKey,
            title: title,
            isCustom: isCustom,
            countdownTargetSec: countdownTargetSec,
            checkedTrackIds: Array(checkedTrackIds).sorted(),
            sessionCreatedAt: sessionCreatedAt,
            lastUpdatedAt: now
        )
    }

    public static func from(_ persisted: PersistedCompanionTimerState) -> CompanionTimerState {
        var state = CompanionTimerState()
        state.sessionId = persisted.sessionId
        state.isActive = persisted.isActive
        state.isRunning = persisted.isRunning
        state.startedAt = persisted.startedAt
        state.accumulatedSec = persisted.accumulatedSec
        state.selectedStageId = persisted.selectedStageId
        state.selectedSeriesId = persisted.selectedSeriesId
        state.categoryKey = persisted.categoryKey
        state.title = persisted.title
        state.isCustom = persisted.isCustom
        state.countdownTargetSec = persisted.countdownTargetSec
        state.checkedTrackIds = Set(persisted.checkedTrackIds)
        state.sessionCreatedAt = persisted.sessionCreatedAt
        return state
    }
}

public struct CompanionRecommendationItem: Identifiable, Equatable, Sendable {
    public let id: String
    public let seriesId: String?
    public let stageId: String
    public let title: String
    public let subtitle: String
    public let categoryKey: CategoryKey
    public let isCustom: Bool
}

public struct CategoryStatSlice: Identifiable, Equatable, Sendable {
    public var id: CategoryKey { categoryKey }
    public let categoryKey: CategoryKey
    public let hours: Double
    public let percentage: Double
}

public struct SeriesStatRow: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let stageId: String
    public let categoryKey: CategoryKey
    public let audioHours: Double
    public let manualHours: Double
    public var totalHours: Double { audioHours + manualHours }
}

public struct CacheStorageBreakdown: Equatable, Sendable {
    public let queueBytes: Int64
    public let seriesBytes: Int64
    public let autoBytes: Int64
    public let quotaBytes: Int64

    public var totalBytes: Int64 { queueBytes + seriesBytes + autoBytes }
    public var usedRatio: Double {
        guard quotaBytes > 0 else { return 0 }
        return min(1.0, Double(totalBytes) / Double(quotaBytes))
    }
}

public struct CachedSeriesSummary: Identifiable, Equatable, Sendable {
    public var id: String { seriesId }
    public let seriesId: String
    public let seriesName: String
    public let categoryKey: CategoryKey
    public let cachedTrackCount: Int
    public let totalTrackCount: Int
    public let sizeBytes: Int64
}

public struct PendingPlayRequest: Equatable, Sendable {
    public let track: TrackRecord?
    public let source: PlaybackSourceType
    public let switchToFocus: Bool
    public let isResumeToggle: Bool
}

public struct ToastItem: Identifiable, Equatable {
    public let id: UUID
    public let message: String
    public let undoTitle: String?
    public let undoAction: (() -> Void)?

    public init(id: UUID = UUID(), message: String, undoTitle: String? = nil, undoAction: (() -> Void)? = nil) {
        self.id = id
        self.message = message
        self.undoTitle = undoTitle
        self.undoAction = undoAction
    }

    public static func == (lhs: ToastItem, rhs: ToastItem) -> Bool {
        lhs.id == rhs.id && lhs.message == rhs.message && lhs.undoTitle == rhs.undoTitle
    }
}

// MARK: - Unified AppViewModel (@MainActor @Observable)

@MainActor
@Observable
public final class AppViewModel {
    // MARK: Core Services (XiaoXiangTingCore)
    @ObservationIgnored public let eventStore: EventStore
    @ObservationIgnored public let nasMatcher: NASMatcher
    @ObservationIgnored public let keychainStore: KeychainStore
    @ObservationIgnored public let endpointResolver: EndpointResolver
    @ObservationIgnored public let eventSyncService: EventSyncService
    @ObservationIgnored public let iCloudSyncService: ICloudEventSyncService
    @ObservationIgnored public let baiduPanClient: BaiduPanClient
    @ObservationIgnored public let localLibraryManager: LocalLibraryManager?
    @ObservationIgnored public let offlineCacheManager: OfflineCacheManager?
    @ObservationIgnored public let audioPlayerEngine: AudioPlayerEngine

    // MARK: Navigation & Chrome State
    public var selectedTab: AppTab = .today {
        didSet {
            if selectedTab != .focus {
                previousNonFocusTab = selectedTab
            }
        }
    }
    public var previousNonFocusTab: AppTab = .today
    public var isDockCollapsed: Bool = false
    public var showOnboarding: Bool = false
    public var showCalendarStatsSheet: Bool = false
    public var calendarStatsInitialTab: StatsSubTab = .calendar
    public var companionOverlayMode: CompanionOverlayMode? = nil {
        didSet {
            syncIdleTimerDisabled()
        }
    }
    public var pendingPlayConflict: PendingPlayRequest? = nil
    public var currentToast: ToastItem? = nil

    // MARK: Theme & Mood State
    public var currentMood: SkyMood = .morning
    public var palette: SkyPalette { currentMood.palette }

    // MARK: Core Projections & Roadmap State
    public var roadmap: RoadmapSeed
    public var settings: AppSettings
    public var isDemoMode: Bool = true
    public var networkMode: NetworkEndpointMode = .lan

    public var tracks: [TrackRecord] = []
    public var reviewSchedules: [String: ReviewSchedule] = [:]
    public var companionLogs: [CompanionLogRecord] = []
    public var audioListeningLogs: [AudioListeningSummary] = []
    public var baselineLogs: [BaselineLogRecord] = []
    public var baselineBatches: [BaselineBatchSummary] = []
    public var dailyStatsMap: [String: DailyStats] = [:]
    public var folderBindings: [FolderBinding] = []
    public var seriesPreferences: [String: SeriesPreference] = [:]
    public var stageGoals: [String: Int] = [:]
    public var offlineCacheEntries: [String: OfflineCacheEntry] = [:]
    public var customSeriesHistory: [CustomSeriesHistory] = []

    // Cached aggregates refreshed from EventStore
    private var tracksById: [String: TrackRecord] = [:]
    private var cachedDynamicExtraSeries: [RoadmapSeries] = []
    private var cachedDynamicExtraSeriesById: [String: RoadmapSeries] = [:]
    public private(set) var todayQueue: [TodayQueueItem] = []
    private var stageTotalSecMap: [String: Int] = [:]
    private var seriesTotalSecMap: [String: Int] = [:]
    private var lastUndoReviewEventId: [String: String] = [:]
    private var lastUndoPrevLastCompletedDate: [String: String?] = [:]

    // MARK: Today View State
    public var todayLogicalDate: String = ""
    public var todayQueueFilter: QueueFilter = .all
    public var selectedWeekDayIndex: Int = 4

    // MARK: Playback State
    public var currentTrackId: String? = nil
    public var isPlaying: Bool = false
    public var playbackSource: PlaybackSourceType = .daily
    public var currentSec: Double = 0
    public var durationSec: Double = 180
    public var effectiveRanges: [ClosedRange<Double>] = []
    public var loopMode: LoopMode = .order
    public var playbackRate: PlaybackRateOption = .normal
    public var sleepTimer: SleepTimerOption = .off
    public var deviceMode: DeviceMode = .local

    // MARK: Companion Timer State (Kill-Safe Single-Clock Persistence + Live Activity)
    public var companionTimer: CompanionTimerState = CompanionTimerState()
    public var companionTimerElapsedSec: Int = 0
    public var isTimerKeepScreenAwake: Bool = UserDefaults.standard.bool(forKey: "xxt.pref.timer_keep_screen_awake") {
        didSet {
            UserDefaults.standard.set(isTimerKeepScreenAwake, forKey: "xxt.pref.timer_keep_screen_awake")
            syncIdleTimerDisabled()
        }
    }
    @ObservationIgnored public let sessionPersistence: SessionPersistenceStore = .shared
    @ObservationIgnored private var lastWidgetSnapshotPublishedAt: Date = .distantPast
    @ObservationIgnored private var isSceneActive: Bool = true

    // MARK: Offline Cache UI State
    public var isCachingTodayQueue: Bool = false
    public var todayQueueCacheProgress: (completed: Int, total: Int) = (0, 0)

    // MARK: Audio Sources / Onboarding / Sync State
    public var webdavPassword: String = ""
    public var baiduPanAccessToken: String = ""
    public var isTestingConnection: Bool = false
    public var connectionTestMessage: String? = nil
    public var connectionTestSucceeded: Bool? = nil
    public var xiaoMusicTestMessage: String? = nil
    public var xiaoMusicTestSucceeded: Bool? = nil
    public var isImportingLocalAudio: Bool = false
    public var localImportStatusText: String = ""
    public var isScanningLibrary: Bool = false
    public var scanProgressFolders: Int = 0
    public var scanProgressTracks: Int = 0
    public var scanStatusText: String = ""
    public var isScanningBaiduPan: Bool = false
    public var baiduPanScanStatusText: String = ""
    public var baiduPanBrowsingPath: String = "/"
    public var baiduPanBrowsingItems: [BaiduPanFileItem] = []
    public var isLoadingBaiduPanDir: Bool = false
    public var baiduPanErrorMessage: String? = nil
    public var iCloudAvailability: ICloudSyncAvailability = .unavailable(reason: "")
    public var lastSyncAt: Date? = nil
    public var isSyncing: Bool = false
    public var syncErrorLog: [String] = []

    // MARK: Internal Tasks & Scroll Tracking
    @ObservationIgnored private var lastScrollOffset: CGFloat = 0
    @ObservationIgnored private var scrollAnchorOffset: CGFloat = 0
    @ObservationIgnored private var lastScrollDirection: Int = 0 // +1 down, -1 up
    @ObservationIgnored private var demoPlaybackTickerTask: Task<Void, Never>? = nil
    @ObservationIgnored private var playbackStartTask: Task<Void, Never>? = nil
    @ObservationIgnored private var companionTickerTask: Task<Void, Never>? = nil
    @ObservationIgnored private var moodTickerTask: Task<Void, Never>? = nil
    @ObservationIgnored private var endpointListenerTask: Task<Void, Never>? = nil
    @ObservationIgnored private var toastDismissTask: Task<Void, Never>? = nil
    @ObservationIgnored private var autoSyncTask: Task<Void, Never>? = nil
    @ObservationIgnored private var sleepTimerDeadline: Date? = nil
    @ObservationIgnored private var repeat3Remaining: Int = 0
    @ObservationIgnored private var demoEffectiveTracker = EffectivePlaybackTracker()

    deinit {
        demoPlaybackTickerTask?.cancel()
        playbackStartTask?.cancel()
        companionTickerTask?.cancel()
        moodTickerTask?.cancel()
        endpointListenerTask?.cancel()
        toastDismissTask?.cancel()
        autoSyncTask?.cancel()
    }

    // MARK: - Init

    public init() {
        let loadedSeed = Self.loadRoadmapSeedFromBundle()
        self.roadmap = loadedSeed
        self.nasMatcher = NASMatcher(seed: loadedSeed)

        let store = Self.openPersistentEventStore()
        self.eventStore = store

        var loadedSettings = (try? store.loadSettings()) ?? AppSettings()
        if !Self.isICloudSyncFeatureEnabled && loadedSettings.syncMode == .iCloud {
            loadedSettings.syncMode = .localOnly
        }
        self.settings = loadedSettings

        let keychain = KeychainStore()
        self.keychainStore = keychain
        let savedPassword = (try? keychain.readWebDAVPassword()) ?? ""
        self.webdavPassword = savedPassword
        let savedBaiduToken = (try? keychain.readBaiduPanAccessToken()) ?? ""
        self.baiduPanAccessToken = savedBaiduToken

        let endpointConfig = EndpointConfiguration(settings: loadedSettings, password: savedPassword.isEmpty ? nil : savedPassword)
        let resolver = EndpointResolver(configuration: endpointConfig)
        self.endpointResolver = resolver

        self.eventSyncService = EventSyncService(eventStore: store, deviceId: loadedSettings.deviceId)
        let icloudSvc = ICloudEventSyncService(eventStore: store, deviceId: loadedSettings.deviceId)
        self.iCloudSyncService = icloudSvc
        self.iCloudAvailability = Self.isICloudSyncFeatureEnabled ? icloudSvc.availability() : .unavailable(reason: "")
        self.baiduPanClient = BaiduPanClient()

        let localLibMgr = try? LocalLibraryManager()
        self.localLibraryManager = localLibMgr

        let cacheMgr = try? OfflineCacheManager(eventStore: store, quotaBytes: loadedSettings.cacheQuotaBytes)
        self.offlineCacheManager = cacheMgr

        let engine = AudioPlayerEngine(
            cacheManager: cacheMgr,
            endpointResolver: resolver,
            autoCacheWhilePlaying: loadedSettings.autoCacheWhilePlaying,
            rolloverHour: loadedSettings.rolloverHour
        )
        engine.localLibraryManager = localLibMgr
        self.audioPlayerEngine = engine

        self.todayLogicalDate = LogicalClock.logicalDate(from: Date(), rolloverHour: loadedSettings.rolloverHour)
        self.currentMood = loadedSettings.appearancePreference.resolvedMood(at: Date())
        self.showOnboarding = !loadedSettings.onboardingCompleted

        let hasNASConfigured = (loadedSettings.webdavLanBaseURL?.isEmpty == false) || (loadedSettings.webdavWanBaseURL?.isEmpty == false)
        var existingTracks = (try? store.allTracks()) ?? []
        let existingEvents = (try? store.allEvents()) ?? []

        // Repair any legacy demo tracks that were previously defaulted to `.webdav` when no WebDAV is configured
        if !hasNASConfigured {
            let demoIds: Set<String> = ["w1-01", "w1-02", "w1-03", "w1-04", "g1-01", "g1-02", "g1-03", "bd-01", "bd-02", "sh-01", "sh-02", "sh-03", "rz-01", "rz-02", "mz-01"]
            let misclassified = existingTracks.filter { demoIds.contains($0.id) && $0.sourceKind == .webdav }
            if !misclassified.isEmpty {
                let fixed = misclassified.map { tr -> TrackRecord in
                    var copy = tr
                    copy.sourceKind = .demo
                    return copy
                }
                try? store.upsertTracks(fixed)
                existingTracks = (try? store.allTracks()) ?? existingTracks
            }
        }

        if !hasNASConfigured && !loadedSettings.baiduPanConnected && !loadedSettings.companionOnlyMode && existingTracks.isEmpty && existingEvents.isEmpty {
            self.isDemoMode = true
            self.seedDemoExperienceIntoStore()
        } else {
            let hasRealTracks = existingTracks.contains { $0.sourceKind != .demo }
            self.isDemoMode = !hasRealTracks && !hasNASConfigured && !loadedSettings.baiduPanConnected && !loadedSettings.companionOnlyMode
        }

        self.refreshFromStore()
        self.currentTrackId = self.todayQueue.first?.id ?? self.tracks.first?.id
        if let first = self.currentTrack {
            self.durationSec = Double(max(1, first.durationSec))
            self.currentSec = (first.sourceKind == .demo) ? min(42, self.durationSec * 0.15) : 0
        }

        self.configureAudioEngineCallbacks()
        self.restorePersistedSessionState()
        self.registerExternalIntentBridge()
        self.publishWidgetSnapshot(reloadTimeline: true)
        self.startEndpointMonitoring()
        self.startMoodAutoRefreshLoop()
    }

    /// Deterministic, fully in-memory initializer for SwiftUI snapshot tests & previews.
    /// Avoids disk I/O, Keychain access, background polling tasks, and widget/Live Activity side effects.
    public init(snapshotMood: SkyMood, referenceLogicalDate: String = "2026-12-20") {
        let loadedSeed = Self.loadRoadmapSeedFromBundle()
        self.roadmap = loadedSeed
        self.nasMatcher = NASMatcher(seed: loadedSeed)

        let store = try! EventStore.inMemory()
        self.eventStore = store

        var snapSettings = AppSettings()
        snapSettings.onboardingCompleted = true
        switch snapshotMood {
        case .morning: snapSettings.appearancePreference = .morning
        case .afternoon: snapSettings.appearancePreference = .afternoon
        case .night: snapSettings.appearancePreference = .night
        }
        self.settings = snapSettings
        self.keychainStore = KeychainStore()
        self.endpointResolver = EndpointResolver(configuration: EndpointConfiguration(settings: snapSettings, password: nil))
        self.eventSyncService = EventSyncService(eventStore: store, deviceId: snapSettings.deviceId)
        self.iCloudSyncService = ICloudEventSyncService(eventStore: store, deviceId: snapSettings.deviceId)
        self.iCloudAvailability = .unavailable(reason: "")
        self.baiduPanClient = BaiduPanClient()
        self.localLibraryManager = nil
        self.offlineCacheManager = nil
        self.audioPlayerEngine = AudioPlayerEngine(
            cacheManager: nil,
            endpointResolver: self.endpointResolver,
            autoCacheWhilePlaying: false,
            rolloverHour: snapSettings.rolloverHour
        )

        self.todayLogicalDate = referenceLogicalDate
        self.currentMood = snapshotMood
        self.showOnboarding = false
        self.isDemoMode = true
        self.networkMode = .lan

        self.seedDemoExperienceIntoStore()
        self.refreshFromStore()
        self.currentTrackId = self.todayQueue.first?.id ?? self.tracks.first?.id
        if let first = self.currentTrack {
            self.durationSec = Double(max(1, first.durationSec))
            self.currentSec = min(42, self.durationSec * 0.15)
        }
    }

    // MARK: - Core Store Refresh & Event Helpers

    private func refreshFromStore() {
        let profile = settings.profileId
        self.tracks = (try? eventStore.allTracks(includeMissing: false)) ?? []
        let schedules = (try? eventStore.allReviewSchedules(profileId: profile)) ?? []
        self.reviewSchedules = Dictionary(uniqueKeysWithValues: schedules.map { ($0.trackId, $0) })
        self.companionLogs = (try? eventStore.companionLogs(profileId: profile, includeDeleted: false)) ?? []
        self.audioListeningLogs = (try? eventStore.audioListeningSummaries(profileId: profile)) ?? []
        self.baselineLogs = (try? eventStore.baselineLogs(profileId: profile, includeDeleted: false)) ?? []
        self.baselineBatches = (try? eventStore.baselineBatches(profileId: profile)) ?? []

        let dailyList = (try? eventStore.allDailyStats(profileId: profile)) ?? []
        self.dailyStatsMap = Dictionary(uniqueKeysWithValues: dailyList.map { ($0.logicalDate, $0) })

        self.folderBindings = (try? eventStore.allFolderBindings()) ?? []
        let prefs = (try? eventStore.allSeriesPreferences()) ?? []
        self.seriesPreferences = Dictionary(uniqueKeysWithValues: prefs.map { ($0.seriesId, $0) })
        self.stageGoals = (try? eventStore.allStageGoals()) ?? [:]

        let caches = (try? eventStore.allCacheEntries()) ?? []
        self.offlineCacheEntries = Dictionary(uniqueKeysWithValues: caches.map { ($0.trackId, $0) })
        self.customSeriesHistory = (try? eventStore.allCustomSeriesHistory()) ?? []

        self.stageTotalSecMap = (try? eventStore.allStageAccumulatedSeconds(profileId: profile)) ?? [:]
        self.seriesTotalSecMap = (try? eventStore.seriesAccumulatedSeconds(profileId: profile)) ?? [:]

        rebuildDerivedCaches()
    }

    private func rebuildDerivedCaches() {
        self.tracksById = Dictionary(uniqueKeysWithValues: tracks.map { ($0.id, $0) })

        let staticIds = Set(roadmap.allSeries.map(\.id))
        var groupedExtra: [String: TrackRecord] = [:]
        for tr in tracks where !tr.isMissing && !staticIds.contains(tr.seriesId) {
            if groupedExtra[tr.seriesId] == nil {
                groupedExtra[tr.seriesId] = tr
            }
        }
        let extras: [RoadmapSeries] = groupedExtra.keys.sorted().compactMap { sid in
            guard let sample = groupedExtra[sid] else { return nil }
            let folderName = sample.folderPath
                .split(separator: "/")
                .last
                .map(String.init) ?? "自建音频"
            let cleanName = (folderName.isEmpty || folderName == "本地导入") ? "手机导入音频" : folderName
            return RoadmapSeries(
                id: sid,
                name: cleanName,
                categoryKey: sample.categoryKey,
                categoryLabel: sample.categoryKey.displayName,
                externalOnly: false,
                subLevels: ["全部"],
                matchRule: SeriesMatchRule(dirRegex: "")
            )
        }
        self.cachedDynamicExtraSeries = extras
        self.cachedDynamicExtraSeriesById = Dictionary(uniqueKeysWithValues: extras.map { ($0.id, $0) })
        self.todayQueue = computeTodayQueue()
    }

    @discardableResult
    private func recordEvent(
        _ payload: EventPayload,
        logicalDate: String? = nil,
        refreshAndReload: Bool = true
    ) -> EventRecord {
        let event = EventRecord(
            profileId: settings.profileId,
            deviceId: settings.deviceId,
            logicalDate: logicalDate ?? todayLogicalDate,
            createdAt: Self.nowMs(),
            payload: payload
        )
        _ = try? eventStore.appendEvent(event)
        if refreshAndReload {
            refreshFromStore()
            scheduleAutoSyncIfEnabled()
            publishWidgetSnapshot(reloadTimeline: true)
        }
        return event
    }

    @discardableResult
    private func recordEvents(_ payloads: [EventPayload], logicalDate: String? = nil) -> [EventRecord] {
        guard !payloads.isEmpty else { return [] }
        let targetDate = logicalDate ?? todayLogicalDate
        let baseTs = Self.nowMs()
        let events = payloads.enumerated().map { idx, payload in
            EventRecord(
                profileId: settings.profileId,
                deviceId: settings.deviceId,
                logicalDate: targetDate,
                createdAt: baseTs + Int64(idx),
                payload: payload
            )
        }
        _ = try? eventStore.mergeEvents(events)
        refreshFromStore()
        scheduleAutoSyncIfEnabled()
        publishWidgetSnapshot(reloadTimeline: true)
        return events
    }

    private func configureAudioEngineCallbacks() {
        audioPlayerEngine.isExternalActivityBlockingPlayback = { [weak self] in
            self?.companionTimer.isActive == true
        }
        audioPlayerEngine.onPlaybackBlockedByExternalActivity = { [weak self] track, source in
            guard let self else { return }
            Haptics.warning()
            self.pendingPlayConflict = PendingPlayRequest(
                track: track,
                source: source,
                switchToFocus: false,
                isResumeToggle: false
            )
        }
        audioPlayerEngine.beginBackgroundTaskHandler = { name, onExpire in
            let bgId = UIApplication.shared.beginBackgroundTask(withName: name) {
                Task { @MainActor in
                    onExpire()
                }
            }
            return bgId == .invalid ? -1 : bgId.rawValue
        }
        audioPlayerEngine.endBackgroundTaskHandler = { token in
            guard token >= 0 else { return }
            UIApplication.shared.endBackgroundTask(UIBackgroundTaskIdentifier(rawValue: token))
        }
        audioPlayerEngine.nowPlayingArtworkProvider = { track in
            UIImage(named: track.categoryKey.assetName) ?? UIImage(named: AppAsset.mascot)
        }
        audioPlayerEngine.onPlaybackCheckpoint = { [weak self] snap in
            guard let self, let track = snap.currentTrack, track.sourceKind != .demo else { return }
            let checkpoint = PersistedAudioPlaybackState(
                trackId: track.id,
                trackTitle: track.displayTitle,
                seriesName: snap.seriesName,
                sourceType: snap.sourceType,
                positionSec: snap.currentSec,
                durationSec: snap.durationSec,
                loopMode: snap.loopMode,
                playbackRate: snap.playbackRate,
                wasPlaying: snap.isPlaying,
                savedAt: Date()
            )
            self.sessionPersistence.saveAudioPlayback(checkpoint)
            self.publishWidgetSnapshot(reloadTimeline: false)
        }
        audioPlayerEngine.externalStreamResolver = { [weak self] track in
            guard let self else { throw BaiduPanError.missingAccessToken }
            let token = await MainActor.run { self.baiduPanAccessToken }
            guard let fsIdStr = track.remoteFileId, let fsId = UInt64(fsIdStr) else {
                throw BaiduPanError.downloadLinkUnavailable
            }
            return try await self.baiduPanClient.resolveDownloadLink(fsId: fsId, accessToken: token)
        }
        audioPlayerEngine.externalCacheDownloader = { [weak self] track, destURL in
            guard let self else { throw BaiduPanError.missingAccessToken }
            let token = await MainActor.run { self.baiduPanAccessToken }
            guard let fsIdStr = track.remoteFileId, let fsId = UInt64(fsIdStr) else {
                throw BaiduPanError.downloadLinkUnavailable
            }
            return try await self.baiduPanClient.downloadFile(fsId: fsId, accessToken: token, to: destURL)
        }
        audioPlayerEngine.onStateChanged = { [weak self] snap in
            guard let self else { return }
            if self.currentTrack?.sourceKind == .demo { return }
            self.isPlaying = snap.isPlaying
            if let track = snap.currentTrack {
                self.currentTrackId = track.id
            }
            self.currentSec = snap.currentSec
            if snap.durationSec > 0 {
                self.durationSec = snap.durationSec
            }
            self.effectiveRanges = snap.mergedSegments.map { $0.start...$0.end }
            self.loopMode = snap.loopMode
            self.playbackRate = snap.playbackRate
            self.sleepTimer = snap.sleepTimer
        }
        audioPlayerEngine.onTrackListened = { [weak self] report in
            guard let self else { return }
            let resolvedStageId = (report.track.stageId == "stage-extra") ? self.settings.activeStageId : report.track.stageId
            let payload = TrackListenedPayload(
                trackId: report.track.id,
                stageId: resolvedStageId,
                seriesId: report.track.seriesId,
                effectiveSec: report.effectiveSec,
                completionRatio: report.completionRatio,
                sourceType: report.sourceType,
                deviceMode: self.deviceMode
            )
            self.recordEvent(.trackListened(payload), logicalDate: report.logicalDate)
        }
        audioPlayerEngine.onTrackAutoCompleted = { [weak self] track, _ in
            guard let self else { return }
            if self.playbackSource == .daily,
               let sched = self.reviewSchedules[track.id],
               sched.lastCompletedDate != self.todayLogicalDate {
                self.completeReviewSchedule(trackId: track.id, trigger: .auto80pct, showUndo: false)
            }
        }
        audioPlayerEngine.onTrackEnded = { [weak self] _, _ in
            guard let self else { return }
            if self.loopMode == .order || self.loopMode == .repeat3 {
                self.skipTrack(delta: 1)
            }
        }
        audioPlayerEngine.onNextTrackRequested = { [weak self] in
            self?.skipTrack(delta: 1)
        }
        audioPlayerEngine.onPreviousTrackRequested = { [weak self] in
            self?.skipTrack(delta: -1)
        }
        audioPlayerEngine.onSleepTimerTriggered = { [weak self] in
            self?.sleepTimer = .off
        }
        audioPlayerEngine.onError = { [weak self] err in
            self?.showToast(err.localizedDescription)
        }
    }

    private func startEndpointMonitoring() {
        endpointListenerTask?.cancel()
        let resolver = endpointResolver
        endpointListenerTask = Task { [weak self] in
            await resolver.startMonitoring()
            let stream = await resolver.endpointChanges(emitCurrentImmediately: true)
            for await endpoint in stream {
                guard !Task.isCancelled else { break }
                let stillAlive: Bool = await MainActor.run { [weak self] in
                    guard let self else { return false }
                    let hasNAS = (self.settings.webdavLanBaseURL?.isEmpty == false) || (self.settings.webdavWanBaseURL?.isEmpty == false)
                    self.networkMode = hasNAS ? endpoint.mode : .lan
                    return true
                }
                if !stillAlive { break }
            }
        }
    }

    // MARK: - Roadmap & Stage Helpers

    public var orderedStages: [RoadmapStage] {
        roadmap.orderedStages
    }

    public var activeStage: RoadmapStage {
        roadmap.stage(id: settings.activeStageId) ?? orderedStages.first ?? Self.fallbackSeed().stages[0]
    }

    public func stage(id: String) -> RoadmapStage? {
        roadmap.stage(id: id)
    }

    /// Dynamic series synthesized for unmatched imported / cloud folders under `stage-extra`.
    private var dynamicExtraSeries: [RoadmapSeries] {
        cachedDynamicExtraSeries
    }

    public func series(id: String) -> RoadmapSeries? {
        roadmap.series(id: id) ?? cachedDynamicExtraSeriesById[id]
    }

    public func seriesName(for seriesId: String) -> String {
        series(id: seriesId)?.name ?? seriesId
    }

    public func targetHours(for stageId: String) -> Int {
        if let custom = stageGoals[stageId], custom > 0 {
            return custom
        }
        return roadmap.stage(id: stageId)?.targetHoursMin ?? 60
    }

    public func stageProgress(for stageId: String) -> StageProgressStats {
        let companionMin = companionLogs
            .filter { !$0.isDeleted && $0.stageId == stageId }
            .reduce(0) { $0 + $1.durationMin }
        let baselineMin = baselineLogs
            .filter { !$0.isDeleted && $0.stageId == stageId }
            .reduce(0) { $0 + $1.durationMin }
        let manualMin = companionMin + baselineMin
        let totalSec = stageTotalSecMap[stageId] ?? (manualMin * 60)
        let audioSec = max(0, totalSec - manualMin * 60)
        let target: Int? = (roadmap.stage(id: stageId)?.isBrowseOnly == true) ? nil : targetHours(for: stageId)
        return StageProgressStats(stageId: stageId, audioSec: audioSec, manualMin: manualMin, targetHoursMin: target)
    }

    public func visibleSeries(forStage stageId: String) -> [RoadmapSeries] {
        guard let stage = roadmap.stage(id: stageId) else { return [] }
        var list = stage.series
        if stageId == "stage-extra" {
            list.append(contentsOf: dynamicExtraSeries)
        }
        return list.filter { !isSeriesHidden($0.id) }
    }

    public var hiddenSeriesList: [RoadmapSeries] {
        (roadmap.allSeries + dynamicExtraSeries).filter { isSeriesHidden($0.id) }
    }

    public func isSeriesHidden(_ seriesId: String) -> Bool {
        seriesPreferences[seriesId]?.hidden ?? false
    }

    public func setSeriesHidden(_ seriesId: String, hidden: Bool) {
        recordEvent(.seriesVisibilityChanged(SeriesVisibilityChangedPayload(seriesId: seriesId, hidden: hidden)))
    }

    public func isSeriesGroupedByFolder(_ seriesId: String) -> Bool {
        seriesPreferences[seriesId]?.groupByFolder ?? false
    }

    public func setSeriesGroupedByFolder(_ seriesId: String, grouped: Bool) {
        try? eventStore.setSeriesGroupByFolder(seriesId: seriesId, groupByFolder: grouped)
        refreshFromStore()
    }

    public func setActiveStage(_ stageId: String) {
        guard roadmap.stage(id: stageId) != nil else { return }
        settings.activeStageId = stageId
        persistSettings()
        recordEvent(.stageChanged(StageChangedPayload(stageId: stageId)))
    }

    public func updateStageGoal(stageId: String, targetHoursMin: Int) {
        let clamped = max(5, min(500, targetHoursMin))
        recordEvent(.stageGoalUpdated(StageGoalUpdatedPayload(stageId: stageId, targetHoursMin: clamped)))
    }

    public func tracks(forSeries seriesId: String) -> [TrackRecord] {
        tracks.filter { $0.seriesId == seriesId && !$0.isMissing }
    }

    public func folderPaths(forSeries seriesId: String) -> [String] {
        let paths = Set(tracks(forSeries: seriesId).map(\.folderPath))
        return Array(paths).sorted()
    }

    public func seriesHours(for seriesId: String) -> (audioHours: Double, manualHours: Double, totalHours: Double) {
        let companionMin = companionLogs
            .filter { !$0.isDeleted && $0.seriesId == seriesId }
            .reduce(0) { $0 + $1.durationMin }
        let baselineMin = baselineLogs
            .filter { !$0.isDeleted && $0.seriesId == seriesId }
            .reduce(0) { $0 + $1.durationMin }
        let manualMin = companionMin + baselineMin
        let totalSec = seriesTotalSecMap[seriesId] ?? (manualMin * 60)
        let audioSec = max(0, totalSec - manualMin * 60)
        let aHours = Double(audioSec) / 3600.0
        let mHours = Double(manualMin) / 60.0
        return (aHours, mHours, aHours + mHours)
    }

    public func bindFolder(folderPath: String, stageId: String, seriesId: String, categoryKey: CategoryKey) {
        let normFolder = NASMatcher.normalizePath(folderPath)
        recordEvent(.folderBound(FolderBoundPayload(
            folderPath: normFolder,
            stageId: stageId,
            seriesId: seriesId,
            categoryKey: categoryKey
        )), refreshAndReload: false)
        let prefix = normFolder == "/" ? "/" : "\(normFolder)/"
        var updatedTracks: [TrackRecord] = []
        for var t in tracks {
            let normPath = NASMatcher.normalizePath(t.relativePath)
            if t.folderPath == normFolder || normPath.hasPrefix(prefix) {
                t.stageId = stageId
                t.seriesId = seriesId
                t.categoryKey = categoryKey
                t.updatedAt = Self.nowMs()
                updatedTracks.append(t)
            }
        }
        if !updatedTracks.isEmpty {
            try? eventStore.upsertTracks(updatedTracks)
        }
        refreshFromStore()
        scheduleAutoSyncIfEnabled()
        publishWidgetSnapshot(reloadTimeline: true)
    }

    public var favoriteTracks: [TrackRecord] {
        tracks.filter { $0.isFavorite && !$0.isMissing }
    }

    // MARK: - Today Queue (Powered by EbbinghausEngine) & Weekly History

    private func computeTodayQueue() -> [TodayQueueItem] {
        let today = todayLogicalDate
        let visibleTracksById = Dictionary(
            uniqueKeysWithValues: tracks
                .filter { !$0.isMissing && !isSeriesHidden($0.seriesId) }
                .map { ($0.id, $0) }
        )

        var pendingCandidates: [ReviewQueueCandidate] = []
        var completedTodayItems: [TodayQueueItem] = []

        for (trackId, sched) in reviewSchedules {
            guard let track = visibleTracksById[trackId] else { continue }
            if sched.lastCompletedDate == today {
                let displayStep = max(0, sched.stepIndex - 1)
                let stepLbl = EbbinghausEngine.stepLabel(for: displayStep)
                let label = displayStep == 0 ? "新学 \(stepLbl)" : "复习 \(stepLbl)"
                completedTodayItems.append(
                    TodayQueueItem(
                        track: track,
                        seriesName: seriesName(for: track.seriesId),
                        stepIndex: displayStep,
                        curveLabel: label,
                        isNew: displayStep == 0,
                        isDone: true,
                        overdueDays: 0
                    )
                )
            } else if sched.nextDueDate <= today && sched.stepIndex < EbbinghausEngine.intervalsDays.count {
                pendingCandidates.append(ReviewQueueCandidate(schedule: sched, durationSec: track.durationSec))
            }
        }

        let built = EbbinghausEngine.buildDailyQueue(
            candidates: pendingCandidates,
            today: today,
            maxBooks: settings.maxDailyReviewBooks,
            maxMinutes: settings.maxDailyReviewMinutes
        )

        let pendingItems: [TodayQueueItem] = built.selected.compactMap { q in
            guard let track = visibleTracksById[q.trackId] else { return nil }
            let label = q.isNewD1 ? "新学 \(q.stepLabel)" : "复习 \(q.stepLabel)"
            return TodayQueueItem(
                track: track,
                seriesName: seriesName(for: track.seriesId),
                stepIndex: q.effectiveStepIndex,
                curveLabel: label,
                isNew: q.isNewD1,
                isDone: false,
                overdueDays: q.overdueDays
            )
        }

        completedTodayItems.sort { $0.track.displayTitle < $1.track.displayTitle }
        return pendingItems + completedTodayItems
    }

    public var todayQueueDoneCount: Int {
        todayQueue.filter(\.isDone).count
    }

    public var todayQueuePendingCount: Int {
        todayQueue.filter { !$0.isDone }.count
    }

    public var todayQueueRemainingMinutes: Int {
        let sec = todayQueue.filter { !$0.isDone }.reduce(0) { $0 + $1.track.durationSec }
        return max(0, Int((Double(sec) / 60.0).rounded()))
    }

    public var weeklyHistory: [DayBarEntry] {
        let cal = Calendar.current
        let todayDate = LogicalClock.parseDate(todayLogicalDate) ?? Date()
        let weekdaySymbols = ["日", "一", "二", "三", "四", "五", "六"]
        let offsets = [-4, -3, -2, -1, 0, 1, 2]
        return offsets.map { offset in
            let key = LogicalClock.addDays(offset, to: todayLogicalDate)
            let d = LogicalClock.parseDate(key) ?? todayDate
            let stats = dailyStatsMap[key]
            let wd = cal.component(.weekday, from: d) - 1
            let dayNum = cal.component(.day, from: d)
            let isFuture = offset > 0
            return DayBarEntry(
                logicalDate: key,
                weekdayLabel: weekdaySymbols[max(0, min(6, wd))],
                dayNumber: dayNum,
                audioMin: isFuture ? 0 : Int((Double(stats?.audioSec ?? 0) / 60.0).rounded()),
                manualMin: isFuture ? 0 : (stats?.manualMin ?? 0),
                isToday: offset == 0,
                isFuture: isFuture
            )
        }
    }

    public var selectedDayEntry: DayBarEntry {
        let hist = weeklyHistory
        if hist.indices.contains(selectedWeekDayIndex) && !hist[selectedWeekDayIndex].isFuture {
            return hist[selectedWeekDayIndex]
        }
        return hist.first(where: \.isToday) ?? hist[0]
    }

    public var streakDays: Int {
        LogicalClock.streakDays(
            dailyStats: Array(dailyStatsMap.values),
            asOf: todayLogicalDate,
            requireToday: false
        )
    }

    public var todayAudioMin: Int {
        Int((Double(dailyStatsMap[todayLogicalDate]?.audioSec ?? 0) / 60.0).rounded())
    }

    public var todayManualMin: Int {
        dailyStatsMap[todayLogicalDate]?.manualMin ?? 0
    }

    public var todayTotalMin: Int {
        todayAudioMin + todayManualMin
    }

    public var isTodayQualified: Bool {
        LogicalClock.isQualified(audioSec: dailyStatsMap[todayLogicalDate]?.audioSec ?? 0, manualMin: todayManualMin)
    }

    // MARK: - Queue Check / Undo & Track Read / Favorite

    public func toggleQueueItemDone(_ trackId: String, showUndo: Bool = true) {
        guard let sched = reviewSchedules[trackId] else { return }
        if sched.lastCompletedDate == todayLogicalDate {
            revertQueueItemDone(trackId)
        } else {
            completeReviewSchedule(trackId: trackId, trigger: .manualCheck, showUndo: showUndo)
        }
    }

    private func completeReviewSchedule(
        trackId: String,
        trigger: ReviewTrigger,
        showUndo: Bool,
        refreshAndReload: Bool = true
    ) {
        guard let sched = reviewSchedules[trackId] else { return }
        lastUndoPrevLastCompletedDate[trackId] = sched.lastCompletedDate

        let completion = EbbinghausEngine.completeReview(
            schedule: sched,
            on: todayLogicalDate,
            trigger: trigger
        )
        let event = recordEvent(.reviewCompleted(completion.payload), refreshAndReload: refreshAndReload)
        lastUndoReviewEventId[trackId] = event.eventId

        if refreshAndReload && todayQueuePendingCount == 0 {
            Haptics.success()
        }

        if showUndo {
            let title = tracksById[trackId]?.displayTitle ?? "本曲"
            showToast("已完成「\(title)」", undoTitle: "撤销") { [weak self] in
                self?.revertQueueItemDone(trackId)
            }
        }
    }

    public func revertQueueItemDone(_ trackId: String, refreshAndReload: Bool = true) {
        let targetEventId = lastUndoReviewEventId[trackId] ?? reviewSchedules[trackId]?.lastReviewEventId
        if let targetId = targetEventId,
           let origEvent = try? eventStore.event(id: targetId),
           let revertPayload = EbbinghausEngine.makeRevertPayload(
            from: origEvent,
            previousLastCompletedDate: lastUndoPrevLastCompletedDate[trackId] ?? nil
           ) {
            recordEvent(.reviewReverted(revertPayload), refreshAndReload: refreshAndReload)
            return
        }

        // Fallback revert if schedule was seeded without prior review_completed event
        if let sched = reviewSchedules[trackId] {
            let fallback = ReviewRevertedPayload(
                trackId: trackId,
                targetEventId: targetEventId ?? EventIDGenerator.nextID(),
                restoredStepIndex: max(0, sched.stepIndex - 1),
                restoredDueDate: todayLogicalDate,
                restoredLastCompletedDate: nil
            )
            recordEvent(.reviewReverted(fallback), refreshAndReload: refreshAndReload)
        }
    }

    public func toggleAllQueueDone() {
        let queue = todayQueue
        guard !queue.isEmpty else { return }
        let allDone = queue.allSatisfy(\.isDone)
        let affectedIds = queue.filter { allDone ? $0.isDone : !$0.isDone }.map(\.id)
        for id in affectedIds {
            if allDone {
                revertQueueItemDone(id, refreshAndReload: false)
            } else {
                completeReviewSchedule(trackId: id, trigger: .manualCheck, showUndo: false, refreshAndReload: false)
            }
        }
        refreshFromStore()
        scheduleAutoSyncIfEnabled()
        publishWidgetSnapshot(reloadTimeline: true)
        if !allDone {
            Haptics.success()
            showToast("已全部标为已听（\(affectedIds.count) 本）", undoTitle: "撤销") { [weak self] in
                guard let self else { return }
                for id in affectedIds {
                    self.revertQueueItemDone(id, refreshAndReload: false)
                }
                self.refreshFromStore()
                self.scheduleAutoSyncIfEnabled()
                self.publishWidgetSnapshot(reloadTimeline: true)
            }
        }
    }

    public func toggleTrackRead(_ trackId: String) {
        guard let track = tracksById[trackId] else { return }
        let nextRead = !track.isRead
        recordEvent(.trackReadToggled(TrackReadToggledPayload(trackId: trackId, isRead: nextRead)))
    }

    public func toggleTrackFavorite(_ trackId: String) {
        guard let track = tracksById[trackId] else { return }
        let nextFav = !track.isFavorite
        recordEvent(.trackFavoriteToggled(TrackFavoriteToggledPayload(trackId: trackId, isFavorite: nextFav)))
    }

    // MARK: - Audio Playback & Mutual Exclusion Iron Law

    public var currentTrack: TrackRecord? {
        if let id = currentTrackId, let found = tracksById[id] {
            return found
        }
        return todayQueue.first?.track ?? tracks.first
    }

    public var currentSeriesName: String {
        guard let track = currentTrack else { return "" }
        return seriesName(for: track.seriesId)
    }

    public var currentQueueItem: TodayQueueItem? {
        guard let id = currentTrack?.id else { return nil }
        return todayQueue.first(where: { $0.id == id })
    }

    public func playTrack(_ track: TrackRecord, source: PlaybackSourceType = .daily, switchToFocus: Bool = false) {
        // IRON LAW: Cannot play audio while companion timer is active (running or paused awaiting settlement)!
        if companionTimer.isActive {
            Haptics.warning()
            pendingPlayConflict = PendingPlayRequest(
                track: track,
                source: source,
                switchToFocus: switchToFocus,
                isResumeToggle: false
            )
            return
        }
        startPlaybackUnchecked(track: track, source: source, switchToFocus: switchToFocus)
    }

    public func playTodayQueueNow(switchToFocus: Bool = false) {
        let pendingTracks = todayQueue.filter { !$0.isDone }.map(\.track)
        if let nextPending = pendingTracks.first {
            if pushTodayQueueToXiaoMusicIfConfigured(pendingTracks: pendingTracks, switchToFocus: switchToFocus) {
                return
            }
            playTrack(nextPending, source: .daily, switchToFocus: switchToFocus)
        } else if let freeTrack = nextFreeListenTrack() {
            playTrack(freeTrack, source: .free, switchToFocus: switchToFocus)
        } else if let anyTrack = tracks.first {
            playTrack(anyTrack, source: .free, switchToFocus: switchToFocus)
        }
    }

    private func pushTodayQueueToXiaoMusicIfConfigured(
        pendingTracks: [TrackRecord],
        switchToFocus: Bool
    ) -> Bool {
        guard !companionTimer.isActive else { return false }
        guard deviceMode == .xiaomusic,
              settings.xiaoMusicEnabled,
              settings.xiaoMusicAutoSyncQueue,
              let rawBase = settings.xiaoMusicBaseURL,
              let xmURL = URL(string: rawBase) else {
            return false
        }
        let webdavTracks = pendingTracks.filter { $0.sourceKind == .webdav }
        guard !webdavTracks.isEmpty, let leadTrack = webdavTracks.first else {
            return false
        }

        playbackStartTask?.cancel()
        playbackStartTask = nil
        demoPlaybackTickerTask?.cancel()
        demoPlaybackTickerTask = nil
        audioPlayerEngine.pause()

        currentTrackId = leadTrack.id
        playbackSource = .daily
        durationSec = Double(max(1, leadTrack.durationSec))
        currentSec = 0
        effectiveRanges = []
        repeat3Remaining = (loopMode == .repeat3) ? 2 : 0
        if switchToFocus {
            selectedTab = .focus
            isDockCollapsed = false
        }

        let leadSeriesName = seriesName(for: leadTrack.seriesId)
        playbackStartTask = Task { @MainActor [weak self] in
            guard let self, !Task.isCancelled else { return }
            let xmClient = XiaoMusicClient(baseURL: xmURL, deviceId: self.settings.xiaoMusicDeviceId)
            if let webdav = await self.endpointResolver.makeActiveWebDAVClient() {
                let queueItems: [(track: TrackRecord, streamURL: URL)] = webdavTracks.compactMap { tr in
                    guard let url = try? webdav.resourceURL(for: tr.relativePath) else { return nil }
                    return (track: tr, streamURL: url)
                }
                if !queueItems.isEmpty,
                   let res = try? await xmClient.pushQueue(
                    queueItems,
                    sourceType: .daily,
                    logicalDate: self.todayLogicalDate,
                    localDeviceId: self.settings.deviceId,
                    activeStageId: self.settings.activeStageId,
                    profileId: self.settings.profileId
                   ) {
                    guard !Task.isCancelled else { return }
                    _ = try? self.eventStore.mergeEvents(res.estimatedEvents)
                    self.refreshFromStore()
                    self.scheduleAutoSyncIfEnabled()
                    self.publishWidgetSnapshot(reloadTimeline: true)
                    self.showToast(res.message)
                    return
                }
            }
            guard !Task.isCancelled else { return }
            self.showToast("小爱队列推送暂不可达，已切回本机播放")
            let started = await self.audioPlayerEngine.play(
                track: leadTrack,
                seriesName: leadSeriesName,
                sourceType: .daily,
                startAt: 0
            )
            guard !Task.isCancelled, started else { return }
            self.prefetchUpcomingTrackIfNeeded(after: leadTrack)
            self.publishWidgetSnapshot(reloadTimeline: true)
        }
        return true
    }

    public func togglePlayPause() {
        if isPlaying {
            pauseAudio()
            return
        }
        // IRON LAW: Check mutual exclusion before resuming playback
        if companionTimer.isActive {
            Haptics.warning()
            pendingPlayConflict = PendingPlayRequest(
                track: currentTrack,
                source: playbackSource,
                switchToFocus: false,
                isResumeToggle: true
            )
            return
        }

        let isCurrentTrackDemo = (currentTrack?.sourceKind == .demo)
        if isCurrentTrackDemo {
            if let track = currentTrack {
                if currentTrackId != track.id {
                    startPlaybackUnchecked(track: track, source: playbackSource, switchToFocus: false)
                } else {
                    isPlaying = true
                    demoEffectiveTracker.beginPlayback(at: currentSec)
                    startDemoPlaybackTicker()
                }
            }
        } else {
            if audioPlayerEngine.currentTrack?.id == currentTrack?.id {
                _ = audioPlayerEngine.resume()
            } else if let track = currentTrack {
                let resumeAt = (currentTrackId == track.id && currentSec > 1 && currentSec + 3 < durationSec) ? currentSec : 0
                startPlaybackUnchecked(
                    track: track,
                    source: playbackSource,
                    switchToFocus: false,
                    startAt: resumeAt
                )
            }
        }
    }

    public func pauseAudio() {
        playbackStartTask?.cancel()
        playbackStartTask = nil
        if currentTrack?.sourceKind == .demo {
            demoEffectiveTracker.pause(at: currentSec)
            isPlaying = false
            demoPlaybackTickerTask?.cancel()
            demoPlaybackTickerTask = nil
        } else {
            audioPlayerEngine.pause()
            isPlaying = false
        }
        publishWidgetSnapshot(reloadTimeline: true)
    }

    public func skipTrack(delta: Int) {
        let playlist = currentPlaylist()
        guard !playlist.isEmpty else { return }
        let idx = playlist.firstIndex(where: { $0.id == currentTrack?.id }) ?? 0
        let nextIdx = (idx + delta + playlist.count) % playlist.count
        let nextTrack = playlist[nextIdx]
        if companionTimer.isActive {
            pendingPlayConflict = PendingPlayRequest(track: nextTrack, source: playbackSource, switchToFocus: false, isResumeToggle: false)
            return
        }
        startPlaybackUnchecked(track: nextTrack, source: playbackSource, switchToFocus: false)
    }

    public func seekAudio(to seconds: Double) {
        let clamped = min(max(0, seconds), max(1, durationSec))
        currentSec = clamped
        if currentTrack?.sourceKind == .demo {
            demoEffectiveTracker.seek(to: clamped, isPlaying: isPlaying)
            effectiveRanges = demoEffectiveTracker.evaluate().mergedSegments.map { $0.start...$0.end }
        } else {
            audioPlayerEngine.seek(to: clamped)
        }
    }

    public func cycleLoopMode() {
        Haptics.light()
        loopMode = audioPlayerEngine.cycleLoopMode()
        repeat3Remaining = (loopMode == .repeat3) ? 2 : 0
    }

    public func setPlaybackRate(_ rate: PlaybackRateOption) {
        Haptics.selection()
        playbackRate = rate
        audioPlayerEngine.setPlaybackRate(rate)
    }

    public func setSleepTimer(_ option: SleepTimerOption) {
        Haptics.selection()
        sleepTimer = option
        audioPlayerEngine.setSleepTimer(option)
        if let sec = option.durationSeconds {
            sleepTimerDeadline = Date().addingTimeInterval(sec)
        } else {
            sleepTimerDeadline = nil
        }
    }

    public func setDeviceMode(_ mode: DeviceMode) {
        Haptics.selection()
        deviceMode = mode
    }

    public func resolveConflictContinueTimer() {
        pendingPlayConflict = nil
    }

    public func resolveConflictSettleTimer() {
        pendingPlayConflict = nil
        openCompanionTimerFinish()
    }

    private func startPlaybackUnchecked(
        track: TrackRecord,
        source: PlaybackSourceType,
        switchToFocus: Bool,
        startAt startSec: Double = 0
    ) {
        if track.sourceKind == .webdav && networkMode == .offline && !track.isCachedLocally && offlineCacheEntries[track.id] == nil {
            showToast("当前离线，该曲目尚未缓存")
            return
        }

        playbackStartTask?.cancel()
        playbackStartTask = nil

        currentTrackId = track.id
        playbackSource = source
        durationSec = Double(max(1, track.durationSec))
        let clampedStart = min(max(0, startSec), max(0, durationSec - 1))
        currentSec = clampedStart
        effectiveRanges = []
        repeat3Remaining = (loopMode == .repeat3) ? 2 : 0
        if source == .free {
            settings.freeListenLastTrackId = track.id
            persistSettings()
        }
        if switchToFocus {
            selectedTab = .focus
            isDockCollapsed = false
        }

        // XiaoMusic remote push mode (for WebDAV tracks): only fall back to local playback on push failure
        if deviceMode == .xiaomusic && settings.xiaoMusicEnabled && track.sourceKind == .webdav,
           let rawBase = settings.xiaoMusicBaseURL,
           let xmURL = URL(string: rawBase) {
            demoPlaybackTickerTask?.cancel()
            demoPlaybackTickerTask = nil
            audioPlayerEngine.pause()
            let sName = seriesName(for: track.seriesId)
            playbackStartTask = Task { @MainActor [weak self] in
                guard let self, !Task.isCancelled else { return }
                let xmClient = XiaoMusicClient(baseURL: xmURL, deviceId: self.settings.xiaoMusicDeviceId)
                if let webdav = await self.endpointResolver.makeActiveWebDAVClient(),
                   let streamURL = try? webdav.resourceURL(for: track.relativePath) {
                    if let res = try? await xmClient.pushTrack(
                        track,
                        streamURL: streamURL,
                        sourceType: source,
                        logicalDate: self.todayLogicalDate,
                        localDeviceId: self.settings.deviceId,
                        activeStageId: self.settings.activeStageId,
                        profileId: self.settings.profileId
                    ) {
                        guard !Task.isCancelled else { return }
                        for evt in res.estimatedEvents {
                            _ = try? self.eventStore.appendEvent(evt)
                        }
                        self.refreshFromStore()
                        self.scheduleAutoSyncIfEnabled()
                        self.publishWidgetSnapshot(reloadTimeline: true)
                        return
                    }
                }
                guard !Task.isCancelled else { return }
                self.showToast("小爱推送暂不可达，已切回本机播放")
                let started = await self.audioPlayerEngine.play(track: track, seriesName: sName, sourceType: source, startAt: clampedStart)
                guard !Task.isCancelled, started else { return }
                self.prefetchUpcomingTrackIfNeeded(after: track)
                self.publishWidgetSnapshot(reloadTimeline: true)
            }
            return
        }

        if track.sourceKind == .demo {
            audioPlayerEngine.pause()
            isPlaying = true
            demoEffectiveTracker.reset(durationSec: durationSec)
            demoEffectiveTracker.beginPlayback(at: clampedStart)
            startDemoPlaybackTicker()
        } else {
            demoPlaybackTickerTask?.cancel()
            demoPlaybackTickerTask = nil
            let sName = seriesName(for: track.seriesId)
            playbackStartTask = Task { @MainActor [weak self] in
                guard let self, !Task.isCancelled else { return }
                let started = await self.audioPlayerEngine.play(track: track, seriesName: sName, sourceType: source, startAt: clampedStart)
                guard !Task.isCancelled, started else { return }
                self.prefetchUpcomingTrackIfNeeded(after: track)
                self.publishWidgetSnapshot(reloadTimeline: true)
            }
        }
    }

    private func prefetchUpcomingTrackIfNeeded(after current: TrackRecord) {
        let playlist = currentPlaylist()
        guard playlist.count > 1,
              let idx = playlist.firstIndex(where: { $0.id == current.id }) else {
            return
        }
        let nextTrack = playlist[(idx + 1) % playlist.count]
        guard nextTrack.id != current.id else { return }
        audioPlayerEngine.prefetchNextTrack(nextTrack)
    }

    private func currentPlaylist() -> [TrackRecord] {
        switch playbackSource {
        case .daily:
            let q = todayQueue.map(\.track)
            return q.isEmpty ? activeStageTracks() : q
        case .series:
            if let sid = currentTrack?.seriesId {
                let s = tracks(forSeries: sid)
                if !s.isEmpty { return s }
            }
            return activeStageTracks()
        case .free:
            return activeStageTracks()
        }
    }

    private func activeStageTracks() -> [TrackRecord] {
        let stageTracks = tracks.filter { $0.stageId == settings.activeStageId && !$0.isMissing && !isSeriesHidden($0.seriesId) }
        return stageTracks.isEmpty ? tracks : stageTracks
    }

    private func nextFreeListenTrack() -> TrackRecord? {
        let pool = activeStageTracks()
        guard !pool.isEmpty else { return nil }
        if let lastId = settings.freeListenLastTrackId,
           let idx = pool.firstIndex(where: { $0.id == lastId }) {
            return pool[(idx + 1) % pool.count]
        }
        return pool.first
    }

    private func startDemoPlaybackTicker() {
        demoPlaybackTickerTask?.cancel()
        demoPlaybackTickerTask = Task { @MainActor [weak self] in
            while let self, !Task.isCancelled, self.isPlaying, self.currentTrack?.sourceKind == .demo {
                try? await Task.sleep(nanoseconds: 500_000_000)
                guard !Task.isCancelled, self.isPlaying else { break }

                if let deadline = self.sleepTimerDeadline, Date() >= deadline {
                    self.sleepTimer = .off
                    self.sleepTimerDeadline = nil
                    self.pauseAudio()
                    break
                }

                let step = 0.5 * self.playbackRate.rawValue
                self.currentSec = min(self.durationSec, self.currentSec + step)
                let eval = self.demoEffectiveTracker.advance(to: self.currentSec)
                self.effectiveRanges = eval.mergedSegments.map { $0.start...$0.end }

                if let autoDone = self.demoEffectiveTracker.consumeAutoCompleteTrigger(),
                   let track = self.currentTrack,
                   self.playbackSource == .daily,
                   self.reviewSchedules[track.id]?.lastCompletedDate != self.todayLogicalDate {
                    _ = autoDone
                    self.completeReviewSchedule(trackId: track.id, trigger: .auto80pct, showUndo: false)
                }

                if self.currentSec >= self.durationSec {
                    self.handleDemoTrackFinished()
                }
            }
        }
    }

    private func handleDemoTrackFinished() {
        demoEffectiveTracker.pause(at: currentSec)
        let eval = demoEffectiveTracker.evaluate()
        if let track = currentTrack, eval.effectiveSec >= 1 {
            let stageId = (track.stageId == "stage-extra") ? settings.activeStageId : track.stageId
            recordEvent(.trackListened(TrackListenedPayload(
                trackId: track.id,
                stageId: stageId,
                seriesId: track.seriesId,
                effectiveSec: Int(eval.effectiveSec.rounded()),
                completionRatio: eval.completionRatio,
                sourceType: playbackSource,
                deviceMode: deviceMode
            )))
        }

        if sleepTimer == .endOfTrack {
            sleepTimer = .off
            pauseAudio()
            return
        }

        switch loopMode {
        case .repeat1:
            currentSec = 0
            demoEffectiveTracker.reset(durationSec: durationSec)
            demoEffectiveTracker.beginPlayback(at: 0)
            effectiveRanges = []
        case .repeat3:
            if repeat3Remaining > 0 {
                repeat3Remaining -= 1
                currentSec = 0
                demoEffectiveTracker.reset(durationSec: durationSec)
                demoEffectiveTracker.beginPlayback(at: 0)
                effectiveRanges = []
            } else {
                skipTrack(delta: 1)
            }
        case .order:
            skipTrack(delta: 1)
        }
    }

    // MARK: - Companion Timer & Manual Log (Mutual Exclusion + Single-Clock)

    public func openCompanionLauncher(seriesId: String? = nil, initialTab: CompanionLauncherTab = .timer) {
        if companionTimer.isActive {
            companionOverlayMode = .running
            return
        }
        companionOverlayMode = .launcher(prefillSeriesId: seriesId, initialTab: initialTab)
    }

    public func startCompanionTimer(
        seriesId: String?,
        customTitle: String?,
        categoryKey: CategoryKey,
        stageId: String,
        countdownMinutes: Int? = nil
    ) {
        // IRON LAW: Starting companion timer automatically pauses active audio playback!
        if isPlaying || audioPlayerEngine.isActiveSession {
            audioPlayerEngine.pauseForExternalActivity(reason: "companion_timer")
            pauseAudio()
            showToast("已自动暂停熏听")
        }

        let now = Date()
        var state = CompanionTimerState()
        state.sessionId = UUID().uuidString
        state.sessionCreatedAt = now
        state.isActive = true
        state.isRunning = true
        state.startedAt = now
        state.accumulatedSec = 0
        if let cdMin = countdownMinutes, cdMin > 0 {
            state.countdownTargetSec = cdMin * 60
        }
        if let seriesId, let ser = self.series(id: seriesId) {
            state.selectedSeriesId = seriesId
            state.selectedStageId = roadmap.stageForSeries(id: seriesId)?.id ?? (stageId.isEmpty ? settings.activeStageId : stageId)
            state.categoryKey = ser.categoryKey
            state.title = ser.name
            state.isCustom = false
        } else {
            state.selectedSeriesId = nil
            state.selectedStageId = stageId.isEmpty ? settings.activeStageId : stageId
            state.categoryKey = categoryKey
            state.title = (customTitle?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
                ? customTitle!.trimmingCharacters(in: .whitespacesAndNewlines)
                : "亲子阅读"
            state.isCustom = true
        }
        companionTimer = state
        companionTimerElapsedSec = 0
        companionOverlayMode = .running
        isDockCollapsed = false
        startCompanionTicker()
        persistCompanionTimerAndSyncLiveActivity()
        syncIdleTimerDisabled()
    }

    public func toggleCompanionTimerPause() {
        guard applyCompanionTimerPauseMutation() else { return }
        persistCompanionTimerAndSyncLiveActivity()
        syncIdleTimerDisabled()
    }

    /// Async variant invoked by Lock Screen / Dynamic Island `ToggleCompanionTimerIntent`
    /// so ActivityKit updates are awaited before iOS suspends the background process.
    public func toggleCompanionTimerPauseAwaitingLiveActivity() async {
        guard applyCompanionTimerPauseMutation() else { return }
        await persistCompanionTimerAndSyncLiveActivityAwaiting()
        syncIdleTimerDisabled()
    }

    private func applyCompanionTimerPauseMutation() -> Bool {
        guard companionTimer.isActive else { return false }
        let now = Date()
        if companionTimer.isRunning {
            if let start = companionTimer.startedAt {
                companionTimer.accumulatedSec += max(0, now.timeIntervalSince(start))
            }
            if let target = companionTimer.countdownTargetSec, target > 0 {
                companionTimer.accumulatedSec = min(TimeInterval(target), companionTimer.accumulatedSec)
            }
            companionTimer.startedAt = nil
            companionTimer.isRunning = false
            companionTimerElapsedSec = companionTimer.elapsedSeconds(at: now)
            companionTickerTask?.cancel()
            companionTickerTask = nil
        } else {
            guard !companionTimer.isCountdownCompleted(at: now) else { return false }
            companionTimer.startedAt = now
            companionTimer.isRunning = true
            startCompanionTicker()
        }
        return true
    }

    public func minimizeCompanionTimer() {
        companionOverlayMode = nil
        syncIdleTimerDisabled()
    }

    public func openCompanionTimerFinish() {
        if companionTimer.isRunning {
            toggleCompanionTimerPause()
        }
        companionOverlayMode = .finish
        syncIdleTimerDisabled()
    }

    public func discardCompanionTimer() {
        companionTickerTask?.cancel()
        companionTickerTask = nil
        companionTimer = CompanionTimerState()
        companionTimerElapsedSec = 0
        companionOverlayMode = nil
        sessionPersistence.clearCompanionTimer()
        LiveActivityManager.shared.endAllCompanionActivities()
        LiveActivityManager.shared.cancelOvertimeReminder()
        publishWidgetSnapshot(reloadTimeline: true)
        syncIdleTimerDisabled()
    }

    public func toggleTimerCheckedTrack(_ trackId: String) {
        if companionTimer.checkedTrackIds.contains(trackId) {
            companionTimer.checkedTrackIds.remove(trackId)
        } else {
            companionTimer.checkedTrackIds.insert(trackId)
        }
        if companionTimer.isActive {
            persistCompanionTimerAndSyncLiveActivity()
        }
    }

    public func commitCompanionTimer(adjustedMinutes: Int, enqueueD1: Bool) {
        let minutes = max(1, adjustedMinutes)
        let linked = Array(companionTimer.checkedTrackIds)
        let stageId = companionTimer.selectedStageId
        let seriesId = companionTimer.selectedSeriesId
        let categoryKey = companionTimer.categoryKey
        let title = companionTimer.title
        let isCustom = companionTimer.isCustom

        // Clear timer state BEFORE recording event so the single widget reload reflects settled state
        companionTickerTask?.cancel()
        companionTickerTask = nil
        companionTimer = CompanionTimerState()
        companionTimerElapsedSec = 0
        companionOverlayMode = nil
        sessionPersistence.clearCompanionTimer()
        LiveActivityManager.shared.endAllCompanionActivities()
        LiveActivityManager.shared.cancelOvertimeReminder()
        syncIdleTimerDisabled()

        logManualCompanion(
            stageId: stageId,
            seriesId: seriesId,
            categoryKey: categoryKey,
            title: title,
            durationMin: minutes,
            isCustom: isCustom,
            linkedTrackIds: linked,
            enqueueD1: enqueueD1
        )
    }

    /// Manual companion log — NEVER interrupts active background audio!
    public func logManualCompanion(
        stageId: String,
        seriesId: String?,
        categoryKey: CategoryKey,
        title: String,
        durationMin: Int,
        isCustom: Bool,
        linkedTrackIds: [String] = [],
        enqueueD1: Bool = true
    ) {
        let minutes = max(1, durationMin)
        let resolvedStageId: String
        if let sid = seriesId, let st = roadmap.stageForSeries(id: sid) {
            resolvedStageId = st.id
        } else {
            resolvedStageId = stageId.isEmpty ? settings.activeStageId : stageId
        }

        recordEvent(.companionLogged(CompanionLoggedPayload(
            stageId: resolvedStageId,
            seriesId: seriesId,
            categoryKey: categoryKey,
            durationMin: minutes,
            isCustom: isCustom,
            title: title,
            linkedTrackIds: linkedTrackIds,
            enqueueD1: enqueueD1
        )))

        Haptics.success()
    }

    public func updateCompanionLog(
        _ log: CompanionLogRecord,
        newTitle: String,
        newDurationMin: Int,
        newCategoryKey: CategoryKey
    ) {
        let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        recordEvent(.companionUpdated(CompanionUpdatedPayload(
            targetEventId: log.eventId,
            stageId: log.stageId,
            seriesId: log.seriesId,
            categoryKey: newCategoryKey,
            durationMin: max(1, newDurationMin),
            isCustom: log.isCustom,
            title: trimmed.isEmpty ? log.title : trimmed,
            linkedTrackIds: log.linkedTrackIds,
            enqueueD1: log.enqueueD1
        )), logicalDate: log.logicalDate)
    }

    public func deleteCompanionLog(_ eventId: String) {
        recordEvent(.companionDeleted(CompanionDeletedPayload(targetEventId: eventId)))
    }

    public var recommendedCompanionItems: [CompanionRecommendationItem] {
        let hiddenIds = Set(seriesPreferences.values.filter(\.hidden).map(\.seriesId))
        let recs = CompanionRecommender.recommend(
            seed: roadmap,
            activeStageId: settings.activeStageId,
            hiddenSeriesIds: hiddenIds,
            tracks: tracks,
            companionLogs: companionLogs,
            now: Date(),
            rolloverHour: settings.rolloverHour,
            limit: 4
        )
        return recs.map { rec in
            let stName = roadmap.stage(id: rec.stageId)?.name ?? activeStage.name
            return CompanionRecommendationItem(
                id: rec.series.id,
                seriesId: rec.series.id,
                stageId: rec.stageId,
                title: rec.series.name,
                subtitle: "\(rec.reasonTag) · \(stName)",
                categoryKey: rec.series.categoryKey,
                isCustom: false
            )
        }
    }

    private func startCompanionTicker() {
        companionTickerTask?.cancel()
        companionTickerTask = Task { @MainActor [weak self] in
            while let self, !Task.isCancelled, self.companionTimer.isRunning {
                let now = Date()
                let nextSec = self.companionTimer.elapsedSeconds(at: now)
                if self.companionTimerElapsedSec != nextSec {
                    self.companionTimerElapsedSec = nextSec
                }
                if self.companionTimer.isCountdownCompleted(at: now) {
                    Haptics.success()
                    self.openCompanionTimerFinish()
                    break
                }
                try? await Task.sleep(nanoseconds: 500_000_000)
            }
        }
    }

    // MARK: - Calendar & Stats Analytics

    public func openCalendarStats(initialTab: StatsSubTab = .calendar) {
        calendarStatsInitialTab = initialTab
        showCalendarStatsSheet = true
    }

    public func dailyStats(for logicalDate: String) -> DailyStats {
        dailyStatsMap[logicalDate] ?? DailyStats(logicalDate: logicalDate, profileId: settings.profileId)
    }

    public func companionLogs(for logicalDate: String) -> [CompanionLogRecord] {
        companionLogs.filter { !$0.isDeleted && $0.logicalDate == logicalDate }
    }

    public var activeCompanionLogs: [CompanionLogRecord] {
        companionLogs.filter { !$0.isDeleted }
    }

    public func audioListeningLogs(for logicalDate: String) -> [AudioListeningSummary] {
        audioListeningLogs.filter { $0.logicalDate == logicalDate }
    }

    public func trackTitle(for trackId: String, seriesId: String) -> String {
        if let tr = tracks.first(where: { $0.id == trackId }) {
            return tr.displayTitle
        }
        return seriesName(for: seriesId)
    }

    public func deleteAudioListeningLog(_ summary: AudioListeningSummary) {
        guard !summary.eventIds.isEmpty else { return }
        recordEvent(
            .trackListenedDeleted(TrackListenedDeletedPayload(targetEventIds: summary.eventIds)),
            logicalDate: summary.logicalDate
        )
        showToast("已删除该条熏听记录")
    }

    public func deleteAllAudioListeningLogs(for logicalDate: String) {
        let dayLogs = audioListeningLogs(for: logicalDate)
        let ids = dayLogs.flatMap(\.eventIds)
        guard !ids.isEmpty else { return }
        recordEvent(
            .trackListenedDeleted(TrackListenedDeletedPayload(targetEventIds: ids)),
            logicalDate: logicalDate
        )
        showToast("已清空当日音频熏听记录")
    }

    private func rangeBounds(for range: StatsTimeRange) -> (start: String?, end: String?) {
        switch range {
        case .all:
            return (nil, nil)
        case .thisMonth:
            let ym = LogicalClock.yearMonth(from: todayLogicalDate)
            return ("\(ym)-01", todayLogicalDate)
        case .thisWeek:
            let start = LogicalClock.addDays(-6, to: todayLogicalDate)
            return (start, todayLogicalDate)
        }
    }

    private func dateFilterMatches(_ logicalDate: String, range: StatsTimeRange) -> Bool {
        let bounds = rangeBounds(for: range)
        if let start = bounds.start, logicalDate < start { return false }
        if let end = bounds.end, logicalDate > end { return false }
        return true
    }

    public func totalAudioHours(range: StatsTimeRange) -> Double {
        let sec = dailyStatsMap.values
            .filter { dateFilterMatches($0.logicalDate, range: range) }
            .reduce(0) { $0 + $1.audioSec }
        return Double(sec) / 3600.0
    }

    public var totalBaselineHours: Double {
        let mins = baselineLogs.filter { !$0.isDeleted }.reduce(0) { $0 + $1.durationMin }
        return Double(mins) / 60.0
    }

    public func totalManualHours(range: StatsTimeRange) -> Double {
        let min = dailyStatsMap.values
            .filter { dateFilterMatches($0.logicalDate, range: range) }
            .reduce(0) { $0 + $1.manualMin }
        let baselineHours = (range == .all) ? totalBaselineHours : 0.0
        return Double(min) / 60.0 + baselineHours
    }

    public func totalQualifiedDays(range: StatsTimeRange) -> Int {
        dailyStatsMap.values.filter { dateFilterMatches($0.logicalDate, range: range) && $0.qualified }.count
    }

    public func averageDailyMinutes(range: StatsTimeRange) -> Int {
        // Compute strictly from dailyStatsMap so historical carry-overs never distort daily averages.
        let filtered = dailyStatsMap.values.filter { dateFilterMatches($0.logicalDate, range: range) }
        let totalDailyMinutes = filtered.reduce(0.0) { $0 + Double($1.audioSec) / 60.0 + Double($1.manualMin) }
        let days: Double
        switch range {
        case .thisWeek:
            days = 7.0
        case .thisMonth:
            let dayOfMonth = Int(todayLogicalDate.suffix(2)) ?? 1
            days = Double(max(1, dayOfMonth))
        case .all:
            let recordedDays = dailyStatsMap.values.filter { $0.totalMinutes > 0 }.count
            days = Double(max(1, recordedDays))
        }
        return Int((totalDailyMinutes / days).rounded())
    }

    public func categoryBreakdown(range: StatsTimeRange) -> [CategoryStatSlice] {
        let bounds = rangeBounds(for: range)
        let seriesSecs = (try? eventStore.seriesAccumulatedSeconds(
            profileId: settings.profileId,
            from: bounds.start,
            to: bounds.end
        )) ?? [:]

        var hoursMap: [CategoryKey: Double] = [:]
        for (seriesId, sec) in seriesSecs {
            let cat = self.series(id: seriesId)?.categoryKey ?? .explore
            hoursMap[cat, default: 0] += Double(sec) / 3600.0
        }
        // Custom out-of-library companion logs (seriesId == nil)
        for log in companionLogs where !log.isDeleted && log.seriesId == nil && dateMatchesBounds(log.logicalDate, bounds: bounds) {
            hoursMap[log.categoryKey, default: 0] += Double(log.durationMin) / 60.0
        }
        // Custom out-of-library historical baseline logs (seriesId == nil) for `.all`
        if range == .all {
            for base in baselineLogs where !base.isDeleted && base.seriesId == nil {
                hoursMap[base.categoryKey, default: 0] += Double(base.durationMin) / 60.0
            }
        }

        let total = max(0.001, hoursMap.values.reduce(0, +))
        return CategoryKey.allCases.compactMap { key in
            let hrs = hoursMap[key] ?? 0
            guard hrs > 0.01 else { return nil }
            return CategoryStatSlice(categoryKey: key, hours: hrs, percentage: hrs / total)
        }.sorted { $0.hours > $1.hours }
    }

    public func seriesBreakdown(range: StatsTimeRange) -> [SeriesStatRow] {
        let bounds = rangeBounds(for: range)
        let seriesSecs = (try? eventStore.seriesAccumulatedSeconds(
            profileId: settings.profileId,
            from: bounds.start,
            to: bounds.end
        )) ?? [:]

        var manualMinBySeries: [String: Int] = [:]
        for log in companionLogs where !log.isDeleted && dateMatchesBounds(log.logicalDate, bounds: bounds) {
            if let sid = log.seriesId {
                manualMinBySeries[sid, default: 0] += log.durationMin
            }
        }
        if range == .all {
            for base in baselineLogs where !base.isDeleted {
                if let sid = base.seriesId {
                    manualMinBySeries[sid, default: 0] += base.durationMin
                }
            }
        }

        var rows: [SeriesStatRow] = []
        var seenSeriesIds = Set<String>()

        func appendRow(series ser: RoadmapSeries, stageId: String) {
            guard seenSeriesIds.insert(ser.id).inserted else { return }
            let totalSec = seriesSecs[ser.id] ?? 0
            let manualMin = manualMinBySeries[ser.id] ?? 0
            let audioSec = max(0, totalSec - manualMin * 60)
            let aHrs = Double(audioSec) / 3600.0
            let mHrs = Double(manualMin) / 60.0
            if aHrs + mHrs > 0.01 {
                rows.append(
                    SeriesStatRow(
                        id: ser.id,
                        name: ser.name,
                        stageId: stageId,
                        categoryKey: ser.categoryKey,
                        audioHours: aHrs,
                        manualHours: mHrs
                    )
                )
            }
        }

        for stage in orderedStages {
            for ser in stage.series {
                appendRow(series: ser, stageId: stage.id)
            }
        }
        for extra in dynamicExtraSeries {
            appendRow(series: extra, stageId: "stage-extra")
        }

        if range == .all {
            var customGrouped: [String: (title: String, stageId: String, categoryKey: CategoryKey, minutes: Int)] = [:]
            for base in baselineLogs where !base.isDeleted && base.seriesId == nil {
                let key = "\(base.stageId)|\(base.categoryKey.rawValue)|\(base.title)"
                if var cur = customGrouped[key] {
                    cur.minutes += base.durationMin
                    customGrouped[key] = cur
                } else {
                    customGrouped[key] = (base.title, base.stageId, base.categoryKey, base.durationMin)
                }
            }
            for (key, entry) in customGrouped {
                let hrs = Double(entry.minutes) / 60.0
                if hrs > 0.01 {
                    rows.append(
                        SeriesStatRow(
                            id: "baseline-custom:\(key)",
                            name: entry.title,
                            stageId: entry.stageId,
                            categoryKey: entry.categoryKey,
                            audioHours: 0,
                            manualHours: hrs
                        )
                    )
                }
            }
        }

        return rows.sorted { $0.totalHours > $1.totalHours }
    }

    // MARK: - Historical Baseline Import, Edit, Undo & Data Export/Restore

    @discardableResult
    public func commitBaselineImport(items: [IHourParsedItem], source: BaselineSource) -> Int {
        let selected = items.filter { $0.isSelected && $0.durationMin > 0 }
        guard !selected.isEmpty else { return 0 }

        let existingFps = (try? eventStore.existingBaselineFingerprints(profileId: settings.profileId)) ?? []
        let batchId = EventIDGenerator.nextID()
        var payloads: [EventPayload] = []
        var totalMin = 0

        for item in selected {
            if !item.externalFingerprint.isEmpty && existingFps.contains(item.externalFingerprint) {
                continue
            }
            let cleanTitle = item.resolvedTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleanTitle.isEmpty else { continue }
            payloads.append(
                .baselineLogged(
                    BaselineLoggedPayload(
                        batchId: batchId,
                        source: source,
                        stageId: item.stageId,
                        seriesId: item.matchedSeriesId,
                        categoryKey: item.categoryKey,
                        durationMin: item.durationMin,
                        title: cleanTitle,
                        externalFingerprint: item.externalFingerprint.isEmpty ? nil : item.externalFingerprint
                    )
                )
            )
            totalMin += item.durationMin
        }

        guard !payloads.isEmpty else {
            showToast("所选记录已存在，未重复导入")
            return 0
        }

        let created = recordEvents(payloads)
        let insertedIds = created.map(\.eventId)
        let hoursStr = String(format: "%.1f", Double(totalMin) / 60.0)
        showToast("已结转 \(hoursStr) 小时", undoTitle: "撤销") { [weak self] in
            self?.deleteBaselineLogs(insertedIds)
        }
        return created.count
    }

    @discardableResult
    public func commitManualStageBaselines(_ stageMinutes: [String: Int]) -> Int {
        let entries = stageMinutes.filter { $0.value > 0 }
        guard !entries.isEmpty else { return 0 }

        let batchId = EventIDGenerator.nextID()
        var payloads: [EventPayload] = []
        var totalMin = 0

        for stage in orderedStages where !stage.isBrowseOnly {
            guard let mins = entries[stage.id], mins > 0 else { continue }
            payloads.append(
                .baselineLogged(
                    BaselineLoggedPayload(
                        batchId: batchId,
                        source: .manual,
                        stageId: stage.id,
                        seriesId: nil,
                        categoryKey: .storybook,
                        durationMin: mins,
                        title: "\(stage.name) 历史结转",
                        externalFingerprint: nil
                    )
                )
            )
            totalMin += mins
        }

        guard !payloads.isEmpty else { return 0 }
        let created = recordEvents(payloads)
        let insertedIds = created.map(\.eventId)
        let hoursStr = String(format: "%.1f", Double(totalMin) / 60.0)
        showToast("已结转 \(hoursStr) 小时", undoTitle: "撤销") { [weak self] in
            self?.deleteBaselineLogs(insertedIds)
        }
        return created.count
    }

    public func updateBaselineLog(
        eventId: String,
        stageId: String,
        seriesId: String?,
        categoryKey: CategoryKey,
        durationMin: Int,
        title: String
    ) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, durationMin > 0 else { return }
        recordEvent(
            .baselineUpdated(
                BaselineUpdatedPayload(
                    targetEventId: eventId,
                    stageId: stageId,
                    seriesId: seriesId,
                    categoryKey: categoryKey,
                    durationMin: durationMin,
                    title: trimmed
                )
            )
        )
        showToast("已更新结转记录")
    }

    public func deleteBaselineLogs(_ eventIds: [String]) {
        guard !eventIds.isEmpty else { return }
        recordEvent(.baselineDeleted(BaselineDeletedPayload(targetEventIds: eventIds)))
        showToast("已撤销结转记录")
    }

    public func baselineLogs(forBatch batchId: String) -> [BaselineLogRecord] {
        baselineLogs.filter { !$0.isDeleted && $0.batchId == batchId }
    }

    public func exportAllDataCSVFile() -> URL? {
        let csv = DataExportService.exportCSV(
            audioSummaries: audioListeningLogs,
            companionLogs: companionLogs,
            baselineLogs: baselineLogs,
            tracksById: tracksById,
            roadmap: roadmap
        )
        let filename = "小象听记录-\(todayLogicalDate).csv"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
        do {
            try csv.write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            showToast("导出表格失败")
            return nil
        }
    }

    public func exportEventsJSONLFile() -> URL? {
        do {
            let events = try eventStore.allEvents(profileId: settings.profileId)
            let jsonl = try DataExportService.exportEventsJSONL(events)
            let filename = "小象听备份-\(todayLogicalDate).jsonl"
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
            try jsonl.write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            showToast("导出备份失败")
            return nil
        }
    }

    @discardableResult
    public func importBackupJSONL(from url: URL) -> Int {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let content = try String(contentsOf: url, encoding: .utf8)
            let inserted = try eventStore.mergeJSONL(content, skipInvalidLines: true)
            refreshFromStore()
            if inserted > 0 {
                showToast("已恢复 \(inserted) 条记录")
            } else {
                showToast("数据已是最新")
            }
            return inserted
        } catch {
            showToast("备份文件无法读取")
            return 0
        }
    }

    private func dateMatchesBounds(_ date: String, bounds: (start: String?, end: String?)) -> Bool {
        if let s = bounds.start, date < s { return false }
        if let e = bounds.end, date > e { return false }
        return true
    }

    // MARK: - Offline Cache Management

    public var cacheQuota: CacheQuotaOption {
        CacheQuotaOption(rawValue: settings.cacheQuotaBytes) ?? .gb1
    }

    public var cacheStorageBreakdown: CacheStorageBreakdown {
        if let mgr = offlineCacheManager, let stats = try? mgr.storageStats() {
            return CacheStorageBreakdown(
                queueBytes: stats.queueBytes,
                seriesBytes: stats.seriesBytes,
                autoBytes: stats.autoBytes,
                quotaBytes: stats.quotaBytes
            )
        }
        var q: Int64 = 0, s: Int64 = 0, a: Int64 = 0
        for entry in offlineCacheEntries.values {
            switch entry.pinLevel {
            case .queue: q += entry.sizeBytes
            case .series: s += entry.sizeBytes
            case .auto: a += entry.sizeBytes
            }
        }
        return CacheStorageBreakdown(queueBytes: q, seriesBytes: s, autoBytes: a, quotaBytes: settings.cacheQuotaBytes)
    }

    public var cachedSeriesSummaries: [CachedSeriesSummary] {
        var totalTracksBySeries: [String: Int] = [:]
        for tr in tracks where !tr.isMissing {
            totalTracksBySeries[tr.seriesId, default: 0] += 1
        }
        var grouped: [String: (count: Int, bytes: Int64)] = [:]
        for (tid, entry) in offlineCacheEntries {
            guard let track = tracksById[tid] else { continue }
            var cur = grouped[track.seriesId] ?? (0, 0)
            cur.count += 1
            cur.bytes += entry.sizeBytes
            grouped[track.seriesId] = cur
        }
        return grouped.compactMap { sid, val in
            let ser = self.series(id: sid)
            let totalCount = totalTracksBySeries[sid] ?? 0
            return CachedSeriesSummary(
                seriesId: sid,
                seriesName: ser?.name ?? sid,
                categoryKey: ser?.categoryKey ?? .explore,
                cachedTrackCount: val.count,
                totalTrackCount: max(val.count, totalCount),
                sizeBytes: val.bytes
            )
        }.sorted { $0.sizeBytes > $1.sizeBytes }
    }

    public func isSeriesCached(_ seriesId: String) -> Bool {
        let seriesTracks = tracks(forSeries: seriesId)
        guard !seriesTracks.isEmpty else { return false }
        return seriesTracks.allSatisfy { offlineCacheEntries[$0.id] != nil }
    }

    public func setCacheQuota(_ quota: CacheQuotaOption) {
        settings.cacheQuotaBytes = quota.rawValue
        persistSettings()
        _ = try? offlineCacheManager?.setQuota(quota, evictImmediately: true)
        refreshFromStore()
    }

    public func setAutoCacheWhilePlaying(_ enabled: Bool) {
        settings.autoCacheWhilePlaying = enabled
        audioPlayerEngine.autoCacheWhilePlaying = enabled
        persistSettings()
    }

    @discardableResult
    public func cacheTodayQueue() async -> (cached: Int, failed: Int) {
        let queueTracks = todayQueue.map(\.track)
        guard !queueTracks.isEmpty else { return (0, 0) }
        isCachingTodayQueue = true
        todayQueueCacheProgress = (0, queueTracks.count)

        let webdavClient = await endpointResolver.makeActiveWebDAVClient()
        let token = baiduPanAccessToken
        var completed = 0
        var cachedCount = 0
        var failedCount = 0

        for track in queueTracks {
            switch track.sourceKind {
            case .local:
                // Permanently stored in local sandbox; already offline-ready
                cachedCount += 1
            case .baiduPan:
                if let mgr = offlineCacheManager,
                   let fsIdStr = track.remoteFileId,
                   let fsId = UInt64(fsIdStr),
                   !token.isEmpty {
                    do {
                        _ = try await mgr.cacheTrackFromExternalDownload(track, pinLevel: .queue) { destURL in
                            try await self.baiduPanClient.downloadFile(fsId: fsId, accessToken: token, to: destURL)
                        }
                        cachedCount += 1
                    } catch {
                        failedCount += 1
                    }
                } else {
                    failedCount += 1
                }
            case .webdav:
                if let mgr = offlineCacheManager, let client = webdavClient {
                    do {
                        _ = try await mgr.cacheTrack(track, using: client, pinLevel: .queue)
                        cachedCount += 1
                    } catch {
                        failedCount += 1
                    }
                } else {
                    failedCount += 1
                }
            case .demo:
                try? await Task.sleep(nanoseconds: 140_000_000)
                let entry = OfflineCacheEntry(
                    trackId: track.id,
                    localFilename: "\(track.id).mp3",
                    sizeBytes: max(track.fileSizeBytes, 3_600_000),
                    pinLevel: .queue,
                    lastAccessedAt: Self.nowMs(),
                    createdAt: Self.nowMs()
                )
                do {
                    try eventStore.upsertCacheEntry(entry)
                    cachedCount += 1
                } catch {
                    failedCount += 1
                }
            }
            completed += 1
            todayQueueCacheProgress = (completed, queueTracks.count)
        }

        refreshFromStore()
        isCachingTodayQueue = false
        if cachedCount > 0 && failedCount == 0 {
            Haptics.success()
        } else if failedCount > 0 {
            Haptics.warning()
        }
        return (cachedCount, failedCount)
    }

    public func cacheSeries(_ seriesId: String) async {
        let seriesTracks = tracks(forSeries: seriesId)
        guard !seriesTracks.isEmpty else {
            showToast("该系列暂无可缓存音频")
            return
        }
        let webdavClient = await endpointResolver.makeActiveWebDAVClient()
        let token = baiduPanAccessToken

        for track in seriesTracks {
            switch track.sourceKind {
            case .local:
                continue
            case .baiduPan:
                if let mgr = offlineCacheManager,
                   let fsIdStr = track.remoteFileId,
                   let fsId = UInt64(fsIdStr),
                   !token.isEmpty {
                    _ = try? await mgr.cacheTrackFromExternalDownload(track, pinLevel: .series) { destURL in
                        try await self.baiduPanClient.downloadFile(fsId: fsId, accessToken: token, to: destURL)
                    }
                }
            case .webdav:
                if let mgr = offlineCacheManager, let client = webdavClient {
                    _ = try? await mgr.cacheTrack(track, using: client, pinLevel: .series)
                }
            case .demo:
                let entry = OfflineCacheEntry(
                    trackId: track.id,
                    localFilename: "\(track.id).mp3",
                    sizeBytes: max(track.fileSizeBytes, 4_200_000),
                    pinLevel: .series,
                    lastAccessedAt: Self.nowMs(),
                    createdAt: Self.nowMs()
                )
                try? eventStore.upsertCacheEntry(entry)
            }
        }
        refreshFromStore()
        Haptics.success()
    }

    public func clearSeriesCache(_ seriesId: String) {
        if let mgr = offlineCacheManager {
            try? mgr.clearSeriesCache(seriesId: seriesId, tracks: tracks)
        } else {
            for track in tracks(forSeries: seriesId) {
                try? eventStore.deleteCacheEntry(trackId: track.id)
            }
        }
        refreshFromStore()
    }

    public func clearAllCache() {
        if let mgr = offlineCacheManager {
            try? mgr.clearAllCache()
        } else {
            try? eventStore.deleteAllCacheEntries()
        }
        refreshFromStore()
    }

    // MARK: - Scroll-Linked Dock Collapse (Audio Mini Player & Timer Bar, 120Hz Hysteresis)

    public func handleScrollOffset(_ offset: CGFloat) {
        let hasUpperBar = companionTimer.isActive || (selectedTab != .focus && currentTrack != nil)
        guard hasUpperBar else {
            if isDockCollapsed { isDockCollapsed = false }
            scrollAnchorOffset = offset
            lastScrollOffset = offset
            lastScrollDirection = 0
            return
        }

        if offset <= 12 {
            if isDockCollapsed { isDockCollapsed = false }
            scrollAnchorOffset = offset
            lastScrollOffset = offset
            lastScrollDirection = 0
            return
        }

        if offset > lastScrollOffset {
            if lastScrollDirection != 1 {
                lastScrollDirection = 1
                scrollAnchorOffset = lastScrollOffset
            }
            if offset > 24 && (offset - scrollAnchorOffset) > 12 {
                if !isDockCollapsed { isDockCollapsed = true }
                scrollAnchorOffset = offset
            }
        } else if offset < lastScrollOffset {
            if lastScrollDirection != -1 {
                lastScrollDirection = -1
                scrollAnchorOffset = lastScrollOffset
            }
            if (scrollAnchorOffset - offset) > 10 {
                if isDockCollapsed { isDockCollapsed = false }
                scrollAnchorOffset = offset
            }
        }
        lastScrollOffset = offset
    }

    public func expandDock() {
        isDockCollapsed = false
        scrollAnchorOffset = lastScrollOffset
    }

    // MARK: - Multi-Source Audio Library Summary & Helpers

    public var hasNASConfigured: Bool {
        (settings.webdavLanBaseURL?.isEmpty == false) || (settings.webdavWanBaseURL?.isEmpty == false)
    }

    public var localTrackCount: Int {
        tracks.filter { $0.sourceKind == .local && !$0.isMissing }.count
    }

    public var baiduPanTrackCount: Int {
        tracks.filter { $0.sourceKind == .baiduPan && !$0.isMissing }.count
    }

    public var webdavTrackCount: Int {
        tracks.filter { $0.sourceKind == .webdav && !$0.isMissing }.count
    }

    public var demoTrackCount: Int {
        tracks.filter { $0.sourceKind == .demo && !$0.isMissing }.count
    }

    public var hasRealAudioLibrary: Bool {
        localTrackCount + baiduPanTrackCount + webdavTrackCount > 0
    }

    public var hasAnyCloudSource: Bool {
        hasNASConfigured || settings.baiduPanConnected
    }

    public var localLibraryBytes: Int64 {
        localLibraryManager?.totalStorageBytes() ?? 0
    }

    public var activeSourcesSummary: String {
        var parts: [String] = []
        if localTrackCount > 0 { parts.append("手机本地 \(localTrackCount) 首") }
        if baiduPanTrackCount > 0 {
            parts.append("百度网盘 \(baiduPanTrackCount) 首")
        } else if settings.baiduPanConnected {
            parts.append("百度网盘已连")
        }
        if webdavTrackCount > 0 {
            parts.append("家庭云盘 \(webdavTrackCount) 首")
        } else if hasNASConfigured {
            parts.append("家庭云盘（\(networkMode.displayName)）")
        }
        if !parts.isEmpty {
            return parts.joined(separator: " · ")
        }
        if settings.companionOnlyMode && demoTrackCount == 0 {
            return "仅记录阅读"
        }
        if demoTrackCount > 0 {
            return "示例曲库"
        }
        return "暂未添加音频"
    }

    public var mineSettingsStatusLabel: String? {
        if hasNASConfigured && networkMode == .offline {
            return "云盘离线"
        }
        if localTrackCount > 0 && !hasAnyCloudSource {
            return "本机 \(localTrackCount) 首"
        }
        if settings.baiduPanConnected && !hasNASConfigured {
            return "百度网盘"
        }
        if hasNASConfigured {
            return "云盘\(networkMode.displayName)"
        }
        return nil
    }

    public var configuredNASHostDisplay: String? {
        let primary = settings.webdavLanBaseURL ?? settings.webdavWanBaseURL
        guard let raw = primary, !raw.isEmpty else { return nil }
        if let comps = URLComponents(string: raw), let host = comps.host {
            if let port = comps.port {
                return "\(host):\(port)"
            }
            return host
        }
        return raw
    }

    public var appVersionDisplay: String {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        return "v\(short)"
    }

    public func setAppearancePreference(_ pref: AppearancePreference) {
        Haptics.selection()
        settings.appearancePreference = pref
        currentMood = pref.resolvedMood(at: Date())
        persistSettings()
    }

    public func setReduceTransparency(_ enabled: Bool) {
        settings.reduceTransparency = enabled
        persistSettings()
    }

    public func updateReviewRules(maxMinutes: Int, maxBooks: Int, rolloverHour: Int) {
        let clampedMin = max(5, min(120, maxMinutes))
        let clampedBooks = max(1, min(30, maxBooks))
        let clampedHour = max(0, min(6, rolloverHour))
        settings.maxDailyReviewMinutes = clampedMin
        settings.maxDailyReviewBooks = clampedBooks
        settings.rolloverHour = clampedHour
        audioPlayerEngine.rolloverHour = clampedHour
        todayLogicalDate = LogicalClock.logicalDate(from: Date(), rolloverHour: clampedHour)
        persistSettings()
        rebuildDerivedCaches()
        Haptics.success()
    }

    public func clearConnectionTestState() {
        connectionTestMessage = nil
        connectionTestSucceeded = nil
    }

    public func clearXiaoMusicTestState() {
        xiaoMusicTestMessage = nil
        xiaoMusicTestSucceeded = nil
    }

    /// Personal Development Teams do not support iCloud or App Group capabilities.
    /// When signing with a paid Apple Developer Program team, flip to `true` and set
    /// `CODE_SIGN_ENTITLEMENTS` on BOTH `XiaoXiangTing` (`XiaoXiangTing/Resources/XiaoXiangTing.entitlements`)
    /// and `XiaoXiangTingWidgetExtension` (`XiaoXiangTingWidgetExtension/XiaoXiangTingWidgetExtension.entitlements`).
    public static let isICloudSyncFeatureEnabled: Bool = false

    public var availableSyncModes: [SyncMode] {
        Self.isICloudSyncFeatureEnabled ? SyncMode.allCases : SyncMode.allCases.filter { $0 != .iCloud }
    }

    public var effectiveSyncMode: SyncMode {
        if !Self.isICloudSyncFeatureEnabled && settings.syncMode == .iCloud {
            return .localOnly
        }
        return settings.syncMode
    }

    public func refreshICloudAvailability() {
        guard Self.isICloudSyncFeatureEnabled else {
            iCloudAvailability = .unavailable(reason: "")
            return
        }
        let service = iCloudSyncService
        Task.detached(priority: .utility) { [weak self] in
            let status = service.availability()
            await MainActor.run { [weak self] in
                self?.iCloudAvailability = status
            }
        }
    }

    public func setSyncMode(_ mode: SyncMode) {
        Haptics.selection()
        let resolvedMode = (!Self.isICloudSyncFeatureEnabled && mode == .iCloud) ? .localOnly : mode
        settings.syncMode = resolvedMode
        settings.webdavSyncEnabled = (resolvedMode == .webdav)
        persistSettings()
        refreshICloudAvailability()
        if resolvedMode != .localOnly {
            scheduleAutoSyncIfEnabled(delayNanoseconds: 0)
        } else {
            autoSyncTask?.cancel()
            autoSyncTask = nil
        }
    }

    // MARK: - Scene Lifecycle, Kill-Safe Session Recovery & Live Activity Sync

    public func handleSceneDidBecomeActive() {
        isSceneActive = true
        let nextDate = LogicalClock.logicalDate(from: Date(), rolloverHour: settings.rolloverHour)
        if todayLogicalDate != nextDate {
            todayLogicalDate = nextDate
            rebuildDerivedCaches()
        }
        refreshICloudAvailability()
        scheduleAutoSyncIfEnabled(delayNanoseconds: 0)

        // Reconcile companion timer with persisted truth (covers Lock Screen Live Activity pause/resume
        // performed while the app was suspended or backgrounded).
        var syncedWidgets = false
        let now = Date()
        if let persisted = sessionPersistence.loadCompanionTimer(), persisted.isActive {
            let restored = CompanionTimerState.from(persisted)
            if !companionTimer.isActive
                || companionTimer.sessionId != restored.sessionId
                || companionTimer.isRunning != restored.isRunning
                || abs(companionTimer.accumulatedSec - restored.accumulatedSec) > 0.5
                || companionTimer.startedAt != restored.startedAt
                || companionTimer.countdownTargetSec != restored.countdownTargetSec {
                companionTimer = restored
            }
            companionTimerElapsedSec = companionTimer.elapsedSeconds(at: now)
            if companionTimer.isCountdownCompleted(at: now) {
                companionTickerTask?.cancel()
                companionTickerTask = nil
                if companionOverlayMode != .finish {
                    openCompanionTimerFinish()
                } else {
                    persistCompanionTimerAndSyncLiveActivity()
                }
            } else if companionTimer.isRunning {
                startCompanionTicker()
                persistCompanionTimerAndSyncLiveActivity()
            } else {
                companionTickerTask?.cancel()
                companionTickerTask = nil
                persistCompanionTimerAndSyncLiveActivity()
            }
            syncedWidgets = true
        } else if companionTimer.isActive {
            // Re-sync wall-clock display & Live Activity after waking from lock screen
            companionTimerElapsedSec = companionTimer.elapsedSeconds(at: now)
            if companionTimer.isCountdownCompleted(at: now) {
                companionTickerTask?.cancel()
                companionTickerTask = nil
                if companionOverlayMode != .finish {
                    openCompanionTimerFinish()
                } else {
                    persistCompanionTimerAndSyncLiveActivity()
                }
            } else {
                if companionTimer.isRunning {
                    startCompanionTicker()
                }
                persistCompanionTimerAndSyncLiveActivity()
            }
            syncedWidgets = true
        }

        consumePendingExternalActionIfNeeded()
        if !syncedWidgets {
            publishWidgetSnapshot(reloadTimeline: true)
        }
        syncIdleTimerDisabled()
    }

    public func handleSceneWillResignActive() {
        isSceneActive = false
        flushActiveAudioAndPersistCheckpoints()
    }

    public func handleSceneDidEnterBackground() {
        isSceneActive = false
        flushActiveAudioAndPersistCheckpoints()
        // Never hold screen awake while backgrounded
        UIApplication.shared.isIdleTimerDisabled = false
        publishWidgetSnapshot(reloadTimeline: true)
    }

    public func handleApplicationWillTerminate() {
        isSceneActive = false
        flushActiveAudioAndPersistCheckpoints()
        UIApplication.shared.isIdleTimerDisabled = false
    }

    public func syncIdleTimerDisabled() {
        let shouldKeepAwake = isSceneActive
            && isTimerKeepScreenAwake
            && companionTimer.isActive
            && companionTimer.isRunning
            && companionOverlayMode == .running
        UIApplication.shared.isIdleTimerDisabled = shouldKeepAwake
    }

    private func flushActiveAudioAndPersistCheckpoints() {
        if companionTimer.isActive {
            sessionPersistence.saveCompanionTimer(companionTimer.toPersisted(now: Date()))
        }

        if let track = currentTrack {
            if track.sourceKind == .demo {
                if isPlaying {
                    demoEffectiveTracker.pause(at: currentSec)
                    let eval = demoEffectiveTracker.evaluate()
                    if eval.effectiveSec >= 1 {
                        let stageId = (track.stageId == "stage-extra") ? settings.activeStageId : track.stageId
                        recordEvent(.trackListened(TrackListenedPayload(
                            trackId: track.id,
                            stageId: stageId,
                            seriesId: track.seriesId,
                            effectiveSec: Int(eval.effectiveSec.rounded()),
                            completionRatio: eval.completionRatio,
                            sourceType: playbackSource,
                            deviceMode: deviceMode
                        )))
                        demoEffectiveTracker.reset(durationSec: durationSec)
                    }
                    // Always resume tracking while demo playback remains active
                    demoEffectiveTracker.beginPlayback(at: currentSec)
                }
            } else {
                audioPlayerEngine.flushCheckpointNow()
            }
        }
    }

    private func restorePersistedSessionState() {
        // 1. Restore kill-safe Companion Timer if one was active before background kill / reboot
        if let persistedTimer = sessionPersistence.loadCompanionTimer(), persistedTimer.isActive {
            let now = Date()
            let restored = CompanionTimerState.from(persistedTimer)
            companionTimer = restored
            companionTimerElapsedSec = restored.elapsedSeconds(at: now)
            if restored.isCountdownCompleted(at: now) {
                if companionTimer.isRunning {
                    _ = applyCompanionTimerPauseMutation()
                }
                companionOverlayMode = .finish
                persistCompanionTimerAndSyncLiveActivity(reloadWidgets: false)
                showToast("倒计时已结束，可一键结算本次阅读")
            } else {
                if restored.isRunning {
                    startCompanionTicker()
                }
                persistCompanionTimerAndSyncLiveActivity(reloadWidgets: false)
                showToast("已自动恢复进行中的阅读计时")
            }
        }

        // 2. Restore last real audio track & exact playback timestamp for 1-tap resume
        if let checkpoint = sessionPersistence.loadAudioPlayback(),
           tracksById[checkpoint.trackId] != nil {
            currentTrackId = checkpoint.trackId
            playbackSource = checkpoint.sourceType
            durationSec = max(1, checkpoint.durationSec)
            currentSec = min(max(0, checkpoint.positionSec), durationSec)
            loopMode = checkpoint.loopMode
            playbackRate = checkpoint.playbackRate
            audioPlayerEngine.setLoopMode(checkpoint.loopMode)
            audioPlayerEngine.setPlaybackRate(checkpoint.playbackRate)
        }
    }

    private func registerExternalIntentBridge() {
        let bridge = CompanionTimerIntentBridge.shared
        bridge.onTogglePause = { [weak self] in
            await self?.toggleCompanionTimerPauseAwaitingLiveActivity()
        }
        bridge.onOpenFinish = { [weak self] in
            guard let self else { return }
            if self.companionTimer.isActive {
                self.openCompanionTimerFinish()
            } else {
                self.openCompanionLauncher(seriesId: nil, initialTab: .timer)
            }
        }
        bridge.onOpenTimer = { [weak self] in
            self?.openCompanionLauncher(seriesId: nil, initialTab: .timer)
        }
        bridge.onPlayTodayQueue = { [weak self] in
            guard let self else { return }
            if self.companionTimer.isActive {
                self.companionOverlayMode = .running
                self.showToast("当前正在阅读计时，先结算后再熏听哦")
            } else {
                self.playTodayQueueNow(switchToFocus: true)
            }
        }
        consumePendingExternalActionIfNeeded()
    }

    private func consumePendingExternalActionIfNeeded() {
        guard let action = sessionPersistence.consumePendingExternalAction() else { return }
        switch action {
        case .openTimer:
            openCompanionLauncher(seriesId: nil, initialTab: .timer)
        case .openTimerFinish:
            if companionTimer.isActive {
                openCompanionTimerFinish()
            } else {
                openCompanionLauncher(seriesId: nil, initialTab: .timer)
            }
        case .toggleTimerPause:
            if companionTimer.isActive {
                toggleCompanionTimerPause()
            }
        case .playTodayQueue:
            if companionTimer.isActive {
                companionOverlayMode = .running
            } else {
                playTodayQueueNow(switchToFocus: true)
            }
        }
    }

    private func persistCompanionTimerAndSyncLiveActivity(reloadWidgets: Bool = true) {
        let now = Date()
        if companionTimer.isActive {
            let persisted = companionTimer.toPersisted(now: now)
            sessionPersistence.saveCompanionTimer(persisted)
            let stageName = stage(id: companionTimer.selectedStageId)?.name ?? activeStage.name
            LiveActivityManager.shared.syncCompanionTimer(
                persisted,
                stageName: stageName,
                todayTotalMin: todayTotalMin,
                dailyGoalMin: 30,
                mood: currentMood
            )
        } else {
            sessionPersistence.clearCompanionTimer()
            LiveActivityManager.shared.endAllCompanionActivities()
        }
        if reloadWidgets {
            publishWidgetSnapshot(reloadTimeline: true)
        }
    }

    private func persistCompanionTimerAndSyncLiveActivityAwaiting() async {
        let now = Date()
        if companionTimer.isActive {
            let persisted = companionTimer.toPersisted(now: now)
            sessionPersistence.saveCompanionTimer(persisted)
            let stageName = stage(id: companionTimer.selectedStageId)?.name ?? activeStage.name
            await LiveActivityManager.shared.syncCompanionTimerAwaitingUpdate(
                persisted,
                stageName: stageName,
                todayTotalMin: todayTotalMin,
                dailyGoalMin: 30,
                mood: currentMood
            )
        } else {
            sessionPersistence.clearCompanionTimer()
            await LiveActivityManager.shared.syncCompanionTimerAwaitingUpdate(
                nil,
                stageName: activeStage.name,
                todayTotalMin: todayTotalMin,
                dailyGoalMin: 30,
                mood: currentMood
            )
        }
        publishWidgetSnapshot(reloadTimeline: true)
    }

    public func publishWidgetSnapshot(reloadTimeline: Bool) {
        let now = Date()
        if !reloadTimeline && now.timeIntervalSince(lastWidgetSnapshotPublishedAt) < 10 {
            return
        }
        lastWidgetSnapshotPublishedAt = now

        let stage = activeStage
        let stageStats = stageProgress(for: stage.id)
        let targetH = targetHours(for: stage.id)
        let nextTrack = todayQueue.first(where: { !$0.isDone })?.track.displayTitle
        let activePersisted: PersistedCompanionTimerState? = companionTimer.isActive
            ? companionTimer.toPersisted(now: now)
            : nil

        let snap = WidgetSummarySnapshot(
            todayTotalMin: todayTotalMin,
            dailyGoalMin: 30,
            todayAudioMin: todayAudioMin,
            todayCompanionMin: todayManualMin,
            streakDays: streakDays,
            stageName: stage.name,
            stageCompletedHours: stageStats.totalHours,
            stageTargetHours: targetH,
            pendingQueueCount: todayQueuePendingCount,
            nextTrackTitle: nextTrack,
            isAudioPlaying: isPlaying,
            currentAudioTitle: isPlaying ? currentTrack?.displayTitle : nil,
            activeTimer: activePersisted,
            mood: currentMood,
            updatedAt: now
        )
        sessionPersistence.saveWidgetSnapshot(snap)
        if reloadTimeline {
            LiveActivityManager.shared.reloadWidgets()
        }
    }

    public func scheduleAutoSyncIfEnabled(delayNanoseconds: UInt64 = 2_000_000_000) {
        switch effectiveSyncMode {
        case .localOnly:
            autoSyncTask?.cancel()
            autoSyncTask = nil
            return
        case .iCloud:
            guard Self.isICloudSyncFeatureEnabled else { return }
        case .webdav:
            guard hasNASConfigured else { return }
        }

        autoSyncTask?.cancel()
        autoSyncTask = Task { @MainActor [weak self] in
            if delayNanoseconds > 0 {
                try? await Task.sleep(nanoseconds: delayNanoseconds)
            }
            guard let self, !Task.isCancelled else { return }
            await self.syncEventsNow(silent: true)
        }
    }

    // MARK: - Deep Links (OAuth + Live Activity / Widget URLs) & Local Audio Import

    public func handleIncomingURL(_ url: URL) async {
        if url.scheme?.lowercased() == "xiaoxiangting" {
            let host = url.host?.lowercased() ?? ""
            let path = url.path.lowercased()

            if host == "oauth" && path.contains("baidu") {
                await completeBaiduPanOAuth(callbackURL: url)
                return
            }
            if host == "timer" {
                if path.contains("finish") {
                    if companionTimer.isActive {
                        openCompanionTimerFinish()
                    } else {
                        openCompanionLauncher(seriesId: nil, initialTab: .timer)
                    }
                } else if path.contains("toggle") {
                    if companionTimer.isActive {
                        toggleCompanionTimerPause()
                        companionOverlayMode = .running
                    } else {
                        openCompanionLauncher(seriesId: nil, initialTab: .timer)
                    }
                } else {
                    openCompanionLauncher(seriesId: nil, initialTab: .timer)
                }
                return
            }
            if host == "play" {
                if companionTimer.isActive {
                    companionOverlayMode = .running
                    showToast("当前正在阅读计时，先结算后再熏听哦")
                } else {
                    playTodayQueueNow(switchToFocus: true)
                }
                return
            }
            return
        }
        if url.isFileURL {
            await importLocalAudioURLs([url], defaultFolderName: "分享导入音频")
        }
    }

    @discardableResult
    public func importLocalAudioURLs(_ urls: [URL], defaultFolderName: String = "手机导入音频") async -> LocalImportResult {
        guard !urls.isEmpty, let mgr = localLibraryManager else {
            return LocalImportResult()
        }
        isImportingLocalAudio = true
        localImportStatusText = "正在拷贝音频到本机曲库并自动归类…"

        let existing = (try? eventStore.allTracks(includeMissing: true)) ?? []
        let result = await mgr.importURLs(
            urls,
            matcher: nasMatcher,
            existingTracks: existing,
            folderBindings: folderBindings,
            defaultFolderName: defaultFolderName
        )

        if !result.importedTracks.isEmpty {
            // Retire built-in demo tracks once the user adds their first real audio
            try? eventStore.deleteTracks(sourceKind: .demo)
            try? eventStore.upsertTracks(result.importedTracks)
            isDemoMode = false
            settings.companionOnlyMode = false
            persistSettings()
            refreshFromStore()
            if currentTrack == nil || currentTrack?.sourceKind == .demo {
                currentTrackId = result.importedTracks.first?.id
                if let first = currentTrack {
                    durationSec = Double(max(1, first.durationSec))
                    currentSec = 0
                }
            }
            Haptics.success()
            let msg = result.skippedCount > 0
                ? "已导入 \(result.importedTracks.count) 首音频（跳过 \(result.skippedCount) 首非音频/重复）"
                : "已成功导入 \(result.importedTracks.count) 首音频到曲库"
            localImportStatusText = msg
            showToast(msg)
        } else {
            let msg = result.failedCount > 0
                ? "未能导入选中的文件，请确认文件已下载到本机"
                : "未发现新的音频文件（支持 MP3 / M4A 等常见格式）"
            localImportStatusText = msg
            showToast(msg)
        }

        isImportingLocalAudio = false
        return result
    }

    public func clearLocalImportedAudio() {
        if currentTrack?.sourceKind == .local {
            pauseAudio()
        }
        let localTracks = tracks.filter { $0.sourceKind == .local }
        for tr in localTracks {
            if let filename = tr.localLibraryPath {
                localLibraryManager?.deleteLocalFile(relativeFilename: filename)
            }
        }
        try? eventStore.deleteTracks(sourceKind: .local)
        refreshFromStore()
        Haptics.medium()
        showToast("已清空本机导入音频（历史听读统计保留）")
    }

    public func enterCompanionOnlyMode() {
        settings.companionOnlyMode = true
        settings.onboardingCompleted = true
        showOnboarding = false
        selectedTab = .today
        if !hasRealAudioLibrary {
            pauseAudio()
            try? eventStore.deleteTracks(sourceKind: .demo)
            isDemoMode = false
            refreshFromStore()
        }
        persistSettings()
    }

    public func restoreDemoLibrary() {
        settings.companionOnlyMode = false
        if demoTrackCount == 0 {
            seedDemoTracksOnly()
        }
        isDemoMode = !hasRealAudioLibrary
        persistSettings()
        refreshFromStore()
        if currentTrack == nil {
            currentTrackId = tracks.first?.id
        }
        Haptics.success()
        showToast("已恢复内置示例体验曲库")
    }

    // MARK: - Baidu Pan Official OAuth, Browsing & Scanning

    public func saveBaiduPanAppKey(_ appKey: String) {
        let trimmed = appKey.trimmingCharacters(in: .whitespacesAndNewlines)
        settings.baiduPanAppKey = trimmed.isEmpty ? nil : trimmed
        persistSettings()
    }

    public func completeBaiduPanOAuth(callbackURL: URL) async {
        baiduPanErrorMessage = nil
        do {
            let oauth = try BaiduPanClient.parseOAuthCallback(url: callbackURL)
            _ = await connectBaiduPanWithToken(oauth.accessToken)
        } catch {
            baiduPanErrorMessage = error.localizedDescription
            showToast(error.localizedDescription)
        }
    }

    @discardableResult
    public func connectBaiduPanWithToken(_ rawToken: String) async -> Bool {
        let token = rawToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else {
            baiduPanErrorMessage = "请提供有效的百度网盘授权凭证"
            return false
        }
        baiduPanErrorMessage = nil
        do {
            let user = try await baiduPanClient.fetchUserInfo(accessToken: token)
            baiduPanAccessToken = token
            try? keychainStore.saveBaiduPanAccessToken(token)
            settings.baiduPanConnected = true
            settings.baiduPanUserName = user.displayName
            settings.baiduPanIsVIP = user.isVIP
            settings.companionOnlyMode = false
            persistSettings()
            Haptics.success()
            showToast("已连接百度网盘：\(user.displayName)")
            await browseBaiduPanDirectory("/")
            return true
        } catch {
            baiduPanErrorMessage = error.localizedDescription
            showToast(error.localizedDescription)
            return false
        }
    }

    public func browseBaiduPanDirectory(_ path: String) async {
        guard !baiduPanAccessToken.isEmpty else {
            baiduPanErrorMessage = BaiduPanError.missingAccessToken.localizedDescription
            return
        }
        isLoadingBaiduPanDir = true
        baiduPanErrorMessage = nil
        let target = NASMatcher.normalizePath(path)
        do {
            let items = try await baiduPanClient.listDirectory(path: target, accessToken: baiduPanAccessToken)
            baiduPanBrowsingPath = target
            baiduPanBrowsingItems = items.sorted { lhs, rhs in
                if lhs.isDir != rhs.isDir { return lhs.isDir && !rhs.isDir }
                return lhs.serverFilename.localizedStandardCompare(rhs.serverFilename) == .orderedAscending
            }
        } catch {
            baiduPanErrorMessage = error.localizedDescription
        }
        isLoadingBaiduPanDir = false
    }

    public func selectBaiduPanRootPath(_ path: String) {
        let normalized = NASMatcher.normalizePath(path)
        settings.baiduPanRootPath = normalized
        persistSettings()
        Haptics.selection()
    }

    public func scanBaiduPanLibrary() async {
        guard settings.baiduPanConnected && !baiduPanAccessToken.isEmpty else {
            baiduPanErrorMessage = BaiduPanError.missingAccessToken.localizedDescription
            return
        }
        isScanningBaiduPan = true
        baiduPanErrorMessage = nil
        baiduPanScanStatusText = "正在读取百度网盘目录 \(settings.baiduPanRootPath)…"

        do {
            let files = try await baiduPanClient.scanAudioRecursively(
                rootPath: settings.baiduPanRootPath,
                accessToken: baiduPanAccessToken
            ) { [weak self] count in
                Task { @MainActor in
                    self?.baiduPanScanStatusText = "已扫描百度网盘，发现 \(count) 个文件…"
                }
            }
            let existing = (try? eventStore.allTracks(includeMissing: true)) ?? []
            let reconciled = BaiduPanClient.reconcileScan(
                existingTracks: existing,
                baiduItems: files,
                matcher: nasMatcher,
                folderBindings: folderBindings
            )
            let hasActiveScannedTracks = reconciled.tracks.contains { !$0.isMissing }
            if hasActiveScannedTracks {
                try? eventStore.deleteTracks(sourceKind: .demo)
            }
            if !reconciled.tracks.isEmpty {
                try? eventStore.upsertTracks(reconciled.tracks)
            }
            refreshFromStore()
            isDemoMode = !hasRealAudioLibrary && demoTrackCount > 0
            if hasRealAudioLibrary {
                settings.companionOnlyMode = false
                persistSettings()
            }
            isScanningBaiduPan = false
            baiduPanScanStatusText = "百度网盘更新完成，共识别 \(baiduPanTrackCount) 首音频"
            Haptics.success()
            showToast(baiduPanScanStatusText)
        } catch {
            syncErrorLog.insert("百度网盘扫库失败：\(error.localizedDescription)", at: 0)
            isScanningBaiduPan = false
            baiduPanErrorMessage = error.localizedDescription
            baiduPanScanStatusText = "扫描遇到问题：\(error.localizedDescription)"
            showToast("百度网盘扫描失败")
        }
    }

    public func disconnectBaiduPan(removeTracks: Bool = true) {
        if currentTrack?.sourceKind == .baiduPan {
            pauseAudio()
        }
        baiduPanAccessToken = ""
        try? keychainStore.deleteBaiduPanAccessToken()
        try? keychainStore.deleteBaiduPanRefreshToken()
        settings.baiduPanConnected = false
        settings.baiduPanUserName = nil
        settings.baiduPanIsVIP = false
        baiduPanBrowsingItems = []
        baiduPanErrorMessage = nil
        if removeTracks {
            try? eventStore.deleteTracks(sourceKind: .baiduPan)
        }
        persistSettings()
        refreshFromStore()
        Haptics.medium()
        showToast("已断开百度网盘")
    }

    public func refreshAllAudioSources() async {
        if settings.baiduPanConnected {
            await scanBaiduPanLibrary()
        }
        if hasNASConfigured {
            await scanNASLibrary()
        }
    }

    public func saveWebDAVConfig(
        lanURL: String,
        wanURL: String,
        rootPath: String,
        username: String,
        password: String,
        resolveEndpoint: Bool = true
    ) {
        let lan = lanURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let wan = wanURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let root = rootPath.trimmingCharacters(in: .whitespacesAndNewlines)
        let user = username.trimmingCharacters(in: .whitespacesAndNewlines)

        settings.webdavLanBaseURL = lan.isEmpty ? nil : lan
        settings.webdavWanBaseURL = wan.isEmpty ? nil : wan
        settings.webdavRootPath = root.isEmpty ? "/" : root
        settings.webdavUsername = user.isEmpty ? nil : user
        webdavPassword = password
        if !password.isEmpty {
            try? keychainStore.saveWebDAVPassword(password)
        } else {
            try? keychainStore.deleteWebDAVPassword()
        }
        if lan.isEmpty && wan.isEmpty {
            isDemoMode = true
            networkMode = .lan
        }
        persistSettings()

        let cfg = EndpointConfiguration(settings: settings, password: password.isEmpty ? nil : password)
        if resolveEndpoint {
            Task { [weak self] in
                guard let self else { return }
                await self.endpointResolver.updateConfiguration(cfg, resolveImmediately: true)
                let resolved = await self.endpointResolver.currentEndpoint
                await MainActor.run {
                    self.networkMode = (!lan.isEmpty || !wan.isEmpty) ? resolved.mode : .lan
                }
            }
        }
    }

    public func testWebDAVConnection(lanURL: String, wanURL: String, rootPath: String, username: String, password: String) async -> Bool {
        saveWebDAVConfig(lanURL: lanURL, wanURL: wanURL, rootPath: rootPath, username: username, password: password, resolveEndpoint: false)
        isTestingConnection = true
        connectionTestMessage = "正在探测家庭 NAS WebDAV…"
        connectionTestSucceeded = nil

        var candidates: [(url: URL, mode: NetworkEndpointMode)] = []
        if let lan = settings.webdavLanBaseURL, let u = URL(string: lan) {
            candidates.append((u, .lan))
        }
        if let wan = settings.webdavWanBaseURL, let u = URL(string: wan) {
            candidates.append((u, .wan))
        }
        guard !candidates.isEmpty else {
            isTestingConnection = false
            connectionTestSucceeded = false
            connectionTestMessage = "请先填写有效的局域网或外网 WebDAV 地址（如 http://192.168.1.10:5005）"
            return false
        }

        let cfg = EndpointConfiguration(settings: settings, password: password.isEmpty ? nil : password)
        await endpointResolver.updateConfiguration(cfg, resolveImmediately: false)

        var lastErrorMessage = "连接失败"
        for candidate in candidates {
            let client = WebDAVClient(
                baseURL: candidate.url,
                rootPath: settings.webdavRootPath,
                username: settings.webdavUsername,
                password: password.isEmpty ? nil : password,
                timeoutInterval: candidate.mode == .lan ? 2.5 : 4.5
            )
            do {
                try await client.testConnection(timeout: candidate.mode == .lan ? 2.5 : 4.5)
                isTestingConnection = false
                connectionTestSucceeded = true
                connectionTestMessage = candidate.mode == .lan
                    ? "局域网连接成功"
                    : "外网连接成功"
                networkMode = candidate.mode
                return true
            } catch {
                lastErrorMessage = error.localizedDescription
            }
        }

        isTestingConnection = false
        connectionTestSucceeded = false
        connectionTestMessage = lastErrorMessage
        return false
    }

    public func scanNASLibrary() async {
        isScanningLibrary = true
        scanProgressFolders = 0
        scanProgressTracks = 0
        scanStatusText = "正在扫描家庭云盘音频目录…"

        if let client = await endpointResolver.makeActiveWebDAVClient() {
            do {
                let fileItems = try await client.scanRecursively(rootPath: nil) { [weak self] folders, files, currentPath in
                    Task { @MainActor in
                        self?.scanProgressFolders = folders
                        self?.scanProgressTracks = files
                        self?.scanStatusText = "已扫描 \(folders) 个目录（\(currentPath)），发现 \(files) 个文件…"
                    }
                }
                let existing = ((try? eventStore.allTracks(includeMissing: true)) ?? [])
                    .filter { $0.sourceKind == .webdav }
                var reconciled = nasMatcher.reconcileScan(
                    existingTracks: existing,
                    scannedItems: fileItems,
                    folderBindings: folderBindings
                )
                reconciled.tracks = reconciled.tracks.map { tr in
                    var copy = tr
                    copy.sourceKind = .webdav
                    return copy
                }
                let hasActiveScannedTracks = reconciled.tracks.contains { !$0.isMissing }
                if hasActiveScannedTracks {
                    try? eventStore.deleteTracks(sourceKind: .demo)
                }
                if !reconciled.tracks.isEmpty {
                    try? eventStore.upsertTracks(reconciled.tracks)
                }
                refreshFromStore()
                isDemoMode = !hasRealAudioLibrary && demoTrackCount > 0
                if hasRealAudioLibrary {
                    settings.companionOnlyMode = false
                    persistSettings()
                }
                isScanningLibrary = false
                scanStatusText = "家庭云盘更新完成，共识别 \(webdavTrackCount) 首音频（新增 \(reconciled.newlyAddedCount) 首）"
                Haptics.success()
                return
            } catch {
                syncErrorLog.insert("云盘扫库失败：\(error.localizedDescription)", at: 0)
                isScanningLibrary = false
                scanStatusText = "扫库遇到问题：\(error.localizedDescription)（已保留现有曲库）"
                showToast("扫库失败，已保留本地索引")
                return
            }
        }

        // Demo progressive scan when no real WebDAV endpoint is reachable
        let checkpoints: [(Int, Int, String)] = [
            (4, 18, "发现动画：Wow English S1-3"),
            (9, 46, "发现绘本：古力小超人 / 巴塔木"),
            (15, 82, "发现分级：Super Hammy / RAZ AA-A"),
            (18, 108, "正在对齐艾宾浩斯复习曲线…")
        ]
        for (folders, count, text) in checkpoints {
            try? await Task.sleep(nanoseconds: 240_000_000)
            scanProgressFolders = folders
            scanProgressTracks = count
            scanStatusText = text
        }

        isScanningLibrary = false
        scanStatusText = "曲库已就绪，共 \(tracks.count) 首精选音频"
        Haptics.success()
    }

    public func completeOnboarding() {
        settings.onboardingCompleted = true
        showOnboarding = false
        selectedTab = .today
        persistSettings()
    }

    public func reopenOnboarding() {
        showOnboarding = true
    }

    public func syncEventsNow(silent: Bool = false) async {
        guard !isSyncing else { return }
        refreshICloudAvailability()
        switch effectiveSyncMode {
        case .localOnly:
            if !silent {
                let msg = Self.isICloudSyncFeatureEnabled
                    ? "当前为仅本机保存，可在「多端同步」中开启 iCloud 或家庭云盘同步"
                    : "当前为仅本机保存，可在「多端同步」中开启家庭云盘同步"
                showToast(msg)
            }
            return
        case .iCloud:
            guard Self.isICloudSyncFeatureEnabled else { return }
            if silent && !iCloudAvailability.isAvailable {
                return
            }
            isSyncing = true
            do {
                let res = try await iCloudSyncService.sync()
                lastSyncAt = res.syncedAt
                refreshFromStore()
                isSyncing = false
                if !silent {
                    Haptics.success()
                    showToast("iCloud 同步完成")
                }
            } catch {
                isSyncing = false
                syncErrorLog.insert("iCloud 同步失败：\(error.localizedDescription)", at: 0)
                if !silent {
                    showToast(error.localizedDescription)
                }
            }
        case .webdav:
            if silent && !hasNASConfigured {
                return
            }
            isSyncing = true
            do {
                let res = try await eventSyncService.sync(using: endpointResolver)
                lastSyncAt = res.syncedAt
                refreshFromStore()
                isSyncing = false
                if !silent {
                    Haptics.success()
                    showToast("家庭云盘同步完成")
                }
            } catch {
                isSyncing = false
                syncErrorLog.insert("云盘同步失败：\(error.localizedDescription)", at: 0)
                if !silent {
                    showToast("同步暂不可用：\(error.localizedDescription)")
                }
            }
        }
    }

    public func setXiaoMusicConfig(enabled: Bool, baseURL: String, deviceId: String, autoSyncQueue: Bool) {
        let trimmedURL = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedId = deviceId.trimmingCharacters(in: .whitespacesAndNewlines)
        settings.xiaoMusicEnabled = enabled
        settings.xiaoMusicBaseURL = trimmedURL.isEmpty ? nil : trimmedURL
        settings.xiaoMusicDeviceId = trimmedId.isEmpty ? nil : trimmedId
        settings.xiaoMusicAutoSyncQueue = autoSyncQueue
        if !enabled { deviceMode = .local }
        persistSettings()
    }

    public func testXiaoMusicConnection() async -> Bool {
        xiaoMusicTestMessage = nil
        xiaoMusicTestSucceeded = nil
        guard let raw = settings.xiaoMusicBaseURL, let url = URL(string: raw) else {
            xiaoMusicTestSucceeded = false
            xiaoMusicTestMessage = "请先填写 XiaoMusic 服务地址（如 http://192.168.1.10:8090）"
            return false
        }
        let client = XiaoMusicClient(baseURL: url, deviceId: settings.xiaoMusicDeviceId)
        do {
            let res = try await client.testConnection()
            xiaoMusicTestSucceeded = res.isReachable
            xiaoMusicTestMessage = res.message
            return res.isReachable
        } catch {
            xiaoMusicTestSucceeded = false
            xiaoMusicTestMessage = error.localizedDescription
            return false
        }
    }

    public func rebuildLocalIndexFromEvents() {
        try? eventStore.rebuildProjectionsFromEvents()
        refreshFromStore()
        let eventCount = (try? eventStore.allEvents().count) ?? 0
        Haptics.success()
        showToast("已重建本地统计索引（共 \(eventCount) 条记录）")
    }

    public func exportDiagnosticsText() -> String {
        let eventCount = (try? eventStore.allEvents().count) ?? 0
        let recentErrors = syncErrorLog.isEmpty
            ? "无"
            : syncErrorLog.prefix(5).enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n")
        return """
        XiaoXiangTing Diagnostics (\(appVersionDisplay))
        Device: \(settings.deviceId)
        Profile: \(settings.profileId)
        Active Stage: \(settings.activeStageId)
        Audio Sources: \(activeSourcesSummary)
        Sync Mode: \(settings.syncMode.displayName)
        iCloud Ready: \(iCloudAvailability.isAvailable)
        Baidu Pan: \(settings.baiduPanConnected ? (settings.baiduPanUserName ?? "Connected") : "Off")
        WebDAV: \(hasNASConfigured ? networkMode.displayName : "Off")
        Review Rules: \(settings.maxDailyReviewMinutes)m / \(settings.maxDailyReviewBooks) books / \(String(format: "%02d:00", settings.rolloverHour))
        XiaoMusic: \(settings.xiaoMusicEnabled ? "Enabled" : "Off")
        Events Logged: \(eventCount)
        Tracks: \(tracks.count) (Local: \(localTrackCount), Baidu: \(baiduPanTrackCount), Cloud: \(webdavTrackCount), Demo: \(demoTrackCount))
        Local Imported Storage: \(formatBytes(localLibraryBytes))
        Offline Cache: \(offlineCacheEntries.count) (\(formatBytes(cacheStorageBreakdown.totalBytes)))
        Review Schedules: \(reviewSchedules.count)
        Companion Logs: \(activeCompanionLogs.count)
        Folder Bindings: \(folderBindings.count)
        Recent Errors:
        \(recentErrors)
        """
    }

    // MARK: - Toast Helper

    public func showToast(_ message: String, undoTitle: String? = nil, undoAction: (() -> Void)? = nil) {
        toastDismissTask?.cancel()
        withAnimation(AppSpring.soft) {
            currentToast = ToastItem(message: message, undoTitle: undoTitle, undoAction: undoAction)
        }
        toastDismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(AppSpring.xswap) {
                self?.currentToast = nil
            }
        }
    }

    // MARK: - Mood Auto-Refresh Loop

    private func startMoodAutoRefreshLoop() {
        moodTickerTask?.cancel()
        moodTickerTask = Task { @MainActor [weak self] in
            while let self, !Task.isCancelled {
                let target = self.settings.appearancePreference.resolvedMood(at: Date())
                if self.currentMood != target {
                    withAnimation(AppSpring.xswap) {
                        self.currentMood = target
                    }
                }
                let nextDate = LogicalClock.logicalDate(from: Date(), rolloverHour: self.settings.rolloverHour)
                if self.todayLogicalDate != nextDate {
                    self.todayLogicalDate = nextDate
                    self.rebuildDerivedCaches()
                }
                try? await Task.sleep(nanoseconds: 60_000_000_000)
            }
        }
    }

    // MARK: - Persistent Store & Settings

    private static func openPersistentEventStore() -> EventStore {
        if let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            let dir = appSupport.appendingPathComponent("XiaoXiangTing", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let dbPath = dir.appendingPathComponent("xiaoxiangting.sqlite").path
            if let store = try? EventStore(path: dbPath) {
                return store
            }
        }
        return (try? EventStore.inMemory())!
    }

    private func persistSettings() {
        try? eventStore.saveSettings(settings)
    }

    // MARK: - Realistic Stage 1 ("常规 1") Built-In Experience Seed (Into Real EventStore!)

    private func seedDemoTracksOnly() {
        let demoTracks: [TrackRecord] = [
            TrackRecord(id: "w1-01", relativePath: "/常规1/Wow English/01 黄色/01 Hello Maggie.mp3", fileFingerprint: "01 hello maggie.mp3:4820000", fileSizeBytes: 4_820_000, displayTitle: "01 Hello Maggie", stageId: "stage-1", seriesId: "r1-wow-s1-3", categoryKey: .animation, subLevel: "01 黄色", durationSec: 268, isFavorite: true, isRead: true, cachedLocalPath: "w1-01.mp3", sourceKind: .demo),
            TrackRecord(id: "w1-02", relativePath: "/常规1/Wow English/01 黄色/02 Numbers & Colors.mp3", fileFingerprint: "02 numbers.mp3:4510000", fileSizeBytes: 4_510_000, displayTitle: "02 Numbers & Colors", stageId: "stage-1", seriesId: "r1-wow-s1-3", categoryKey: .animation, subLevel: "01 黄色", durationSec: 254, isFavorite: false, isRead: true, cachedLocalPath: "w1-02.mp3", sourceKind: .demo),
            TrackRecord(id: "w1-03", relativePath: "/常规1/Wow English/01 黄色/03 At the Lake.mp3", fileFingerprint: "03 at the lake.mp3:5120000", fileSizeBytes: 5_120_000, displayTitle: "03 At the Lake", stageId: "stage-1", seriesId: "r1-wow-s1-3", categoryKey: .animation, subLevel: "01 黄色", durationSec: 282, isFavorite: true, isRead: true, cachedLocalPath: "w1-03.mp3", sourceKind: .demo),
            TrackRecord(id: "w1-04", relativePath: "/常规1/Wow English/02 蓝色/04 My Family Picnic.mp3", fileFingerprint: "04 family picnic.mp3:4900000", fileSizeBytes: 4_900_000, displayTitle: "04 My Family Picnic", stageId: "stage-1", seriesId: "r1-wow-s1-3", categoryKey: .animation, subLevel: "02 蓝色", durationSec: 275, isFavorite: false, isRead: false, sourceKind: .demo),

            TrackRecord(id: "g1-01", relativePath: "/常规1/古力小超人/01 Good Morning Guli.mp3", fileFingerprint: "01 good morning guli.mp3:3420000", fileSizeBytes: 3_420_000, displayTitle: "Good Morning Guli", stageId: "stage-1", seriesId: "r1-guli-1", categoryKey: .storybook, subLevel: "全部", durationSec: 196, isFavorite: true, isRead: true, cachedLocalPath: "g1-01.mp3", sourceKind: .demo),
            TrackRecord(id: "g1-02", relativePath: "/常规1/古力小超人/02 Where Is My Hat.mp3", fileFingerprint: "02 where is my hat.mp3:3180000", fileSizeBytes: 3_180_000, displayTitle: "Where Is My Hat?", stageId: "stage-1", seriesId: "r1-guli-1", categoryKey: .storybook, subLevel: "全部", durationSec: 184, isFavorite: false, isRead: true, sourceKind: .demo),
            TrackRecord(id: "g1-03", relativePath: "/常规1/古力小超人/03 Let's Share Apples.mp3", fileFingerprint: "03 share apples.mp3:3260000", fileSizeBytes: 3_260_000, displayTitle: "Let's Share Apples", stageId: "stage-1", seriesId: "r1-guli-1", categoryKey: .storybook, subLevel: "全部", durationSec: 205, isFavorite: false, isRead: false, sourceKind: .demo),

            TrackRecord(id: "bd-01", relativePath: "/常规1/巴塔木口语书/01 I Like Bananas.mp3", fileFingerprint: "01 bananas.mp3:2980000", fileSizeBytes: 2_980_000, displayTitle: "I Like Bananas", stageId: "stage-1", seriesId: "r1-badanamu", categoryKey: .storybook, subLevel: "全部", durationSec: 162, isFavorite: false, isRead: true, cachedLocalPath: "bd-01.mp3", sourceKind: .demo),
            TrackRecord(id: "bd-02", relativePath: "/常规1/巴塔木口语书/02 Wash Your Hands.mp3", fileFingerprint: "02 wash hands.mp3:3050000", fileSizeBytes: 3_050_000, displayTitle: "Wash Your Hands", stageId: "stage-1", seriesId: "r1-badanamu", categoryKey: .storybook, subLevel: "全部", durationSec: 170, isFavorite: true, isRead: true, sourceKind: .demo),

            TrackRecord(id: "sh-01", relativePath: "/常规1/Super Hammy/A/A-01 Hammy Goes to School.mp3", fileFingerprint: "a01 hammy.mp3:2650000", fileSizeBytes: 2_650_000, displayTitle: "A-01 Hammy Goes to School", stageId: "stage-1", seriesId: "r1-super-hammy-ab", categoryKey: .graded, subLevel: "A", durationSec: 148, isFavorite: false, isRead: true, cachedLocalPath: "sh-01.mp3", sourceKind: .demo),
            TrackRecord(id: "sh-02", relativePath: "/常规1/Super Hammy/A/A-02 Big Red Ball.mp3", fileFingerprint: "a02 red ball.mp3:2510000", fileSizeBytes: 2_510_000, displayTitle: "A-02 Big Red Ball", stageId: "stage-1", seriesId: "r1-super-hammy-ab", categoryKey: .graded, subLevel: "A", durationSec: 142, isFavorite: false, isRead: true, sourceKind: .demo),
            TrackRecord(id: "sh-03", relativePath: "/常规1/Super Hammy/B/B-01 Rainy Day Fun.mp3", fileFingerprint: "b01 rainy day.mp3:2780000", fileSizeBytes: 2_780_000, displayTitle: "B-01 Rainy Day Fun", stageId: "stage-1", seriesId: "r1-super-hammy-ab", categoryKey: .graded, subLevel: "B", durationSec: 155, isFavorite: false, isRead: false, sourceKind: .demo),

            TrackRecord(id: "rz-01", relativePath: "/常规1/RAZ/AA/AA-01 Farm Animals.mp3", fileFingerprint: "aa01 farm.mp3:2100000", fileSizeBytes: 2_100_000, displayTitle: "AA-01 Farm Animals", stageId: "stage-1", seriesId: "r1-raz-aa-a", categoryKey: .graded, subLevel: "AA", durationSec: 126, isFavorite: false, isRead: true, sourceKind: .demo),
            TrackRecord(id: "rz-02", relativePath: "/常规1/RAZ/A/A-03 My Dog Buddy.mp3", fileFingerprint: "a03 dog buddy.mp3:2340000", fileSizeBytes: 2_340_000, displayTitle: "A-03 My Dog Buddy", stageId: "stage-1", seriesId: "r1-raz-aa-a", categoryKey: .graded, subLevel: "A", durationSec: 138, isFavorite: false, isRead: false, sourceKind: .demo),

            TrackRecord(id: "mz-01", relativePath: "/常规1/Muzzy/01 Big Muzzy.mp3", fileFingerprint: "01 muzzy.mp3:6100000", fileSizeBytes: 6_100_000, displayTitle: "Muzzy Episode 01", stageId: "stage-1", seriesId: "r1-muzzy-1-6", categoryKey: .animation, subLevel: "全部", durationSec: 360, isFavorite: false, isRead: true, sourceKind: .demo)
        ]

        try? eventStore.upsertTracks(demoTracks)
    }

    private func seedDemoExperienceIntoStore() {
        let today = todayLogicalDate
        let d1 = LogicalClock.addDays(-1, to: today)
        let d2 = LogicalClock.addDays(-2, to: today)
        let d3 = LogicalClock.addDays(-3, to: today)
        let d4 = LogicalClock.addDays(-4, to: today)

        seedDemoTracksOnly()

        // Seed favorites & read flags via real EventStore events so rebuildProjectionsFromEvents preserves everything!
        let baseTs = Self.nowMs() - 600_000
        var offset: Int64 = 0
        func seedEvt(_ payload: EventPayload, date: String) {
            offset += 10
            let evt = EventRecord(
                profileId: settings.profileId,
                deviceId: settings.deviceId,
                logicalDate: date,
                createdAt: baseTs + offset,
                payload: payload
            )
            _ = try? eventStore.appendEvent(evt)
        }

        // Favorites
        for favId in ["w1-01", "w1-03", "g1-01", "bd-02"] {
            seedEvt(.trackFavoriteToggled(TrackFavoriteToggledPayload(trackId: favId, isFavorite: true)), date: d3)
        }

        // Mark read yesterday -> due today (D+1 new)
        seedEvt(.trackReadToggled(TrackReadToggledPayload(trackId: "w1-03", isRead: true)), date: d1)
        seedEvt(.trackReadToggled(TrackReadToggledPayload(trackId: "g1-02", isRead: true)), date: d1)

        // Review items due today / yesterday (D+2 / D+4)
        seedEvt(.trackReadToggled(TrackReadToggledPayload(trackId: "sh-02", isRead: true)), date: d2)
        seedEvt(.reviewCompleted(ReviewCompletedPayload(trackId: "sh-02", prevStepIndex: 0, prevDueDate: d1, newStepIndex: 1, nextDueDate: today, trigger: .auto80pct)), date: d1)

        seedEvt(.trackReadToggled(TrackReadToggledPayload(trackId: "bd-02", isRead: true)), date: d4)
        seedEvt(.reviewCompleted(ReviewCompletedPayload(trackId: "bd-02", prevStepIndex: 1, prevDueDate: d3, newStepIndex: 2, nextDueDate: d1, trigger: .auto80pct)), date: d3)

        // Already completed today (2 books -> shows 2/6 progress ring right away!)
        seedEvt(.trackReadToggled(TrackReadToggledPayload(trackId: "w1-01", isRead: true)), date: d3)
        seedEvt(.reviewCompleted(ReviewCompletedPayload(trackId: "w1-01", prevStepIndex: 1, prevDueDate: today, newStepIndex: 2, nextDueDate: LogicalClock.addDays(2, to: today), trigger: .auto80pct)), date: today)

        seedEvt(.trackReadToggled(TrackReadToggledPayload(trackId: "g1-01", isRead: true)), date: d2)
        seedEvt(.reviewCompleted(ReviewCompletedPayload(trackId: "g1-01", prevStepIndex: 0, prevDueDate: today, newStepIndex: 1, nextDueDate: LogicalClock.addDays(1, to: today), trigger: .manualCheck)), date: today)

        // 5-day listening history + historical Stage 1 progress (~26.5H / 60H)
        let d10 = LogicalClock.addDays(-10, to: today)
        seedEvt(.trackListened(TrackListenedPayload(trackId: "w1-01", stageId: "stage-1", seriesId: "r1-wow-s1-3", effectiveSec: 32_400, completionRatio: 1.0, sourceType: .series)), date: d10)
        seedEvt(.trackListened(TrackListenedPayload(trackId: "g1-01", stageId: "stage-1", seriesId: "r1-guli-1", effectiveSec: 16_200, completionRatio: 1.0, sourceType: .daily)), date: d10)
        seedEvt(.trackListened(TrackListenedPayload(trackId: "bd-01", stageId: "stage-1", seriesId: "r1-badanamu", effectiveSec: 11_400, completionRatio: 1.0, sourceType: .daily)), date: d10)
        seedEvt(.trackListened(TrackListenedPayload(trackId: "sh-01", stageId: "stage-1", seriesId: "r1-super-hammy-ab", effectiveSec: 9_600, completionRatio: 1.0, sourceType: .daily)), date: d10)
        seedEvt(.trackListened(TrackListenedPayload(trackId: "rz-01", stageId: "stage-1", seriesId: "r1-raz-aa-a", effectiveSec: 4_800, completionRatio: 1.0, sourceType: .free)), date: d10)

        seedEvt(.trackListened(TrackListenedPayload(trackId: "w1-01", stageId: "stage-1", seriesId: "r1-wow-s1-3", effectiveSec: 1_320, completionRatio: 0.95, sourceType: .daily)), date: d4)
        seedEvt(.trackListened(TrackListenedPayload(trackId: "g1-01", stageId: "stage-1", seriesId: "r1-guli-1", effectiveSec: 1_680, completionRatio: 0.92, sourceType: .daily)), date: d3)
        seedEvt(.trackListened(TrackListenedPayload(trackId: "sh-01", stageId: "stage-1", seriesId: "r1-super-hammy-ab", effectiveSec: 960, completionRatio: 0.90, sourceType: .daily)), date: d2)
        seedEvt(.trackListened(TrackListenedPayload(trackId: "bd-01", stageId: "stage-1", seriesId: "r1-badanamu", effectiveSec: 1_500, completionRatio: 0.96, sourceType: .daily)), date: d1)
        seedEvt(.trackListened(TrackListenedPayload(trackId: "w1-03", stageId: "stage-1", seriesId: "r1-wow-s1-3", effectiveSec: 1_380, completionRatio: 0.94, sourceType: .daily)), date: today)

        // Companion logs across recent days
        seedEvt(.companionLogged(CompanionLoggedPayload(stageId: "stage-1", seriesId: "r1-wow-s1-3", categoryKey: .animation, durationMin: 20, isCustom: false, title: "Wow English S1-3")), date: d4)
        seedEvt(.companionLogged(CompanionLoggedPayload(stageId: "stage-1", seriesId: nil, categoryKey: .storybook, durationMin: 15, isCustom: true, title: "Brown Bear, Brown Bear")), date: d3)
        seedEvt(.companionLogged(CompanionLoggedPayload(stageId: "stage-1", seriesId: "r1-super-hammy-ab", categoryKey: .graded, durationMin: 12, isCustom: false, title: "Super Hammy A-B")), date: d2)
        seedEvt(.companionLogged(CompanionLoggedPayload(stageId: "stage-1", seriesId: "r1-youqu-1-4", categoryKey: .app, durationMin: 18, isCustom: false, title: "小小优趣 Phase 1-4")), date: d1)
        seedEvt(.companionLogged(CompanionLoggedPayload(stageId: "stage-1", seriesId: "r1-guli-1", categoryKey: .storybook, durationMin: 14, isCustom: false, title: "古力小超人（古力 1）")), date: today)

        // Sample 3-tier offline cache entries (series / queue / auto)
        let sampleCaches: [OfflineCacheEntry] = [
            OfflineCacheEntry(trackId: "w1-01", localFilename: "w1-01.mp3", sizeBytes: 48_200_000, pinLevel: .series),
            OfflineCacheEntry(trackId: "w1-02", localFilename: "w1-02.mp3", sizeBytes: 45_100_000, pinLevel: .series),
            OfflineCacheEntry(trackId: "w1-03", localFilename: "w1-03.mp3", sizeBytes: 51_200_000, pinLevel: .queue),
            OfflineCacheEntry(trackId: "g1-01", localFilename: "g1-01.mp3", sizeBytes: 34_200_000, pinLevel: .queue),
            OfflineCacheEntry(trackId: "bd-01", localFilename: "bd-01.mp3", sizeBytes: 29_800_000, pinLevel: .auto),
            OfflineCacheEntry(trackId: "sh-01", localFilename: "sh-01.mp3", sizeBytes: 26_500_000, pinLevel: .auto)
        ]
        for entry in sampleCaches {
            try? eventStore.upsertCacheEntry(entry)
        }
    }

    // MARK: - Bundle Seed Loader & Static Utilities

    private static func loadRoadmapSeedFromBundle() -> RoadmapSeed {
        if let url = Bundle.main.url(forResource: "roadmap_seed", withExtension: "json"),
           let seed = try? RoadmapSeed.load(from: url) {
            return seed
        }
        return fallbackSeed()
    }

    private static func fallbackSeed() -> RoadmapSeed {
        let stage1 = RoadmapStage(
            id: "stage-1",
            order: 1,
            name: "常规 1",
            vocabRange: "200-300 词",
            targetHoursMin: 60,
            targetHoursMax: 80,
            phaseTarget: "Phase 5",
            isBrowseOnly: false,
            theme: StageTheme(name: "晨空蓝", dot: "#2563EB", lightBg: "#EAF3FF", lightText: "#1D4ED8", darkBg: "rgba(37,99,235,0.24)", darkText: "#93C5FD", from: "#5B9BFF", to: "#2563EB"),
            series: [
                RoadmapSeries(id: "r1-wow-s1-3", name: "Wow English S1-3", categoryKey: .animation, categoryLabel: "动画", externalOnly: false, subLevels: ["01 黄色", "02 蓝色", "03 红色"], matchRule: SeriesMatchRule(dirRegex: "wow")),
                RoadmapSeries(id: "r1-guli-1", name: "古力小超人（古力 1）", categoryKey: .storybook, categoryLabel: "绘本", externalOnly: false, subLevels: ["全部"], matchRule: SeriesMatchRule(dirRegex: "古力")),
                RoadmapSeries(id: "r1-super-hammy-ab", name: "Super Hammy A-B", categoryKey: .graded, categoryLabel: "分级", externalOnly: false, subLevels: ["A", "B"], matchRule: SeriesMatchRule(dirRegex: "hammy")),
                RoadmapSeries(id: "r1-youqu-1-4", name: "小小优趣 Phase 1-4", categoryKey: .app, categoryLabel: "融合 APP", externalOnly: true, subLevels: ["Phase 1-4"], matchRule: SeriesMatchRule(dirRegex: "小小优趣"))
            ]
        )
        return RoadmapSeed(
            schemaVersion: "1.1.0",
            roadmapName: "常规素材 2.0",
            updatedAt: "2026-12-23",
            matchingContract: MatchingContract(matchScope: "dir", wordBoundaryRequiredForLatin: true, conflictResolutionOrder: [], filenameLeadingLevelPrefixRegex: ""),
            globalScannerRules: GlobalScannerRules(supportedAudioExtensions: [".mp3", ".m4a"], ignoreDirectoryWithAudioExt: true, normalizeUnicodeDashes: [], excludeFilenameKeywords: [], ignoreHiddenPrefixes: ["."]),
            categoryStyles: [:],
            stages: [stage1]
        )
    }

    public static func computeLogicalDate(_ date: Date, rolloverHour: Int = LogicalClock.rolloverHour) -> String {
        LogicalClock.logicalDate(from: date, rolloverHour: rolloverHour)
    }

    public static func formatDateYYYYMMDD(_ date: Date) -> String {
        LogicalClock.formatDate(date)
    }

    public static func parseLogicalDate(_ str: String) -> Date? {
        LogicalClock.parseDate(str)
    }

    public static func addDays(to logicalDate: String, days: Int) -> String {
        LogicalClock.addDays(days, to: logicalDate)
    }

    public static func daysBetween(from: String, to: String) -> Int {
        LogicalClock.daysBetween(from, and: to)
    }

    private static func nowMs() -> Int64 {
        Int64(Date().timeIntervalSince1970 * 1000)
    }
}
