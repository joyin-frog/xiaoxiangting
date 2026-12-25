import Foundation

/// Event Sourcing store managing the append-only `events` table and all 9 local projection tables:
/// `tracks`, `review_schedules`, `companion_logs`, `folder_bindings`, `series_preferences`,
/// `stage_goals`, `daily_stats`, `offline_cache_entries`, `custom_series_history`, `app_settings`.
public final class EventStore: @unchecked Sendable {
    public let database: SQLiteDatabase

    public init(database: SQLiteDatabase) throws {
        self.database = database
        try createSchema()
    }

    public convenience init(path: String) throws {
        let db = try SQLiteDatabase(path: path)
        try self.init(database: db)
    }

    public static func inMemory() throws -> EventStore {
        let db = try SQLiteDatabase.inMemory()
        return try EventStore(database: db)
    }

    // MARK: - Schema Definition

    private func createSchema() throws {
        let ddl = """
        CREATE TABLE IF NOT EXISTS events (
            event_id TEXT PRIMARY KEY,
            schema_version TEXT NOT NULL DEFAULT '1.0.0',
            profile_id TEXT NOT NULL DEFAULT 'default',
            device_id TEXT NOT NULL,
            event_type TEXT NOT NULL,
            logical_date TEXT NOT NULL,
            payload_json TEXT NOT NULL,
            created_at INTEGER NOT NULL,
            synced_at INTEGER NULL
        );
        CREATE INDEX IF NOT EXISTS idx_events_profile_date ON events(profile_id, logical_date);
        CREATE INDEX IF NOT EXISTS idx_events_order ON events(created_at, event_id);
        CREATE INDEX IF NOT EXISTS idx_events_synced ON events(synced_at);

        CREATE TABLE IF NOT EXISTS tracks (
            id TEXT PRIMARY KEY,
            relative_path TEXT NOT NULL,
            file_fingerprint TEXT NOT NULL,
            file_size_bytes INTEGER NOT NULL DEFAULT 0,
            display_title TEXT NOT NULL,
            stage_id TEXT NOT NULL,
            series_id TEXT NOT NULL,
            category_key TEXT NOT NULL,
            sub_level TEXT NULL,
            duration_sec INTEGER NOT NULL DEFAULT 0,
            is_favorite INTEGER NOT NULL DEFAULT 0,
            is_read INTEGER NOT NULL DEFAULT 0,
            is_missing INTEGER NOT NULL DEFAULT 0,
            cached_local_path TEXT NULL,
            source_kind TEXT NOT NULL DEFAULT 'webdav',
            local_library_path TEXT NULL,
            remote_file_id TEXT NULL,
            updated_at INTEGER NOT NULL,
            UNIQUE(source_kind, relative_path)
        );
        CREATE INDEX IF NOT EXISTS idx_tracks_stage_series ON tracks(stage_id, series_id);
        CREATE INDEX IF NOT EXISTS idx_tracks_fingerprint ON tracks(file_fingerprint);

        CREATE TABLE IF NOT EXISTS review_schedules (
            track_id TEXT NOT NULL,
            profile_id TEXT NOT NULL DEFAULT 'default',
            step_index INTEGER NOT NULL,
            next_due_date TEXT NOT NULL,
            last_completed_date TEXT NULL,
            last_review_event_id TEXT NULL,
            updated_at INTEGER NOT NULL,
            PRIMARY KEY (profile_id, track_id)
        );
        CREATE INDEX IF NOT EXISTS idx_review_due ON review_schedules(profile_id, next_due_date);

        CREATE TABLE IF NOT EXISTS companion_logs (
            event_id TEXT PRIMARY KEY,
            profile_id TEXT NOT NULL DEFAULT 'default',
            logical_date TEXT NOT NULL,
            stage_id TEXT NOT NULL,
            series_id TEXT NULL,
            category_key TEXT NOT NULL,
            duration_min INTEGER NOT NULL,
            is_custom INTEGER NOT NULL DEFAULT 0,
            title TEXT NOT NULL,
            linked_track_ids_json TEXT NOT NULL DEFAULT '[]',
            enqueue_d1 INTEGER NOT NULL DEFAULT 0,
            is_deleted INTEGER NOT NULL DEFAULT 0,
            updated_at INTEGER NOT NULL
        );
        CREATE INDEX IF NOT EXISTS idx_companion_profile_date ON companion_logs(profile_id, logical_date);

        CREATE TABLE IF NOT EXISTS audio_listening_logs (
            event_id TEXT PRIMARY KEY,
            profile_id TEXT NOT NULL DEFAULT 'default',
            logical_date TEXT NOT NULL,
            track_id TEXT NOT NULL,
            stage_id TEXT NOT NULL,
            series_id TEXT NOT NULL,
            effective_sec INTEGER NOT NULL,
            source_type TEXT NOT NULL,
            device_mode TEXT NOT NULL DEFAULT 'local',
            is_deleted INTEGER NOT NULL DEFAULT 0,
            created_at INTEGER NOT NULL
        );
        CREATE INDEX IF NOT EXISTS idx_audio_logs_profile_date ON audio_listening_logs(profile_id, logical_date);
        CREATE INDEX IF NOT EXISTS idx_audio_logs_profile_active ON audio_listening_logs(profile_id, is_deleted);

        CREATE TABLE IF NOT EXISTS baseline_logs (
            event_id TEXT PRIMARY KEY,
            profile_id TEXT NOT NULL DEFAULT 'default',
            batch_id TEXT NOT NULL,
            source TEXT NOT NULL DEFAULT 'manual',
            stage_id TEXT NOT NULL,
            series_id TEXT NULL,
            category_key TEXT NOT NULL,
            duration_min INTEGER NOT NULL,
            title TEXT NOT NULL,
            external_fingerprint TEXT NULL,
            is_deleted INTEGER NOT NULL DEFAULT 0,
            created_at INTEGER NOT NULL,
            updated_at INTEGER NOT NULL
        );
        CREATE INDEX IF NOT EXISTS idx_baseline_profile_active ON baseline_logs(profile_id, is_deleted);
        CREATE INDEX IF NOT EXISTS idx_baseline_batch ON baseline_logs(batch_id);

        CREATE TABLE IF NOT EXISTS folder_bindings (
            folder_path TEXT PRIMARY KEY,
            stage_id TEXT NOT NULL,
            series_id TEXT NOT NULL,
            category_key TEXT NOT NULL,
            updated_at INTEGER NOT NULL
        );

        CREATE TABLE IF NOT EXISTS series_preferences (
            series_id TEXT PRIMARY KEY,
            hidden INTEGER NOT NULL DEFAULT 0,
            group_by_folder INTEGER NOT NULL DEFAULT 0,
            updated_at INTEGER NOT NULL
        );

        CREATE TABLE IF NOT EXISTS stage_goals (
            stage_id TEXT PRIMARY KEY,
            target_hours_min INTEGER NOT NULL,
            updated_at INTEGER NOT NULL
        );

        CREATE TABLE IF NOT EXISTS daily_stats (
            logical_date TEXT NOT NULL,
            profile_id TEXT NOT NULL DEFAULT 'default',
            audio_sec INTEGER NOT NULL DEFAULT 0,
            manual_min INTEGER NOT NULL DEFAULT 0,
            qualified INTEGER NOT NULL DEFAULT 0,
            PRIMARY KEY (logical_date, profile_id)
        );

        CREATE TABLE IF NOT EXISTS offline_cache_entries (
            track_id TEXT PRIMARY KEY,
            local_filename TEXT NOT NULL,
            size_bytes INTEGER NOT NULL,
            pin_level TEXT NOT NULL DEFAULT 'auto',
            last_accessed_at INTEGER NOT NULL,
            created_at INTEGER NOT NULL
        );

        CREATE TABLE IF NOT EXISTS custom_series_history (
            id TEXT PRIMARY KEY,
            title TEXT NOT NULL,
            category_key TEXT NOT NULL,
            stage_id TEXT NOT NULL,
            total_minutes INTEGER NOT NULL DEFAULT 0,
            last_used_at INTEGER NOT NULL
        );

        CREATE TABLE IF NOT EXISTS app_settings (
            key TEXT PRIMARY KEY,
            value TEXT NOT NULL
        );

        CREATE INDEX IF NOT EXISTS idx_events_device_date
            ON events(device_id, logical_date);
        """
        try database.executeScript(ddl)
        try migrateTracksSchemaIfNeeded()
        try migrateToSchemaV2IfNeeded()
        try backfillAudioListeningLogsIfNeeded()
    }

