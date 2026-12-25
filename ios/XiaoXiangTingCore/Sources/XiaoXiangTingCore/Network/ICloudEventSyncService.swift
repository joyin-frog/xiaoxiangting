import Foundation

// MARK: - iCloud Availability & Errors

public enum ICloudSyncAvailability: Sendable, Equatable {
    case available(containerURL: URL)
    case unavailable(reason: String)

    public var isAvailable: Bool {
        if case .available = self { return true }
        return false
    }
}

public enum ICloudSyncError: Error, LocalizedError, Sendable, Equatable {
    case unavailable(String)
    case invalidDeviceId
    case coordinationFailed(String)

    public var errorDescription: String? {
        switch self {
        case .unavailable(let reason):
            return reason
        case .invalidDeviceId:
            return "设备标识无效，无法写入 iCloud 同步目录"
        case .coordinationFailed(let detail):
            return "iCloud 文件同步失败：\(detail)"
        }
    }
}

// MARK: - ICloudEventSyncService

/// Zero-conflict append-only JSONL event sync over Apple iCloud Drive private ubiquity container.
///
/// Layout inside iCloud Drive container:
/// `Documents/XiaoXiangTingSync/devices/<deviceId>/events-YYYY-MM.jsonl`
///
/// Mirrors `EventSyncService` so iPhone + iPad under the same Apple ID sync listening logs,
/// companion reading logs, and Ebbinghaus review progress automatically without configuring WebDAV.
public final class ICloudEventSyncService: Sendable {
    public let eventStore: EventStore
    public let deviceId: String
    private let overrideRootURL: URL?

    public init(
        eventStore: EventStore,
        deviceId: String,
        overrideRootURL: URL? = nil
    ) {
        self.eventStore = eventStore
        self.deviceId = deviceId
        self.overrideRootURL = overrideRootURL
    }

    /// Checks whether iCloud Drive container is ready on this device.
    public func availability() -> ICloudSyncAvailability {
        if let overrideRootURL {
            return .available(containerURL: overrideRootURL)
        }
        guard FileManager.default.ubiquityIdentityToken != nil else {
            return .unavailable(reason: "尚未登录系统 iCloud，请在手机「设置 → Apple ID」开启 iCloud 云盘")
        }
        guard let container = FileManager.default.url(forUbiquityContainerIdentifier: nil) else {
            return .unavailable(reason: "当前安装包暂未启用 iCloud 容器权限（需使用开启 iCloud 能力的开发者证书签名）")
        }
        let devicesDir = container
            .appendingPathComponent("Documents", isDirectory: true)
            .appendingPathComponent("XiaoXiangTingSync", isDirectory: true)
            .appendingPathComponent("devices", isDirectory: true)
        return .available(containerURL: devicesDir)
    }

    /// Performs full bidirectional JSONL push + pull sync against iCloud container.
    /// Runs NSFileCoordinator and ubiquity lookups on a detached background task so callers on `@MainActor` never block.
    public func sync(now: Date = Date()) async throws -> EventSyncResult {
        try await Task.detached(priority: .utility) { [self] in
            try self.performSyncBlocking(now: now)
        }.value
    }

    private func performSyncBlocking(now: Date) throws -> EventSyncResult {
        let rootURL: URL
        switch availability() {
        case .available(let url):
            rootURL = url
        case .unavailable(let reason):
            throw ICloudSyncError.unavailable(reason)
        }

        let safeDeviceId = Self.sanitizeDeviceId(deviceId)
        guard !safeDeviceId.isEmpty else {
            throw ICloudSyncError.invalidDeviceId
        }

        let fm = FileManager.default
        try fm.createDirectory(at: rootURL, withIntermediateDirectories: true)

        let nowMs = Int64(now.timeIntervalSince1970 * 1000)
        var warnings: [String] = []

        // 1. Push local unsynced events grouped by YYYY-MM into own device directory
        let unsynced = try eventStore.unsyncedEvents(deviceId: deviceId)
        var uploadedCount = 0
        var uploadedMonths: [String] = []

        if !unsynced.isEmpty {
            let grouped = Dictionary(grouping: unsynced) { LogicalClock.yearMonth(from: $0.logicalDate) }
            let ownDir = rootURL.appendingPathComponent(safeDeviceId, isDirectory: true)
            try fm.createDirectory(at: ownDir, withIntermediateDirectories: true)

            for ym in grouped.keys.sorted() {
                guard let batch = grouped[ym], !batch.isEmpty else { continue }
                let fileURL = ownDir.appendingPathComponent("events-\(ym).jsonl", isDirectory: false)

                var existingEvents: [EventRecord] = []
                if fm.fileExists(atPath: fileURL.path),
                   let data = try? coordinatedRead(at: fileURL),
                   let text = String(data: data, encoding: .utf8) {
                    existingEvents = (try? EventJSONLCodec.decodeLines(text, skipInvalidLines: true)) ?? []
                }

                let localMonthEvents = (try? eventStore.eventsForDeviceMonth(deviceId: deviceId, yearMonth: ym)) ?? batch
                var byId: [String: EventRecord] = [:]
                for evt in existingEvents { byId[evt.eventId] = evt }
                for evt in localMonthEvents { byId[evt.eventId] = evt }
                for evt in batch { byId[evt.eventId] = evt }

                let merged = byId.values.sorted {
                    if $0.createdAt != $1.createdAt { return $0.createdAt < $1.createdAt }
                    return $0.eventId < $1.eventId
                }
                let encoded = try EventJSONLCodec.encodeLines(merged)
                guard let outData = (encoded + "\n").data(using: .utf8) else { continue }
                try coordinatedWrite(outData, to: fileURL)

                try eventStore.markEventsSynced(batch.map(\.eventId), syncedAt: nowMs)
                uploadedCount += batch.count
                uploadedMonths.append(ym)
            }
        }

        // 2. Pull & merge JSONL shards from all device folders (including un-materialized `.events-*.jsonl.icloud` placeholders)
        let deviceDirs = (try? fm.contentsOfDirectory(
            at: rootURL,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ))?.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true } ?? []

