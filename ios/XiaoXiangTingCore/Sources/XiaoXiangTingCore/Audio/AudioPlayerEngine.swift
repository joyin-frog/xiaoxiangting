import Foundation
import AVFoundation

#if canImport(UIKit) && !os(watchOS)
import UIKit
import MediaPlayer
#endif

// MARK: - Pure Effective Playback Tracker (Seek-Safe, Testable)

/// Tracks contiguous listened intervals during active audio playback.
/// - Paused time and seeked-over gaps are NEVER credited to `effectiveSec`.
/// - Delegates interval merging & `>= 80%` auto-completion evaluation to `EbbinghausEngine`.
public struct EffectivePlaybackTracker: Sendable, Equatable {
    public var durationSec: Double
    public private(set) var segments: [PlaybackSegment]
    public private(set) var activeAnchorSec: Double?
    public private(set) var lastPositionSec: Double
    public private(set) var hasTriggeredAutoComplete: Bool
    public var maxContinuousStepSec: Double

    public init(
        durationSec: Double = 0,
        maxContinuousStepSec: Double = 5.0
    ) {
        self.durationSec = max(0, durationSec)
        self.segments = []
        self.activeAnchorSec = nil
        self.lastPositionSec = 0
        self.hasTriggeredAutoComplete = false
        self.maxContinuousStepSec = max(1.0, maxContinuousStepSec)
    }

    public mutating func reset(durationSec: Double) {
        self.durationSec = max(0, durationSec)
        self.segments = []
        self.activeAnchorSec = nil
        self.lastPositionSec = 0
        self.hasTriggeredAutoComplete = false
    }

    public mutating func updateDuration(_ newDurationSec: Double) {
        guard newDurationSec > 0 else { return }
        self.durationSec = newDurationSec
    }

    public mutating func beginPlayback(at sec: Double) {
        let clamped = clamp(sec)
        activeAnchorSec = clamped
        lastPositionSec = clamped
    }

    /// Advances active playback position. If the delta exceeds `maxContinuousStepSec` (or moves backward),
    /// treats it as a seek/jump without crediting the skipped gap.
    @discardableResult
    public mutating func advance(to sec: Double) -> EffectivePlaybackResult {
        let clamped = clamp(sec)
        if let anchor = activeAnchorSec {
            let delta = clamped - lastPositionSec
            if delta >= 0 && delta <= maxContinuousStepSec {
                lastPositionSec = clamped
            } else {
                // Discontinuity detected (seek or loop jump): flush previous segment up to lastPositionSec
                if lastPositionSec > anchor {
                    segments.append(PlaybackSegment(start: anchor, end: lastPositionSec))
                }
                activeAnchorSec = clamped
                lastPositionSec = clamped
            }
        } else {
            activeAnchorSec = clamped
            lastPositionSec = clamped
        }
        return evaluate()
    }

    public mutating func pause(at sec: Double? = nil) {
        if let sec {
            let clamped = clamp(sec)
            if let anchor = activeAnchorSec {
                let delta = clamped - lastPositionSec
                if delta >= 0 && delta <= maxContinuousStepSec {
                    lastPositionSec = clamped
                }
                if lastPositionSec > anchor {
                    segments.append(PlaybackSegment(start: anchor, end: lastPositionSec))
                }
            }
        } else if let anchor = activeAnchorSec, lastPositionSec > anchor {
            segments.append(PlaybackSegment(start: anchor, end: lastPositionSec))
        }
        activeAnchorSec = nil
    }

    /// Handles an explicit user seek: flushes prior active segment and resets anchor at `toSec`
    /// without counting the skipped region `[fromSec, toSec]`.
    public mutating func seek(to newSec: Double, isPlaying: Bool) {
        if let anchor = activeAnchorSec, lastPositionSec > anchor {
            segments.append(PlaybackSegment(start: anchor, end: lastPositionSec))
        }
        let clamped = clamp(newSec)
        lastPositionSec = clamped
        activeAnchorSec = isPlaying ? clamped : nil
    }

    public func allSegmentsIncludingActive() -> [PlaybackSegment] {
        var combined = segments
        if let anchor = activeAnchorSec, lastPositionSec > anchor {
            combined.append(PlaybackSegment(start: anchor, end: lastPositionSec))
        }
        return combined
    }

    public func evaluate(threshold: Double = EbbinghausEngine.autoCompleteThreshold) -> EffectivePlaybackResult {
        let all = allSegmentsIncludingActive()
        guard durationSec > 0 else {
            let maxPos = max(lastPositionSec, all.map(\.end).max() ?? 0)
            let merged = maxPos > 0 ? EbbinghausEngine.mergeSegments(all, clampTo: maxPos) : []
            let effectiveSec = merged.reduce(0.0) { $0 + $1.length }
            return EffectivePlaybackResult(
                mergedSegments: merged,
                effectiveSec: effectiveSec,
                completionRatio: 0,
                isCompleted: false
            )
        }
        return EbbinghausEngine.evaluatePlayback(
            durationSec: durationSec,
            segments: all,
            threshold: threshold
        )
    }

    /// Returns the evaluation result ONCE when effective playback crosses `>= threshold` (default 80%).
    public mutating func consumeAutoCompleteTrigger(
        threshold: Double = EbbinghausEngine.autoCompleteThreshold
    ) -> EffectivePlaybackResult? {
        guard !hasTriggeredAutoComplete else { return nil }
        let result = evaluate(threshold: threshold)
        if result.isCompleted {
            hasTriggeredAutoComplete = true
            return result
        }
        return nil
    }

    private func clamp(_ sec: Double) -> Double {
        let nonNegative = max(0, sec)
        if durationSec > 0 {
            return min(nonNegative, durationSec)
        }
        return nonNegative
    }
}

// MARK: - Playback State & Event Models

public enum AudioPlaybackStatus: Sendable, Equatable {
    case idle
    case loading
    case playing
    case paused
    case stalled
    case failed(String)

    public var isPlaying: Bool {
        if case .playing = self { return true }
        return false
    }

    public var isActiveSession: Bool {
        switch self {
        case .loading, .playing, .stalled:
            return true
        case .idle, .paused, .failed:
            return false
        }
    }
}

public struct AudioPlaybackSnapshot: Sendable, Equatable {
    public var status: AudioPlaybackStatus
    public var currentTrack: TrackRecord?
    public var seriesName: String
    public var sourceType: PlaybackSourceType
    public var currentSec: Double
    public var durationSec: Double
    public var effectiveSec: Double
    public var completionRatio: Double
    public var mergedSegments: [PlaybackSegment]
    public var hasAutoCompleted: Bool
    public var loopMode: LoopMode
    public var playbackRate: PlaybackRateOption
    public var sleepTimer: SleepTimerOption
    public var sleepRemainingSec: TimeInterval?
    public var isPlayingFromLocalCache: Bool
    public var endpointMode: NetworkEndpointMode
    public var repeat3Remaining: Int

