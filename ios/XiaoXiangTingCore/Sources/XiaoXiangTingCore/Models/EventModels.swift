import Foundation

// MARK: - UUIDv7 Time-Ordered Event ID Generator

public enum EventIDGenerator {
    private final class State: @unchecked Sendable {
        private let lock = NSLock()
        private var lastTimestampMs: UInt64 = 0
        private var monotonicCounter: UInt16 = 0

        func nextTimestampAndCounter(nowMs: UInt64) -> (UInt64, UInt16) {
            lock.lock()
            defer { lock.unlock() }
            if nowMs > lastTimestampMs {
                lastTimestampMs = nowMs
                monotonicCounter = UInt16.random(in: 0..<0x0FFF)
                return (nowMs, monotonicCounter)
            } else {
                if monotonicCounter == 0x0FFF {
                    lastTimestampMs += 1
                    monotonicCounter = 0
                } else {
                    monotonicCounter += 1
                }
                return (lastTimestampMs, monotonicCounter)
            }
        }
    }

    private static let state = State()

    /// Generates an RFC 9562 UUIDv7 string (lowercase, time-ordered, globally unique).
    public static func nextID(at date: Date = Date()) -> String {
        let nowMs = UInt64(max(0, date.timeIntervalSince1970 * 1000.0))
        let (timestampMs, randA) = state.nextTimestampAndCounter(nowMs: nowMs)

        var bytes = [UInt8](repeating: 0, count: 16)
        // 48-bit big-endian Unix timestamp in milliseconds
        bytes[0] = UInt8((timestampMs >> 40) & 0xFF)
        bytes[1] = UInt8((timestampMs >> 32) & 0xFF)
        bytes[2] = UInt8((timestampMs >> 24) & 0xFF)
        bytes[3] = UInt8((timestampMs >> 16) & 0xFF)
        bytes[4] = UInt8((timestampMs >> 8) & 0xFF)
        bytes[5] = UInt8(timestampMs & 0xFF)

        // Version 7 (0111) + 12-bit rand_a / monotonic sequence
        bytes[6] = 0x70 | UInt8((randA >> 8) & 0x0F)
        bytes[7] = UInt8(randA & 0xFF)

        // Variant RFC 4122 (10xx) + 62-bit random
        let randB = UInt64.random(in: 0...UInt64.max)
        bytes[8] = 0x80 | UInt8((randB >> 56) & 0x3F)
        bytes[9] = UInt8((randB >> 48) & 0xFF)
        bytes[10] = UInt8((randB >> 40) & 0xFF)
        bytes[11] = UInt8((randB >> 32) & 0xFF)
        bytes[12] = UInt8((randB >> 24) & 0xFF)
        bytes[13] = UInt8((randB >> 16) & 0xFF)
        bytes[14] = UInt8((randB >> 8) & 0xFF)
        bytes[15] = UInt8(randB & 0xFF)

        let hex = bytes.map { String(format: "%02x", $0) }.joined()
        let p1 = hex.prefix(8)
        let p2 = hex.dropFirst(8).prefix(4)
        let p3 = hex.dropFirst(12).prefix(4)
        let p4 = hex.dropFirst(16).prefix(4)
        let p5 = hex.dropFirst(20).prefix(12)
        return "\(p1)-\(p2)-\(p3)-\(p4)-\(p5)"
    }
}

// MARK: - Event Type & Payloads (Aligned 100% with shared/event_schema.json)

public enum EventType: String, Codable, Sendable, CaseIterable, Hashable {
    case trackListened = "track_listened"
    case trackListenedDeleted = "track_listened_deleted"
    case trackReadToggled = "track_read_toggled"
    case reviewCompleted = "review_completed"
    case reviewReverted = "review_reverted"
    case trackFavoriteToggled = "track_favorite_toggled"
    case companionLogged = "companion_logged"
    case companionUpdated = "companion_updated"
    case companionDeleted = "companion_deleted"
    case folderBound = "folder_bound"
    case stageChanged = "stage_changed"
    case seriesVisibilityChanged = "series_visibility_changed"
    case stageGoalUpdated = "stage_goal_updated"
    case baselineLogged = "baseline_logged"
    case baselineUpdated = "baseline_updated"
    case baselineDeleted = "baseline_deleted"
}

