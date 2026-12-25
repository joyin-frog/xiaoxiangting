import Foundation

// MARK: - Shared App Group & Container Configuration

public enum SharedContainerConfig {
    /// App Group identifier shared between the main app and Widget/Live Activity extension
    /// when signed with a paid Apple Developer Program team.
    /// Under Personal Team signing (without App Groups capability), `SessionPersistenceStore`
    /// automatically and silently falls back to the main app's local sandbox + `UserDefaults.standard`.
    public static let appGroupID = "group.com.xiaoxiangting.shared"

    /// Returns the App Group container directory URL only when the entitlement is active.
    public static func appGroupContainerURL(
        groupID: String = appGroupID,
        fileManager: FileManager = .default
    ) -> URL? {
        fileManager.containerURL(forSecurityApplicationGroupIdentifier: groupID)
    }

    /// Returns the shared `UserDefaults` suite only when the App Group container is accessible;
    /// otherwise falls back to `.standard` without triggering sandbox CFPrefs warnings.
    public static func sharedUserDefaults(
        groupID: String = appGroupID,
        fileManager: FileManager = .default
    ) -> UserDefaults {
        if appGroupContainerURL(groupID: groupID, fileManager: fileManager) != nil,
           let suite = UserDefaults(suiteName: groupID) {
            return suite
        }
        return .standard
    }
}

// MARK: - Persisted Companion Timer State (Kill-Safe Wall-Clock Truth)

/// Durable snapshot of an active Companion Timer session.
///
/// Design invariants:
/// - Elapsed duration is computed strictly from wall-clock timestamps (`startedAt` + `accumulatedSec`),
///   so background suspension, process termination (Jetsam), or device reboot never loses a single second.
/// - `effectiveStartDate` collapses prior paused segments into a single anchor (`startedAt - accumulatedSec`)
///   so SwiftUI's system-rendered `Text(effectiveStartDate, style: .timer)` counts up seamlessly on
///   Lock Screen and Dynamic Island without the app running in the background.
public struct PersistedCompanionTimerState: Codable, Equatable, Sendable {
    public static let defaultOvertimeWarningThresholdSec: Int = 3 * 3600

    public var sessionId: String
    public var isActive: Bool
    public var isRunning: Bool
    public var startedAt: Date?
    public var accumulatedSec: TimeInterval
    public var selectedStageId: String
    public var selectedSeriesId: String?
    public var categoryKey: CategoryKey
    public var title: String
    public var isCustom: Bool
    public var countdownTargetSec: Int?
    public var checkedTrackIds: [String]
    public var sessionCreatedAt: Date
    public var lastUpdatedAt: Date

    public init(
        sessionId: String = UUID().uuidString,
        isActive: Bool = false,
        isRunning: Bool = false,
        startedAt: Date? = nil,
        accumulatedSec: TimeInterval = 0,
        selectedStageId: String = "stage-1",
        selectedSeriesId: String? = nil,
        categoryKey: CategoryKey = .storybook,
        title: String = "",
        isCustom: Bool = false,
        countdownTargetSec: Int? = nil,
        checkedTrackIds: [String] = [],
        sessionCreatedAt: Date = Date(),
        lastUpdatedAt: Date = Date()
    ) {
        self.sessionId = sessionId
        self.isActive = isActive
        self.isRunning = isRunning
        self.startedAt = startedAt
        self.accumulatedSec = max(0, accumulatedSec)
        self.selectedStageId = selectedStageId
        self.selectedSeriesId = selectedSeriesId
        self.categoryKey = categoryKey
        self.title = title
        self.isCustom = isCustom
        if let target = countdownTargetSec, target > 0 {
            self.countdownTargetSec = target
        } else {
            self.countdownTargetSec = nil
        }
        self.checkedTrackIds = checkedTrackIds
        self.sessionCreatedAt = sessionCreatedAt
        self.lastUpdatedAt = lastUpdatedAt
    }

    public var isCountdown: Bool {
        if let target = countdownTargetSec, target > 0 { return true }
        return false
    }