    public init(
        status: AudioPlaybackStatus = .idle,
        currentTrack: TrackRecord? = nil,
        seriesName: String = "",
        sourceType: PlaybackSourceType = .daily,
        currentSec: Double = 0,
        durationSec: Double = 0,
        effectiveSec: Double = 0,
        completionRatio: Double = 0,
        mergedSegments: [PlaybackSegment] = [],
        hasAutoCompleted: Bool = false,
        loopMode: LoopMode = .order,
        playbackRate: PlaybackRateOption = .normal,
        sleepTimer: SleepTimerOption = .off,
        sleepRemainingSec: TimeInterval? = nil,
        isPlayingFromLocalCache: Bool = false,
        endpointMode: NetworkEndpointMode = .offline,
        repeat3Remaining: Int = 0
    ) {
        self.status = status
        self.currentTrack = currentTrack
        self.seriesName = seriesName
        self.sourceType = sourceType
        self.currentSec = currentSec
        self.durationSec = durationSec
        self.effectiveSec = effectiveSec
        self.completionRatio = completionRatio
        self.mergedSegments = mergedSegments
        self.hasAutoCompleted = hasAutoCompleted
        self.loopMode = loopMode
        self.playbackRate = playbackRate
        self.sleepTimer = sleepTimer
        self.sleepRemainingSec = sleepRemainingSec
        self.isPlayingFromLocalCache = isPlayingFromLocalCache
        self.endpointMode = endpointMode
        self.repeat3Remaining = repeat3Remaining
    }

    public var isPlaying: Bool { status.isPlaying }
    public var isActiveSession: Bool { status.isActiveSession }
}

public struct TrackListenedReport: Sendable, Equatable {
    public var track: TrackRecord
    public var sourceType: PlaybackSourceType
    public var effectiveSec: Int
    public var completionRatio: Double
    public var isAutoCompleted: Bool
    public var logicalDate: String
    public var recordedAt: Date

    public init(
        track: TrackRecord,
        sourceType: PlaybackSourceType,
        effectiveSec: Int,
        completionRatio: Double,
        isAutoCompleted: Bool,
        logicalDate: String,
        recordedAt: Date = Date()
    ) {
        self.track = track
        self.sourceType = sourceType
        self.effectiveSec = effectiveSec
        self.completionRatio = completionRatio
        self.isAutoCompleted = isAutoCompleted
        self.logicalDate = logicalDate
        self.recordedAt = recordedAt
    }

    public func makeEventRecord(
        deviceId: String,
        profileId: String = EventRecord.defaultProfileId
    ) -> EventRecord {
        EventRecord(
            profileId: profileId,
            deviceId: deviceId,
            logicalDate: logicalDate,
            createdAt: Int64(recordedAt.timeIntervalSince1970 * 1000),
            payload: .trackListened(
                TrackListenedPayload(
                    trackId: track.id,
                    stageId: track.stageId,
                    seriesId: track.seriesId,
                    effectiveSec: effectiveSec,
                    completionRatio: completionRatio,
                    sourceType: sourceType,
                    deviceMode: .local
                )
            )
        )
    }
}

public enum AudioEngineError: Error, LocalizedError, Sendable, Equatable {
    case offlineNotCached(trackTitle: String)
    case missingEndpoint
    case invalidStreamURL(String)
    case playbackFailed(String)
    case blockedByExternalActivity

    public var errorDescription: String? {
        switch self {
        case .offlineNotCached(let title):
            return "离线模式下无法播放未缓存的曲目：《\(title)》"
        case .missingEndpoint:
            return "尚未配置可用的 NAS WebDAV 连接地址"
        case .invalidStreamURL(let path):
            return "无法构建音频播放地址：\(path)"
        case .playbackFailed(let detail):
            return "音频播放失败：\(detail)"
        case .blockedByExternalActivity:
            return "当前有进行中的陪读计时，已暂停发起音频播放"
        }
    }
}

// MARK: - AudioPlayerEngine

/// Cross-platform AVFoundation audio engine for XiaoXiangTing.
///
/// Capabilities:
/// - `AVPlayer` streaming (with authenticated HTTP headers for WebDAV) and offline-first local cache playback
/// - `#if canImport(UIKit) && !os(watchOS)` integration with `AVAudioSession(.playback)`,
///   `MPNowPlayingInfoCenter`, `MPRemoteCommandCenter`, phone interruption recovery, and route-change pause
/// - Seek-safe effective listening interval tracking & `>= 80%` automatic completion reporting
/// - Sleep timer (`off / 15m / 30m / endOfTrack`), playback speed (`0.8x / 1.0x / 1.2x`), loop mode (`order / repeat3 / repeat1`)
/// - Automatic LAN ↔ WAN seamless URL rebuild & seek-resume on `EndpointResolver` changes
/// - Clean playback state & external guard hooks to enforce strict mutual exclusion with Companion Timer
@MainActor
public final class AudioPlayerEngine {
    // MARK: Public Configuration & Dependencies

    public let cacheManager: OfflineCacheManager?
    public let endpointResolver: EndpointResolver?
    public var localLibraryManager: LocalLibraryManager?
    public var fallbackWebDAVClient: WebDAVClient?
    public var autoCacheWhilePlaying: Bool
    public var rolloverHour: Int
    /// Periodic checkpoint interval (seconds) for flushing effective listening progress to storage
    /// so long tracks never lose progress if the process is terminated mid-playback.
    public var periodicFlushIntervalSec: Int = 30

    /// Optional stream resolver for cloud drives such as Baidu Pan (`(streamURL, httpHeaders)`).
    public var externalStreamResolver: (@Sendable (TrackRecord) async throws -> (url: URL, headers: [String: String]))?
    /// Optional downloader for edge-caching cloud drive tracks while streaming.
    public var externalCacheDownloader: (@Sendable (TrackRecord, URL) async throws -> Int64)?

    // MARK: Public State

    public private(set) var snapshot: AudioPlaybackSnapshot = AudioPlaybackSnapshot()
    public var isPlaying: Bool { snapshot.isPlaying }
    public var isActiveSession: Bool { snapshot.isActiveSession }
    public var currentTrack: TrackRecord? { snapshot.currentTrack }

    // MARK: Callbacks & Mutual Exclusion Guard