public enum ReviewTrigger: String, Codable, Sendable, CaseIterable, Hashable {
    case auto80pct = "auto_80pct"
    case manualCheck = "manual_check"
}

public struct TrackListenedPayload: Codable, Sendable, Equatable, Hashable {
    public var trackId: String
    public var stageId: String
    public var seriesId: String
    public var effectiveSec: Int
    public var completionRatio: Double
    public var sourceType: PlaybackSourceType
    public var deviceMode: DeviceMode

    public init(
        trackId: String,
        stageId: String,
        seriesId: String,
        effectiveSec: Int,
        completionRatio: Double,
        sourceType: PlaybackSourceType,
        deviceMode: DeviceMode = .local
    ) {
        self.trackId = trackId
        self.stageId = stageId
        self.seriesId = seriesId
        self.effectiveSec = max(0, effectiveSec)
        self.completionRatio = min(1.0, max(0.0, completionRatio))
        self.sourceType = sourceType
        self.deviceMode = deviceMode
    }

    enum CodingKeys: String, CodingKey {
        case trackId = "track_id"
        case stageId = "stage_id"
        case seriesId = "series_id"
        case effectiveSec = "effective_sec"
        case completionRatio = "completion_ratio"
        case sourceType = "source_type"
        case deviceMode = "device_mode"
    }
}

public struct TrackListenedDeletedPayload: Codable, Sendable, Equatable, Hashable {
    public var targetEventIds: [String]

    public init(targetEventIds: [String]) {
        self.targetEventIds = targetEventIds
    }

    enum CodingKeys: String, CodingKey {
        case targetEventIds = "target_event_ids"
    }
}

public struct TrackReadToggledPayload: Codable, Sendable, Equatable, Hashable {
    public var trackId: String
    public var isRead: Bool

    public init(trackId: String, isRead: Bool) {
        self.trackId = trackId
        self.isRead = isRead
    }

    enum CodingKeys: String, CodingKey {
        case trackId = "track_id"
        case isRead = "is_read"
    }
}

public struct ReviewCompletedPayload: Codable, Sendable, Equatable, Hashable {
    public var trackId: String
    public var prevStepIndex: Int?
    public var prevDueDate: String?
    public var newStepIndex: Int
    public var nextDueDate: String
    public var trigger: ReviewTrigger

    public init(
        trackId: String,
        prevStepIndex: Int? = nil,
        prevDueDate: String? = nil,
        newStepIndex: Int,
        nextDueDate: String,
        trigger: ReviewTrigger
    ) {
        self.trackId = trackId
        self.prevStepIndex = prevStepIndex
        self.prevDueDate = prevDueDate
        self.newStepIndex = newStepIndex
        self.nextDueDate = nextDueDate
        self.trigger = trigger
    }

    enum CodingKeys: String, CodingKey {
        case trackId = "track_id"
        case prevStepIndex = "prev_step_index"
        case prevDueDate = "prev_due_date"
        case newStepIndex = "new_step_index"
        case nextDueDate = "next_due_date"
        case trigger
    }
}

public struct ReviewRevertedPayload: Codable, Sendable, Equatable, Hashable {
    public var trackId: String
    public var targetEventId: String
    public var restoredStepIndex: Int
    public var restoredDueDate: String
    public var restoredLastCompletedDate: String?

    public init(
        trackId: String,
        targetEventId: String,
        restoredStepIndex: Int,
        restoredDueDate: String,
        restoredLastCompletedDate: String? = nil
    ) {
        self.trackId = trackId
        self.targetEventId = targetEventId
        self.restoredStepIndex = restoredStepIndex
        self.restoredDueDate = restoredDueDate
        self.restoredLastCompletedDate = restoredLastCompletedDate
    }

    enum CodingKeys: String, CodingKey {
        case trackId = "track_id"
        case targetEventId = "target_event_id"
        case restoredStepIndex = "restored_step_index"
        case restoredDueDate = "restored_due_date"
        case restoredLastCompletedDate = "restored_last_completed_date"
    }
}

public struct TrackFavoriteToggledPayload: Codable, Sendable, Equatable, Hashable {
    public var trackId: String
    public var isFavorite: Bool