    private func migrateToSchemaV2IfNeeded() throws {
        let version = try database.query("PRAGMA user_version;").first?.int("user_version") ?? 0
        guard version < 2 else { return }

        try database.inTransaction {
            // 1. Rebuild `tracks` if legacy single-column UNIQUE(relative_path) is present
            if let tracksSQL = try database.query(
                "SELECT sql FROM sqlite_master WHERE type = 'table' AND name = 'tracks';"
            ).first?.optionalString("sql"),
               !tracksSQL.contains("UNIQUE(source_kind, relative_path)") {
                try database.executeScript(
                    """
                    CREATE TABLE tracks_v2 (
                        id TEXT PRIMARY KEY,
                        relative_path TEXT NOT NULL,
                        file_fingerprint TEXT NOT NULL,
                        file_size_bytes INTEGER NOT NULL DEFAULT 0,
                        display_title TEXT NOT NULL,
                        stage_id TEXT NOT NULL,
                        series_id TEXT NOT NULL,
                        category_key TEXT NOT NULL,
                        sub_level TEXT NULL,
                        duration_sec INTEGER NOT NULL DEFAULT 0,
                        is_favorite INTEGER NOT NULL DEFAULT 0,
                        is_read INTEGER NOT NULL DEFAULT 0,
                        is_missing INTEGER NOT NULL DEFAULT 0,
                        cached_local_path TEXT NULL,
                        source_kind TEXT NOT NULL DEFAULT 'webdav',
                        local_library_path TEXT NULL,
                        remote_file_id TEXT NULL,
                        updated_at INTEGER NOT NULL,
                        UNIQUE(source_kind, relative_path)
                    );
                    INSERT INTO tracks_v2 (
                        id, relative_path, file_fingerprint, file_size_bytes, display_title,
                        stage_id, series_id, category_key, sub_level, duration_sec,
                        is_favorite, is_read, is_missing, cached_local_path,
                        source_kind, local_library_path, remote_file_id, updated_at
                    )
                    SELECT
                        id, relative_path, file_fingerprint, file_size_bytes, display_title,
                        stage_id, series_id, category_key, sub_level, duration_sec,
                        is_favorite, is_read, is_missing, cached_local_path,
                        source_kind, local_library_path, remote_file_id, updated_at
                    FROM tracks;
                    DROP TABLE tracks;
                    ALTER TABLE tracks_v2 RENAME TO tracks;
                    CREATE INDEX IF NOT EXISTS idx_tracks_stage_series ON tracks(stage_id, series_id);
                    CREATE INDEX IF NOT EXISTS idx_tracks_fingerprint ON tracks(file_fingerprint);
                    """
                )
            }

            // 2. Rebuild `review_schedules` if legacy single-column PRIMARY KEY(track_id) is present
            if let rsSQL = try database.query(
                "SELECT sql FROM sqlite_master WHERE type = 'table' AND name = 'review_schedules';"
            ).first?.optionalString("sql"),
               !rsSQL.contains("PRIMARY KEY (profile_id, track_id)") {
                try database.executeScript(
                    """
                    CREATE TABLE review_schedules_v2 (
                        track_id TEXT NOT NULL,
                        profile_id TEXT NOT NULL DEFAULT 'default',
                        step_index INTEGER NOT NULL,
                        next_due_date TEXT NOT NULL,
                        last_completed_date TEXT NULL,
                        last_review_event_id TEXT NULL,
                        updated_at INTEGER NOT NULL,
                        PRIMARY KEY (profile_id, track_id)
                    );
                    INSERT INTO review_schedules_v2 (
                        track_id, profile_id, step_index, next_due_date,
                        last_completed_date, last_review_event_id, updated_at
                    )
                    SELECT
                        track_id, profile_id, step_index, next_due_date,
                        last_completed_date, last_review_event_id, updated_at
                    FROM review_schedules;
                    DROP TABLE review_schedules;
                    ALTER TABLE review_schedules_v2 RENAME TO review_schedules;
                    CREATE INDEX IF NOT EXISTS idx_review_due ON review_schedules(profile_id, next_due_date);
                    """
                )
            }

            try database.execute("PRAGMA user_version = 2;")
        }
    }

    private func backfillAudioListeningLogsIfNeeded() throws {
        let logCount = try database.query("SELECT COUNT(*) AS cnt FROM audio_listening_logs;").first?.int("cnt") ?? 0
        guard logCount == 0 else { return }
        let eventCount = try database.query(
            "SELECT COUNT(*) AS cnt FROM events WHERE event_type = ?;",
            bindings: [.text(EventType.trackListened.rawValue)]
        ).first?.int("cnt") ?? 0
        guard eventCount > 0 else { return }

        try database.inTransaction {
            let rows = try database.query(
                "SELECT * FROM events WHERE event_type IN (?, ?) ORDER BY created_at ASC, event_id ASC;",
                bindings: [
                    .text(EventType.trackListened.rawValue),
                    .text(EventType.trackListenedDeleted.rawValue)
                ]
            )
            for row in rows {
                let event = try decodeEventRow(row)
                switch event.payload {
                case .trackListened(let p):
                    try insertAudioListeningLog(event: event, payload: p)
                case .trackListenedDeleted(let p):
                    for targetId in p.targetEventIds {
                        try database.execute(
                            "UPDATE audio_listening_logs SET is_deleted = 1 WHERE event_id = ?;",
                            bindings: [.text(targetId)]
                        )
                    }
                default:
                    break
                }
            }
        }
    }

    private func migrateTracksSchemaIfNeeded() throws {
        let cols = Set(try database.query("PRAGMA table_info(tracks);").map { $0.string("name") })
        var addedSourceKind = false
        if !cols.contains("source_kind") {
            try database.execute("ALTER TABLE tracks ADD COLUMN source_kind TEXT NOT NULL DEFAULT 'webdav';")
            addedSourceKind = true
        }
        if !cols.contains("local_library_path") {
            try database.execute("ALTER TABLE tracks ADD COLUMN local_library_path TEXT NULL;")
        }
        if !cols.contains("remote_file_id") {
            try database.execute("ALTER TABLE tracks ADD COLUMN remote_file_id TEXT NULL;")
        }
        if addedSourceKind {
            // Reclassify legacy seeded demo tracks so upgraded installs don't display them as WebDAV cloud tracks
            try database.execute(
                """
                UPDATE tracks SET source_kind = 'demo'
                WHERE id IN ('w1-01','w1-02','w1-03','w1-04','g1-01','g1-02','g1-03','bd-01','bd-02','sh-01','sh-02','sh-03','rz-01','rz-02','mz-01');
                """
            )
        }
    }

    // MARK: - Append & Multi-Device Merge

    /// Appends a single event to the log and incrementally updates local projections.
    /// Returns `true` if inserted, `false` if duplicate `event_id`.
    @discardableResult
    public func appendEvent(_ event: EventRecord, syncedAt: Int64? = nil) throws -> Bool {
        try database.inTransaction {
            let latestRows = try database.query(
                "SELECT created_at, event_id FROM events ORDER BY created_at DESC, event_id DESC LIMIT 1;"
            )
            let isOutOfOrder: Bool
            if let latest = latestRows.first {
                let lastCreated = latest.int64("created_at")
                let lastId = latest.string("event_id")
                isOutOfOrder = (event.createdAt < lastCreated) || (event.createdAt == lastCreated && event.eventId < lastId)
            } else {
                isOutOfOrder = false
            }

            let inserted = try insertEventRow(event, syncedAt: syncedAt)
            guard inserted else { return false }

            if isOutOfOrder {
                try rebuildProjectionsInCurrentTransaction()
            } else {
                try applyEventToProjections(event)
            }
            return true
        }
    }

    /// Merges events from one or more devices, deduplicating by `event_id` and rebuilding projections deterministically.
    /// Returns the number of newly inserted unique events.
    @discardableResult
    public func mergeEvents(_ incoming: [EventRecord], markSyncedAt: Int64? = nil) throws -> Int {
        guard !incoming.isEmpty else { return 0 }
        return try database.inTransaction {
            var newlyInserted = 0
            for event in incoming {
                if try insertEventRow(event, syncedAt: markSyncedAt) {
                    newlyInserted += 1
                }
            }
            if newlyInserted > 0 {
                try rebuildProjectionsInCurrentTransaction()
            }
            return newlyInserted
        }
    }

    /// Parses a JSONL payload (e.g., downloaded from WebDAV) and merges events idempotently by `event_id`.
    @discardableResult
    public func mergeJSONL(_ jsonl: String, markSyncedAt: Int64? = nil, skipInvalidLines: Bool = false) throws -> Int {
        let records = try EventJSONLCodec.decodeLines(jsonl, skipInvalidLines: skipInvalidLines)
        return try mergeEvents(records, markSyncedAt: markSyncedAt)
    }

    /// Idempotently rebuilds all event-derived local projection tables from the `events` table in chronological order.
    public func rebuildProjectionsFromEvents() throws {
        try database.inTransaction {
            try rebuildProjectionsInCurrentTransaction()
        }
    }

