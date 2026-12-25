import Foundation

// MARK: - Offline Cache Models & Errors

public struct OfflineCacheStorageStats: Sendable, Equatable {
    public var queueBytes: Int64
    public var seriesBytes: Int64
    public var autoBytes: Int64
    public var quotaBytes: Int64
    public var entryCount: Int

    public init(
        queueBytes: Int64 = 0,
        seriesBytes: Int64 = 0,
        autoBytes: Int64 = 0,
        quotaBytes: Int64 = CacheQuotaOption.gb1.rawValue,
        entryCount: Int = 0
    ) {
        self.queueBytes = max(0, queueBytes)
        self.seriesBytes = max(0, seriesBytes)
        self.autoBytes = max(0, autoBytes)
        self.quotaBytes = max(1, quotaBytes)
        self.entryCount = max(0, entryCount)
    }

    public var totalBytes: Int64 {
        queueBytes + seriesBytes + autoBytes
    }

    public var usedRatio: Double {
        guard quotaBytes > 0 else { return 0 }
        return min(1.0, Double(totalBytes) / Double(quotaBytes))
    }

    public var queueRatio: Double {
        guard quotaBytes > 0 else { return 0 }
        return min(1.0, Double(queueBytes) / Double(quotaBytes))
    }

    public var seriesRatio: Double {
        guard quotaBytes > 0 else { return 0 }
        return min(1.0, Double(seriesBytes) / Double(quotaBytes))
    }

    public var autoRatio: Double {
        guard quotaBytes > 0 else { return 0 }
        return min(1.0, Double(autoBytes) / Double(quotaBytes))
    }
}

public struct OfflineCacheSeriesSummary: Identifiable, Sendable, Equatable {
    public var id: String { seriesId }
    public var seriesId: String
    public var cachedTrackCount: Int
    public var totalTrackCount: Int
    public var sizeBytes: Int64

    public init(
        seriesId: String,
        cachedTrackCount: Int,
        totalTrackCount: Int,
        sizeBytes: Int64
    ) {
        self.seriesId = seriesId
        self.cachedTrackCount = cachedTrackCount
        self.totalTrackCount = totalTrackCount
        self.sizeBytes = sizeBytes
    }
}

public struct OfflineCacheProgress: Sendable, Equatable {
    public var completedCount: Int
    public var totalCount: Int
    public var currentTrackId: String?
    public var currentTrackTitle: String?
    public var bytesDownloaded: Int64
    public var failedTrackIds: [String]
    public var isFinished: Bool
    public var isCancelled: Bool

    public init(
        completedCount: Int = 0,
        totalCount: Int = 0,
        currentTrackId: String? = nil,
        currentTrackTitle: String? = nil,
        bytesDownloaded: Int64 = 0,
        failedTrackIds: [String] = [],
        isFinished: Bool = false,
        isCancelled: Bool = false
    ) {
        self.completedCount = completedCount
        self.totalCount = totalCount
        self.currentTrackId = currentTrackId
        self.currentTrackTitle = currentTrackTitle
        self.bytesDownloaded = bytesDownloaded
        self.failedTrackIds = failedTrackIds
        self.isFinished = isFinished
        self.isCancelled = isCancelled
    }

    public var fractionCompleted: Double {
        guard totalCount > 0 else { return isFinished ? 1.0 : 0.0 }
        return min(1.0, Double(completedCount) / Double(totalCount))
    }
}

public struct OfflineCacheEvictionReport: Sendable, Equatable {
    public var evictedTrackIds: [String]
    public var freedBytes: Int64
    public var remainingBytes: Int64

    public init(evictedTrackIds: [String], freedBytes: Int64, remainingBytes: Int64) {
        self.evictedTrackIds = evictedTrackIds
        self.freedBytes = freedBytes
        self.remainingBytes = remainingBytes
    }
}