    public init(trackId: String, isFavorite: Bool) {
        self.trackId = trackId
        self.isFavorite = isFavorite
    }

    enum CodingKeys: String, CodingKey {
        case trackId = "track_id"
        case isFavorite = "is_favorite"
    }
}

public struct CompanionLoggedPayload: Codable, Sendable, Equatable, Hashable {
    public var stageId: String
    public var seriesId: String?
    public var categoryKey: CategoryKey
    public var durationMin: Int
    public var isCustom: Bool
    public var title: String
    public var linkedTrackIds: [String]
    public var enqueueD1: Bool

    public init(
        stageId: String,
        seriesId: String? = nil,
        categoryKey: CategoryKey,
        durationMin: Int,
        isCustom: Bool,
        title: String,
        linkedTrackIds: [String] = [],
        enqueueD1: Bool = false
    ) {
        self.stageId = stageId
        self.seriesId = seriesId
        self.categoryKey = categoryKey
        self.durationMin = max(1, durationMin)
        self.isCustom = isCustom
        self.title = title
        self.linkedTrackIds = linkedTrackIds
        self.enqueueD1 = enqueueD1
    }

    enum CodingKeys: String, CodingKey {
        case stageId = "stage_id"
        case seriesId = "series_id"
        case categoryKey = "category_key"
        case durationMin = "duration_min"
        case isCustom = "is_custom"
        case title
        case linkedTrackIds = "linked_track_ids"
        case enqueueD1 = "enqueue_d1"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.stageId = try c.decode(String.self, forKey: .stageId)
        self.seriesId = try c.decodeIfPresent(String.self, forKey: .seriesId)
        self.categoryKey = try c.decode(CategoryKey.self, forKey: .categoryKey)
        self.durationMin = try c.decode(Int.self, forKey: .durationMin)
        self.isCustom = try c.decode(Bool.self, forKey: .isCustom)
        self.title = try c.decode(String.self, forKey: .title)
        self.linkedTrackIds = try c.decodeIfPresent([String].self, forKey: .linkedTrackIds) ?? []
        self.enqueueD1 = try c.decodeIfPresent(Bool.self, forKey: .enqueueD1) ?? false
    }
}

public struct CompanionUpdatedPayload: Codable, Sendable, Equatable, Hashable {
    public var targetEventId: String
    public var stageId: String
    public var seriesId: String?
    public var categoryKey: CategoryKey
    public var durationMin: Int
    public var isCustom: Bool
    public var title: String
    public var linkedTrackIds: [String]
    public var enqueueD1: Bool

    public init(
        targetEventId: String,
        stageId: String,
        seriesId: String? = nil,
        categoryKey: CategoryKey,
        durationMin: Int,
        isCustom: Bool,
        title: String,
        linkedTrackIds: [String] = [],
        enqueueD1: Bool = false
    ) {
        self.targetEventId = targetEventId
        self.stageId = stageId
        self.seriesId = seriesId
        self.categoryKey = categoryKey
        self.durationMin = max(1, durationMin)
        self.isCustom = isCustom
        self.title = title
        self.linkedTrackIds = linkedTrackIds
        self.enqueueD1 = enqueueD1
    }

    enum CodingKeys: String, CodingKey {
        case targetEventId = "target_event_id"
        case stageId = "stage_id"
        case seriesId = "series_id"
        case categoryKey = "category_key"
        case durationMin = "duration_min"
        case isCustom = "is_custom"
        case title
        case linkedTrackIds = "linked_track_ids"
        case enqueueD1 = "enqueue_d1"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.targetEventId = try c.decode(String.self, forKey: .targetEventId)
        self.stageId = try c.decode(String.self, forKey: .stageId)
        self.seriesId = try c.decodeIfPresent(String.self, forKey: .seriesId)
        self.categoryKey = try c.decode(CategoryKey.self, forKey: .categoryKey)
        self.durationMin = try c.decode(Int.self, forKey: .durationMin)
        self.isCustom = try c.decode(Bool.self, forKey: .isCustom)
        self.title = try c.decode(String.self, forKey: .title)
        self.linkedTrackIds = try c.decodeIfPresent([String].self, forKey: .linkedTrackIds) ?? []
        self.enqueueD1 = try c.decodeIfPresent(Bool.self, forKey: .enqueueD1) ?? false
    }
}