        var downloadedCount = 0
        var allIncoming: [EventRecord] = []

        for dir in deviceDirs {
            let files = (try? fm.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: nil,
                options: []
            )) ?? []

            var seenShardNames = Set<String>()
            for rawURL in files {
                let rawName = rawURL.lastPathComponent
                let lower = rawName.lowercased()
                let targetURL: URL
                let canonicalName: String

                if lower.hasPrefix("events-") && lower.hasSuffix(".jsonl") {
                    targetURL = rawURL
                    canonicalName = rawName
                } else if lower.hasPrefix(".events-") && lower.hasSuffix(".jsonl.icloud") {
                    let stripped = String(rawName.dropFirst(1).dropLast(".icloud".count))
                    targetURL = dir.appendingPathComponent(stripped, isDirectory: false)
                    canonicalName = stripped
                } else {
                    continue
                }

                guard seenShardNames.insert(canonicalName.lowercased()).inserted else { continue }

                // Trigger download if file is an un-materialized iCloud placeholder
                if overrideRootURL == nil {
                    try? fm.startDownloadingUbiquitousItem(at: targetURL)
                }
                do {
                    let data = try coordinatedRead(at: targetURL)
                    guard let text = String(data: data, encoding: .utf8) else { continue }
                    let parsed = try EventJSONLCodec.decodeLines(text, skipInvalidLines: true)
                    downloadedCount += parsed.count
                    allIncoming.append(contentsOf: parsed)
                } catch {
                    warnings.append("读取 \(canonicalName) 失败：\(error.localizedDescription)")
                }
            }
        }

        let mergedNew = try eventStore.mergeEvents(allIncoming, markSyncedAt: nowMs)

        return EventSyncResult(
            uploadedEventCount: uploadedCount,
            uploadedMonths: uploadedMonths.sorted(),
            downloadedEventCount: downloadedCount,
            mergedNewEventCount: mergedNew,
            scannedDeviceCount: deviceDirs.count,
            syncedAt: now,
            warnings: warnings
        )
    }

    // MARK: - NSFileCoordinator Helpers

    private func coordinatedRead(at url: URL) throws -> Data {
        if overrideRootURL != nil {
            return try Data(contentsOf: url)
        }
        var coordinatorError: NSError?
        var readResult: Result<Data, Error> = .failure(ICloudSyncError.coordinationFailed("读取中断"))
        let coordinator = NSFileCoordinator()
        coordinator.coordinate(readingItemAt: url, options: [], error: &coordinatorError) { actualURL in
            readResult = Result { try Data(contentsOf: actualURL) }
        }
        if let coordinatorError {
            throw ICloudSyncError.coordinationFailed(coordinatorError.localizedDescription)
        }
        return try readResult.get()
    }

    private func coordinatedWrite(_ data: Data, to url: URL) throws {
        if overrideRootURL != nil {
            try data.write(to: url, options: [.atomic])
            return
        }
        var coordinatorError: NSError?
        var writeError: Error?
        let coordinator = NSFileCoordinator()
        coordinator.coordinate(writingItemAt: url, options: [.forReplacing], error: &coordinatorError) { actualURL in
            do {
                try data.write(to: actualURL, options: [.atomic])
            } catch {
                writeError = error
            }
        }
        if let coordinatorError {
            throw ICloudSyncError.coordinationFailed(coordinatorError.localizedDescription)
        }
        if let writeError {
            throw writeError
        }
    }

    private static func sanitizeDeviceId(_ raw: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let filtered = raw.unicodeScalars.filter { allowed.contains($0) }
        return String(String.UnicodeScalarView(filtered))
    }
}
