import Foundation

// MARK: - Sync Types & Errors

public struct EventSyncResult: Sendable, Equatable {
    public var uploadedEventCount: Int
    public var uploadedMonths: [String]
    public var downloadedEventCount: Int
    public var mergedNewEventCount: Int
    public var scannedDeviceCount: Int
    public var syncedAt: Date
    public var warnings: [String]

    public init(
        uploadedEventCount: Int = 0,
        uploadedMonths: [String] = [],
        downloadedEventCount: Int = 0,
        mergedNewEventCount: Int = 0,
        scannedDeviceCount: Int = 0,
        syncedAt: Date = Date(),
        warnings: [String] = []
    ) {
        self.uploadedEventCount = uploadedEventCount
        self.uploadedMonths = uploadedMonths
        self.downloadedEventCount = downloadedEventCount
        self.mergedNewEventCount = mergedNewEventCount
        self.scannedDeviceCount = scannedDeviceCount
        self.syncedAt = syncedAt
        self.warnings = warnings
    }
}

public enum EventSyncError: Error, LocalizedError, Sendable, Equatable {
    case offline
    case invalidDeviceId
    case syncFailed(String)

    public var errorDescription: String? {
        switch self {
        case .offline:
            return "当前处于离线模式，暂无法与 NAS 同步事件日志"
        case .invalidDeviceId:
            return "设备 ID 无效，无法生成同步目录"
        case .syncFailed(let detail):
            return "事件日志同步失败：\(detail)"
        }
    }
}

// MARK: - EventSyncService

/// Cross-device append-only JSONL synchronization service over WebDAV.
///
/// Remote storage layout (SPEC 3.1):
/// `/.xiaoxiangting/devices/<deviceId>/events-YYYY-MM.jsonl`
///
/// Each device writes ONLY to its own `<deviceId>` folder (zero cross-device write conflicts),
/// scans all sibling device folders, pulls monthly `.jsonl` shards, and delegates deduplicated
/// deterministic replay to `EventStore.mergeEvents(...)`.
public final class EventSyncService: Sendable {
    public static let defaultSyncRootPath = "/.xiaoxiangting/devices"

    public let eventStore: EventStore
    public let deviceId: String
    public let syncRootPath: String

    public init(
        eventStore: EventStore,
        deviceId: String,
        syncRootPath: String = EventSyncService.defaultSyncRootPath
    ) {
        self.eventStore = eventStore
        self.deviceId = deviceId
        self.syncRootPath = NASMatcher.normalizePath(syncRootPath)
    }

    // MARK: - Remote Path Helpers

    public func deviceDirectoryPath(for targetDeviceId: String) -> String {
        let safeId = Self.sanitizeDeviceId(targetDeviceId)
        return NASMatcher.normalizePath("\(syncRootPath)/\(safeId)")
    }

    public func monthlyFilePath(for targetDeviceId: String, yearMonth: String) -> String {
        "\(deviceDirectoryPath(for: targetDeviceId))/events-\(yearMonth).jsonl"
    }

    // MARK: - Bidirectional Sync

    /// Resolves the active endpoint from `EndpointResolver` and performs a full push + pull sync.
    public func sync(
        using resolver: EndpointResolver,
        transport: HTTPTransport = URLSessionHTTPTransport(),
        now: Date = Date()
    ) async throws -> EventSyncResult {
        guard let client = await resolver.makeActiveWebDAVClient(transport: transport) else {
            throw EventSyncError.offline
        }
        return try await sync(using: client, now: now)
    }

    /// Performs incremental upload of local device events and pulls + deduplicates all remote device JSONL shards.
    public func sync(
        using client: WebDAVClient,
        now: Date = Date()
    ) async throws -> EventSyncResult {
        let safeDeviceId = Self.sanitizeDeviceId(deviceId)
        guard !safeDeviceId.isEmpty else {
            throw EventSyncError.invalidDeviceId
        }

        let nowMs = Int64(now.timeIntervalSince1970 * 1000)
        var warnings: [String] = []

        // 1. Push local unsynced events grouped by YYYY-MM
        let (uploadedCount, uploadedMonths, pushWarnings) = try await uploadLocalUnsyncedEvents(
            using: client,
            safeDeviceId: safeDeviceId,
            nowMs: nowMs
        )
        warnings.append(contentsOf: pushWarnings)

        // 2. Pull & merge JSONL shards from all devices (including own folder in case of fresh reinstall)
        let (downloadedCount, mergedCount, scannedDevices, pullWarnings) = try await pullAndMergeRemoteEvents(
            using: client,
            nowMs: nowMs
        )
        warnings.append(contentsOf: pullWarnings)

        return EventSyncResult(
            uploadedEventCount: uploadedCount,
            uploadedMonths: uploadedMonths.sorted(),
            downloadedEventCount: downloadedCount,
            mergedNewEventCount: mergedCount,
            scannedDeviceCount: scannedDevices,
            syncedAt: now,
            warnings: warnings
        )
    }