public struct CompanionDeletedPayload: Codable, Sendable, Equatable, Hashable {
    public var targetEventId: String

    public init(targetEventId: String) {
        self.targetEventId = targetEventId
    }

    enum CodingKeys: String, CodingKey {
        case targetEventId = "target_event_id"
    }
}

public struct FolderBoundPayload: Codable, Sendable, Equatable, Hashable {
    public var folderPath: String
    public var stageId: String
    public var seriesId: String
    public var categoryKey: CategoryKey

    public init(folderPath: String, stageId: String, seriesId: String, categoryKey: CategoryKey) {
        self.folderPath = folderPath
        self.stageId = stageId
        self.seriesId = seriesId
        self.categoryKey = categoryKey
    }

    enum CodingKeys: String, CodingKey {
        case folderPath = "folder_path"
        case stageId = "stage_id"
        case seriesId = "series_id"
        case categoryKey = "category_key"
    }
}

public struct StageChangedPayload: Codable, Sendable, Equatable, Hashable {
    public var stageId: String

    public init(stageId: String) {
        self.stageId = stageId
    }

    enum CodingKeys: String, CodingKey {
        case stageId = "stage_id"
    }
}

public struct SeriesVisibilityChangedPayload: Codable, Sendable, Equatable, Hashable {
    public var seriesId: String
    public var hidden: Bool

    public init(seriesId: String, hidden: Bool) {
        self.seriesId = seriesId
        self.hidden = hidden
    }

    enum CodingKeys: String, CodingKey {
        case seriesId = "series_id"
        case hidden
    }
}

public struct StageGoalUpdatedPayload: Codable, Sendable, Equatable, Hashable {
    public var stageId: String
    public var targetHoursMin: Int

    public init(stageId: String, targetHoursMin: Int) {
        self.stageId = stageId
        self.targetHoursMin = max(1, targetHoursMin)
    }

    enum CodingKeys: String, CodingKey {
        case stageId = "stage_id"
        case targetHoursMin = "target_hours_min"
    }
}

public struct BaselineLoggedPayload: Codable, Sendable, Equatable, Hashable {
    public var batchId: String
    public var source: BaselineSource
    public var stageId: String
    public var seriesId: String?
    public var categoryKey: CategoryKey
    public var durationMin: Int
    public var title: String
    public var externalFingerprint: String?

    public init(
        batchId: String,
        source: BaselineSource = .manual,
        stageId: String,
        seriesId: String? = nil,
        categoryKey: CategoryKey = .storybook,
        durationMin: Int,
        title: String,
        externalFingerprint: String? = nil
    ) {
        self.batchId = batchId
        self.source = source
        self.stageId = stageId
        self.seriesId = seriesId
        self.categoryKey = categoryKey
        self.durationMin = max(1, durationMin)
        self.title = title
        self.externalFingerprint = externalFingerprint
    }

    enum CodingKeys: String, CodingKey {
        case batchId = "batch_id"
        case source
        case stageId = "stage_id"
        case seriesId = "series_id"
        case categoryKey = "category_key"
        case durationMin = "duration_min"
        case title
        case externalFingerprint = "external_fingerprint"
    }
}

public struct BaselineUpdatedPayload: Codable, Sendable, Equatable, Hashable {
    public var targetEventId: String
    public var stageId: String
    public var seriesId: String?
    public var categoryKey: CategoryKey
    public var durationMin: Int
    public var title: String

    public init(
        targetEventId: String,
        stageId: String,
        seriesId: String? = nil,
        categoryKey: CategoryKey,
        durationMin: Int,
        title: String
    ) {
        self.targetEventId = targetEventId
        self.stageId = stageId
        self.seriesId = seriesId
        self.categoryKey = categoryKey
        self.durationMin = max(1, durationMin)
        self.title = title
    }

    enum CodingKeys: String, CodingKey {
        case targetEventId = "target_event_id"
        case stageId = "stage_id"
        case seriesId = "series_id"
        case categoryKey = "category_key"
        case durationMin = "duration_min"
        case title
    }
}

public struct BaselineDeletedPayload: Codable, Sendable, Equatable, Hashable {
    public var targetEventIds: [String]

    public init(targetEventIds: [String]) {
        self.targetEventIds = targetEventIds
    }