    /// Wall-clock elapsed seconds at `now`. Never drifts across lock screen or app kill.
    public func elapsedSeconds(at now: Date = Date()) -> Int {
        var total = max(0, accumulatedSec)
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

    public func isCountdownCompleted(at now: Date = Date()) -> Bool {
        guard let target = countdownTargetSec, target > 0 else { return false }
        return elapsedSeconds(at: now) >= target
    }

    /// Anchor date for SwiftUI `Text(effectiveStartDate, style: .timer)` so live counting
    /// remains continuous even after multiple pause/resume cycles.
    public func effectiveStartDate(at now: Date = Date()) -> Date {
        if isRunning, let start = startedAt {
            return start.addingTimeInterval(-max(0, accumulatedSec))
        }
        return now.addingTimeInterval(-max(0, accumulatedSec))
    }

    /// Wall-clock target end date for countdown Live Activity / Widget `Text(timerInterval:countsDown:)`.
    public func countdownEndDate(at now: Date = Date()) -> Date? {
        guard let target = countdownTargetSec, target > 0 else { return nil }
        if isRunning {
            return effectiveStartDate(at: now).addingTimeInterval(TimeInterval(target))
        }
        return now.addingTimeInterval(TimeInterval(remainingSeconds(at: now)))
    }

    /// Whether the session has exceeded the forgot-to-stop guardrail (default 3 hours).
    public func isOvertimeWarningEligible(
        at now: Date = Date(),
        thresholdSec: Int = PersistedCompanionTimerState.defaultOvertimeWarningThresholdSec
    ) -> Bool {
        guard isActive else { return false }
        return elapsedSeconds(at: now) >= max(60, thresholdSec)
    }

    /// Pauses a running timer and folds elapsed wall-clock delta into `accumulatedSec`.
    public mutating func pause(at now: Date = Date()) {
        guard isActive, isRunning else { return }
        if let start = startedAt {
            accumulatedSec = max(0, accumulatedSec) + max(0, now.timeIntervalSince(start))
        }
        if let target = countdownTargetSec, target > 0 {
            accumulatedSec = min(TimeInterval(target), accumulatedSec)
        }
        startedAt = nil
        isRunning = false
        lastUpdatedAt = now
    }

    /// Resumes a paused timer from `now`, preserving `accumulatedSec`.
    public mutating func resume(at now: Date = Date()) {
        guard isActive, !isRunning, !isCountdownCompleted(at: now) else { return }
        startedAt = now
        isRunning = true
        lastUpdatedAt = now
    }

    /// Toggles pause/resume state atomically at `now`.
    public mutating func togglePause(at now: Date = Date()) {
        if isRunning {
            pause(at: now)
        } else {
            resume(at: now)
        }
    }
}

// MARK: - Persisted Audio Playback Resume State

/// Durable checkpoint for the currently loaded/playing audio track so a killed or interrupted
/// listening session can resume from the exact track and timestamp.
public struct PersistedAudioPlaybackState: Codable, Equatable, Sendable {
    public var trackId: String
    public var trackTitle: String
    public var seriesName: String
    public var sourceType: PlaybackSourceType
    public var positionSec: Double
    public var durationSec: Double
    public var loopMode: LoopMode
    public var playbackRate: PlaybackRateOption
    public var wasPlaying: Bool
    public var savedAt: Date

    public init(
        trackId: String,
        trackTitle: String,
        seriesName: String,
        sourceType: PlaybackSourceType,
        positionSec: Double,
        durationSec: Double,
        loopMode: LoopMode = .order,
        playbackRate: PlaybackRateOption = .normal,
        wasPlaying: Bool = false,
        savedAt: Date = Date()
    ) {
        self.trackId = trackId
        self.trackTitle = trackTitle
        self.seriesName = seriesName
        self.sourceType = sourceType
        self.positionSec = max(0, positionSec)
        self.durationSec = max(0, durationSec)
        self.loopMode = loopMode
        self.playbackRate = playbackRate
        self.wasPlaying = wasPlaying
        self.savedAt = savedAt
    }
}

// MARK: - Widget Summary Snapshot

/// Lightweight read-model written by the main app and consumed by Home Screen & Lock Screen widgets.
public struct WidgetSummarySnapshot: Codable, Equatable, Sendable {
    public var todayTotalMin: Int
    public var dailyGoalMin: Int
    public var todayAudioMin: Int
    public var todayCompanionMin: Int
    public var streakDays: Int
    public var stageName: String
    public var stageCompletedHours: Double
    public var stageTargetHours: Int
    public var pendingQueueCount: Int
    public var nextTrackTitle: String?
    public var isAudioPlaying: Bool
    public var currentAudioTitle: String?
    public var activeTimer: PersistedCompanionTimerState?
    public var mood: SkyMood
    public var updatedAt: Date

