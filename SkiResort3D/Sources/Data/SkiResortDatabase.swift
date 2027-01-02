import Foundation
import SQLite3

/// Lightweight async SQLite3 persistence layer matching Android's Room schema for tracks, points, and segments.
actor SkiResortDatabase {
    static let shared = SkiResortDatabase()

    private var db: OpaquePointer?
    private let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    init(databaseURL: URL? = nil) {
        let url = databaseURL ?? Self.defaultDatabaseURL()
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var handle: OpaquePointer?
        if sqlite3_open(url.path, &handle) == SQLITE_OK {
            self.db = handle
            Self.execStatic(handle, "PRAGMA foreign_keys = ON;")
            Self.execStatic(handle, "PRAGMA journal_mode = WAL;")
            Self.createSchema(handle)
            Self.migrateSchema(handle)
        } else if let handle {
            sqlite3_close(handle)
        }
    }

    deinit {
        if let db {
            sqlite3_close(db)
        }
    }

    private static func defaultDatabaseURL() -> URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return support.appendingPathComponent("skiresort3d.sqlite")
    }

    private static func execStatic(_ db: OpaquePointer?, _ sql: String) {
        guard let db else { return }
        sqlite3_exec(db, sql, nil, nil, nil)
    }

    private static func createSchema(_ db: OpaquePointer?) {
        execStatic(db, """
        CREATE TABLE IF NOT EXISTS tracks (
            id TEXT PRIMARY KEY,
            title TEXT NOT NULL,
            activity_type TEXT NOT NULL,
            resort_id TEXT,
            start_time_ms INTEGER NOT NULL,
            end_time_ms INTEGER,
            is_recording INTEGER NOT NULL,
            point_count INTEGER NOT NULL,
            total_distance_m REAL NOT NULL,
            ski_descent_distance_m REAL NOT NULL,
            ski_vertical_drop_m REAL NOT NULL,
            ski_run_count INTEGER NOT NULL,
            lift_ascent_m REAL NOT NULL,
            walk_ascent_m REAL NOT NULL,
            hike_ascent_m REAL NOT NULL,
            hike_descent_m REAL NOT NULL,
            duration_sec INTEGER NOT NULL,
            moving_sec INTEGER NOT NULL,
            max_speed_kmh REAL NOT NULL,
            avg_speed_kmh REAL NOT NULL,
            min_ele_m REAL,
            max_ele_m REAL,
            dem_corrected INTEGER NOT NULL,
            source TEXT NOT NULL DEFAULT 'recorded',
            category TEXT NOT NULL DEFAULT 'explore',
            region_name TEXT,
            location_label TEXT,
            notes TEXT,
            is_starred INTEGER NOT NULL DEFAULT 0
        );
        """)
        execStatic(db, """
        CREATE TABLE IF NOT EXISTS track_points (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            track_id TEXT NOT NULL,
            seq INTEGER NOT NULL,
            timestamp_ms INTEGER NOT NULL,
            lat REAL NOT NULL,
            lon REAL NOT NULL,
            raw_gps_ele_m REAL,
            baro_rel_ele_m REAL,
            speed_mps REAL,
            accuracy_m REAL,
            is_pause_resume_break INTEGER NOT NULL,
            FOREIGN KEY(track_id) REFERENCES tracks(id) ON DELETE CASCADE
        );
        """)
        execStatic(db, "CREATE INDEX IF NOT EXISTS idx_track_points_track_seq ON track_points(track_id, seq);")
        execStatic(db, """
        CREATE TABLE IF NOT EXISTS track_segments (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            track_id TEXT NOT NULL,
            seq INTEGER NOT NULL,
            kind TEXT NOT NULL,
            start_time_ms INTEGER NOT NULL,
            end_time_ms INTEGER NOT NULL,
            start_seq INTEGER NOT NULL,
            end_seq INTEGER NOT NULL,
            distance_m REAL NOT NULL,
            ele_delta_m REAL NOT NULL,
            max_speed_kmh REAL NOT NULL,
            avg_speed_kmh REAL NOT NULL,
            FOREIGN KEY(track_id) REFERENCES tracks(id) ON DELETE CASCADE
        );
        """)
        execStatic(db, "CREATE INDEX IF NOT EXISTS idx_track_segments_track_seq ON track_segments(track_id, seq);")
        execStatic(db, """
        CREATE TABLE IF NOT EXISTS routes (
            id TEXT PRIMARY KEY,
            title TEXT NOT NULL,
            activity_type TEXT NOT NULL,
            resort_id TEXT,
            waypoints_json TEXT NOT NULL,
            total_distance_3d_m REAL NOT NULL,
            ascent_m REAL NOT NULL,
            descent_m REAL NOT NULL,
            vertical_drop_m REAL NOT NULL,
            estimated_duration_sec INTEGER NOT NULL,
            created_at_ms INTEGER NOT NULL,
            updated_at_ms INTEGER NOT NULL DEFAULT 0,
            category TEXT NOT NULL DEFAULT 'explore',
            region_name TEXT,
            location_label TEXT,
            notes TEXT,
            is_starred INTEGER NOT NULL DEFAULT 0
        );
        """)
        execStatic(db, """
        CREATE TABLE IF NOT EXISTS relive_projects (
            id TEXT PRIMARY KEY,
            title TEXT NOT NULL,
            payload_json TEXT NOT NULL,
            updated_at_ms INTEGER NOT NULL
        );
        """)
    }

    private static func existingColumns(in db: OpaquePointer?, table: String) -> Set<String> {
        guard let db else { return [] }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "PRAGMA table_info(\(table));", -1, &stmt, nil) == SQLITE_OK else {
            return []
        }
        defer { sqlite3_finalize(stmt) }
        var cols = Set<String>()
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let cStr = sqlite3_column_text(stmt, 1) {
                cols.insert(String(cString: cStr))
            }
        }
        return cols
    }

    private static func migrateSchema(_ db: OpaquePointer?) {
        guard let db else { return }

        let trackCols = existingColumns(in: db, table: "tracks")
        var trackCategoryAdded = false
        if !trackCols.contains("source") {
            execStatic(db, "ALTER TABLE tracks ADD COLUMN source TEXT NOT NULL DEFAULT 'recorded';")
        }
        if !trackCols.contains("category") {
            execStatic(db, "ALTER TABLE tracks ADD COLUMN category TEXT NOT NULL DEFAULT 'explore';")
            trackCategoryAdded = true
        }
        if !trackCols.contains("region_name") {
            execStatic(db, "ALTER TABLE tracks ADD COLUMN region_name TEXT;")
        }
        if !trackCols.contains("location_label") {
            execStatic(db, "ALTER TABLE tracks ADD COLUMN location_label TEXT;")
        }
        if !trackCols.contains("notes") {
            execStatic(db, "ALTER TABLE tracks ADD COLUMN notes TEXT;")
        }
        if !trackCols.contains("is_starred") {
            execStatic(db, "ALTER TABLE tracks ADD COLUMN is_starred INTEGER NOT NULL DEFAULT 0;")
        }
        if trackCategoryAdded {
            execStatic(db, "UPDATE tracks SET category = 'resort3d' WHERE resort_id IS NOT NULL AND resort_id != '';")
        }

        let routeCols = existingColumns(in: db, table: "routes")
        var routeCategoryAdded = false
        var routeUpdatedAdded = false
        if !routeCols.contains("updated_at_ms") {
            execStatic(db, "ALTER TABLE routes ADD COLUMN updated_at_ms INTEGER NOT NULL DEFAULT 0;")
            routeUpdatedAdded = true
        }
        if !routeCols.contains("category") {
            execStatic(db, "ALTER TABLE routes ADD COLUMN category TEXT NOT NULL DEFAULT 'explore';")
            routeCategoryAdded = true
        }
        if !routeCols.contains("region_name") {
            execStatic(db, "ALTER TABLE routes ADD COLUMN region_name TEXT;")
        }
        if !routeCols.contains("location_label") {
            execStatic(db, "ALTER TABLE routes ADD COLUMN location_label TEXT;")
        }
        if !routeCols.contains("notes") {
            execStatic(db, "ALTER TABLE routes ADD COLUMN notes TEXT;")
        }
        if !routeCols.contains("is_starred") {
            execStatic(db, "ALTER TABLE routes ADD COLUMN is_starred INTEGER NOT NULL DEFAULT 0;")
        }
        if routeCategoryAdded {
            execStatic(db, "UPDATE routes SET category = 'resort3d' WHERE resort_id IS NOT NULL AND resort_id != '';")
        }
        if routeUpdatedAdded {
            execStatic(db, "UPDATE routes SET updated_at_ms = created_at_ms WHERE updated_at_ms = 0;")
        }
    }

    func upsertTrack(_ track: TrackRecord) {
        guard let db else { return }
        let sql = """
        INSERT INTO tracks (
            id, title, activity_type, resort_id, start_time_ms, end_time_ms, is_recording,
            point_count, total_distance_m, ski_descent_distance_m, ski_vertical_drop_m,
            ski_run_count, lift_ascent_m, walk_ascent_m, hike_ascent_m, hike_descent_m,
            duration_sec, moving_sec, max_speed_kmh, avg_speed_kmh, min_ele_m, max_ele_m,
            dem_corrected, source, category, region_name, location_label, notes, is_starred
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(id) DO UPDATE SET
            title = excluded.title,
            activity_type = excluded.activity_type,
            resort_id = excluded.resort_id,
            start_time_ms = excluded.start_time_ms,
            end_time_ms = excluded.end_time_ms,
            is_recording = excluded.is_recording,
            point_count = excluded.point_count,
            total_distance_m = excluded.total_distance_m,
            ski_descent_distance_m = excluded.ski_descent_distance_m,
            ski_vertical_drop_m = excluded.ski_vertical_drop_m,
            ski_run_count = excluded.ski_run_count,
            lift_ascent_m = excluded.lift_ascent_m,
            walk_ascent_m = excluded.walk_ascent_m,
            hike_ascent_m = excluded.hike_ascent_m,
            hike_descent_m = excluded.hike_descent_m,
            duration_sec = excluded.duration_sec,
            moving_sec = excluded.moving_sec,
            max_speed_kmh = excluded.max_speed_kmh,
            avg_speed_kmh = excluded.avg_speed_kmh,
            min_ele_m = excluded.min_ele_m,
            max_ele_m = excluded.max_ele_m,
            dem_corrected = excluded.dem_corrected,
            source = excluded.source,
            category = excluded.category,
            region_name = excluded.region_name,
            location_label = excluded.location_label,
            notes = excluded.notes,
            is_starred = excluded.is_starred;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }

        bindText(stmt, 1, track.id)
        bindText(stmt, 2, track.title)
        bindText(stmt, 3, track.activityType)
        bindOptionalText(stmt, 4, track.resortId)
        sqlite3_bind_int64(stmt, 5, track.startTimeMs)
        bindOptionalInt64(stmt, 6, track.endTimeMs)
        sqlite3_bind_int(stmt, 7, track.isRecording ? 1 : 0)
        sqlite3_bind_int(stmt, 8, Int32(track.pointCount))
        sqlite3_bind_double(stmt, 9, track.totalDistanceM)
        sqlite3_bind_double(stmt, 10, track.skiDescentDistanceM)
        sqlite3_bind_double(stmt, 11, track.skiVerticalDropM)
        sqlite3_bind_int(stmt, 12, Int32(track.skiRunCount))
        sqlite3_bind_double(stmt, 13, track.liftAscentM)
        sqlite3_bind_double(stmt, 14, track.walkAscentM)
        sqlite3_bind_double(stmt, 15, track.hikeAscentM)
        sqlite3_bind_double(stmt, 16, track.hikeDescentM)
        sqlite3_bind_int64(stmt, 17, track.durationSec)
        sqlite3_bind_int64(stmt, 18, track.movingSec)
        sqlite3_bind_double(stmt, 19, track.maxSpeedKmh)
        sqlite3_bind_double(stmt, 20, track.avgSpeedKmh)
        bindOptionalDouble(stmt, 21, track.minEleM)
        bindOptionalDouble(stmt, 22, track.maxEleM)
        sqlite3_bind_int(stmt, 23, track.demCorrected ? 1 : 0)
        bindText(stmt, 24, track.source)
        bindText(stmt, 25, RecordCategory.normalize(track.category, resortId: track.resortId))
        bindOptionalText(stmt, 26, track.regionName)
        bindOptionalText(stmt, 27, track.locationLabel)
        bindOptionalText(stmt, 28, track.notes)
        sqlite3_bind_int(stmt, 29, track.isStarred ? 1 : 0)

        sqlite3_step(stmt)
    }

    func insertPoint(_ point: TrackPoint) {
        guard let db else { return }
        let sql = """
        INSERT INTO track_points (
            track_id, seq, timestamp_ms, lat, lon, raw_gps_ele_m, baro_rel_ele_m,
            speed_mps, accuracy_m, is_pause_resume_break
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }

        bindText(stmt, 1, point.trackId)
        sqlite3_bind_int(stmt, 2, Int32(point.seq))
        sqlite3_bind_int64(stmt, 3, point.timestampMs)
        sqlite3_bind_double(stmt, 4, point.lat)
        sqlite3_bind_double(stmt, 5, point.lon)
        bindOptionalDouble(stmt, 6, point.rawGpsEleM)
        bindOptionalDouble(stmt, 7, point.baroRelEleM)
        bindOptionalDouble(stmt, 8, point.speedMps)
        bindOptionalDouble(stmt, 9, point.accuracyM)
        sqlite3_bind_int(stmt, 10, point.isPauseResumeBreak ? 1 : 0)

        sqlite3_step(stmt)
    }

    func replaceSegments(trackId: String, segments: [TrackSegment]) {
        guard let db else { return }
        guard sqlite3_exec(db, "BEGIN TRANSACTION;", nil, nil, nil) == SQLITE_OK else { return }
        var ok = true

        var delStmt: OpaquePointer?
        if sqlite3_prepare_v2(db, "DELETE FROM track_segments WHERE track_id = ?;", -1, &delStmt, nil) == SQLITE_OK {
            bindText(delStmt, 1, trackId)
            if sqlite3_step(delStmt) != SQLITE_DONE { ok = false }
            sqlite3_finalize(delStmt)
        } else {
            ok = false
        }

        if ok {
            let insertSql = """
            INSERT INTO track_segments (
                track_id, seq, kind, start_time_ms, end_time_ms, start_seq, end_seq,
                distance_m, ele_delta_m, max_speed_kmh, avg_speed_kmh
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
            """
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(db, insertSql, -1, &stmt, nil) == SQLITE_OK {
                for seg in segments {
                    sqlite3_reset(stmt)
                    bindText(stmt, 1, seg.trackId)
                    sqlite3_bind_int(stmt, 2, Int32(seg.seq))
                    bindText(stmt, 3, seg.kind)
                    sqlite3_bind_int64(stmt, 4, seg.startTimeMs)
                    sqlite3_bind_int64(stmt, 5, seg.endTimeMs)
                    sqlite3_bind_int(stmt, 6, Int32(seg.startSeq))
                    sqlite3_bind_int(stmt, 7, Int32(seg.endSeq))
                    sqlite3_bind_double(stmt, 8, seg.distanceM)
                    sqlite3_bind_double(stmt, 9, seg.eleDeltaM)
                    sqlite3_bind_double(stmt, 10, seg.maxSpeedKmh)
                    sqlite3_bind_double(stmt, 11, seg.avgSpeedKmh)
                    if sqlite3_step(stmt) != SQLITE_DONE {
                        ok = false
                        break
                    }
                }
                sqlite3_finalize(stmt)
            } else {
                ok = false
            }
        }
        Self.execStatic(db, ok ? "COMMIT;" : "ROLLBACK;")
    }

    func fetchTracks() -> [TrackRecord] {
        guard let db else { return [] }
        let sql = """
        SELECT id, title, activity_type, resort_id, start_time_ms, end_time_ms, is_recording,
               point_count, total_distance_m, ski_descent_distance_m, ski_vertical_drop_m,
               ski_run_count, lift_ascent_m, walk_ascent_m, hike_ascent_m, hike_descent_m,
               duration_sec, moving_sec, max_speed_kmh, avg_speed_kmh, min_ele_m, max_ele_m,
               dem_corrected, source, category, region_name, location_label, notes, is_starred
        FROM tracks ORDER BY start_time_ms DESC;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }

        var results: [TrackRecord] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let resortId = readOptionalText(stmt, 3)
            let rawCategory = readOptionalText(stmt, 24)
            results.append(
                TrackRecord(
                    id: readText(stmt, 0),
                    title: readText(stmt, 1),
                    activityType: readText(stmt, 2),
                    resortId: resortId,
                    startTimeMs: sqlite3_column_int64(stmt, 4),
                    endTimeMs: readOptionalInt64(stmt, 5),
                    isRecording: sqlite3_column_int(stmt, 6) != 0,
                    pointCount: Int(sqlite3_column_int(stmt, 7)),
                    totalDistanceM: sqlite3_column_double(stmt, 8),
                    skiDescentDistanceM: sqlite3_column_double(stmt, 9),
                    skiVerticalDropM: sqlite3_column_double(stmt, 10),
                    skiRunCount: Int(sqlite3_column_int(stmt, 11)),
                    liftAscentM: sqlite3_column_double(stmt, 12),
                    walkAscentM: sqlite3_column_double(stmt, 13),
                    hikeAscentM: sqlite3_column_double(stmt, 14),
                    hikeDescentM: sqlite3_column_double(stmt, 15),
                    durationSec: sqlite3_column_int64(stmt, 16),
                    movingSec: sqlite3_column_int64(stmt, 17),
                    maxSpeedKmh: sqlite3_column_double(stmt, 18),
                    avgSpeedKmh: sqlite3_column_double(stmt, 19),
                    minEleM: readOptionalDouble(stmt, 20),
                    maxEleM: readOptionalDouble(stmt, 21),
                    demCorrected: sqlite3_column_int(stmt, 22) != 0,
                    source: readOptionalText(stmt, 23) ?? "recorded",
                    category: RecordCategory.normalize(rawCategory, resortId: resortId),
                    regionName: readOptionalText(stmt, 25),
                    locationLabel: readOptionalText(stmt, 26),
                    notes: readOptionalText(stmt, 27),
                    isStarred: sqlite3_column_int(stmt, 28) != 0
                )
            )
        }
        return results
    }

    func fetchPoints(trackId: String) -> [TrackPoint] {
        guard let db else { return [] }
        let sql = """
        SELECT id, track_id, seq, timestamp_ms, lat, lon, raw_gps_ele_m, baro_rel_ele_m,
               speed_mps, accuracy_m, is_pause_resume_break
        FROM track_points WHERE track_id = ? ORDER BY seq ASC;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, trackId)

        var points: [TrackPoint] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            points.append(
                TrackPoint(
                    id: sqlite3_column_int64(stmt, 0),
                    trackId: readText(stmt, 1),
                    seq: Int(sqlite3_column_int(stmt, 2)),
                    timestampMs: sqlite3_column_int64(stmt, 3),
                    lat: sqlite3_column_double(stmt, 4),
                    lon: sqlite3_column_double(stmt, 5),
                    rawGpsEleM: readOptionalDouble(stmt, 6),
                    baroRelEleM: readOptionalDouble(stmt, 7),
                    speedMps: readOptionalDouble(stmt, 8),
                    accuracyM: readOptionalDouble(stmt, 9),
                    isPauseResumeBreak: sqlite3_column_int(stmt, 10) != 0
                )
            )
        }
        return points
    }

    func fetchSegments(trackId: String) -> [TrackSegment] {
        guard let db else { return [] }
        let sql = """
        SELECT id, track_id, seq, kind, start_time_ms, end_time_ms, start_seq, end_seq,
               distance_m, ele_delta_m, max_speed_kmh, avg_speed_kmh
        FROM track_segments WHERE track_id = ? ORDER BY seq ASC;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, trackId)

        var segments: [TrackSegment] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            segments.append(
                TrackSegment(
                    id: sqlite3_column_int64(stmt, 0),
                    trackId: readText(stmt, 1),
                    seq: Int(sqlite3_column_int(stmt, 2)),
                    kind: readText(stmt, 3),
                    startTimeMs: sqlite3_column_int64(stmt, 4),
                    endTimeMs: sqlite3_column_int64(stmt, 5),
                    startSeq: Int(sqlite3_column_int(stmt, 6)),
                    endSeq: Int(sqlite3_column_int(stmt, 7)),
                    distanceM: sqlite3_column_double(stmt, 8),
                    eleDeltaM: sqlite3_column_double(stmt, 9),
                    maxSpeedKmh: sqlite3_column_double(stmt, 10),
                    avgSpeedKmh: sqlite3_column_double(stmt, 11)
                )
            )
        }
        return segments
    }

    func deleteTrack(id: String) {
        guard let db else { return }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "DELETE FROM tracks WHERE id = ?;", -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, id)
        sqlite3_step(stmt)
    }

    func updateTrackMeta(
        id: String,
        title: String,
        category: String,
        resortId: String?,
        regionName: String?,
        locationLabel: String?,
        notes: String?
    ) {
        guard let db else { return }
        let sql = """
        UPDATE tracks
        SET title = ?, category = ?, resort_id = ?, region_name = ?, location_label = ?, notes = ?
        WHERE id = ?;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }

        let normalizedCat = RecordCategory.normalize(category, resortId: resortId)
        let cleanResortId = normalizedCat == RecordCategory.resort3d ? resortId?.trimmingCharacters(in: .whitespacesAndNewlines) : nil
        bindText(stmt, 1, title)
        bindText(stmt, 2, normalizedCat)
        bindOptionalText(stmt, 3, (cleanResortId?.isEmpty == false) ? cleanResortId : nil)
        bindOptionalText(stmt, 4, regionName?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty)
        bindOptionalText(stmt, 5, locationLabel?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty)
        bindOptionalText(stmt, 6, notes?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty)
        bindText(stmt, 7, id)
        sqlite3_step(stmt)
    }

    func setTrackStarred(id: String, isStarred: Bool) {
        guard let db else { return }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "UPDATE tracks SET is_starred = ? WHERE id = ?;", -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int(stmt, 1, isStarred ? 1 : 0)
        bindText(stmt, 2, id)
        sqlite3_step(stmt)
    }

    func batchUpdateTracksOrganization(
        ids: [String],
        category: String,
        resortId: String?,
        regionName: String?,
        locationLabel: String?
    ) {
        guard let db, !ids.isEmpty else { return }
        let placeholders = Array(repeating: "?", count: ids.count).joined(separator: ",")
        let sql = """
        UPDATE tracks
        SET category = ?, resort_id = ?, region_name = ?, location_label = ?
        WHERE id IN (\(placeholders));
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }

        let normalizedCat = RecordCategory.normalize(category, resortId: resortId)
        let cleanResortId = normalizedCat == RecordCategory.resort3d ? resortId?.trimmingCharacters(in: .whitespacesAndNewlines) : nil
        bindText(stmt, 1, normalizedCat)
        bindOptionalText(stmt, 2, (cleanResortId?.isEmpty == false) ? cleanResortId : nil)
        bindOptionalText(stmt, 3, regionName?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty)
        bindOptionalText(stmt, 4, locationLabel?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty)
        for (offset, id) in ids.enumerated() {
            bindText(stmt, Int32(5 + offset), id)
        }
        sqlite3_step(stmt)
    }

    func deleteTracks(ids: [String]) {
        guard let db, !ids.isEmpty else { return }
        let placeholders = Array(repeating: "?", count: ids.count).joined(separator: ",")
        let sql = "DELETE FROM tracks WHERE id IN (\(placeholders));"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }
        for (offset, id) in ids.enumerated() {
            bindText(stmt, Int32(1 + offset), id)
        }
        sqlite3_step(stmt)
    }

    // MARK: - Saved Routes

    func upsertRoute(_ route: RouteRecord) {
        guard let db else { return }
        let sql = """
        INSERT OR REPLACE INTO routes (
            id, title, activity_type, resort_id, waypoints_json,
            total_distance_3d_m, ascent_m, descent_m, vertical_drop_m,
            estimated_duration_sec, created_at_ms, updated_at_ms,
            category, region_name, location_label, notes, is_starred
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, route.id)
        bindText(stmt, 2, route.title)
        bindText(stmt, 3, route.activityType)
        bindOptionalText(stmt, 4, route.resortId)
        bindText(stmt, 5, route.waypointsJson)
        sqlite3_bind_double(stmt, 6, route.totalDistance3dM)
        sqlite3_bind_double(stmt, 7, route.ascentM)
        sqlite3_bind_double(stmt, 8, route.descentM)
        sqlite3_bind_double(stmt, 9, route.verticalDropM)
        sqlite3_bind_int64(stmt, 10, route.estimatedDurationSec)
        sqlite3_bind_int64(stmt, 11, route.createdAtMs)
        sqlite3_bind_int64(stmt, 12, route.updatedAtMs)
        bindText(stmt, 13, RecordCategory.normalize(route.category, resortId: route.resortId))
        bindOptionalText(stmt, 14, route.regionName)
        bindOptionalText(stmt, 15, route.locationLabel)
        bindOptionalText(stmt, 16, route.notes)
        sqlite3_bind_int(stmt, 17, route.isStarred ? 1 : 0)
        sqlite3_step(stmt)
    }

    func fetchRoutes() -> [RouteRecord] {
        guard let db else { return [] }
        let sql = """
        SELECT id, title, activity_type, resort_id, waypoints_json,
               total_distance_3d_m, ascent_m, descent_m, vertical_drop_m,
               estimated_duration_sec, created_at_ms, updated_at_ms,
               category, region_name, location_label, notes, is_starred
        FROM routes ORDER BY updated_at_ms DESC, created_at_ms DESC;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }
        var results: [RouteRecord] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let resortId = readOptionalText(stmt, 3)
            let createdAt = sqlite3_column_int64(stmt, 10)
            let rawUpdatedAt = sqlite3_column_int64(stmt, 11)
            let rawCategory = readOptionalText(stmt, 12)
            results.append(
                RouteRecord(
                    id: readText(stmt, 0),
                    title: readText(stmt, 1),
                    activityType: readText(stmt, 2),
                    resortId: resortId,
                    waypointsJson: readText(stmt, 4),
                    totalDistance3dM: sqlite3_column_double(stmt, 5),
                    ascentM: sqlite3_column_double(stmt, 6),
                    descentM: sqlite3_column_double(stmt, 7),
                    verticalDropM: sqlite3_column_double(stmt, 8),
                    estimatedDurationSec: sqlite3_column_int64(stmt, 9),
                    createdAtMs: createdAt,
                    updatedAtMs: rawUpdatedAt > 0 ? rawUpdatedAt : createdAt,
                    category: RecordCategory.normalize(rawCategory, resortId: resortId),
                    regionName: readOptionalText(stmt, 13),
                    locationLabel: readOptionalText(stmt, 14),
                    notes: readOptionalText(stmt, 15),
                    isStarred: sqlite3_column_int(stmt, 16) != 0
                )
            )
        }
        return results
    }

    func updateRouteMeta(
        id: String,
        title: String,
        category: String,
        resortId: String?,
        regionName: String?,
        locationLabel: String?,
        notes: String?
    ) {
        guard let db else { return }
        let sql = """
        UPDATE routes
        SET title = ?, category = ?, resort_id = ?, region_name = ?, location_label = ?, notes = ?
        WHERE id = ?;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }

        let normalizedCat = RecordCategory.normalize(category, resortId: resortId)
        let cleanResortId = normalizedCat == RecordCategory.resort3d ? resortId?.trimmingCharacters(in: .whitespacesAndNewlines) : nil
        bindText(stmt, 1, title)
        bindText(stmt, 2, normalizedCat)
        bindOptionalText(stmt, 3, (cleanResortId?.isEmpty == false) ? cleanResortId : nil)
        bindOptionalText(stmt, 4, regionName?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty)
        bindOptionalText(stmt, 5, locationLabel?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty)
        bindOptionalText(stmt, 6, notes?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty)
        bindText(stmt, 7, id)
        sqlite3_step(stmt)
    }

    func setRouteStarred(id: String, isStarred: Bool) {
        guard let db else { return }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "UPDATE routes SET is_starred = ? WHERE id = ?;", -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int(stmt, 1, isStarred ? 1 : 0)
        bindText(stmt, 2, id)
        sqlite3_step(stmt)
    }

    func batchUpdateRoutesOrganization(
        ids: [String],
        category: String,
        resortId: String?,
        regionName: String?,
        locationLabel: String?
    ) {
        guard let db, !ids.isEmpty else { return }
        let placeholders = Array(repeating: "?", count: ids.count).joined(separator: ",")
        let sql = """
        UPDATE routes
        SET category = ?, resort_id = ?, region_name = ?, location_label = ?
        WHERE id IN (\(placeholders));
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }

        let normalizedCat = RecordCategory.normalize(category, resortId: resortId)
        let cleanResortId = normalizedCat == RecordCategory.resort3d ? resortId?.trimmingCharacters(in: .whitespacesAndNewlines) : nil
        bindText(stmt, 1, normalizedCat)
        bindOptionalText(stmt, 2, (cleanResortId?.isEmpty == false) ? cleanResortId : nil)
        bindOptionalText(stmt, 3, regionName?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty)
        bindOptionalText(stmt, 4, locationLabel?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty)
        for (offset, id) in ids.enumerated() {
            bindText(stmt, Int32(5 + offset), id)
        }
        sqlite3_step(stmt)
    }

    func deleteRoute(id: String) {
        guard let db else { return }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "DELETE FROM routes WHERE id = ?;", -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, id)
        sqlite3_step(stmt)
    }

    func deleteRoutes(ids: [String]) {
        guard let db, !ids.isEmpty else { return }
        let placeholders = Array(repeating: "?", count: ids.count).joined(separator: ",")
        let sql = "DELETE FROM routes WHERE id IN (\(placeholders));"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }
        for (offset, id) in ids.enumerated() {
            bindText(stmt, Int32(1 + offset), id)
        }
        sqlite3_step(stmt)
    }

    // MARK: - Relive Projects

    func upsertReliveProject(_ project: ReliveProjectRecord) {
        guard let db else { return }
        let sql = """
        INSERT OR REPLACE INTO relive_projects (id, title, payload_json, updated_at_ms)
        VALUES (?, ?, ?, ?);
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, project.id)
        bindText(stmt, 2, project.title)
        bindText(stmt, 3, project.payloadJson)
        sqlite3_bind_int64(stmt, 4, project.updatedAtMs)
        sqlite3_step(stmt)
    }

    func fetchReliveProjects() -> [ReliveProjectRecord] {
        guard let db else { return [] }
        let sql = "SELECT id, title, payload_json, updated_at_ms FROM relive_projects ORDER BY updated_at_ms DESC;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }
        var results: [ReliveProjectRecord] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            results.append(
                ReliveProjectRecord(
                    id: readText(stmt, 0),
                    title: readText(stmt, 1),
                    payloadJson: readText(stmt, 2),
                    updatedAtMs: sqlite3_column_int64(stmt, 3)
                )
            )
        }
        return results
    }

    func deleteReliveProject(id: String) {
        guard let db else { return }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "DELETE FROM relive_projects WHERE id = ?;", -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, id)
        sqlite3_step(stmt)
    }

    private func bindText(_ stmt: OpaquePointer?, _ idx: Int32, _ value: String) {
        sqlite3_bind_text(stmt, idx, (value as NSString).utf8String, -1, transient)
    }

    private func bindOptionalText(_ stmt: OpaquePointer?, _ idx: Int32, _ value: String?) {
        if let value {
            bindText(stmt, idx, value)
        } else {
            sqlite3_bind_null(stmt, idx)
        }
    }

    private func bindOptionalDouble(_ stmt: OpaquePointer?, _ idx: Int32, _ value: Double?) {
        if let value {
            sqlite3_bind_double(stmt, idx, value)
        } else {
            sqlite3_bind_null(stmt, idx)
        }
    }

    private func bindOptionalInt64(_ stmt: OpaquePointer?, _ idx: Int32, _ value: Int64?) {
        if let value {
            sqlite3_bind_int64(stmt, idx, value)
        } else {
            sqlite3_bind_null(stmt, idx)
        }
    }

    private func readText(_ stmt: OpaquePointer?, _ idx: Int32) -> String {
        guard let cStr = sqlite3_column_text(stmt, idx) else { return "" }
        return String(cString: cStr)
    }

    private func readOptionalText(_ stmt: OpaquePointer?, _ idx: Int32) -> String? {
        sqlite3_column_type(stmt, idx) == SQLITE_NULL ? nil : readText(stmt, idx)
    }

    private func readOptionalDouble(_ stmt: OpaquePointer?, _ idx: Int32) -> Double? {
        sqlite3_column_type(stmt, idx) == SQLITE_NULL ? nil : sqlite3_column_double(stmt, idx)
    }

    private func readOptionalInt64(_ stmt: OpaquePointer?, _ idx: Int32) -> Int64? {
        sqlite3_column_type(stmt, idx) == SQLITE_NULL ? nil : sqlite3_column_int64(stmt, idx)
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