    enum CodingKeys: String, CodingKey {
        case targetEventIds = "target_event_ids"
    }
}

// MARK: - Tagged EventPayload Enum

public enum EventPayload: Sendable, Equatable, Hashable {
    case trackListened(TrackListenedPayload)
    case trackListenedDeleted(TrackListenedDeletedPayload)
    case trackReadToggled(TrackReadToggledPayload)
    case reviewCompleted(ReviewCompletedPayload)
    case reviewReverted(ReviewRevertedPayload)
    case trackFavoriteToggled(TrackFavoriteToggledPayload)
    case companionLogged(CompanionLoggedPayload)
    case companionUpdated(CompanionUpdatedPayload)
    case companionDeleted(CompanionDeletedPayload)
    case folderBound(FolderBoundPayload)
    case stageChanged(StageChangedPayload)
    case seriesVisibilityChanged(SeriesVisibilityChangedPayload)
    case stageGoalUpdated(StageGoalUpdatedPayload)
    case baselineLogged(BaselineLoggedPayload)
    case baselineUpdated(BaselineUpdatedPayload)
    case baselineDeleted(BaselineDeletedPayload)

    public var eventType: EventType {
        switch self {
        case .trackListened: return .trackListened
        case .trackListenedDeleted: return .trackListenedDeleted
        case .trackReadToggled: return .trackReadToggled
        case .reviewCompleted: return .reviewCompleted
        case .reviewReverted: return .reviewReverted
        case .trackFavoriteToggled: return .trackFavoriteToggled
        case .companionLogged: return .companionLogged
        case .companionUpdated: return .companionUpdated
        case .companionDeleted: return .companionDeleted
        case .folderBound: return .folderBound
        case .stageChanged: return .stageChanged
        case .seriesVisibilityChanged: return .seriesVisibilityChanged
        case .stageGoalUpdated: return .stageGoalUpdated
        case .baselineLogged: return .baselineLogged
        case .baselineUpdated: return .baselineUpdated
        case .baselineDeleted: return .baselineDeleted
        }
    }

    public func encodePayloadJSON() throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data: Data
        switch self {
        case .trackListened(let p): data = try encoder.encode(p)
        case .trackListenedDeleted(let p): data = try encoder.encode(p)
        case .trackReadToggled(let p): data = try encoder.encode(p)
        case .reviewCompleted(let p): data = try encoder.encode(p)
        case .reviewReverted(let p): data = try encoder.encode(p)
        case .trackFavoriteToggled(let p): data = try encoder.encode(p)
        case .companionLogged(let p): data = try encoder.encode(p)
        case .companionUpdated(let p): data = try encoder.encode(p)
        case .companionDeleted(let p): data = try encoder.encode(p)
        case .folderBound(let p): data = try encoder.encode(p)
        case .stageChanged(let p): data = try encoder.encode(p)
        case .seriesVisibilityChanged(let p): data = try encoder.encode(p)
        case .stageGoalUpdated(let p): data = try encoder.encode(p)
        case .baselineLogged(let p): data = try encoder.encode(p)
        case .baselineUpdated(let p): data = try encoder.encode(p)
        case .baselineDeleted(let p): data = try encoder.encode(p)
        }
        guard let str = String(data: data, encoding: .utf8) else {
            throw EventCodecError.invalidUTF8
        }
        return str
    }

    public static func decode(type: EventType, fromJSON json: String) throws -> EventPayload {
        guard let data = json.data(using: .utf8) else {
            throw EventCodecError.invalidUTF8
        }
        let decoder = JSONDecoder()
        switch type {
        case .trackListened:
            return .trackListened(try decoder.decode(TrackListenedPayload.self, from: data))
        case .trackListenedDeleted:
            return .trackListenedDeleted(try decoder.decode(TrackListenedDeletedPayload.self, from: data))
        case .trackReadToggled:
            return .trackReadToggled(try decoder.decode(TrackReadToggledPayload.self, from: data))
        case .reviewCompleted:
            return .reviewCompleted(try decoder.decode(ReviewCompletedPayload.self, from: data))
        case .reviewReverted:
            return .reviewReverted(try decoder.decode(ReviewRevertedPayload.self, from: data))
        case .trackFavoriteToggled:
            return .trackFavoriteToggled(try decoder.decode(TrackFavoriteToggledPayload.self, from: data))
        case .companionLogged:
            return .companionLogged(try decoder.decode(CompanionLoggedPayload.self, from: data))
        case .companionUpdated:
            return .companionUpdated(try decoder.decode(CompanionUpdatedPayload.self, from: data))
        case .companionDeleted:
            return .companionDeleted(try decoder.decode(CompanionDeletedPayload.self, from: data))
        case .folderBound:
            return .folderBound(try decoder.decode(FolderBoundPayload.self, from: data))
        case .stageChanged:
            return .stageChanged(try decoder.decode(StageChangedPayload.self, from: data))
        case .seriesVisibilityChanged:
            return .seriesVisibilityChanged(try decoder.decode(SeriesVisibilityChangedPayload.self, from: data))
        case .stageGoalUpdated:
            return .stageGoalUpdated(try decoder.decode(StageGoalUpdatedPayload.self, from: data))
        case .baselineLogged:
            return .baselineLogged(try decoder.decode(BaselineLoggedPayload.self, from: data))
        case .baselineUpdated:
            return .baselineUpdated(try decoder.decode(BaselineUpdatedPayload.self, from: data))
        case .baselineDeleted:
            return .baselineDeleted(try decoder.decode(BaselineDeletedPayload.self, from: data))
        }
    }
}