    /// Uploads only local unsynced events for this device.
    public func uploadUnsyncedOnly(
        using client: WebDAVClient,
        now: Date = Date()
    ) async throws -> (uploadedCount: Int, uploadedMonths: [String]) {
        let safeDeviceId = Self.sanitizeDeviceId(deviceId)
        guard !safeDeviceId.isEmpty else {
            throw EventSyncError.invalidDeviceId
        }
        let nowMs = Int64(now.timeIntervalSince1970 * 1000)
        let (count, months, _) = try await uploadLocalUnsyncedEvents(
            using: client,
            safeDeviceId: safeDeviceId,
            nowMs: nowMs
        )
        return (count, months.sorted())
    }

    /// Pulls and replays remote events from all device directories on WebDAV.
    public func pullRemoteOnly(
        using client: WebDAVClient,
        now: Date = Date()
    ) async throws -> (downloadedCount: Int, mergedNewCount: Int, scannedDevices: Int) {
        let nowMs = Int64(now.timeIntervalSince1970 * 1000)
        let (downloaded, merged, devices, _) = try await pullAndMergeRemoteEvents(
            using: client,
            nowMs: nowMs
        )
        return (downloaded, merged, devices)
    }

    // MARK: - Private Push & Pull

    private func uploadLocalUnsyncedEvents(
        using client: WebDAVClient,
        safeDeviceId: String,
        nowMs: Int64
    ) async throws -> (uploadedCount: Int, uploadedMonths: [String], warnings: [String]) {
        let unsynced = try eventStore.unsyncedEvents(deviceId: deviceId)
        guard !unsynced.isEmpty else {
            return (0, [], [])
        }

        let groupedByMonth = Dictionary(grouping: unsynced) { event in
            LogicalClock.yearMonth(from: event.logicalDate)
        }

        let deviceDir = deviceDirectoryPath(for: safeDeviceId)
        try await client.ensureDirectoryHierarchy(path: deviceDir)

        var totalUploaded = 0
        var uploadedMonths: [String] = []
        var warnings: [String] = []

        for yearMonth in groupedByMonth.keys.sorted() {
            guard let monthUnsynced = groupedByMonth[yearMonth], !monthUnsynced.isEmpty else { continue }
            let remotePath = monthlyFilePath(for: safeDeviceId, yearMonth: yearMonth)

            // Read existing remote file first so we append cleanly without ever losing prior events
            var existingRemoteEvents: [EventRecord] = []
            do {
                let (remoteData, _) = try await client.get(path: remotePath)
                if let remoteText = String(data: remoteData, encoding: .utf8), !remoteText.isEmpty {
                    existingRemoteEvents = try EventJSONLCodec.decodeLines(remoteText, skipInvalidLines: true)
                }
            } catch WebDAVError.notFound {
                // First upload for this month
            } catch {
                warnings.append("读取远端月度日志 \(remotePath) 时回退到本地全量月度集：\(error.localizedDescription)")
            }

            // Merge remote lines + local month events deduplicated by event_id
            let localMonthEvents = try eventStore.eventsForDeviceMonth(deviceId: deviceId, yearMonth: yearMonth)
            var mergedById: [String: EventRecord] = [:]
            for e in existingRemoteEvents {
                mergedById[e.eventId] = e
            }
            for e in localMonthEvents {
                mergedById[e.eventId] = e
            }
            for e in monthUnsynced {
                mergedById[e.eventId] = e
            }

            let ordered = mergedById.values.sorted { lhs, rhs in
                if lhs.createdAt != rhs.createdAt { return lhs.createdAt < rhs.createdAt }
                return lhs.eventId < rhs.eventId
            }

            let encoded = try EventJSONLCodec.encodeLines(ordered) + "\n"
            guard let data = encoded.data(using: .utf8) else {
                throw EventCodecError.invalidUTF8
            }

            try await client.put(
                path: remotePath,
                data: data,
                contentType: "application/x-ndjson; charset=utf-8"
            )

            let syncedIds = monthUnsynced.map(\.eventId)
            try eventStore.markEventsSynced(syncedIds, syncedAt: nowMs)
            totalUploaded += syncedIds.count
            uploadedMonths.append(yearMonth)
        }

        return (totalUploaded, uploadedMonths, warnings)
    }