    // MARK: - Event Queries & Sync Bookkeeping

    public func allEvents(profileId: String? = nil) throws -> [EventRecord] {
        let rows: [SQLiteRow]
        if let profileId {
            rows = try database.query(
                "SELECT * FROM events WHERE profile_id = ? ORDER BY created_at ASC, event_id ASC;",
                bindings: [.text(profileId)]
            )
        } else {
            rows = try database.query(
                "SELECT * FROM events ORDER BY created_at ASC, event_id ASC;"
            )
        }
        return try rows.map(decodeEventRow)
    }

    public func event(id: String) throws -> EventRecord? {
        let rows = try database.query("SELECT * FROM events WHERE event_id = ? LIMIT 1;", bindings: [.text(id)])
        return try rows.first.map(decodeEventRow)
    }

    public func unsyncedEvents(deviceId: String? = nil) throws -> [EventRecord] {
        let rows: [SQLiteRow]
        if let deviceId {
            rows = try database.query(
                "SELECT * FROM events WHERE synced_at IS NULL AND device_id = ? ORDER BY created_at ASC, event_id ASC;",
                bindings: [.text(deviceId)]
            )
        } else {
            rows = try database.query(
                "SELECT * FROM events WHERE synced_at IS NULL ORDER BY created_at ASC, event_id ASC;"
            )
        }
        return try rows.map(decodeEventRow)
    }

    public func eventsForDeviceMonth(deviceId: String, yearMonth: String) throws -> [EventRecord] {
        let rows = try database.query(
            "SELECT * FROM events WHERE device_id = ? AND substr(logical_date, 1, 7) = ? ORDER BY created_at ASC, event_id ASC;",
            bindings: [.text(deviceId), .text(yearMonth)]
        )
        return try rows.map(decodeEventRow)
    }