// MARK: - Top-Level Event Record

public struct EventRecord: Codable, Sendable, Equatable, Hashable, Identifiable {
    public static let currentSchemaVersion = "1.0.0"
    public static let defaultProfileId = "default"

    public var id: String { eventId }
    public var schemaVersion: String
    public var eventId: String
    public var profileId: String
    public var deviceId: String
    public var eventType: EventType
    public var logicalDate: String
    public var createdAt: Int64
    public var payload: EventPayload

    public init(
        schemaVersion: String = EventRecord.currentSchemaVersion,
        eventId: String = EventIDGenerator.nextID(),
        profileId: String = EventRecord.defaultProfileId,
        deviceId: String,
        logicalDate: String,
        createdAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000),
        payload: EventPayload
    ) {
        self.schemaVersion = schemaVersion
        self.eventId = eventId
        self.profileId = profileId
        self.deviceId = deviceId
        self.eventType = payload.eventType
        self.logicalDate = logicalDate
        self.createdAt = createdAt
        self.payload = payload
    }

    enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case eventId = "event_id"
        case profileId = "profile_id"
        case deviceId = "device_id"
        case eventType = "event_type"
        case logicalDate = "logical_date"
        case createdAt = "created_at"
        case payload
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.schemaVersion = try c.decode(String.self, forKey: .schemaVersion)
        self.eventId = try c.decode(String.self, forKey: .eventId)
        self.profileId = try c.decode(String.self, forKey: .profileId)
        self.deviceId = try c.decode(String.self, forKey: .deviceId)
        let type = try c.decode(EventType.self, forKey: .eventType)
        self.eventType = type
        self.logicalDate = try c.decode(String.self, forKey: .logicalDate)
        self.createdAt = try c.decode(Int64.self, forKey: .createdAt)

        switch type {
        case .trackListened:
            self.payload = .trackListened(try c.decode(TrackListenedPayload.self, forKey: .payload))
        case .trackListenedDeleted:
            self.payload = .trackListenedDeleted(try c.decode(TrackListenedDeletedPayload.self, forKey: .payload))
        case .trackReadToggled:
            self.payload = .trackReadToggled(try c.decode(TrackReadToggledPayload.self, forKey: .payload))
        case .reviewCompleted:
            self.payload = .reviewCompleted(try c.decode(ReviewCompletedPayload.self, forKey: .payload))
        case .reviewReverted:
            self.payload = .reviewReverted(try c.decode(ReviewRevertedPayload.self, forKey: .payload))
        case .trackFavoriteToggled:
            self.payload = .trackFavoriteToggled(try c.decode(TrackFavoriteToggledPayload.self, forKey: .payload))
        case .companionLogged:
            self.payload = .companionLogged(try c.decode(CompanionLoggedPayload.self, forKey: .payload))
        case .companionUpdated:
            self.payload = .companionUpdated(try c.decode(CompanionUpdatedPayload.self, forKey: .payload))
        case .companionDeleted:
            self.payload = .companionDeleted(try c.decode(CompanionDeletedPayload.self, forKey: .payload))
        case .folderBound:
            self.payload = .folderBound(try c.decode(FolderBoundPayload.self, forKey: .payload))
        case .stageChanged:
            self.payload = .stageChanged(try c.decode(StageChangedPayload.self, forKey: .payload))
        case .seriesVisibilityChanged:
            self.payload = .seriesVisibilityChanged(try c.decode(SeriesVisibilityChangedPayload.self, forKey: .payload))
        case .stageGoalUpdated:
            self.payload = .stageGoalUpdated(try c.decode(StageGoalUpdatedPayload.self, forKey: .payload))
        case .baselineLogged:
            self.payload = .baselineLogged(try c.decode(BaselineLoggedPayload.self, forKey: .payload))
        case .baselineUpdated:
            self.payload = .baselineUpdated(try c.decode(BaselineUpdatedPayload.self, forKey: .payload))
        case .baselineDeleted:
            self.payload = .baselineDeleted(try c.decode(BaselineDeletedPayload.self, forKey: .payload))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(schemaVersion, forKey: .schemaVersion)
        try c.encode(eventId, forKey: .eventId)
        try c.encode(profileId, forKey: .profileId)
        try c.encode(deviceId, forKey: .deviceId)
        try c.encode(payload.eventType, forKey: .eventType)
        try c.encode(logicalDate, forKey: .logicalDate)
        try c.encode(createdAt, forKey: .createdAt)

        switch payload {
        case .trackListened(let p): try c.encode(p, forKey: .payload)
        case .trackListenedDeleted(let p): try c.encode(p, forKey: .payload)
        case .trackReadToggled(let p): try c.encode(p, forKey: .payload)
        case .reviewCompleted(let p): try c.encode(p, forKey: .payload)
        case .reviewReverted(let p): try c.encode(p, forKey: .payload)
        case .trackFavoriteToggled(let p): try c.encode(p, forKey: .payload)
        case .companionLogged(let p): try c.encode(p, forKey: .payload)
        case .companionUpdated(let p): try c.encode(p, forKey: .payload)
        case .companionDeleted(let p): try c.encode(p, forKey: .payload)
        case .folderBound(let p): try c.encode(p, forKey: .payload)
        case .stageChanged(let p): try c.encode(p, forKey: .payload)
        case .seriesVisibilityChanged(let p): try c.encode(p, forKey: .payload)
        case .stageGoalUpdated(let p): try c.encode(p, forKey: .payload)
        case .baselineLogged(let p): try c.encode(p, forKey: .payload)
        case .baselineUpdated(let p): try c.encode(p, forKey: .payload)
        case .baselineDeleted(let p): try c.encode(p, forKey: .payload)
        }
    }
}