    public init(
        todayTotalMin: Int = 0,
        dailyGoalMin: Int = 30,
        todayAudioMin: Int = 0,
        todayCompanionMin: Int = 0,
        streakDays: Int = 0,
        stageName: String = "启蒙起步",
        stageCompletedHours: Double = 0,
        stageTargetHours: Int = 100,
        pendingQueueCount: Int = 0,
        nextTrackTitle: String? = nil,
        isAudioPlaying: Bool = false,
        currentAudioTitle: String? = nil,
        activeTimer: PersistedCompanionTimerState? = nil,
        mood: SkyMood = .morning,
        updatedAt: Date = Date()
    ) {
        self.todayTotalMin = max(0, todayTotalMin)
        self.dailyGoalMin = max(1, dailyGoalMin)
        self.todayAudioMin = max(0, todayAudioMin)
        self.todayCompanionMin = max(0, todayCompanionMin)
        self.streakDays = max(0, streakDays)
        self.stageName = stageName
        self.stageCompletedHours = max(0, stageCompletedHours)
        self.stageTargetHours = max(1, stageTargetHours)
        self.pendingQueueCount = max(0, pendingQueueCount)
        self.nextTrackTitle = nextTrackTitle
        self.isAudioPlaying = isAudioPlaying
        self.currentAudioTitle = currentAudioTitle
        self.activeTimer = activeTimer
        self.mood = mood
        self.updatedAt = updatedAt
    }

    public var dailyGoalProgress: Double {
        min(1.0, Double(todayTotalMin) / Double(max(1, dailyGoalMin)))
    }
}

// MARK: - Pending External Widget/LiveActivity Action

/// Action queued by an AppIntent when the main app is cold-launched from Lock Screen / Widget.
public enum PendingExternalAction: String, Codable, Sendable, Equatable {
    case openTimer
    case openTimerFinish
    case toggleTimerPause
    case playTodayQueue
}

// MARK: - SessionPersistenceStore

/// Thread-safe, crash-resilient atomic store for active timer state, audio resume checkpoints,
/// and widget summaries. Writes atomically to disk AND mirrors into `UserDefaults` for instant
/// cold-start recovery.
public final class SessionPersistenceStore: @unchecked Sendable {
    public static let shared = SessionPersistenceStore()

    private enum Keys {
        static let companionTimer = "xxt.session.companion_timer.v1"
        static let audioPlayback = "xxt.session.audio_playback.v1"
        static let widgetSnapshot = "xxt.session.widget_snapshot.v1"
        static let pendingAction = "xxt.session.pending_action.v1"
    }

    private enum Files {
        static let companionTimer = "session_companion_timer.json"
        static let audioPlayback = "session_audio_playback.json"
        static let widgetSnapshot = "session_widget_snapshot.json"
    }

    private let lock = NSLock()
    private let fileManager: FileManager
    private let storageDirectory: URL
    private let defaults: UserDefaults
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    public init(
        storageDirectory: URL? = nil,
        userDefaults: UserDefaults? = nil,
        fileManager: FileManager = .default
    ) {
        self.fileManager = fileManager
        self.defaults = userDefaults ?? SharedContainerConfig.sharedUserDefaults(fileManager: fileManager)

        if let explicitDir = storageDirectory {
            self.storageDirectory = explicitDir
        } else if let groupURL = SharedContainerConfig.appGroupContainerURL(fileManager: fileManager) {
            self.storageDirectory = groupURL.appendingPathComponent("XiaoXiangTingSession", isDirectory: true)
        } else {
            let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? fileManager.temporaryDirectory
            self.storageDirectory = appSupport
                .appendingPathComponent("XiaoXiangTing", isDirectory: true)
                .appendingPathComponent("Session", isDirectory: true)
        }

        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .millisecondsSince1970
        self.encoder = enc

        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .millisecondsSince1970
        self.decoder = dec

        try? fileManager.createDirectory(at: self.storageDirectory, withIntermediateDirectories: true)
    }

    // MARK: Companion Timer

    public func saveCompanionTimer(_ state: PersistedCompanionTimerState) {
        lock.lock()
        defer { lock.unlock() }
        writeValue(state, fileName: Files.companionTimer, defaultsKey: Keys.companionTimer)
    }

    public func loadCompanionTimer() -> PersistedCompanionTimerState? {
        lock.lock()
        defer { lock.unlock() }
        guard let state: PersistedCompanionTimerState = readValue(
            PersistedCompanionTimerState.self,
            fileName: Files.companionTimer,
            defaultsKey: Keys.companionTimer
        ), state.isActive else {
            return nil
        }
        return state
    }