    public func markEventsSynced(_ eventIds: [String], syncedAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000)) throws {
        guard !eventIds.isEmpty else { return }
        try database.inTransaction {
            for eid in eventIds {
                try database.execute(
                    "UPDATE events SET synced_at = ? WHERE event_id = ?;",
                    bindings: [.integer(syncedAt), .text(eid)]
                )
            }
        }
    }

    // MARK: - Tracks CRUD

    public func upsertTracks(_ tracks: [TrackRecord]) throws {
        guard !tracks.isEmpty else { return }
        try database.inTransaction {
            for t in tracks {
                try database.execute(
                    """
                    INSERT INTO tracks (
                        id, relative_path, file_fingerprint, file_size_bytes, display_title,
                        stage_id, series_id, category_key, sub_level, duration_sec,
                        is_favorite, is_read, is_missing, cached_local_path,
                        source_kind, local_library_path, remote_file_id, updated_at
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    ON CONFLICT(id) DO UPDATE SET
                        relative_path = excluded.relative_path,
                        file_fingerprint = excluded.file_fingerprint,
                        file_size_bytes = excluded.file_size_bytes,
                        display_title = excluded.display_title,
                        stage_id = excluded.stage_id,
                        series_id = excluded.series_id,
                        category_key = excluded.category_key,
                        sub_level = excluded.sub_level,
                        duration_sec = CASE WHEN excluded.duration_sec > 0 THEN excluded.duration_sec ELSE tracks.duration_sec END,
                        is_favorite = excluded.is_favorite,
                        is_read = excluded.is_read,
                        is_missing = excluded.is_missing,
                        cached_local_path = COALESCE(excluded.cached_local_path, tracks.cached_local_path),
                        source_kind = excluded.source_kind,
                        local_library_path = COALESCE(excluded.local_library_path, tracks.local_library_path),
                        remote_file_id = COALESCE(excluded.remote_file_id, tracks.remote_file_id),
                        updated_at = excluded.updated_at;
                    """,
                    bindings: [
                        .text(t.id),
                        .text(t.relativePath),
                        .text(t.fileFingerprint),
                        .integer(t.fileSizeBytes),
                        .text(t.displayTitle),
                        .text(t.stageId),
                        .text(t.seriesId),
                        .text(t.categoryKey.rawValue),
                        .optionalText(t.subLevel),
                        .int(t.durationSec),
                        .bool(t.isFavorite),
                        .bool(t.isRead),
                        .bool(t.isMissing),
                        .optionalText(t.cachedLocalPath),
                        .text(t.sourceKind.rawValue),
                        .optionalText(t.localLibraryPath),
                        .optionalText(t.remoteFileId),
                        .integer(t.updatedAt)
                    ]
                )
            }
        }
    }

    public func deleteTracks(sourceKind: AudioSourceKind) throws {
        try database.execute(
            "DELETE FROM tracks WHERE source_kind = ?;",
            bindings: [.text(sourceKind.rawValue)]
        )
    }

    public func deleteTrack(id: String) throws {
        try database.execute(
            "DELETE FROM tracks WHERE id = ?;",
            bindings: [.text(id)]
        )
    }

    public func allTracks(includeMissing: Bool = false) throws -> [TrackRecord] {
        let sql = includeMissing
            ? "SELECT * FROM tracks ORDER BY relative_path ASC;"
            : "SELECT * FROM tracks WHERE is_missing = 0 ORDER BY relative_path ASC;"
        return try database.query(sql).map(decodeTrackRow)
    }

    public func track(id: String) throws -> TrackRecord? {
        let rows = try database.query("SELECT * FROM tracks WHERE id = ? LIMIT 1;", bindings: [.text(id)])
        return rows.first.map(decodeTrackRow)
    }

    public func tracks(seriesId: String, includeMissing: Bool = false) throws -> [TrackRecord] {
        let sql = includeMissing
            ? "SELECT * FROM tracks WHERE series_id = ? ORDER BY relative_path ASC;"
            : "SELECT * FROM tracks WHERE series_id = ? AND is_missing = 0 ORDER BY relative_path ASC;"
        return try database.query(sql, bindings: [.text(seriesId)]).map(decodeTrackRow)
    }

    public func tracks(stageId: String, includeMissing: Bool = false) throws -> [TrackRecord] {
        let sql = includeMissing
            ? "SELECT * FROM tracks WHERE stage_id = ? ORDER BY relative_path ASC;"
            : "SELECT * FROM tracks WHERE stage_id = ? AND is_missing = 0 ORDER BY relative_path ASC;"
        return try database.query(sql, bindings: [.text(stageId)]).map(decodeTrackRow)
    }

    public func favoriteTracks() throws -> [TrackRecord] {
        try database.query("SELECT * FROM tracks WHERE is_favorite = 1 AND is_missing = 0 ORDER BY updated_at DESC;")
            .map(decodeTrackRow)
    }

    public func updateTrackDuration(trackId: String, durationSec: Int) throws {
        try database.execute(
            "UPDATE tracks SET duration_sec = ? WHERE id = ?;",
            bindings: [.int(max(0, durationSec)), .text(trackId)]
        )
    }

    public func updateTrackCachedPath(trackId: String, cachedLocalPath: String?) throws {
        try database.execute(
            "UPDATE tracks SET cached_local_path = ? WHERE id = ?;",
            bindings: [.optionalText(cachedLocalPath), .text(trackId)]
        )
    }

    // MARK: - Review Schedules Queries

    public func allReviewSchedules(profileId: String = EventRecord.defaultProfileId) throws -> [ReviewSchedule] {
        let rows = try database.query(
            "SELECT * FROM review_schedules WHERE profile_id = ? ORDER BY next_due_date ASC, step_index ASC;",
            bindings: [.text(profileId)]
        )
        return rows.map(decodeReviewScheduleRow)
    }

    public func reviewSchedule(trackId: String, profileId: String = EventRecord.defaultProfileId) throws -> ReviewSchedule? {
        let rows = try database.query(
            "SELECT * FROM review_schedules WHERE track_id = ? AND profile_id = ? LIMIT 1;",
            bindings: [.text(trackId), .text(profileId)]
        )
        return rows.first.map(decodeReviewScheduleRow)
    }

    // MARK: - Companion Logs Queries

    public func companionLogs(
        profileId: String = EventRecord.defaultProfileId,
        logicalDate: String? = nil,
        includeDeleted: Bool = false
    ) throws -> [CompanionLogRecord] {
        var conditions = ["profile_id = ?"]
        var bindings: [SQLiteValue] = [.text(profileId)]
        if let logicalDate {
            conditions.append("logical_date = ?")
            bindings.append(.text(logicalDate))
        }
        if !includeDeleted {
            conditions.append("is_deleted = 0")
        }
        let sql = "SELECT * FROM companion_logs WHERE \(conditions.joined(separator: " AND ")) ORDER BY updated_at DESC, event_id DESC;"
        return try database.query(sql, bindings: bindings).map(decodeCompanionLogRow)
    }

    public func companionLog(eventId: String) throws -> CompanionLogRecord? {
        let rows = try database.query("SELECT * FROM companion_logs WHERE event_id = ? LIMIT 1;", bindings: [.text(eventId)])
        return rows.first.map(decodeCompanionLogRow)
    }

    // MARK: - Historical Baseline Logs Queries

    public func baselineLogs(
        profileId: String = EventRecord.defaultProfileId,
        includeDeleted: Bool = false
    ) throws -> [BaselineLogRecord] {
        var conditions = ["profile_id = ?"]
        let bindings: [SQLiteValue] = [.text(profileId)]
        if !includeDeleted {
            conditions.append("is_deleted = 0")
        }
        let sql = "SELECT * FROM baseline_logs WHERE \(conditions.joined(separator: " AND ")) ORDER BY created_at DESC, event_id DESC;"
        return try database.query(sql, bindings: bindings).map(decodeBaselineLogRow)
    }

    public func baselineLog(eventId: String) throws -> BaselineLogRecord? {
        let rows = try database.query("SELECT * FROM baseline_logs WHERE event_id = ? LIMIT 1;", bindings: [.text(eventId)])
        return rows.first.map(decodeBaselineLogRow)
    }

    public func baselineBatches(profileId: String = EventRecord.defaultProfileId) throws -> [BaselineBatchSummary] {
        let logs = try baselineLogs(profileId: profileId, includeDeleted: false)
        var grouped: [String: BaselineBatchSummary] = [:]
        var orderedIds: [String] = []
        for log in logs {
            if var existing = grouped[log.batchId] {
                existing.itemCount += 1
                existing.totalMinutes += log.durationMin
                existing.eventIds.append(log.eventId)
                if log.createdAt > existing.createdAt {
                    existing.createdAt = log.createdAt
                }
                grouped[log.batchId] = existing
            } else {
                orderedIds.append(log.batchId)
                grouped[log.batchId] = BaselineBatchSummary(
                    batchId: log.batchId,
                    source: log.source,
                    itemCount: 1,
                    totalMinutes: log.durationMin,
                    createdAt: log.createdAt,
                    eventIds: [log.eventId]
                )
            }
        }
        return orderedIds.compactMap { grouped[$0] }.sorted { $0.createdAt > $1.createdAt }
    }

    public func existingBaselineFingerprints(profileId: String = EventRecord.defaultProfileId) throws -> Set<String> {
        let rows = try database.query(
            "SELECT external_fingerprint FROM baseline_logs WHERE profile_id = ? AND is_deleted = 0 AND external_fingerprint IS NOT NULL;",
            bindings: [.text(profileId)]
        )
        return Set(rows.compactMap { $0.optionalString("external_fingerprint") })
    }

    // MARK: - Folder Bindings, Series Preferences, Stage Goals

    public func allFolderBindings() throws -> [FolderBinding] {
        try database.query("SELECT * FROM folder_bindings ORDER BY folder_path ASC;").map { row in
            FolderBinding(
                folderPath: row.string("folder_path"),
                stageId: row.string("stage_id"),
                seriesId: row.string("series_id"),
                categoryKey: CategoryKey(rawValue: row.string("category_key")) ?? .explore,
                updatedAt: row.int64("updated_at")
            )
        }
    }

    public func allSeriesPreferences() throws -> [SeriesPreference] {
        try database.query("SELECT * FROM series_preferences ORDER BY series_id ASC;").map { row in
            SeriesPreference(
                seriesId: row.string("series_id"),
                hidden: row.bool("hidden"),
                groupByFolder: row.bool("group_by_folder"),
                updatedAt: row.int64("updated_at")
            )
        }
    }

    public func hiddenSeriesIds() throws -> Set<String> {
        let rows = try database.query("SELECT series_id FROM series_preferences WHERE hidden = 1;")
        return Set(rows.map { $0.string("series_id") })
    }

    public func isSeriesGroupedByFolder(_ seriesId: String) throws -> Bool {
        let rows = try database.query(
            "SELECT group_by_folder FROM series_preferences WHERE series_id = ? LIMIT 1;",
            bindings: [.text(seriesId)]
        )
        return rows.first?.bool("group_by_folder") ?? false
    }

    public func setSeriesGroupByFolder(
        seriesId: String,
        groupByFolder: Bool,
        updatedAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) throws {
        try database.execute(
            """
            INSERT INTO series_preferences (series_id, hidden, group_by_folder, updated_at)
            VALUES (?, 0, ?, ?)
            ON CONFLICT(series_id) DO UPDATE SET
                group_by_folder = excluded.group_by_folder,
                updated_at = excluded.updated_at;
            """,
            bindings: [.text(seriesId), .bool(groupByFolder), .integer(updatedAt)]
        )
    }

    public func allStageGoals() throws -> [String: Int] {
        let rows = try database.query("SELECT stage_id, target_hours_min FROM stage_goals;")
        var result: [String: Int] = [:]
        for row in rows {
            result[row.string("stage_id")] = row.int("target_hours_min")
        }
        return result
    }

    public func stageGoal(stageId: String) throws -> Int? {
        let rows = try database.query(
            "SELECT target_hours_min FROM stage_goals WHERE stage_id = ? LIMIT 1;",
            bindings: [.text(stageId)]
        )
        return rows.first?.optionalInt("target_hours_min")
    }

    // MARK: - Daily Stats & Aggregated Time Statistics

    public func dailyStats(logicalDate: String, profileId: String = EventRecord.defaultProfileId) throws -> DailyStats? {
        let rows = try database.query(
            "SELECT * FROM daily_stats WHERE logical_date = ? AND profile_id = ? LIMIT 1;",
            bindings: [.text(logicalDate), .text(profileId)]
        )
        return rows.first.map(decodeDailyStatsRow)
    }

    public func allDailyStats(profileId: String = EventRecord.defaultProfileId) throws -> [DailyStats] {
        try database.query(
            "SELECT * FROM daily_stats WHERE profile_id = ? ORDER BY logical_date ASC;",
            bindings: [.text(profileId)]
        ).map(decodeDailyStatsRow)
    }

    public func dailyStats(
        from startDate: String,
        to endDate: String,
        profileId: String = EventRecord.defaultProfileId
    ) throws -> [DailyStats] {
        try database.query(
            "SELECT * FROM daily_stats WHERE profile_id = ? AND logical_date >= ? AND logical_date <= ? ORDER BY logical_date ASC;",
            bindings: [.text(profileId), .text(startDate), .text(endDate)]
        ).map(decodeDailyStatsRow)
    }

    /// Returns active (non-deleted) audio listening summaries grouped per `(logicalDate, trackId, stageId, seriesId)`
    /// so 30-second incremental checkpoints appear as one clean deletable row per track per day.
    public func audioListeningSummaries(
        profileId: String = EventRecord.defaultProfileId,
        logicalDate: String? = nil
    ) throws -> [AudioListeningSummary] {
        var conditions = ["profile_id = ?", "is_deleted = 0"]
        var bindings: [SQLiteValue] = [.text(profileId)]
        if let logicalDate {
            conditions.append("logical_date = ?")
            bindings.append(.text(logicalDate))
        }
        let rows = try database.query(
            """
            SELECT event_id, profile_id, logical_date, track_id, stage_id, series_id, effective_sec, created_at
            FROM audio_listening_logs
            WHERE \(conditions.joined(separator: " AND "))
            ORDER BY created_at DESC, event_id DESC;
            """,
            bindings: bindings
        )

        var grouped: [String: AudioListeningSummary] = [:]
        var orderedKeys: [String] = []
        for row in rows {
            let lDate = row.string("logical_date")
            let trackId = row.string("track_id")
            let stageId = row.string("stage_id")
            let seriesId = row.string("series_id")
            let eventId = row.string("event_id")
            let sec = row.int("effective_sec")
            let createdAt = row.int64("created_at")
            let key = "\(lDate)|\(trackId)|\(stageId)|\(seriesId)"

            if var existing = grouped[key] {
                existing.totalEffectiveSec += sec
                existing.eventIds.append(eventId)
                if createdAt > existing.latestCreatedAt {
                    existing.latestCreatedAt = createdAt
                }
                grouped[key] = existing
            } else {
                orderedKeys.append(key)
                grouped[key] = AudioListeningSummary(
                    profileId: row.string("profile_id"),
                    logicalDate: lDate,
                    trackId: trackId,
                    stageId: stageId,
                    seriesId: seriesId,
                    totalEffectiveSec: sec,
                    eventIds: [eventId],
                    latestCreatedAt: createdAt
                )
            }
        }
        return orderedKeys.compactMap { grouped[$0] }.filter { $0.totalEffectiveSec > 0 }
    }

    /// Computes total accumulated seconds per stage from active `audio_listening_logs`, `companion_logs`, and `baseline_logs`.
    /// Deleted/missing tracks still retain 100% of their historical duration unless explicitly deleted via `track_listened_deleted`.
    public func allStageAccumulatedSeconds(profileId: String = EventRecord.defaultProfileId) throws -> [String: Int] {
        var totals: [String: Int] = [:]

        let listenedRows = try database.query(
            "SELECT stage_id, SUM(effective_sec) AS total_sec FROM audio_listening_logs WHERE profile_id = ? AND is_deleted = 0 GROUP BY stage_id;",
            bindings: [.text(profileId)]
        )
        for row in listenedRows {
            let sid = row.string("stage_id")
            totals[sid, default: 0] += row.int("total_sec")
        }

        let companionRows = try database.query(
            "SELECT stage_id, SUM(duration_min) AS total_min FROM companion_logs WHERE profile_id = ? AND is_deleted = 0 GROUP BY stage_id;",
            bindings: [.text(profileId)]
        )
        for row in companionRows {
            let sid = row.string("stage_id")
            totals[sid, default: 0] += row.int("total_min") * 60
        }

        let baselineRows = try database.query(
            "SELECT stage_id, SUM(duration_min) AS total_min FROM baseline_logs WHERE profile_id = ? AND is_deleted = 0 GROUP BY stage_id;",
            bindings: [.text(profileId)]
        )
        for row in baselineRows {
            let sid = row.string("stage_id")
            totals[sid, default: 0] += row.int("total_min") * 60
        }

        return totals
    }

    public func stageAccumulatedSeconds(stageId: String, profileId: String = EventRecord.defaultProfileId) throws -> Int {
        let audioRows = try database.query(
            "SELECT COALESCE(SUM(effective_sec), 0) AS total_sec FROM audio_listening_logs WHERE profile_id = ? AND stage_id = ? AND is_deleted = 0;",
            bindings: [.text(profileId), .text(stageId)]
        )
        let companionRows = try database.query(
            "SELECT COALESCE(SUM(duration_min), 0) AS total_min FROM companion_logs WHERE profile_id = ? AND stage_id = ? AND is_deleted = 0;",
            bindings: [.text(profileId), .text(stageId)]
        )
        let baselineRows = try database.query(
            "SELECT COALESCE(SUM(duration_min), 0) AS total_min FROM baseline_logs WHERE profile_id = ? AND stage_id = ? AND is_deleted = 0;",
            bindings: [.text(profileId), .text(stageId)]
        )
        let audioSec = audioRows.first?.int("total_sec") ?? 0
        let manualSec = (companionRows.first?.int("total_min") ?? 0) * 60
        let baselineSec = (baselineRows.first?.int("total_min") ?? 0) * 60
        return audioSec + manualSec + baselineSec
    }

    /// Computes total accumulated seconds per series in an optional `[startDate, endDate]` logical date range.
    /// Historical baseline carry-overs are included only for unbounded (`.all`) queries.
    public func seriesAccumulatedSeconds(
        profileId: String = EventRecord.defaultProfileId,
        from startDate: String? = nil,
        to endDate: String? = nil
    ) throws -> [String: Int] {
        var totals: [String: Int] = [:]

        var audioConditions = ["profile_id = ?", "is_deleted = 0"]
        var audioBindings: [SQLiteValue] = [.text(profileId)]
        if let startDate {
            audioConditions.append("logical_date >= ?")
            audioBindings.append(.text(startDate))
        }
        if let endDate {
            audioConditions.append("logical_date <= ?")
            audioBindings.append(.text(endDate))
        }
        let listenedRows = try database.query(
            "SELECT series_id, SUM(effective_sec) AS total_sec FROM audio_listening_logs WHERE \(audioConditions.joined(separator: " AND ")) GROUP BY series_id;",
            bindings: audioBindings
        )
        for row in listenedRows {
            let sid = row.string("series_id")
            totals[sid, default: 0] += row.int("total_sec")
        }

        var compConditions = ["profile_id = ?", "is_deleted = 0", "series_id IS NOT NULL"]
        var compBindings: [SQLiteValue] = [.text(profileId)]
        if let startDate {
            compConditions.append("logical_date >= ?")
            compBindings.append(.text(startDate))
        }
        if let endDate {
            compConditions.append("logical_date <= ?")
            compBindings.append(.text(endDate))
        }
        let compRows = try database.query(
            "SELECT series_id, SUM(duration_min) AS total_min FROM companion_logs WHERE \(compConditions.joined(separator: " AND ")) GROUP BY series_id;",
            bindings: compBindings
        )
        for row in compRows {
            if let sid = row.optionalString("series_id") {
                totals[sid, default: 0] += row.int("total_min") * 60
            }
        }

        if startDate == nil && endDate == nil {
            let baseRows = try database.query(
                "SELECT series_id, SUM(duration_min) AS total_min FROM baseline_logs WHERE profile_id = ? AND is_deleted = 0 AND series_id IS NOT NULL GROUP BY series_id;",
                bindings: [.text(profileId)]
            )
            for row in baseRows {
                if let sid = row.optionalString("series_id") {
                    totals[sid, default: 0] += row.int("total_min") * 60
                }
            }
        }

        return totals
    }

    // MARK: - Offline Cache Entries CRUD

    public func upsertCacheEntry(_ entry: OfflineCacheEntry) throws {
        try database.inTransaction {
            try database.execute(
                """
                INSERT INTO offline_cache_entries (
                    track_id, local_filename, size_bytes, pin_level, last_accessed_at, created_at
                ) VALUES (?, ?, ?, ?, ?, ?)
                ON CONFLICT(track_id) DO UPDATE SET
                    local_filename = excluded.local_filename,
                    size_bytes = excluded.size_bytes,
                    pin_level = excluded.pin_level,
                    last_accessed_at = excluded.last_accessed_at;
                """,
                bindings: [
                    .text(entry.trackId),
                    .text(entry.localFilename),
                    .integer(entry.sizeBytes),
                    .text(entry.pinLevel.rawValue),
                    .integer(entry.lastAccessedAt),
                    .integer(entry.createdAt)
                ]
            )
            try database.execute(
                "UPDATE tracks SET cached_local_path = ? WHERE id = ?;",
                bindings: [.text(entry.localFilename), .text(entry.trackId)]
            )
        }
    }

    public func deleteCacheEntry(trackId: String) throws {
        try database.inTransaction {
            try database.execute("DELETE FROM offline_cache_entries WHERE track_id = ?;", bindings: [.text(trackId)])
            try database.execute("UPDATE tracks SET cached_local_path = NULL WHERE id = ?;", bindings: [.text(trackId)])
        }
    }

    public func deleteAllCacheEntries() throws {
        try database.inTransaction {
            try database.execute("DELETE FROM offline_cache_entries;")
            try database.execute("UPDATE tracks SET cached_local_path = NULL;")
        }
    }

    public func cacheEntry(trackId: String) throws -> OfflineCacheEntry? {
        let rows = try database.query(
            "SELECT * FROM offline_cache_entries WHERE track_id = ? LIMIT 1;",
            bindings: [.text(trackId)]
        )
        return rows.first.map(decodeCacheEntryRow)
    }

    public func allCacheEntries() throws -> [OfflineCacheEntry] {
        try database.query("SELECT * FROM offline_cache_entries ORDER BY last_accessed_at ASC;")
            .map(decodeCacheEntryRow)
    }

    public func touchCacheEntry(
        trackId: String,
        accessedAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) throws {
        try database.execute(
            "UPDATE offline_cache_entries SET last_accessed_at = ? WHERE track_id = ?;",
            bindings: [.integer(accessedAt), .text(trackId)]
        )
    }

    public func updateCachePinLevel(trackId: String, pinLevel: CachePinLevel) throws {
        try database.execute(
            "UPDATE offline_cache_entries SET pin_level = ? WHERE track_id = ?;",
            bindings: [.text(pinLevel.rawValue), .text(trackId)]
        )
    }

    // MARK: - Custom Series History

    public func allCustomSeriesHistory() throws -> [CustomSeriesHistory] {
        try database.query("SELECT * FROM custom_series_history ORDER BY last_used_at DESC;").map { row in
            CustomSeriesHistory(
                id: row.string("id"),
                title: row.string("title"),
                categoryKey: CategoryKey(rawValue: row.string("category_key")) ?? .storybook,
                stageId: row.string("stage_id"),
                totalMinutes: row.int("total_minutes"),
                lastUsedAt: row.int64("last_used_at")
            )
        }
    }

    // MARK: - App Settings

    public func loadSettings() throws -> AppSettings {
        let rows = try database.query("SELECT key, value FROM app_settings;")
        var map: [String: String] = [:]
        for row in rows {
            map[row.string("key")] = row.string("value")
        }

        if let json = map["app_settings_json"], let data = json.data(using: .utf8),
           var decoded = try? JSONDecoder().decode(AppSettings.self, from: data) {
            if let stageOverride = map["active_stage_id"] {
                decoded.activeStageId = stageOverride
            }
            return decoded
        }

        var defaults = AppSettings()
        if let stageOverride = map["active_stage_id"] {
            defaults.activeStageId = stageOverride
        }
        return defaults
    }

    public func saveSettings(_ settings: AppSettings) throws {
        let data = try JSONEncoder().encode(settings)
        guard let json = String(data: data, encoding: .utf8) else {
            throw EventCodecError.invalidUTF8
        }
        try database.inTransaction {
            try database.execute(
                """
                INSERT INTO app_settings (key, value) VALUES ('app_settings_json', ?)
                ON CONFLICT(key) DO UPDATE SET value = excluded.value;
                """,
                bindings: [.text(json)]
            )
            try database.execute(
                """
                INSERT INTO app_settings (key, value) VALUES ('active_stage_id', ?)
                ON CONFLICT(key) DO UPDATE SET value = excluded.value;
                """,
                bindings: [.text(settings.activeStageId)]
            )
        }
    }

    public func appSettingValue(forKey key: String) throws -> String? {
        try database.query(
            "SELECT value FROM app_settings WHERE key = ? LIMIT 1;",
            bindings: [.text(key)]
        ).first?.optionalString("value")
    }

    public func setAppSettingValue(_ value: String?, forKey key: String) throws {
        if let value {
            try database.execute(
                """
                INSERT INTO app_settings (key, value) VALUES (?, ?)
                ON CONFLICT(key) DO UPDATE SET value = excluded.value;
                """,
                bindings: [.text(key), .text(value)]
            )
        } else {
            try database.execute(
                "DELETE FROM app_settings WHERE key = ?;",
                bindings: [.text(key)]
            )
        }
    }

    // MARK: - Private Projection Engine

    private func insertEventRow(_ event: EventRecord, syncedAt: Int64?) throws -> Bool {
        let payloadJSON = try event.payload.encodePayloadJSON()
        let changes = try database.execute(
            """
            INSERT OR IGNORE INTO events (
                event_id, schema_version, profile_id, device_id, event_type,
                logical_date, payload_json, created_at, synced_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?);
            """,
            bindings: [
                .text(event.eventId),
                .text(event.schemaVersion),
                .text(event.profileId),
                .text(event.deviceId),
                .text(event.payload.eventType.rawValue),
                .text(event.logicalDate),
                .text(payloadJSON),
                .integer(event.createdAt),
                .optionalInt64(syncedAt)
            ]
        )
        return changes > 0
    }

    private func rebuildProjectionsInCurrentTransaction() throws {
        // Preserve local-only series preference `group_by_folder`
        let groupedRows = try database.query("SELECT series_id, updated_at FROM series_preferences WHERE group_by_folder = 1;")
        let preservedGroupByFolder: [(String, Int64)] = groupedRows.map { ($0.string("series_id"), $0.int64("updated_at")) }

        try database.execute("DELETE FROM review_schedules;")
        try database.execute("DELETE FROM companion_logs;")
        try database.execute("DELETE FROM audio_listening_logs;")
        try database.execute("DELETE FROM baseline_logs;")
        try database.execute("DELETE FROM folder_bindings;")
        try database.execute("DELETE FROM series_preferences;")
        try database.execute("DELETE FROM stage_goals;")
        try database.execute("DELETE FROM daily_stats;")
        try database.execute("DELETE FROM custom_series_history;")
        try database.execute("UPDATE tracks SET is_read = 0, is_favorite = 0;")

        for (seriesId, updatedAt) in preservedGroupByFolder {
            try database.execute(
                "INSERT INTO series_preferences (series_id, hidden, group_by_folder, updated_at) VALUES (?, 0, 1, ?);",
                bindings: [.text(seriesId), .integer(updatedAt)]
            )
        }

        let rows = try database.query("SELECT * FROM events ORDER BY created_at ASC, event_id ASC;")
        for row in rows {
            let event = try decodeEventRow(row)
            try applyEventToProjections(event)
        }
    }

    private func insertAudioListeningLog(event: EventRecord, payload p: TrackListenedPayload) throws {
        try database.execute(
            """
            INSERT OR REPLACE INTO audio_listening_logs (
                event_id, profile_id, logical_date, track_id, stage_id, series_id,
                effective_sec, source_type, device_mode, is_deleted, created_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?);
            """,
            bindings: [
                .text(event.eventId),
                .text(event.profileId),
                .text(event.logicalDate),
                .text(p.trackId),
                .text(p.stageId),
                .text(p.seriesId),
                .int(p.effectiveSec),
                .text(p.sourceType.rawValue),
                .text(p.deviceMode.rawValue),
                .integer(event.createdAt)
            ]
        )
    }

    private func applyEventToProjections(_ event: EventRecord) throws {
        switch event.payload {
        case .trackListened(let p):
            try insertAudioListeningLog(event: event, payload: p)
            try adjustDailyStats(
                logicalDate: event.logicalDate,
                profileId: event.profileId,
                audioSecDelta: p.effectiveSec,
                manualMinDelta: 0
            )

        case .trackListenedDeleted(let p):
            for targetId in p.targetEventIds {
                let rows = try database.query(
                    "SELECT profile_id, logical_date, effective_sec FROM audio_listening_logs WHERE event_id = ? AND is_deleted = 0 LIMIT 1;",
                    bindings: [.text(targetId)]
                )
                guard let row = rows.first else { continue }
                let profileId = row.string("profile_id")
                let logicalDate = row.string("logical_date")
                let effectiveSec = row.int("effective_sec")

                try database.execute(
                    "UPDATE audio_listening_logs SET is_deleted = 1 WHERE event_id = ?;",
                    bindings: [.text(targetId)]
                )
                try adjustDailyStats(
                    logicalDate: logicalDate,
                    profileId: profileId,
                    audioSecDelta: -effectiveSec,
                    manualMinDelta: 0
                )
            }

        case .trackReadToggled(let p):
            try database.execute(
                "UPDATE tracks SET is_read = ?, updated_at = ? WHERE id = ?;",
                bindings: [.bool(p.isRead), .integer(event.createdAt), .text(p.trackId)]
            )
            if p.isRead {
                let existing = try reviewSchedule(trackId: p.trackId, profileId: event.profileId)
                if existing == nil {
                    let initial = EbbinghausEngine.initialSchedule(
                        trackId: p.trackId,
                        markedReadDate: event.logicalDate,
                        profileId: event.profileId,
                        updatedAt: event.createdAt
                    )
                    try upsertReviewSchedule(initial)
                }
            } else {
                try database.execute(
                    "DELETE FROM review_schedules WHERE track_id = ? AND profile_id = ?;",
                    bindings: [.text(p.trackId), .text(event.profileId)]
                )
            }

        case .reviewCompleted(let p):
            let schedule = ReviewSchedule(
                trackId: p.trackId,
                profileId: event.profileId,
                stepIndex: p.newStepIndex,
                nextDueDate: p.nextDueDate,
                lastCompletedDate: event.logicalDate,
                lastReviewEventId: event.eventId,
                updatedAt: event.createdAt
            )
            try upsertReviewSchedule(schedule)

        case .reviewReverted(let p):
            let existing = try reviewSchedule(trackId: p.trackId, profileId: event.profileId)
            let restored = EbbinghausEngine.applyRevert(
                to: existing,
                payload: p,
                profileId: event.profileId,
                updatedAt: event.createdAt
            )
            try upsertReviewSchedule(restored)

        case .trackFavoriteToggled(let p):
            try database.execute(
                "UPDATE tracks SET is_favorite = ?, updated_at = ? WHERE id = ?;",
                bindings: [.bool(p.isFavorite), .integer(event.createdAt), .text(p.trackId)]
            )

        case .companionLogged(let p):
            let linkedJSON = (try? String(data: JSONEncoder().encode(p.linkedTrackIds), encoding: .utf8)) ?? "[]"
            try database.execute(
                """
                INSERT OR REPLACE INTO companion_logs (
                    event_id, profile_id, logical_date, stage_id, series_id, category_key,
                    duration_min, is_custom, title, linked_track_ids_json, enqueue_d1,
                    is_deleted, updated_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?);
                """,
                bindings: [
                    .text(event.eventId),
                    .text(event.profileId),
                    .text(event.logicalDate),
                    .text(p.stageId),
                    .optionalText(p.seriesId),
                    .text(p.categoryKey.rawValue),
                    .int(p.durationMin),
                    .bool(p.isCustom),
                    .text(p.title),
                    .text(linkedJSON),
                    .bool(p.enqueueD1),
                    .integer(event.createdAt)
                ]
            )
            try adjustDailyStats(
                logicalDate: event.logicalDate,
                profileId: event.profileId,
                audioSecDelta: 0,
                manualMinDelta: p.durationMin
            )
            if p.isCustom {
                try adjustCustomSeriesHistory(
                    title: p.title,
                    categoryKey: p.categoryKey,
                    stageId: p.stageId,
                    minutesDelta: p.durationMin,
                    lastUsedAt: event.createdAt
                )
            }
            if p.enqueueD1 && !p.isCustom {
                for trackId in p.linkedTrackIds {
                    try database.execute(
                        "UPDATE tracks SET is_read = 1, updated_at = ? WHERE id = ?;",
                        bindings: [.integer(event.createdAt), .text(trackId)]
                    )
                    if try reviewSchedule(trackId: trackId, profileId: event.profileId) == nil {
                        let initial = EbbinghausEngine.initialSchedule(
                            trackId: trackId,
                            markedReadDate: event.logicalDate,
                            profileId: event.profileId,
                            updatedAt: event.createdAt
                        )
                        try upsertReviewSchedule(initial)
                    }
                }
            }

        case .companionUpdated(let p):
            guard let old = try companionLog(eventId: p.targetEventId), !old.isDeleted else {
                return
            }
            let linkedJSON = (try? String(data: JSONEncoder().encode(p.linkedTrackIds), encoding: .utf8)) ?? "[]"
            try database.execute(
                """
                UPDATE companion_logs SET
                    stage_id = ?, series_id = ?, category_key = ?, duration_min = ?,
                    is_custom = ?, title = ?, linked_track_ids_json = ?, enqueue_d1 = ?,
                    updated_at = ?
                WHERE event_id = ?;
                """,
                bindings: [
                    .text(p.stageId),
                    .optionalText(p.seriesId),
                    .text(p.categoryKey.rawValue),
                    .int(p.durationMin),
                    .bool(p.isCustom),
                    .text(p.title),
                    .text(linkedJSON),
                    .bool(p.enqueueD1),
                    .integer(event.createdAt),
                    .text(p.targetEventId)
                ]
            )
            let deltaMin = p.durationMin - old.durationMin
            if deltaMin != 0 {
                try adjustDailyStats(
                    logicalDate: old.logicalDate,
                    profileId: old.profileId,
                    audioSecDelta: 0,
                    manualMinDelta: deltaMin
                )
            }
            if old.isCustom {
                try adjustCustomSeriesHistory(
                    title: old.title,
                    categoryKey: old.categoryKey,
                    stageId: old.stageId,
                    minutesDelta: -old.durationMin,
                    lastUsedAt: event.createdAt
                )
            }
            if p.isCustom {
                try adjustCustomSeriesHistory(
                    title: p.title,
                    categoryKey: p.categoryKey,
                    stageId: p.stageId,
                    minutesDelta: p.durationMin,
                    lastUsedAt: event.createdAt
                )
            }
            let oldLinked = (old.enqueueD1 && !old.isCustom) ? Set(old.linkedTrackIds) : []
            let newLinked = (p.enqueueD1 && !p.isCustom) ? Set(p.linkedTrackIds) : []
            for addedTrackId in newLinked.subtracting(oldLinked).sorted() {
                try database.execute(
                    "UPDATE tracks SET is_read = 1, updated_at = ? WHERE id = ?;",
                    bindings: [.integer(event.createdAt), .text(addedTrackId)]
                )
                if try reviewSchedule(trackId: addedTrackId, profileId: old.profileId) == nil {
                    let initial = EbbinghausEngine.initialSchedule(
                        trackId: addedTrackId,
                        markedReadDate: old.logicalDate,
                        profileId: old.profileId,
                        updatedAt: event.createdAt
                    )
                    try upsertReviewSchedule(initial)
                }
            }
            let expectedInitialDue = LogicalClock.addDays(EbbinghausEngine.intervalsDays[0], to: old.logicalDate)
            for removedTrackId in oldLinked.subtracting(newLinked).sorted() {
                if let sched = try reviewSchedule(trackId: removedTrackId, profileId: old.profileId),
                   sched.stepIndex == 0,
                   sched.lastCompletedDate == nil,
                   sched.nextDueDate == expectedInitialDue {
                    try database.execute(
                        "DELETE FROM review_schedules WHERE track_id = ? AND profile_id = ?;",
                        bindings: [.text(removedTrackId), .text(old.profileId)]
                    )
                }
            }

        case .companionDeleted(let p):
            guard let old = try companionLog(eventId: p.targetEventId), !old.isDeleted else {
                return
            }
            try database.execute(
                "UPDATE companion_logs SET is_deleted = 1, updated_at = ? WHERE event_id = ?;",
                bindings: [.integer(event.createdAt), .text(p.targetEventId)]
            )
            try adjustDailyStats(
                logicalDate: old.logicalDate,
                profileId: old.profileId,
                audioSecDelta: 0,
                manualMinDelta: -old.durationMin
            )
            if old.isCustom {
                try adjustCustomSeriesHistory(
                    title: old.title,
                    categoryKey: old.categoryKey,
                    stageId: old.stageId,
                    minutesDelta: -old.durationMin,
                    lastUsedAt: event.createdAt
                )
            }

        case .folderBound(let p):
            let normFolder = NASMatcher.normalizePath(p.folderPath)
            try database.execute(
                """
                INSERT INTO folder_bindings (folder_path, stage_id, series_id, category_key, updated_at)
                VALUES (?, ?, ?, ?, ?)
                ON CONFLICT(folder_path) DO UPDATE SET
                    stage_id = excluded.stage_id,
                    series_id = excluded.series_id,
                    category_key = excluded.category_key,
                    updated_at = excluded.updated_at;
                """,
                bindings: [
                    .text(normFolder),
                    .text(p.stageId),
                    .text(p.seriesId),
                    .text(p.categoryKey.rawValue),
                    .integer(event.createdAt)
                ]
            )
            let prefix = normFolder == "/" ? "/" : "\(normFolder)/"
            try database.execute(
                """
                UPDATE tracks SET stage_id = ?, series_id = ?, category_key = ?, updated_at = ?
                WHERE substr(relative_path, 1, length(?)) = ?;
                """,
                bindings: [
                    .text(p.stageId),
                    .text(p.seriesId),
                    .text(p.categoryKey.rawValue),
                    .integer(event.createdAt),
                    .text(prefix),
                    .text(prefix)
                ]
            )

        case .stageChanged(let p):
            try database.execute(
                """
                INSERT INTO app_settings (key, value) VALUES ('active_stage_id', ?)
                ON CONFLICT(key) DO UPDATE SET value = excluded.value;
                """,
                bindings: [.text(p.stageId)]
            )

        case .seriesVisibilityChanged(let p):
            try database.execute(
                """
                INSERT INTO series_preferences (series_id, hidden, group_by_folder, updated_at)
                VALUES (?, ?, 0, ?)
                ON CONFLICT(series_id) DO UPDATE SET
                    hidden = excluded.hidden,
                    updated_at = excluded.updated_at;
                """,
                bindings: [.text(p.seriesId), .bool(p.hidden), .integer(event.createdAt)]
            )

        case .stageGoalUpdated(let p):
            try database.execute(
                """
                INSERT INTO stage_goals (stage_id, target_hours_min, updated_at)
                VALUES (?, ?, ?)
                ON CONFLICT(stage_id) DO UPDATE SET
                    target_hours_min = excluded.target_hours_min,
                    updated_at = excluded.updated_at;
                """,
                bindings: [.text(p.stageId), .int(p.targetHoursMin), .integer(event.createdAt)]
            )

        case .baselineLogged(let p):
            try database.execute(
                """
                INSERT OR REPLACE INTO baseline_logs (
                    event_id, profile_id, batch_id, source, stage_id, series_id,
                    category_key, duration_min, title, external_fingerprint,
                    is_deleted, created_at, updated_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?, ?);
                """,
                bindings: [
                    .text(event.eventId),
                    .text(event.profileId),
                    .text(p.batchId),
                    .text(p.source.rawValue),
                    .text(p.stageId),
                    .optionalText(p.seriesId),
                    .text(p.categoryKey.rawValue),
                    .int(p.durationMin),
                    .text(p.title),
                    .optionalText(p.externalFingerprint),
                    .integer(event.createdAt),
                    .integer(event.createdAt)
                ]
            )

        case .baselineUpdated(let p):
            try database.execute(
                """
                UPDATE baseline_logs SET
                    stage_id = ?, series_id = ?, category_key = ?, duration_min = ?,
                    title = ?, updated_at = ?
                WHERE event_id = ? AND is_deleted = 0;
                """,
                bindings: [
                    .text(p.stageId),
                    .optionalText(p.seriesId),
                    .text(p.categoryKey.rawValue),
                    .int(p.durationMin),
                    .text(p.title),
                    .integer(event.createdAt),
                    .text(p.targetEventId)
                ]
            )

        case .baselineDeleted(let p):
            for targetId in p.targetEventIds {
                try database.execute(
                    "UPDATE baseline_logs SET is_deleted = 1, updated_at = ? WHERE event_id = ?;",
                    bindings: [.integer(event.createdAt), .text(targetId)]
                )
            }
        }
    }

    private func upsertReviewSchedule(_ schedule: ReviewSchedule) throws {
        try database.execute(
            """
            INSERT INTO review_schedules (
                track_id, profile_id, step_index, next_due_date,
                last_completed_date, last_review_event_id, updated_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(profile_id, track_id) DO UPDATE SET
                step_index = excluded.step_index,
                next_due_date = excluded.next_due_date,
                last_completed_date = excluded.last_completed_date,
                last_review_event_id = excluded.last_review_event_id,
                updated_at = excluded.updated_at;
            """,
            bindings: [
                .text(schedule.trackId),
                .text(schedule.profileId),
                .int(schedule.stepIndex),
                .text(schedule.nextDueDate),
                .optionalText(schedule.lastCompletedDate),
                .optionalText(schedule.lastReviewEventId),
                .integer(schedule.updatedAt)
            ]
        )
    }

    private func adjustDailyStats(
        logicalDate: String,
        profileId: String,
        audioSecDelta: Int,
        manualMinDelta: Int
    ) throws {
        let existing = try dailyStats(logicalDate: logicalDate, profileId: profileId)
        let newAudio = max(0, (existing?.audioSec ?? 0) + audioSecDelta)
        let newManual = max(0, (existing?.manualMin ?? 0) + manualMinDelta)
        let qualified = LogicalClock.isQualified(audioSec: newAudio, manualMin: newManual)

        try database.execute(
            """
            INSERT INTO daily_stats (logical_date, profile_id, audio_sec, manual_min, qualified)
            VALUES (?, ?, ?, ?, ?)
            ON CONFLICT(logical_date, profile_id) DO UPDATE SET
                audio_sec = excluded.audio_sec,
                manual_min = excluded.manual_min,
                qualified = excluded.qualified;
            """,
            bindings: [
                .text(logicalDate),
                .text(profileId),
                .int(newAudio),
                .int(newManual),
                .bool(qualified)
            ]
        )
    }

    private func adjustCustomSeriesHistory(
        title: String,
        categoryKey: CategoryKey,
        stageId: String,
        minutesDelta: Int,
        lastUsedAt: Int64
    ) throws {
        let key = "\(categoryKey.rawValue):\(title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())"
        let rows = try database.query(
            "SELECT total_minutes FROM custom_series_history WHERE id = ? LIMIT 1;",
            bindings: [.text(key)]
        )
        let current = rows.first?.int("total_minutes") ?? 0
        let updated = current + minutesDelta
        if updated <= 0 {
            try database.execute("DELETE FROM custom_series_history WHERE id = ?;", bindings: [.text(key)])
        } else {
            try database.execute(
                """
                INSERT INTO custom_series_history (id, title, category_key, stage_id, total_minutes, last_used_at)
                VALUES (?, ?, ?, ?, ?, ?)
                ON CONFLICT(id) DO UPDATE SET
                    title = excluded.title,
                    stage_id = excluded.stage_id,
                    total_minutes = excluded.total_minutes,
                    last_used_at = MAX(custom_series_history.last_used_at, excluded.last_used_at);
                """,
                bindings: [
                    .text(key),
                    .text(title),
                    .text(categoryKey.rawValue),
                    .text(stageId),
                    .int(updated),
                    .integer(lastUsedAt)
                ]
            )
        }
    }

    // MARK: - Row Decoders

    private func decodeEventRow(_ row: SQLiteRow) throws -> EventRecord {
        let typeStr = row.string("event_type")
        guard let eventType = EventType(rawValue: typeStr) else {
            throw EventCodecError.malformedLine(lineNumber: 0, underlying: "Unknown event_type: \(typeStr)")
        }
        let payload = try EventPayload.decode(type: eventType, fromJSON: row.string("payload_json"))
        return EventRecord(
            schemaVersion: row.string("schema_version", default: EventRecord.currentSchemaVersion),
            eventId: row.string("event_id"),
            profileId: row.string("profile_id", default: EventRecord.defaultProfileId),
            deviceId: row.string("device_id"),
            logicalDate: row.string("logical_date"),
            createdAt: row.int64("created_at"),
            payload: payload
        )
    }

    private func decodeTrackRow(_ row: SQLiteRow) -> TrackRecord {
        TrackRecord(
            id: row.string("id"),
            relativePath: row.string("relative_path"),
            fileFingerprint: row.string("file_fingerprint"),
            fileSizeBytes: row.int64("file_size_bytes"),
            displayTitle: row.string("display_title"),
            stageId: row.string("stage_id"),
            seriesId: row.string("series_id"),
            categoryKey: CategoryKey(rawValue: row.string("category_key")) ?? .explore,
            subLevel: row.optionalString("sub_level"),
            durationSec: row.int("duration_sec"),
            isFavorite: row.bool("is_favorite"),
            isRead: row.bool("is_read"),
            isMissing: row.bool("is_missing"),
            cachedLocalPath: row.optionalString("cached_local_path"),
            sourceKind: AudioSourceKind(rawValue: row.string("source_kind", default: "webdav")) ?? .webdav,
            localLibraryPath: row.optionalString("local_library_path"),
            remoteFileId: row.optionalString("remote_file_id"),
            updatedAt: row.int64("updated_at")
        )
    }

    private func decodeReviewScheduleRow(_ row: SQLiteRow) -> ReviewSchedule {
        ReviewSchedule(
            trackId: row.string("track_id"),
            profileId: row.string("profile_id", default: EventRecord.defaultProfileId),
            stepIndex: row.int("step_index"),
            nextDueDate: row.string("next_due_date"),
            lastCompletedDate: row.optionalString("last_completed_date"),
            lastReviewEventId: row.optionalString("last_review_event_id"),
            updatedAt: row.int64("updated_at")
        )
    }

    private func decodeCompanionLogRow(_ row: SQLiteRow) -> CompanionLogRecord {
        let linkedJSON = row.string("linked_track_ids_json", default: "[]")
        let linked = (try? JSONDecoder().decode([String].self, from: Data(linkedJSON.utf8))) ?? []
        return CompanionLogRecord(
            eventId: row.string("event_id"),
            profileId: row.string("profile_id", default: EventRecord.defaultProfileId),
            logicalDate: row.string("logical_date"),
            stageId: row.string("stage_id"),
            seriesId: row.optionalString("series_id"),
            categoryKey: CategoryKey(rawValue: row.string("category_key")) ?? .storybook,
            durationMin: row.int("duration_min"),
            isCustom: row.bool("is_custom"),
            title: row.string("title"),
            linkedTrackIds: linked,
            enqueueD1: row.bool("enqueue_d1"),
            isDeleted: row.bool("is_deleted"),
            updatedAt: row.int64("updated_at")
        )
    }

    private func decodeDailyStatsRow(_ row: SQLiteRow) -> DailyStats {
        DailyStats(
            logicalDate: row.string("logical_date"),
            profileId: row.string("profile_id", default: EventRecord.defaultProfileId),
            audioSec: row.int("audio_sec"),
            manualMin: row.int("manual_min"),
            qualified: row.bool("qualified")
        )
    }

    private func decodeCacheEntryRow(_ row: SQLiteRow) -> OfflineCacheEntry {
        OfflineCacheEntry(
            trackId: row.string("track_id"),
            localFilename: row.string("local_filename"),
            sizeBytes: row.int64("size_bytes"),
            pinLevel: CachePinLevel(rawValue: row.string("pin_level")) ?? .auto,
            lastAccessedAt: row.int64("last_accessed_at"),
            createdAt: row.int64("created_at")
        )
    }

    private func decodeBaselineLogRow(_ row: SQLiteRow) -> BaselineLogRecord {
        BaselineLogRecord(
            eventId: row.string("event_id"),
            profileId: row.string("profile_id", default: EventRecord.defaultProfileId),
            batchId: row.string("batch_id"),
            source: BaselineSource(rawValue: row.string("source", default: "manual")) ?? .manual,
            stageId: row.string("stage_id"),
            seriesId: row.optionalString("series_id"),
            categoryKey: CategoryKey(rawValue: row.string("category_key")) ?? .storybook,
            durationMin: row.int("duration_min"),
            title: row.string("title"),
            externalFingerprint: row.optionalString("external_fingerprint"),
            isDeleted: row.bool("is_deleted"),
            createdAt: row.int64("created_at"),
            updatedAt: row.int64("updated_at")
        )
    }
}