    private static let shardFingerprintsSettingKey = "webdav_sync_shard_fingerprints"

    private func loadShardFingerprints() -> [String: String] {
        guard let raw = try? eventStore.appSettingValue(forKey: Self.shardFingerprintsSettingKey),
              let data = raw.data(using: .utf8),
              let map = try? JSONDecoder().decode([String: String].self, from: data) else {
            return [:]
        }
        return map
    }

    private func saveShardFingerprints(_ map: [String: String]) {
        guard let data = try? JSONEncoder().encode(map),
              let raw = String(data: data, encoding: .utf8) else {
            return
        }
        try? eventStore.setAppSettingValue(raw, forKey: Self.shardFingerprintsSettingKey)
    }

    private static func remoteShardFingerprint(for resource: WebDAVResource) -> String? {
        let etag = resource.etag?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let mtime = resource.lastModified.map { String(Int64($0.timeIntervalSince1970)) } ?? ""
        guard !etag.isEmpty || !mtime.isEmpty || resource.contentLength > 0 else {
            return nil
        }
        return "\(etag)|\(mtime)|\(resource.contentLength)"
    }

    private func pullAndMergeRemoteEvents(
        using client: WebDAVClient,
        nowMs: Int64
    ) async throws -> (downloadedCount: Int, mergedNewCount: Int, scannedDevices: Int, warnings: [String]) {
        let rootEntries: [WebDAVResource]
        do {
            rootEntries = try await client.propfind(path: syncRootPath, depth: 1)
        } catch WebDAVError.notFound {
            // Remote sync directory does not exist yet
            return (0, 0, 0, [])
        }

        let normalizedRoot = NASMatcher.normalizePath(syncRootPath)
        let deviceDirs = rootEntries.filter { entry in
            entry.isCollection && NASMatcher.normalizePath(entry.relativePath) != normalizedRoot
        }

        var cachedFingerprints = loadShardFingerprints()
        var pendingFingerprints: [String: String] = [:]
        var collectedEvents: [EventRecord] = []
        var warnings: [String] = []
        var scannedDevices = 0

        for dir in deviceDirs {
            scannedDevices += 1
            let dirPath = NASMatcher.normalizePath(dir.relativePath)

            let shardEntries: [WebDAVResource]
            do {
                shardEntries = try await client.propfind(path: dirPath, depth: 1)
            } catch {
                warnings.append("扫描设备目录 \(dirPath) 失败：\(error.localizedDescription)")
                continue
            }

            let jsonlFiles = shardEntries.filter { entry in
                guard !entry.isCollection else { return false }
                let name = NASMatcher.extractFilename(from: entry.relativePath).lowercased()
                return name.hasPrefix("events-") && name.hasSuffix(".jsonl")
            }

            for file in jsonlFiles {
                let normFilePath = NASMatcher.normalizePath(file.relativePath)
                let remoteFP = Self.remoteShardFingerprint(for: file)
                if let remoteFP, cachedFingerprints[normFilePath] == remoteFP {
                    continue
                }
                do {
                    let (data, _) = try await client.get(path: file.relativePath)
                    if let text = String(data: data, encoding: .utf8), !text.isEmpty {
                        let parsed = try EventJSONLCodec.decodeLines(text, skipInvalidLines: true)
                        collectedEvents.append(contentsOf: parsed)
                    }
                    if let remoteFP {
                        pendingFingerprints[normFilePath] = remoteFP
                    }
                } catch {
                    warnings.append("拉取事件日志 \(file.relativePath) 失败：\(error.localizedDescription)")
                }
            }
        }

        let mergedCount = try eventStore.mergeEvents(collectedEvents, markSyncedAt: nowMs)
        if !pendingFingerprints.isEmpty {
            for (k, v) in pendingFingerprints {
                cachedFingerprints[k] = v
            }
            saveShardFingerprints(cachedFingerprints)
        }
        return (collectedEvents.count, mergedCount, scannedDevices, warnings)
    }

    private static func sanitizeDeviceId(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        return String(trimmed.unicodeScalars.filter { allowed.contains($0) })
    }
}