    public func clearCompanionTimer() {
        lock.lock()
        defer { lock.unlock() }
        removeValue(fileName: Files.companionTimer, defaultsKey: Keys.companionTimer)
    }

    /// Atomically toggles pause/resume on the persisted companion timer.
    /// Used by Lock Screen Live Activity intents when the main app process is woken in background.
    @discardableResult
    public func toggleCompanionTimerPause(now: Date = Date()) -> PersistedCompanionTimerState? {
        lock.lock()
        defer { lock.unlock() }
        guard var state: PersistedCompanionTimerState = readValue(
            PersistedCompanionTimerState.self,
            fileName: Files.companionTimer,
            defaultsKey: Keys.companionTimer
        ), state.isActive else {
            return nil
        }
        state.togglePause(at: now)
        writeValue(state, fileName: Files.companionTimer, defaultsKey: Keys.companionTimer)

        // Keep widget snapshot's embedded timer in sync too
        if var snap: WidgetSummarySnapshot = readValue(
            WidgetSummarySnapshot.self,
            fileName: Files.widgetSnapshot,
            defaultsKey: Keys.widgetSnapshot
        ) {
            snap.activeTimer = state
            snap.updatedAt = now
            writeValue(snap, fileName: Files.widgetSnapshot, defaultsKey: Keys.widgetSnapshot)
        }
        return state
    }

    // MARK: Audio Playback Resume Checkpoint

    public func saveAudioPlayback(_ state: PersistedAudioPlaybackState) {
        lock.lock()
        defer { lock.unlock() }
        writeValue(state, fileName: Files.audioPlayback, defaultsKey: Keys.audioPlayback)
    }

    public func loadAudioPlayback() -> PersistedAudioPlaybackState? {
        lock.lock()
        defer { lock.unlock() }
        return readValue(
            PersistedAudioPlaybackState.self,
            fileName: Files.audioPlayback,
            defaultsKey: Keys.audioPlayback
        )
    }

    public func clearAudioPlayback() {
        lock.lock()
        defer { lock.unlock() }
        removeValue(fileName: Files.audioPlayback, defaultsKey: Keys.audioPlayback)
    }

    // MARK: Widget Summary Snapshot

    public func saveWidgetSnapshot(_ snapshot: WidgetSummarySnapshot) {
        lock.lock()
        defer { lock.unlock() }
        writeValue(snapshot, fileName: Files.widgetSnapshot, defaultsKey: Keys.widgetSnapshot)
    }

    public func loadWidgetSnapshot() -> WidgetSummarySnapshot? {
        lock.lock()
        defer { lock.unlock() }
        return readValue(
            WidgetSummarySnapshot.self,
            fileName: Files.widgetSnapshot,
            defaultsKey: Keys.widgetSnapshot
        )
    }

    // MARK: Pending External Action (Cold-Launch Intent Handoff)

    public func setPendingExternalAction(_ action: PendingExternalAction) {
        lock.lock()
        defer { lock.unlock() }
        defaults.set(action.rawValue, forKey: Keys.pendingAction)
    }

    public func consumePendingExternalAction() -> PendingExternalAction? {
        lock.lock()
        defer { lock.unlock() }
        guard let raw = defaults.string(forKey: Keys.pendingAction),
              let action = PendingExternalAction(rawValue: raw) else {
            return nil
        }
        defaults.removeObject(forKey: Keys.pendingAction)
        return action
    }

    // MARK: Private Atomic IO Helpers

    private func writeValue<T: Encodable>(_ value: T, fileName: String, defaultsKey: String) {
        guard let data = try? encoder.encode(value) else { return }
        let url = storageDirectory.appendingPathComponent(fileName)
        try? data.write(to: url, options: [.atomic])
        defaults.set(data, forKey: defaultsKey)
    }

    private func readValue<T: Decodable>(_ type: T.Type, fileName: String, defaultsKey: String) -> T? {
        let url = storageDirectory.appendingPathComponent(fileName)
        if let fileData = try? Data(contentsOf: url),
           let decoded = try? decoder.decode(type, from: fileData) {
            return decoded
        }
        if let defData = defaults.data(forKey: defaultsKey),
           let decoded = try? decoder.decode(type, from: defData) {
            return decoded
        }
        return nil
    }

    private func removeValue(fileName: String, defaultsKey: String) {
        let url = storageDirectory.appendingPathComponent(fileName)
        try? fileManager.removeItem(at: url)
        defaults.removeObject(forKey: defaultsKey)
    }
}