// MARK: - JSONL Codec

public enum EventCodecError: Error, Sendable, Equatable {
    case invalidUTF8
    case malformedLine(lineNumber: Int, underlying: String)
}

public enum EventJSONLCodec {
    public static func encodeLine(_ event: EventRecord) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(event)
        guard let str = String(data: data, encoding: .utf8) else {
            throw EventCodecError.invalidUTF8
        }
        return str
    }

    public static func encodeLines(_ events: [EventRecord]) throws -> String {
        try events.map { try encodeLine($0) }.joined(separator: "\n")
    }

    public static func decodeLine(_ line: String) throws -> EventRecord {
        guard let data = line.data(using: .utf8) else {
            throw EventCodecError.invalidUTF8
        }
        return try JSONDecoder().decode(EventRecord.self, from: data)
    }

    public static func decodeLines(_ jsonl: String, skipInvalidLines: Bool = false) throws -> [EventRecord] {
        var result: [EventRecord] = []
        let lines = jsonl.split(whereSeparator: \.isNewline)
        for (idx, rawLine) in lines.enumerated() {
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }
            do {
                let record = try decodeLine(trimmed)
                result.append(record)
            } catch {
                if !skipInvalidLines {
                    throw EventCodecError.malformedLine(lineNumber: idx + 1, underlying: String(describing: error))
                }
            }
        }
        return result
    }
}