    /// Optional guard checked before starting or resuming playback (e.g., return `true` when Companion Timer is active).
    public var isExternalActivityBlockingPlayback: (@MainActor () -> Bool)?
    public var onPlaybackBlockedByExternalActivity: (@MainActor (TrackRecord?, PlaybackSourceType) -> Void)?
    public var onStateChanged: (@MainActor (AudioPlaybackSnapshot) -> Void)?
    public var onTrackListened: (@MainActor (TrackListenedReport) -> Void)?
    public var onTrackAutoCompleted: (@MainActor (TrackRecord, EffectivePlaybackResult) -> Void)?
    public var onTrackEnded: (@MainActor (TrackRecord, PlaybackSourceType) -> Void)?
    public var onSleepTimerTriggered: (@MainActor () -> Void)?
    public var onEndpointSwitchedForPlayback: (@MainActor (ResolvedEndpoint, Double) -> Void)?
    public var onNextTrackRequested: (@MainActor () -> Void)?
    public var onPreviousTrackRequested: (@MainActor () -> Void)?
    public var onPlaybackCheckpoint: (@MainActor (AudioPlaybackSnapshot) -> Void)?
    public var onError: (@MainActor (AudioEngineError) -> Void)?
    /// Optional host-app background task hooks (injected by the main iOS app via `UIApplication.shared`
    /// so `XiaoXiangTingCore` stays 100% App-Extension-safe for Widget & Live Activity targets).
    public var beginBackgroundTaskHandler: (@MainActor (_ name: String, _ expiration: @escaping @MainActor () -> Void) -> Int)?
    public var endBackgroundTaskHandler: (@MainActor (_ token: Int) -> Void)?

    #if canImport(UIKit) && !os(watchOS)
    /// Optional artwork provider for Lock Screen / Control Center Now Playing card.
    public var nowPlayingArtworkProvider: (@MainActor (TrackRecord) -> UIImage?)?
    #endif

    // MARK: Private AVPlayer & Tracking State

    private final class ObserverTokenBox: @unchecked Sendable {
        private let lock = NSLock()
        private var tokens: [NSObjectProtocol] = []

        func append(_ token: NSObjectProtocol) {
            lock.lock()
            tokens.append(token)
            lock.unlock()
        }

        func removeAll() {
            lock.lock()
            let current = tokens
            tokens.removeAll()
            lock.unlock()
            for token in current {
                NotificationCenter.default.removeObserver(token)
            }
        }

        deinit {
            removeAll()
        }
    }

    private let player: AVPlayer
    private var tracker = EffectivePlaybackTracker()
    private var lastReportedEffectiveSec: Int = 0
    private var timeObserverToken: Any?
    private let itemObservers = ObserverTokenBox()
    private let sessionObservers = ObserverTokenBox()
    private var itemStatusObservation: NSKeyValueObservation?
    private var loadGeneration: UInt64 = 0
    private var sleepTimerDeadline: Date?
    private var endpointMonitorTask: Task<Void, Never>?
    private var backgroundCacheTask: Task<Void, Never>?
    private var prefetchCacheTask: Task<Void, Never>?
    private var stallRecoveryTask: Task<Void, Never>?
    private var stallRetryCount: Int = 0
    private var transitionBackgroundTaskToken: Int?

    #if canImport(UIKit) && !os(watchOS)
    private var lastNowPlayingSyncAt: Date = .distantPast
    private var wasPlayingBeforeInterruption: Bool = false
    private var remoteCommandsConfigured: Bool = false
    private var remoteCommandTargets: [(MPRemoteCommand, Any)] = []
    #endif

    // MARK: - Init & Lifecycle

    public init(
        cacheManager: OfflineCacheManager? = nil,
        endpointResolver: EndpointResolver? = nil,
        fallbackWebDAVClient: WebDAVClient? = nil,
        autoCacheWhilePlaying: Bool = true,
        rolloverHour: Int = LogicalClock.rolloverHour
    ) {
        self.cacheManager = cacheManager
        self.endpointResolver = endpointResolver
        self.fallbackWebDAVClient = fallbackWebDAVClient
        self.autoCacheWhilePlaying = autoCacheWhilePlaying
        self.rolloverHour = rolloverHour

        self.player = AVPlayer()
        self.player.automaticallyWaitsToMinimizeStalling = true

        installPeriodicTimeObserver()
        #if canImport(UIKit) && !os(watchOS)
        configureAudioSession()
        configureRemoteCommandCenter()
        installAudioSessionObservers()
        #endif

        if let resolver = endpointResolver {
            subscribeToEndpointChanges(resolver)
        }
    }

    deinit {
        endpointMonitorTask?.cancel()
        backgroundCacheTask?.cancel()
        prefetchCacheTask?.cancel()
        stallRecoveryTask?.cancel()
        if let token = timeObserverToken {
            player.removeTimeObserver(token)
        }
        itemStatusObservation?.invalidate()
        itemObservers.removeAll()
        sessionObservers.removeAll()
    }

    public func tearDown() {
        loadGeneration &+= 1
        flushCheckpointNow()
        stopPlayerInternal()
        if let token = timeObserverToken {
            player.removeTimeObserver(token)
            timeObserverToken = nil
        }
        #if canImport(UIKit) && !os(watchOS)
        removeRemoteCommandTargets()
        #endif
        endpointMonitorTask?.cancel()
        endpointMonitorTask = nil
        backgroundCacheTask?.cancel()
        backgroundCacheTask = nil
        prefetchCacheTask?.cancel()
        prefetchCacheTask = nil
        stallRecoveryTask?.cancel()
        stallRecoveryTask = nil
        endTransitionBackgroundTask()
    }

    /// Immediately flushes unrecorded effective listening seconds and emits a resume checkpoint.
    /// Call when entering background or before app termination so zero listening time is lost.
    public func flushCheckpointNow() {
        if snapshot.isPlaying {
            let pos = currentPlayerSeconds()
            _ = tracker.advance(to: pos)
            snapshot.currentSec = pos
            syncTrackerIntoSnapshot()
        }
        flushListeningReportIfNeeded()
        if snapshot.currentTrack != nil {
            onPlaybackCheckpoint?(snapshot)
        }
    }

    /// Proactively caches the next track in the background so background track transitions
    /// play instantaneously from local disk without network stalls or iOS suspension gaps.
    public func prefetchNextTrack(_ track: TrackRecord) {
        guard autoCacheWhilePlaying, let cacheManager else { return }
        if track.sourceKind == .local || track.sourceKind == .demo { return }
        if (try? cacheManager.localFileURL(for: track.id, touchAccessTime: false)) != nil { return }

        prefetchCacheTask?.cancel()
        if track.sourceKind == .baiduPan {
            guard let downloader = externalCacheDownloader else { return }
            prefetchCacheTask = Task.detached(priority: .utility) {
                _ = try? await cacheManager.cacheTrackFromExternalDownload(track, pinLevel: .auto) { destURL in
                    try await downloader(track, destURL)
                }
            }
            return
        }

        if track.sourceKind == .webdav {
            let resolver = endpointResolver
            let fallback = fallbackWebDAVClient
            prefetchCacheTask = Task.detached(priority: .utility) {
                let client: WebDAVClient?
                if let resolver {
                    client = await resolver.makeActiveWebDAVClient()
                } else {
                    client = fallback
                }
                guard let client else { return }
                _ = try? await cacheManager.cacheTrack(track, using: client, pinLevel: .auto)
            }
        }
    }