public enum OfflineCacheError: Error, LocalizedError, Sendable, Equatable {
    case cacheDirectoryUnavailable
    case fileWriteFailed(String)
    case downloadCancelled

    public var errorDescription: String? {
        switch self {
        case .cacheDirectoryUnavailable:
            return "无法创建本地音频缓存目录"
        case .fileWriteFailed(let detail):
            return "写入离线缓存文件失败：\(detail)"
        case .downloadCancelled:
            return "离线缓存下载已取消"
        }
    }
}

// MARK: - OfflineCacheManager

/// Persistent LRU offline audio cache manager backed by `Caches/AudioCache` and `EventStore`.
///
/// Features:
/// - Configurable LRU quota (`500MB / 1GB(default) / 2GB / 5GB` or custom bytes)
/// - 3-tier pin protection (`auto < queue < series`): LRU eviction always evicts `.auto` entries first
///   and protects pinned `.queue` (today's queue) and `.series` (manually pinned series) entries
/// - Batch caching for today's queue or an entire series with structured progress callbacks
/// - 3-color segmented capacity stats (`queueBytes` / `seriesBytes` / `autoBytes`)
public final class OfflineCacheManager: @unchecked Sendable {
    public let eventStore: EventStore
    public let cacheDirectory: URL

    private let lock = NSLock()
    private var _quotaBytes: Int64
    private var _batchCancelRequested: Bool = false

    public var quotaBytes: Int64 {
        lock.lock()
        defer { lock.unlock() }
        return _quotaBytes
    }

    public init(
        eventStore: EventStore,
        cacheDirectory: URL? = nil,
        quotaBytes: Int64 = CacheQuotaOption.gb1.rawValue
    ) throws {
        self.eventStore = eventStore
        self._quotaBytes = max(1, quotaBytes)

        if let explicitDir = cacheDirectory {
            self.cacheDirectory = explicitDir
        } else {
            guard let cachesRoot = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else {
                throw OfflineCacheError.cacheDirectoryUnavailable
            }
            self.cacheDirectory = cachesRoot.appendingPathComponent("AudioCache", isDirectory: true)
        }

        try FileManager.default.createDirectory(at: self.cacheDirectory, withIntermediateDirectories: true)
    }

    // MARK: - Quota Management

    @discardableResult
    public func setQuota(_ option: CacheQuotaOption, evictImmediately: Bool = true) throws -> OfflineCacheEvictionReport {
        try setQuotaBytes(option.rawValue, evictImmediately: evictImmediately)
    }

    @discardableResult
    public func setQuotaBytes(_ bytes: Int64, evictImmediately: Bool = true) throws -> OfflineCacheEvictionReport {
        lock.lock()
        _quotaBytes = max(1, bytes)
        lock.unlock()

        if evictImmediately {
            return try evictIfNeeded()
        }
        let stats = try storageStats()
        return OfflineCacheEvictionReport(evictedTrackIds: [], freedBytes: 0, remainingBytes: stats.totalBytes)
    }

    // MARK: - Local Lookup & Access

    /// Returns the local cached file URL if present on disk, optionally updating LRU `lastAccessedAt`.
    public func localFileURL(
        for trackId: String,
        touchAccessTime: Bool = true,
        nowMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) throws -> URL? {
        guard let entry = try eventStore.cacheEntry(trackId: trackId) else {
            return nil
        }
        let url = cacheDirectory.appendingPathComponent(entry.localFilename, isDirectory: false)
        guard FileManager.default.fileExists(atPath: url.path) else {
            // Reconcile stale DB entry when file was purged by OS
            try? eventStore.deleteCacheEntry(trackId: trackId)
            return nil
        }
        if touchAccessTime {
            try? eventStore.touchCacheEntry(trackId: trackId, accessedAt: nowMs)
        }
        return url
    }

    public func isTrackCached(_ trackId: String) throws -> Bool {
        try localFileURL(for: trackId, touchAccessTime: false) != nil
    }

    // MARK: - Write / Store Single Track