    // MARK: - Primary Playback Controls

    /// Loads and begins playback of `track`, preferring persistent local cache when available
    /// (seamless offline playback), or falling back to authenticated WebDAV streaming.
    @discardableResult
    public func play(
        track: TrackRecord,
        seriesName: String = "",
        sourceType: PlaybackSourceType = .daily,
        startAt startSec: Double = 0
    ) async -> Bool {
        if isExternalActivityBlockingPlayback?() == true {
            onPlaybackBlockedByExternalActivity?(track, sourceType)
            onError?(.blockedByExternalActivity)
            return false
        }

        loadGeneration &+= 1
        let expectedGeneration = loadGeneration
        beginTransitionBackgroundTask()

        // Flush effective time for previous track before switching
        if let prev = snapshot.currentTrack, prev.id != track.id {
            flushListeningReportIfNeeded()
        }

        backgroundCacheTask?.cancel()
        backgroundCacheTask = nil
        stallRecoveryTask?.cancel()
        stallRecoveryTask = nil
        stallRetryCount = 0

        let initialDuration = Double(max(0, track.durationSec))
        tracker.reset(durationSec: initialDuration)
        lastReportedEffectiveSec = 0

        snapshot.currentTrack = track
        snapshot.seriesName = seriesName
        snapshot.sourceType = sourceType
        snapshot.currentSec = max(0, startSec)
        snapshot.durationSec = initialDuration
        snapshot.effectiveSec = 0
        snapshot.completionRatio = 0
        snapshot.mergedSegments = []
        snapshot.hasAutoCompleted = false
        snapshot.repeat3Remaining = (snapshot.loopMode == .repeat3) ? 2 : 0
        snapshot.status = .loading
        notifyStateChanged()

        let started = await loadAndStartItem(
            for: track,
            seekTo: startSec,
            autoPlay: true,
            resetTracker: true,
            expectedGeneration: expectedGeneration
        )
        if !started && loadGeneration == expectedGeneration {
            endTransitionBackgroundTask()
        }
        return started
    }

    public func pause() {
        guard snapshot.isPlaying || snapshot.status == .loading || snapshot.status == .stalled else { return }
        loadGeneration &+= 1
        stallRecoveryTask?.cancel()
        stallRecoveryTask = nil
        tracker.pause(at: currentPlayerSeconds())
        player.pause()
        snapshot.status = .paused
        syncTrackerIntoSnapshot()
        flushListeningReportIfNeeded()
        updateNowPlayingInfo(force: true)
        onPlaybackCheckpoint?(snapshot)
        notifyStateChanged()
        endTransitionBackgroundTask()
    }

    /// Called by upper layer when Companion Timer starts (strict mutual exclusion).
    public func pauseForExternalActivity(reason: String = "companion_timer") {
        guard snapshot.isActiveSession else { return }
        pause()
    }

    @discardableResult
    public func resume() -> Bool {
        guard let track = snapshot.currentTrack else { return false }
        if isExternalActivityBlockingPlayback?() == true {
            onPlaybackBlockedByExternalActivity?(track, snapshot.sourceType)
            onError?(.blockedByExternalActivity)
            return false
        }

        #if canImport(UIKit) && !os(watchOS)
        activateAudioSession()
        #endif

        let pos = currentPlayerSeconds()
        tracker.beginPlayback(at: pos)
        player.playImmediately(atRate: Float(snapshot.playbackRate.rawValue))
        snapshot.status = .playing
        updateNowPlayingInfo(force: true)
        onPlaybackCheckpoint?(snapshot)
        notifyStateChanged()
        return true
    }

    @discardableResult
    public func togglePlayPause() -> Bool {
        if snapshot.isPlaying {
            pause()
            return false
        } else {
            return resume()
        }
    }

    public func stop() {
        loadGeneration &+= 1
        stallRecoveryTask?.cancel()
        stallRecoveryTask = nil
        flushListeningReportIfNeeded()
        stopPlayerInternal()
        snapshot.status = .idle
        snapshot.currentSec = 0
        snapshot.effectiveSec = 0
        snapshot.completionRatio = 0
        snapshot.mergedSegments = []
        snapshot.hasAutoCompleted = false
        updateNowPlayingInfo(force: true)
        notifyStateChanged()
        endTransitionBackgroundTask()
    }

    public func seek(to seconds: Double) {
        let target = max(0, snapshot.durationSec > 0 ? min(seconds, snapshot.durationSec) : seconds)
        let playing = snapshot.isPlaying
        tracker.seek(to: target, isPlaying: playing)
        snapshot.currentSec = target

        let cmTime = CMTime(seconds: target, preferredTimescale: 600)
        player.seek(to: cmTime, toleranceBefore: .zero, toleranceAfter: .zero)

        syncTrackerIntoSnapshot()
        updateNowPlayingInfo(force: true)
        onPlaybackCheckpoint?(snapshot)
        notifyStateChanged()
    }

    // MARK: - Playback Options (Rate, Loop, Sleep Timer)

    public func setPlaybackRate(_ rate: PlaybackRateOption) {
        snapshot.playbackRate = rate
        if snapshot.isPlaying {
            player.rate = Float(rate.rawValue)
        }
        updateNowPlayingInfo()
        notifyStateChanged()
    }

    public func setLoopMode(_ mode: LoopMode) {
        snapshot.loopMode = mode
        snapshot.repeat3Remaining = (mode == .repeat3) ? 2 : 0
        notifyStateChanged()
    }

    @discardableResult
    public func cycleLoopMode() -> LoopMode {
        let next = snapshot.loopMode.next
        setLoopMode(next)
        return next
    }

    public func setSleepTimer(_ option: SleepTimerOption, now: Date = Date()) {
        snapshot.sleepTimer = option
        if let duration = option.durationSeconds {
            sleepTimerDeadline = now.addingTimeInterval(duration)
            snapshot.sleepRemainingSec = duration
        } else {
            sleepTimerDeadline = nil
            snapshot.sleepRemainingSec = nil
        }
        notifyStateChanged()
    }

    // MARK: - Network Endpoint Switch Seamless Resume (LAN ↔ WAN)

    /// Rebuilds the remote `AVPlayerItem` using a newly resolved endpoint and resumes from the saved playback position,
    /// preserving all already-recorded effective listening segments.
    public func handleEndpointChange(_ endpoint: ResolvedEndpoint) async {
        let previousMode = snapshot.endpointMode
        snapshot.endpointMode = endpoint.mode

        guard let track = snapshot.currentTrack else {
            notifyStateChanged()
            return
        }

        // If already playing from local cache, network changes never interrupt playback!
        if snapshot.isPlayingFromLocalCache {
            notifyStateChanged()
            return
        }

        // Only rebuild stream on LAN <-> WAN or offline -> online recovery
        guard endpoint.mode != .offline else {
            notifyStateChanged()
            return
        }

        guard previousMode != endpoint.mode || snapshot.status == .stalled else {
            notifyStateChanged()
            return
        }

        let resumeSec = currentPlayerSeconds()
        let wasPlaying = snapshot.isPlaying
        tracker.pause(at: resumeSec)
        loadGeneration &+= 1
        let expectedGeneration = loadGeneration

        let rebuilt = await loadAndStartItem(
            for: track,
            seekTo: resumeSec,
            autoPlay: wasPlaying,
            resetTracker: false,
            expectedGeneration: expectedGeneration
        )
        if rebuilt && loadGeneration == expectedGeneration {
            onEndpointSwitchedForPlayback?(endpoint, resumeSec)
        }
    }

    // MARK: - Private Item Loading & Cache-First Resolution

    private func loadAndStartItem(
        for track: TrackRecord,
        seekTo startSec: Double,
        autoPlay: Bool,
        resetTracker: Bool,
        expectedGeneration: UInt64
    ) async -> Bool {
        guard loadGeneration == expectedGeneration else { return false }

        // 0. Permanent local imported library file (never subject to LRU eviction, always offline-ready!)
        if track.sourceKind == .local {
            if let relPath = track.localLibraryPath,
               let localURL = localLibraryManager?.fileURL(forLocalLibraryPath: relPath),
               FileManager.default.fileExists(atPath: localURL.path) {
                snapshot.isPlayingFromLocalCache = true
                let asset = AVURLAsset(url: localURL)
                attachAndPreparePlayerItem(
                    asset: asset,
                    seekTo: startSec,
                    autoPlay: autoPlay,
                    resetTracker: resetTracker,
                    expectedGeneration: expectedGeneration
                )
                return true
            }
            let err = AudioEngineError.playbackFailed("本地音频文件不存在")
            snapshot.status = .failed(err.localizedDescription)
            notifyStateChanged()
            onError?(err)
            return false
        }

        // 1. Offline-first: check persistent local cache
        if let localURL = try? cacheManager?.localFileURL(for: track.id, touchAccessTime: true) {
            snapshot.isPlayingFromLocalCache = true
            let asset = AVURLAsset(url: localURL)
            attachAndPreparePlayerItem(
                asset: asset,
                seekTo: startSec,
                autoPlay: autoPlay,
                resetTracker: resetTracker,
                expectedGeneration: expectedGeneration
            )
            return true
        }

        // 1.5. Cloud drive source (e.g. Baidu Pan)
        if track.sourceKind == .baiduPan {
            snapshot.isPlayingFromLocalCache = false
            guard let resolver = externalStreamResolver else {
                let err = AudioEngineError.missingEndpoint
                snapshot.status = .failed(err.localizedDescription)
                notifyStateChanged()
                onError?(err)
                return false
            }
            do {
                let resolved = try await resolver(track)
                guard loadGeneration == expectedGeneration else { return false }
                var options: [String: Any] = [:]
                if !resolved.headers.isEmpty {
                    options["AVURLAssetHTTPHeaderFieldsKey"] = resolved.headers
                }
                let asset = AVURLAsset(url: resolved.url, options: options)
                attachAndPreparePlayerItem(
                    asset: asset,
                    seekTo: startSec,
                    autoPlay: autoPlay,
                    resetTracker: resetTracker,
                    expectedGeneration: expectedGeneration
                )

                if autoCacheWhilePlaying, let cacheManager, let downloader = externalCacheDownloader {
                    backgroundCacheTask?.cancel()
                    backgroundCacheTask = Task.detached(priority: .utility) {
                        _ = try? await cacheManager.cacheTrackFromExternalDownload(track, pinLevel: .auto) { destURL in
                            try await downloader(track, destURL)
                        }
                    }
                }
                return true
            } catch {
                guard loadGeneration == expectedGeneration else { return false }
                let err = AudioEngineError.playbackFailed(error.localizedDescription)
                snapshot.status = .failed(err.localizedDescription)
                notifyStateChanged()
                onError?(err)
                return false
            }
        }

        // 2. Online streaming via resolved WebDAV endpoint
        snapshot.isPlayingFromLocalCache = false
        let resolvedEndpoint: ResolvedEndpoint?
        let activeClient: WebDAVClient?

        if let resolver = endpointResolver {
            let ep = await resolver.currentEndpoint
            guard loadGeneration == expectedGeneration else { return false }
            resolvedEndpoint = ep
            snapshot.endpointMode = ep.mode
            activeClient = await resolver.makeActiveWebDAVClient()
            guard loadGeneration == expectedGeneration else { return false }
        } else {
            resolvedEndpoint = nil
            activeClient = fallbackWebDAVClient
            snapshot.endpointMode = (activeClient != nil) ? .lan : .offline
        }

        if resolvedEndpoint?.mode == .offline || activeClient == nil {
            let err: AudioEngineError = (resolvedEndpoint?.mode == .offline)
                ? .offlineNotCached(trackTitle: track.displayTitle)
                : .missingEndpoint
            snapshot.status = .failed(err.localizedDescription)
            notifyStateChanged()
            onError?(err)
            return false
        }

        guard let client = activeClient else {
            snapshot.status = .failed(AudioEngineError.missingEndpoint.localizedDescription)
            notifyStateChanged()
            onError?(.missingEndpoint)
            return false
        }

        let streamURL: URL
        do {
            streamURL = try client.resourceURL(for: track.relativePath, isCollection: false)
        } catch {
            let err = AudioEngineError.invalidStreamURL(track.relativePath)
            snapshot.status = .failed(err.localizedDescription)
            notifyStateChanged()
            onError?(err)
            return false
        }

        var options: [String: Any] = [:]
        let headers = client.authenticatedRequestHeaders()
        if !headers.isEmpty {
            options["AVURLAssetHTTPHeaderFieldsKey"] = headers
        }
        let asset = AVURLAsset(url: streamURL, options: options)
        attachAndPreparePlayerItem(
            asset: asset,
            seekTo: startSec,
            autoPlay: autoPlay,
            resetTracker: resetTracker,
            expectedGeneration: expectedGeneration
        )

        // 3. Background edge-caching while streaming (LRU `.auto` pin)
        if autoCacheWhilePlaying, let cacheManager {
            backgroundCacheTask?.cancel()
            backgroundCacheTask = Task.detached(priority: .utility) {
                _ = try? await cacheManager.cacheTrack(track, using: client, pinLevel: .auto)
            }
        }

        return true
    }