    /// Stores raw audio data into the cache directory, records its index entry with pin escalation,
    /// and runs LRU quota enforcement protecting pinned `.queue` and `.series` entries.
    @discardableResult
    public func cacheData(
        _ data: Data,
        for track: TrackRecord,
        pinLevel: CachePinLevel = .auto,
        accessedAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000),
        enforceQuota: Bool = true
    ) throws -> OfflineCacheEntry {
        try FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)

        let existing = try eventStore.cacheEntry(trackId: track.id)
        let effectivePin = max(existing?.pinLevel ?? .auto, pinLevel)
        let filename = existing?.localFilename ?? Self.makeCacheFilename(for: track)
        let destURL = cacheDirectory.appendingPathComponent(filename, isDirectory: false)

        do {
            try data.write(to: destURL, options: [.atomic])
        } catch {
            throw OfflineCacheError.fileWriteFailed(error.localizedDescription)
        }

        let entry = OfflineCacheEntry(
            trackId: track.id,
            localFilename: filename,
            sizeBytes: Int64(data.count),
            pinLevel: effectivePin,
            lastAccessedAt: accessedAt,
            createdAt: existing?.createdAt ?? accessedAt
        )
        try eventStore.upsertCacheEntry(entry)

        if enforceQuota {
            _ = try evictIfNeeded()
        }
        return entry
    }

    /// Downloads a single track from WebDAV into persistent cache (or escalates its pin level if already cached).
    @discardableResult
    public func cacheTrack(
        _ track: TrackRecord,
        using client: WebDAVClient,
        pinLevel: CachePinLevel = .auto,
        onByteProgress: (@Sendable (_ received: Int64, _ expected: Int64?) -> Void)? = nil
    ) async throws -> OfflineCacheEntry {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)

        // If already cached on disk, simply escalate pin level and touch timestamp
        if let existing = try eventStore.cacheEntry(trackId: track.id) {
            let fileURL = cacheDirectory.appendingPathComponent(existing.localFilename, isDirectory: false)
            if FileManager.default.fileExists(atPath: fileURL.path) {
                let effectivePin = max(existing.pinLevel, pinLevel)
                let updated = OfflineCacheEntry(
                    trackId: existing.trackId,
                    localFilename: existing.localFilename,
                    sizeBytes: existing.sizeBytes,
                    pinLevel: effectivePin,
                    lastAccessedAt: nowMs,
                    createdAt: existing.createdAt
                )
                try eventStore.upsertCacheEntry(updated)
                onByteProgress?(existing.sizeBytes, existing.sizeBytes)
                return updated
            }
        }

        let filename = Self.makeCacheFilename(for: track)
        let destURL = cacheDirectory.appendingPathComponent(filename, isDirectory: false)
        let writtenBytes = try await client.downloadFile(
            path: track.relativePath,
            to: destURL,
            onProgress: onByteProgress
        )

        let existingAfterDownload = try eventStore.cacheEntry(trackId: track.id)
        let finalPin = max(existingAfterDownload?.pinLevel ?? .auto, pinLevel)
        let entry = OfflineCacheEntry(
            trackId: track.id,
            localFilename: filename,
            sizeBytes: writtenBytes,
            pinLevel: finalPin,
            lastAccessedAt: nowMs,
            createdAt: existingAfterDownload?.createdAt ?? nowMs
        )
        try eventStore.upsertCacheEntry(entry)
        _ = try evictIfNeeded()
        return entry
    }

    /// Caches a track downloaded from any non-WebDAV remote source (e.g. Baidu Pan) into the same
    /// 3-tier LRU cache pool. Local sandbox imported files (`sourceKind == .local`) do NOT enter LRU cache.
    @discardableResult
    public func cacheTrackFromExternalDownload(
        _ track: TrackRecord,
        pinLevel: CachePinLevel = .auto,
        downloader: @Sendable (URL) async throws -> Int64
    ) async throws -> OfflineCacheEntry {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)

        if let existing = try eventStore.cacheEntry(trackId: track.id) {
            let fileURL = cacheDirectory.appendingPathComponent(existing.localFilename, isDirectory: false)
            if FileManager.default.fileExists(atPath: fileURL.path) {
                let effectivePin = max(existing.pinLevel, pinLevel)
                let updated = OfflineCacheEntry(
                    trackId: existing.trackId,
                    localFilename: existing.localFilename,
                    sizeBytes: existing.sizeBytes,
                    pinLevel: effectivePin,
                    lastAccessedAt: nowMs,
                    createdAt: existing.createdAt
                )
                try eventStore.upsertCacheEntry(updated)
                return updated
            }
        }

        let filename = Self.makeCacheFilename(for: track)
        let destURL = cacheDirectory.appendingPathComponent(filename, isDirectory: false)
        let writtenBytes = try await downloader(destURL)

        let existingAfterDownload = try eventStore.cacheEntry(trackId: track.id)
        let finalPin = max(existingAfterDownload?.pinLevel ?? .auto, pinLevel)
        let entry = OfflineCacheEntry(
            trackId: track.id,
            localFilename: filename,
            sizeBytes: writtenBytes,
            pinLevel: finalPin,
            lastAccessedAt: nowMs,
            createdAt: existingAfterDownload?.createdAt ?? nowMs
        )
        try eventStore.upsertCacheEntry(entry)
        _ = try evictIfNeeded()
        return entry
    }

    // MARK: - Batch Caching (Today Queue / Entire Series)

    public func cancelBatchDownloads() {
        lock.lock()
        _batchCancelRequested = true
        lock.unlock()
    }

    /// One-tap cache for today's review queue (pins every track with `.queue`).
    /// Optionally demotes stale `.queue` entries not in today's queue back to `.auto`.
    @discardableResult
    public func cacheTodayQueue(
        _ tracks: [TrackRecord],
        using client: WebDAVClient,
        demoteStaleQueuePins: Bool = true,
        onProgress: (@Sendable (OfflineCacheProgress) -> Void)? = nil
    ) async -> OfflineCacheProgress {
        if demoteStaleQueuePins {
            let activeIds = Set(tracks.map(\.id))
            if let entries = try? eventStore.allCacheEntries() {
                for entry in entries where entry.pinLevel == .queue && !activeIds.contains(entry.trackId) {
                    try? eventStore.updateCachePinLevel(trackId: entry.trackId, pinLevel: .auto)
                }
            }
        }
        return await cacheBatch(tracks, using: client, pinLevel: .queue, onProgress: onProgress)
    }

    /// One-tap cache for an entire series (pins every track with `.series`).
    @discardableResult
    public func cacheSeries(
        _ tracks: [TrackRecord],
        using client: WebDAVClient,
        onProgress: (@Sendable (OfflineCacheProgress) -> Void)? = nil
    ) async -> OfflineCacheProgress {
        await cacheBatch(tracks, using: client, pinLevel: .series, onProgress: onProgress)
    }

    private func resetBatchCancelFlag() {
        lock.lock()
        _batchCancelRequested = false
        lock.unlock()
    }

    private func cacheBatch(
        _ tracks: [TrackRecord],
        using client: WebDAVClient,
        pinLevel: CachePinLevel,
        onProgress: (@Sendable (OfflineCacheProgress) -> Void)?
    ) async -> OfflineCacheProgress {
        resetBatchCancelFlag()

        var progress = OfflineCacheProgress(
            completedCount: 0,
            totalCount: tracks.count,
            currentTrackId: nil,
            currentTrackTitle: nil,
            bytesDownloaded: 0,
            failedTrackIds: [],
            isFinished: tracks.isEmpty,
            isCancelled: false
        )
        onProgress?(progress)

        guard !tracks.isEmpty else { return progress }

        for track in tracks {
            if Task.isCancelled || isBatchCancelRequested() {
                progress.isCancelled = true
                progress.isFinished = true
                progress.currentTrackId = nil
                progress.currentTrackTitle = nil
                onProgress?(progress)
                return progress
            }

            progress.currentTrackId = track.id
            progress.currentTrackTitle = track.displayTitle
            onProgress?(progress)

            do {
                let entry = try await cacheTrack(track, using: client, pinLevel: pinLevel)
                progress.bytesDownloaded += entry.sizeBytes
            } catch {
                progress.failedTrackIds.append(track.id)
            }

            progress.completedCount += 1
            onProgress?(progress)
        }

        progress.currentTrackId = nil
        progress.currentTrackTitle = nil
        progress.isFinished = true
        onProgress?(progress)
        return progress
    }

    // MARK: - LRU Eviction With 3-Tier Pin Protection

    /// Enforces `quotaBytes` using LRU eviction.
    ///
    /// Protection rule (`auto < queue < series`):
    /// - Always evicts `.auto` entries (oldest `lastAccessedAt` first) until `totalBytes <= quotaBytes`.
    /// - Protects `.queue` (today's queue) and `.series` (manually pinned series) by default (`allowEvictingPinned == false`).
    /// - If `allowEvictingPinned == true` and usage still exceeds quota after all `.auto` are removed,
    ///   evicts `.queue` before `.series`, each sorted by `lastAccessedAt ASC`.
    @discardableResult
    public func evictIfNeeded(allowEvictingPinned: Bool = false) throws -> OfflineCacheEvictionReport {
        let limit = quotaBytes
        let allEntries = try eventStore.allCacheEntries()

        var totalBytes: Int64 = 0
        var existingEntries: [OfflineCacheEntry] = []

        for entry in allEntries {
            let fileURL = cacheDirectory.appendingPathComponent(entry.localFilename, isDirectory: false)
            if FileManager.default.fileExists(atPath: fileURL.path) {
                existingEntries.append(entry)
                totalBytes += entry.sizeBytes
            } else {
                // Clean up dangling index row if file was deleted externally
                try? eventStore.deleteCacheEntry(trackId: entry.trackId)
            }
        }

        guard totalBytes > limit else {
            return OfflineCacheEvictionReport(evictedTrackIds: [], freedBytes: 0, remainingBytes: totalBytes)
        }

        // Order eviction candidates: lowest pinLevel first (auto < queue < series), then oldest lastAccessedAt
        let candidates = existingEntries
            .filter { allowEvictingPinned || $0.pinLevel == .auto }
            .sorted { lhs, rhs in
                if lhs.pinLevel != rhs.pinLevel {
                    return lhs.pinLevel < rhs.pinLevel
                }
                if lhs.lastAccessedAt != rhs.lastAccessedAt {
                    return lhs.lastAccessedAt < rhs.lastAccessedAt
                }
                if lhs.createdAt != rhs.createdAt {
                    return lhs.createdAt < rhs.createdAt
                }
                return lhs.trackId < rhs.trackId
            }

        var evictedIds: [String] = []
        var freedBytes: Int64 = 0

        for candidate in candidates {
            guard totalBytes > limit else { break }
            let fileURL = cacheDirectory.appendingPathComponent(candidate.localFilename, isDirectory: false)
            try? FileManager.default.removeItem(at: fileURL)
            try eventStore.deleteCacheEntry(trackId: candidate.trackId)
            totalBytes -= candidate.sizeBytes
            freedBytes += candidate.sizeBytes
            evictedIds.append(candidate.trackId)
        }

        return OfflineCacheEvictionReport(
            evictedTrackIds: evictedIds,
            freedBytes: freedBytes,
            remainingBytes: max(0, totalBytes)
        )
    }

    // MARK: - 3-Color Segmented Storage Stats & Clearing

    /// Computes segmented capacity breakdown: `queueBytes`, `seriesBytes`, and `autoBytes`.
    public func storageStats() throws -> OfflineCacheStorageStats {
        let entries = try eventStore.allCacheEntries()
        var queueBytes: Int64 = 0
        var seriesBytes: Int64 = 0
        var autoBytes: Int64 = 0
        var validCount = 0

        for entry in entries {
            let fileURL = cacheDirectory.appendingPathComponent(entry.localFilename, isDirectory: false)
            guard FileManager.default.fileExists(atPath: fileURL.path) else {
                continue
            }
            validCount += 1
            switch entry.pinLevel {
            case .queue:
                queueBytes += entry.sizeBytes
            case .series:
                seriesBytes += entry.sizeBytes
            case .auto:
                autoBytes += entry.sizeBytes
            }
        }

        return OfflineCacheStorageStats(
            queueBytes: queueBytes,
            seriesBytes: seriesBytes,
            autoBytes: autoBytes,
            quotaBytes: quotaBytes,
            entryCount: validCount
        )
    }

    /// Aggregates cached track count and byte footprint per series.
    public func cachedSeriesSummaries(allTracks: [TrackRecord]) throws -> [OfflineCacheSeriesSummary] {
        let entriesByTrackId = Dictionary(
            uniqueKeysWithValues: try eventStore.allCacheEntries().map { ($0.trackId, $0) }
        )
        let groupedTracks = Dictionary(grouping: allTracks.filter { !$0.isMissing }, by: \.seriesId)

        var summaries: [OfflineCacheSeriesSummary] = []
        for (seriesId, seriesTracks) in groupedTracks {
            var cachedCount = 0
            var sizeBytes: Int64 = 0
            for t in seriesTracks {
                if let entry = entriesByTrackId[t.id] {
                    let url = cacheDirectory.appendingPathComponent(entry.localFilename, isDirectory: false)
                    if FileManager.default.fileExists(atPath: url.path) {
                        cachedCount += 1
                        sizeBytes += entry.sizeBytes
                    }
                }
            }
            if cachedCount > 0 {
                summaries.append(
                    OfflineCacheSeriesSummary(
                        seriesId: seriesId,
                        cachedTrackCount: cachedCount,
                        totalTrackCount: seriesTracks.count,
                        sizeBytes: sizeBytes
                    )
                )
            }
        }
        return summaries.sorted { $0.sizeBytes > $1.sizeBytes }
    }

    public func clearTrackCache(_ trackId: String) throws {
        if let entry = try eventStore.cacheEntry(trackId: trackId) {
            let url = cacheDirectory.appendingPathComponent(entry.localFilename, isDirectory: false)
            try? FileManager.default.removeItem(at: url)
        }
        try eventStore.deleteCacheEntry(trackId: trackId)
    }

    public func clearSeriesCache(seriesId: String, tracks: [TrackRecord]) throws {
        for track in tracks where track.seriesId == seriesId {
            try clearTrackCache(track.id)
        }
    }

    public func clearAllCache() throws {
        let entries = try eventStore.allCacheEntries()
        for entry in entries {
            let url = cacheDirectory.appendingPathComponent(entry.localFilename, isDirectory: false)
            try? FileManager.default.removeItem(at: url)
        }
        // Also sweep any leftover files inside AudioCache
        if let files = try? FileManager.default.contentsOfDirectory(at: cacheDirectory, includingPropertiesForKeys: nil) {
            for file in files {
                try? FileManager.default.removeItem(at: file)
            }
        }
        try eventStore.deleteAllCacheEntries()
    }

    // MARK: - Helpers

    private func isBatchCancelRequested() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return _batchCancelRequested
    }

    public static func makeCacheFilename(for track: TrackRecord) -> String {
        let ext = URL(fileURLWithPath: track.relativePath).pathExtension.lowercased()
        let safeExt = ext.isEmpty ? "mp3" : ext
        let safeId = track.id.replacingOccurrences(of: "/", with: "_")
        return "\(safeId).\(safeExt)"
    }
}