    private func attachAndPreparePlayerItem(
        asset: AVURLAsset,
        seekTo startSec: Double,
        autoPlay: Bool,
        resetTracker: Bool,
        expectedGeneration: UInt64
    ) {
        guard loadGeneration == expectedGeneration else { return }
        removeItemObservers()

        let item = AVPlayerItem(asset: asset)
        item.audioTimePitchAlgorithm = .timeDomain

        itemStatusObservation = item.observe(\.status, options: [.new]) { [weak self] observedItem, _ in
            guard observedItem.status == .failed else { return }
            let message = observedItem.error?.localizedDescription ?? "音频加载失败"
            Task { @MainActor [weak self] in
                guard let self, self.loadGeneration == expectedGeneration else { return }
                self.handleItemPlaybackFailure(message)
            }
        }

        let endObs = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleItemDidPlayToEnd()
            }
        }
        itemObservers.append(endObs)

        let failObs = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] notification in
            let message = (notification.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error)?.localizedDescription
                ?? "播放中断"
            Task { @MainActor [weak self] in
                self?.handleItemPlaybackFailure(message)
            }
        }
        itemObservers.append(failObs)

        let stallObs = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemPlaybackStalled,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleItemPlaybackStalled()
            }
        }
        itemObservers.append(stallObs)

        player.replaceCurrentItem(with: item)

        let targetSec = max(0, startSec)
        if resetTracker || autoPlay {
            tracker.beginPlayback(at: targetSec)
        }

        if targetSec > 0 {
            let cmTime = CMTime(seconds: targetSec, preferredTimescale: 600)
            player.seek(to: cmTime, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] finished in
                Task { @MainActor [weak self] in
                    guard let self, finished, self.loadGeneration == expectedGeneration else { return }
                    self.finishAttachStartPlayback(autoPlay: autoPlay, targetSec: targetSec)
                }
            }
        } else {
            finishAttachStartPlayback(autoPlay: autoPlay, targetSec: targetSec)
        }
    }

    private func finishAttachStartPlayback(autoPlay: Bool, targetSec: Double) {
        if autoPlay {
            #if canImport(UIKit) && !os(watchOS)
            activateAudioSession()
            #endif
            player.playImmediately(atRate: Float(snapshot.playbackRate.rawValue))
            snapshot.status = .playing
        } else {
            player.pause()
            snapshot.status = .paused
        }
        snapshot.currentSec = targetSec
        updateNowPlayingInfo(force: true)
        onPlaybackCheckpoint?(snapshot)
        notifyStateChanged()
        endTransitionBackgroundTask()
    }

    private func installPeriodicTimeObserver() {
        let interval = CMTime(seconds: 0.5, preferredTimescale: 600)
        timeObserverToken = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            let sec = time.seconds
            Task { @MainActor [weak self] in
                self?.handlePeriodicTick(currentTimeSec: sec)
            }
        }
    }

    private func handlePeriodicTick(currentTimeSec: Double) {
        guard currentTimeSec.isFinite && currentTimeSec >= 0 else { return }

        var durationUpdated = false
        if let itemDuration = player.currentItem?.duration.seconds,
           itemDuration.isFinite && itemDuration > 0,
           abs(itemDuration - snapshot.durationSec) > 0.5 {
            snapshot.durationSec = itemDuration
            tracker.updateDuration(itemDuration)
            durationUpdated = true
        }

        snapshot.currentSec = currentTimeSec

        if snapshot.status == .stalled && player.timeControlStatus == .playing {
            snapshot.status = .playing
            stallRetryCount = 0
            stallRecoveryTask?.cancel()
            stallRecoveryTask = nil
        }

        if snapshot.isPlaying {
            stallRetryCount = 0
            let eval = tracker.advance(to: currentTimeSec)
            snapshot.effectiveSec = eval.effectiveSec
            snapshot.completionRatio = eval.completionRatio
            snapshot.mergedSegments = eval.mergedSegments

            if !tracker.hasTriggeredAutoComplete && eval.isCompleted,
               let track = snapshot.currentTrack,
               let autoCompleted = tracker.consumeAutoCompleteTrigger() {
                snapshot.hasAutoCompleted = true
                onTrackAutoCompleted?(track, autoCompleted)
            }

            // Periodic incremental checkpoint flush (every `periodicFlushIntervalSec`, default 30s)
            // so even if the app is killed mid-track, at most a few seconds of listening are unrecorded.
            let totalEffective = Int(eval.effectiveSec.rounded(.down))
            if periodicFlushIntervalSec > 0 && (totalEffective - lastReportedEffectiveSec) >= periodicFlushIntervalSec {
                flushListeningReportIfNeeded(precomputedEval: eval)
                onPlaybackCheckpoint?(snapshot)
            }

            // Sleep timer check (15m / 30m)
            if let deadline = sleepTimerDeadline {
                let remaining = deadline.timeIntervalSinceNow
                if remaining <= 0 {
                    sleepTimerDeadline = nil
                    snapshot.sleepTimer = .off
                    snapshot.sleepRemainingSec = nil
                    pause()
                    onSleepTimerTriggered?()
                    return
                } else {
                    snapshot.sleepRemainingSec = remaining
                }
            }
        }

        updateNowPlayingInfo(force: durationUpdated)
        notifyStateChanged()
    }

    private func handleItemDidPlayToEnd() {
        let endPos = snapshot.durationSec > 0 ? snapshot.durationSec : currentPlayerSeconds()
        _ = tracker.advance(to: endPos)
        tracker.pause(at: endPos)
        syncTrackerIntoSnapshot()

        if let track = snapshot.currentTrack,
           let autoCompleted = tracker.consumeAutoCompleteTrigger() {
            snapshot.hasAutoCompleted = true
            onTrackAutoCompleted?(track, autoCompleted)
        }

        flushListeningReportIfNeeded()

        // Sleep timer: stop at end of current track
        if snapshot.sleepTimer == .endOfTrack {
            snapshot.sleepTimer = .off
            snapshot.sleepRemainingSec = nil
            snapshot.status = .paused
            player.pause()
            updateNowPlayingInfo(force: true)
            onPlaybackCheckpoint?(snapshot)
            notifyStateChanged()
            onSleepTimerTriggered?()
            return
        }

        // Loop modes: repeat1 / repeat3 / order
        switch snapshot.loopMode {
        case .repeat1:
            restartCurrentTrackForRepeat()
            return

        case .repeat3:
            if snapshot.repeat3Remaining > 0 {
                snapshot.repeat3Remaining -= 1
                restartCurrentTrackForRepeat()
                return
            }

        case .order:
            break
        }

        // Hold a short background execution window so async next-track resolution (WebDAV/BaiduPan)
        // finishes cleanly without iOS suspending the app during the track-to-track gap.
        let generationBeforeCallback = loadGeneration
        beginTransitionBackgroundTask()
        snapshot.status = .paused
        updateNowPlayingInfo(force: true)
        notifyStateChanged()
        if let track = snapshot.currentTrack {
            onTrackEnded?(track, snapshot.sourceType)
        }
        // If no next track was started synchronously or asynchronously in this turn, release assertion shortly
        let currentGen = loadGeneration
        if currentGen == generationBeforeCallback {
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 250_000_000)
                guard let self, self.loadGeneration == generationBeforeCallback, !self.snapshot.isPlaying else { return }
                self.endTransitionBackgroundTask()
            }
        }
    }

    private func restartCurrentTrackForRepeat() {
        let expectedGeneration = loadGeneration
        tracker.reset(durationSec: snapshot.durationSec)
        lastReportedEffectiveSec = 0
        snapshot.hasAutoCompleted = false
        snapshot.currentSec = 0

        let zero = CMTime.zero
        player.seek(to: zero, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] finished in
            Task { @MainActor [weak self] in
                guard let self, finished, self.loadGeneration == expectedGeneration else { return }
                self.tracker.beginPlayback(at: 0)
                self.player.playImmediately(atRate: Float(self.snapshot.playbackRate.rawValue))
                self.snapshot.status = .playing
                self.updateNowPlayingInfo(force: true)
                self.notifyStateChanged()
            }
        }
    }

    private func handleItemPlaybackStalled() {
        guard snapshot.isPlaying || snapshot.status == .stalled else { return }
        guard let track = snapshot.currentTrack else { return }

        snapshot.status = .stalled
        flushListeningReportIfNeeded()
        onPlaybackCheckpoint?(snapshot)
        notifyStateChanged()

        guard stallRetryCount < 3 else { return }
        stallRetryCount += 1
        let attempt = stallRetryCount
        let delayNs: UInt64 = UInt64(attempt) * 1_500_000_000

        beginTransitionBackgroundTask()
        stallRecoveryTask?.cancel()
        stallRecoveryTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: delayNs)
            guard let self, !Task.isCancelled else { return }
            guard self.snapshot.status == .stalled, self.snapshot.currentTrack?.id == track.id else {
                self.endTransitionBackgroundTask()
                return
            }

            // First try gently kicking the existing buffer; give AVPlayer 0.6s to resume before tearing down.
            if attempt == 1 {
                #if canImport(UIKit) && !os(watchOS)
                self.activateAudioSession()
                #endif
                self.player.playImmediately(atRate: Float(self.snapshot.playbackRate.rawValue))
                try? await Task.sleep(nanoseconds: 600_000_000)
                guard !Task.isCancelled else { return }
                if self.player.timeControlStatus == .playing {
                    self.snapshot.status = .playing
                    self.updateNowPlayingInfo(force: true)
                    self.notifyStateChanged()
                    self.endTransitionBackgroundTask()
                    return
                }
                guard self.snapshot.status == .stalled, self.snapshot.currentTrack?.id == track.id else {
                    self.endTransitionBackgroundTask()
                    return
                }
            }

            let resumeSec = self.currentPlayerSeconds()
            self.tracker.pause(at: resumeSec)
            self.loadGeneration &+= 1
            let expectedGeneration = self.loadGeneration
            let restarted = await self.loadAndStartItem(
                for: track,
                seekTo: resumeSec,
                autoPlay: true,
                resetTracker: false,
                expectedGeneration: expectedGeneration
            )
            if !restarted && self.loadGeneration == expectedGeneration {
                self.endTransitionBackgroundTask()
            }
        }
    }

    private func handleItemPlaybackFailure(_ message: String) {
        stallRecoveryTask?.cancel()
        stallRecoveryTask = nil
        tracker.pause(at: currentPlayerSeconds())
        flushListeningReportIfNeeded()
        snapshot.status = .failed(message)
        onPlaybackCheckpoint?(snapshot)
        notifyStateChanged()
        onError?(.playbackFailed(message))
        endTransitionBackgroundTask()
    }

    private func flushListeningReportIfNeeded(precomputedEval: EffectivePlaybackResult? = nil) {
        guard let track = snapshot.currentTrack else { return }
        let eval = precomputedEval ?? tracker.evaluate()
        let totalEffective = Int(eval.effectiveSec.rounded(.down))
        let deltaSec = totalEffective - lastReportedEffectiveSec
        guard deltaSec > 0 else { return }

        lastReportedEffectiveSec = totalEffective
        let now = Date()
        let report = TrackListenedReport(
            track: track,
            sourceType: snapshot.sourceType,
            effectiveSec: deltaSec,
            completionRatio: eval.completionRatio,
            isAutoCompleted: eval.isCompleted,
            logicalDate: LogicalClock.logicalDate(from: now, rolloverHour: rolloverHour),
            recordedAt: now
        )
        onTrackListened?(report)
    }

    private func syncTrackerIntoSnapshot() {
        let eval = tracker.evaluate()
        snapshot.effectiveSec = eval.effectiveSec
        snapshot.completionRatio = eval.completionRatio
        snapshot.mergedSegments = eval.mergedSegments
    }

    private func currentPlayerSeconds() -> Double {
        let s = player.currentTime().seconds
        if s.isFinite && s >= 0 {
            return s
        }
        return snapshot.currentSec
    }

    private func stopPlayerInternal() {
        removeItemObservers()
        player.pause()
        player.replaceCurrentItem(with: nil)
        backgroundCacheTask?.cancel()
        backgroundCacheTask = nil
    }

    private func removeItemObservers() {
        itemStatusObservation?.invalidate()
        itemStatusObservation = nil
        itemObservers.removeAll()
    }

    private func subscribeToEndpointChanges(_ resolver: EndpointResolver) {
        endpointMonitorTask?.cancel()
        endpointMonitorTask = Task { [weak self] in
            let stream = await resolver.endpointChanges(emitCurrentImmediately: true)
            for await endpoint in stream {
                guard !Task.isCancelled else { break }
                await self?.handleEndpointChange(endpoint)
            }
        }
    }

    private func notifyStateChanged() {
        onStateChanged?(snapshot)
    }

    // MARK: - Background Transition Task Protection (Extension-Safe via Injected Hooks)

    private func beginTransitionBackgroundTask() {
        guard transitionBackgroundTaskToken == nil, let handler = beginBackgroundTaskHandler else { return }
        let token = handler("XiaoXiangTingAudioTransition") { [weak self] in
            self?.endTransitionBackgroundTask()
        }
        if token >= 0 {
            transitionBackgroundTaskToken = token
        }
    }

    private func endTransitionBackgroundTask() {
        guard let token = transitionBackgroundTaskToken else { return }
        transitionBackgroundTaskToken = nil
        endBackgroundTaskHandler?(token)
    }

    // MARK: - iOS AVAudioSession, MPNowPlayingInfoCenter & MPRemoteCommandCenter

    #if canImport(UIKit) && !os(watchOS)
    private func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(
                .playback,
                mode: .spokenAudio,
                options: [.allowAirPlay, .allowBluetoothA2DP]
            )
        } catch {
            // Non-fatal in simulator or restricted audio contexts
        }
    }

    private func activateAudioSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setActive(true, options: [])
    }

    private func installAudioSessionObservers() {
        let center = NotificationCenter.default
        let intObs = center.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] notification in
            let typeRaw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let optionsRaw = notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt
            Task { @MainActor [weak self] in
                self?.handleAudioSessionInterruption(typeRaw: typeRaw, optionsRaw: optionsRaw)
            }
        }
        sessionObservers.append(intObs)

        let routeObs = center.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] notification in
            let reasonRaw = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            Task { @MainActor [weak self] in
                self?.handleAudioRouteChange(reasonRaw: reasonRaw)
            }
        }
        sessionObservers.append(routeObs)

        let resetObs = center.addObserver(
            forName: AVAudioSession.mediaServicesWereResetNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleMediaServicesReset()
            }
        }
        sessionObservers.append(resetObs)
    }

    private func handleMediaServicesReset() {
        let shouldResume = snapshot.isPlaying
        flushCheckpointNow()
        configureAudioSession()
        remoteCommandsConfigured = false
        configureRemoteCommandCenter()
        if shouldResume {
            _ = resume()
        } else {
            updateNowPlayingInfo(force: true)
        }
    }

    private func handleAudioSessionInterruption(typeRaw: UInt?, optionsRaw: UInt?) {
        guard let typeRaw, let type = AVAudioSession.InterruptionType(rawValue: typeRaw) else { return }
        switch type {
        case .began:
            wasPlayingBeforeInterruption = snapshot.isPlaying || snapshot.status == .stalled
            if snapshot.isActiveSession {
                pause()
            }
        case .ended:
            if let optionsRaw {
                let options = AVAudioSession.InterruptionOptions(rawValue: optionsRaw)
                if options.contains(.shouldResume) && wasPlayingBeforeInterruption {
                    _ = resume()
                }
            }
            wasPlayingBeforeInterruption = false
        @unknown default:
            break
        }
    }

    private func handleAudioRouteChange(reasonRaw: UInt?) {
        guard let reasonRaw, let reason = AVAudioSession.RouteChangeReason(rawValue: reasonRaw) else { return }
        if reason == .oldDeviceUnavailable && snapshot.isPlaying {
            pause()
        }
    }

    private func removeRemoteCommandTargets() {
        for (command, token) in remoteCommandTargets {
            command.removeTarget(token)
        }
        remoteCommandTargets.removeAll()
        remoteCommandsConfigured = false
    }

    private func configureRemoteCommandCenter() {
        guard !remoteCommandsConfigured else { return }
        removeRemoteCommandTargets()
        remoteCommandsConfigured = true
        let center = MPRemoteCommandCenter.shared()

        center.playCommand.isEnabled = true
        remoteCommandTargets.append((center.playCommand, center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                _ = self?.resume()
            }
            return .success
        }))

        center.pauseCommand.isEnabled = true
        remoteCommandTargets.append((center.pauseCommand, center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.pause()
            }
            return .success
        }))

        center.togglePlayPauseCommand.isEnabled = true
        remoteCommandTargets.append((center.togglePlayPauseCommand, center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                _ = self?.togglePlayPause()
            }
            return .success
        }))

        center.nextTrackCommand.isEnabled = true
        remoteCommandTargets.append((center.nextTrackCommand, center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.onNextTrackRequested?()
            }
            return .success
        }))

        center.previousTrackCommand.isEnabled = true
        remoteCommandTargets.append((center.previousTrackCommand, center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.onPreviousTrackRequested?()
            }
            return .success
        }))

        center.skipBackwardCommand.isEnabled = true
        center.skipBackwardCommand.preferredIntervals = [15]
        remoteCommandTargets.append((center.skipBackwardCommand, center.skipBackwardCommand.addTarget { [weak self] event in
            let interval = (event as? MPSkipIntervalCommandEvent)?.interval ?? 15
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.seek(to: max(0, self.currentPlayerSeconds() - interval))
            }
            return .success
        }))

        center.skipForwardCommand.isEnabled = true
        center.skipForwardCommand.preferredIntervals = [15]
        remoteCommandTargets.append((center.skipForwardCommand, center.skipForwardCommand.addTarget { [weak self] event in
            let interval = (event as? MPSkipIntervalCommandEvent)?.interval ?? 15
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.seek(to: self.currentPlayerSeconds() + interval)
            }
            return .success
        }))

        center.changePlaybackPositionCommand.isEnabled = true
        remoteCommandTargets.append((center.changePlaybackPositionCommand, center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let posEvent = event as? MPChangePlaybackPositionCommandEvent else {
                return .commandFailed
            }
            let target = posEvent.positionTime
            Task { @MainActor [weak self] in
                self?.seek(to: target)
            }
            return .success
        }))
    }

    private func updateNowPlayingInfo(force: Bool = false) {
        guard let track = snapshot.currentTrack else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            lastNowPlayingSyncAt = .distantPast
            return
        }
        let now = Date()
        if !force && now.timeIntervalSince(lastNowPlayingSyncAt) < 5.0 {
            return
        }
        lastNowPlayingSyncAt = now

        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.displayTitle,
            MPMediaItemPropertyAlbumTitle: snapshot.seriesName.isEmpty ? "小象听" : snapshot.seriesName,
            MPMediaItemPropertyArtist: "小象听英语启蒙",
            MPNowPlayingInfoPropertyElapsedPlaybackTime: snapshot.currentSec,
            MPNowPlayingInfoPropertyPlaybackRate: snapshot.isPlaying ? snapshot.playbackRate.rawValue : 0.0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: snapshot.playbackRate.rawValue
        ]
        if snapshot.durationSec > 0 {
            info[MPMediaItemPropertyPlaybackDuration] = snapshot.durationSec
        }
        if let image = nowPlayingArtworkProvider?(track) {
            let artwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
            info[MPMediaItemPropertyArtwork] = artwork
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
    #else
    private func updateNowPlayingInfo(force: Bool = false) {
        // No-op on macOS command-line / SwiftPM builds
    }
    #endif
}
