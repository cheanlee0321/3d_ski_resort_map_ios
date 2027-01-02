import XCTest
import SQLite3
@testable import SkiResort3D

final class RecordOrganizationAndZipTests: XCTestCase {
    private let utc = TimeZone(secondsFromGMT: 0)!

    private let sampleResorts: [ResortItem] = [
        ResortItem(
            id: "hakuba-happo-one",
            nameZh: "白馬八方尾根",
            nameJa: "白馬八方尾根",
            nameEn: "Hakuba Happo-One",
            subtitle: "",
            regionName: "長野縣",
            imagePath: "",
            routeCount: 12,
            aboutResorts: [],
            isBackcountry: false,
            packUrl: "",
            packBundled: true,
            lat: 36.7000,
            lon: 137.8180,
            botEle: 760,
            midEle: 1400,
            topEle: 1831,
            snowForecastSlugs: []
        ),
        ResortItem(
            id: "niseko-united",
            nameZh: "二世谷全山",
            nameJa: "ニセコユナイテッド",
            nameEn: "Niseko United",
            subtitle: "",
            regionName: "北海道",
            imagePath: "",
            routeCount: 20,
            aboutResorts: [],
            isBackcountry: false,
            packUrl: "",
            packBundled: true,
            lat: 42.8670,
            lon: 140.6700,
            botEle: 300,
            midEle: 800,
            topEle: 1308,
            snowForecastSlugs: []
        ),
    ]

    private func epochUtc(_ year: Int, _ month: Int, _ day: Int) -> Int64 {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = utc
        var comp = DateComponents()
        comp.year = year
        comp.month = month
        comp.day = day
        comp.hour = 2
        let date = cal.date(from: comp)!
        return Int64(date.timeIntervalSince1970 * 1000)
    }

    private func makeTrack(
        id: String,
        title: String,
        activityType: String,
        resortId: String?,
        startedAtMs: Int64,
        source: String = "recorded",
        category: String? = nil,
        regionName: String? = nil,
        locationLabel: String? = nil,
        notes: String? = nil,
        isStarred: Bool = false,
        totalDistanceM: Double = 0,
        skiVerticalDropM: Double = 0,
        skiRunCount: Int = 0,
        hikeAscentM: Double = 0
    ) -> TrackRecord {
        TrackRecord(
            id: id,
            title: title,
            activityType: activityType,
            resortId: resortId,
            startTimeMs: startedAtMs,
            endTimeMs: startedAtMs + 60_000,
            isRecording: false,
            pointCount: 2,
            totalDistanceM: totalDistanceM,
            skiDescentDistanceM: 0,
            skiVerticalDropM: skiVerticalDropM,
            skiRunCount: skiRunCount,
            liftAscentM: 0,
            walkAscentM: 0,
            hikeAscentM: hikeAscentM,
            hikeDescentM: 0,
            durationSec: 60,
            movingSec: 60,
            maxSpeedKmh: 0,
            avgSpeedKmh: 0,
            minEleM: nil,
            maxEleM: nil,
            demCorrected: false,
            source: source,
            category: category,
            regionName: regionName,
            locationLabel: locationLabel,
            notes: notes,
            isStarred: isStarred
        )
    }

    func testSeasonKeyOctoberRule() {
        XCTAssertEqual(RecordOrganizer.seasonKey(epochMs: epochUtc(2026, 12, 20), timeZone: utc), "2026/27")
        XCTAssertEqual(RecordOrganizer.seasonKey(epochMs: epochUtc(2027, 2, 15), timeZone: utc), "2026/27")
        XCTAssertEqual(RecordOrganizer.seasonKey(epochMs: epochUtc(2026, 9, 30), timeZone: utc), "2025/26")
        XCTAssertEqual(RecordOrganizer.seasonKey(epochMs: epochUtc(2026, 10, 1), timeZone: utc), "2026/27")
    }

    func testOfflineResolverMatchesResortPeakAndExplicitExploreHint() {
        // Layer 1: Near Hakuba Happo-One -> resort3d
        let r1 = RecordLocationResolver.resolveOffline(
            lat: 36.7010,
            lon: 137.8190,
            resorts: sampleResorts
        )
        XCTAssertEqual(r1.category, RecordCategory.resort3d)
        XCTAssertEqual(r1.resortId, "hakuba-happo-one")
        XCTAssertEqual(r1.regionName, "長野縣")
        XCTAssertEqual(r1.locationLabel, "白馬八方尾根")

        // Layer 2: Near Mt. Fuji -> explore + offline peak name
        let r2 = RecordLocationResolver.resolveOffline(
            lat: 35.3620,
            lon: 138.7280,
            resorts: sampleResorts
        )
        XCTAssertEqual(r2.category, RecordCategory.explore)
        XCTAssertNil(r2.resortId)
        XCTAssertEqual(r2.locationLabel, "富士山")

        // Explicit explore hint with custom location is preserved even near a resort
        let r3 = RecordLocationResolver.resolveOffline(
            lat: 36.7010,
            lon: 137.8190,
            resorts: sampleResorts,
            categoryHint: RecordCategory.explore,
            regionNameHint: "長野縣",
            locationLabelHint: "唐松岳野雪"
        )
        XCTAssertEqual(r3.category, RecordCategory.explore)
        XCTAssertNil(r3.resortId)
        XCTAssertEqual(r3.locationLabel, "唐松岳野雪")
    }

    func testFilterAndGroupTracksAndRoutesByDateAndLocation() {
        let resortMap = Dictionary(uniqueKeysWithValues: sampleResorts.map { ($0.id, $0) })
        let tracks: [TrackRecord] = [
            makeTrack(
                id: "t1", title: "Happo Powder", activityType: "ski",
                resortId: "hakuba-happo-one", startedAtMs: epochUtc(2027, 1, 2),
                source: "recorded", category: RecordCategory.resort3d,
                regionName: "長野縣", locationLabel: "白馬八方尾根",
                notes: "Deep powder day", isStarred: true,
                totalDistanceM: 18_500, skiVerticalDropM: 4200, skiRunCount: 9
            ),
            makeTrack(
                id: "t2", title: "Niseko Gate 3", activityType: "ski",
                resortId: "niseko-united", startedAtMs: epochUtc(2026, 12, 24),
                source: "imported", category: RecordCategory.resort3d,
                regionName: "北海道", locationLabel: "二世谷全山",
                totalDistanceM: 12_000, skiVerticalDropM: 2800, skiRunCount: 6
            ),
            makeTrack(
                id: "t3", title: "Mt Fuji Climb", activityType: "hike",
                resortId: nil, startedAtMs: epochUtc(2026, 8, 12),
                source: "recorded", category: RecordCategory.explore,
                regionName: "山梨縣", locationLabel: "富士山",
                totalDistanceM: 14_200, hikeAscentM: 1450
            ),
            makeTrack(
                id: "t4", title: "Unknown Trail", activityType: "hike",
                resortId: nil, startedAtMs: epochUtc(2026, 10, 5),
                source: "recorded", category: RecordCategory.explore,
                totalDistanceM: 5_000, hikeAscentM: 300
            ),
        ]

        // 3D Resorts grouped by Date -> season prefix
        let resortFilter = RecordFilterState(category: .resort3d, groupBy: .date)
        let filteredResort = RecordOrganizer.filterTracks(
            tracks: tracks, filter: resortFilter, resortMap: resortMap, languageCode: "zh-TW", timeZone: utc
        )
        XCTAssertEqual(filteredResort.count, 2)
        let resortDateGroups = RecordOrganizer.groupTracks(
            tracks: filteredResort,
            filter: resortFilter,
            resortMap: resortMap,
            languageCode: "zh-TW",
            unclassifiedLocationLabel: "未分類地點",
            seasonLabelFormatter: { "\($0) 雪季" },
            yearMonthLabelFormatter: { y, m in "\(y)年\(m)月" },
            timeZone: utc
        )
        XCTAssertEqual(resortDateGroups.count, 2)
        XCTAssertEqual(resortDateGroups[0].title, "2026/27 雪季 · 2027年1月")
        XCTAssertEqual(resortDateGroups[1].title, "2026/27 雪季 · 2026年12月")

        // Explore grouped by Location -> unclassified last
        let exploreFilter = RecordFilterState(category: .explore, groupBy: .location)
        let filteredExplore = RecordOrganizer.filterTracks(
            tracks: tracks, filter: exploreFilter, resortMap: resortMap, languageCode: "zh-TW", timeZone: utc
        )
        let locGroups = RecordOrganizer.groupTracks(
            tracks: filteredExplore,
            filter: exploreFilter,
            resortMap: resortMap,
            languageCode: "zh-TW",
            unclassifiedLocationLabel: "未分類地點",
            seasonLabelFormatter: { $0 },
            yearMonthLabelFormatter: { y, m in "\(y)-\(m)" },
            timeZone: utc
        )
        XCTAssertEqual(locGroups.count, 2)
        XCTAssertEqual(locGroups[0].title, "富士山")
        XCTAssertEqual(locGroups[0].subtitle, "山梨縣")
        XCTAssertEqual(locGroups[1].title, "未分類地點")

        // Search by notes + source + starred
        let narrowFilter = RecordFilterState(query: "powder", sourceFilter: .recorded, starredOnly: true)
        let narrow = RecordOrganizer.filterTracks(
            tracks: tracks, filter: narrowFilter, resortMap: resortMap, languageCode: "zh-TW", timeZone: utc
        )
        XCTAssertEqual(narrow.map(\.id), ["t1"])

        // Routes filtering & location grouping
        let routes: [RouteRecord] = [
            RouteRecord(
                id: "r1", title: "Happo Black Line", activityType: "ski", resortId: "hakuba-happo-one",
                waypointsJson: "[]", totalDistance3dM: 3200, ascentM: 0, descentM: 700, verticalDropM: 700,
                estimatedDurationSec: 420, createdAtMs: epochUtc(2027, 1, 2),
                category: RecordCategory.resort3d, regionName: "長野縣", locationLabel: "白馬八方尾根", isStarred: true
            ),
            RouteRecord(
                id: "r2", title: "Tateyama Ridge", activityType: "hike", resortId: nil,
                waypointsJson: "[]", totalDistance3dM: 8400, ascentM: 900, descentM: 900, verticalDropM: 0,
                estimatedDurationSec: 18000, createdAtMs: epochUtc(2026, 10, 12),
                category: RecordCategory.explore, regionName: "富山縣", locationLabel: "立山"
            ),
        ]
        let filteredRoutes = RecordOrganizer.filterRoutes(
            routes: routes, filter: RecordFilterState(category: .explore), resortMap: resortMap, languageCode: "zh-TW", timeZone: utc
        )
        XCTAssertEqual(filteredRoutes.map(\.id), ["r2"])
        let routeGroups = RecordOrganizer.groupRoutes(
            routes: routes,
            filter: RecordFilterState(category: .all, groupBy: .location),
            resortMap: resortMap,
            languageCode: "zh-TW",
            unclassifiedLocationLabel: "未分類地點",
            seasonLabelFormatter: { $0 },
            yearMonthLabelFormatter: { y, m in "\(y)-\(m)" },
            timeZone: utc
        )
        XCTAssertEqual(routeGroups.count, 2)
        XCTAssertEqual(routeGroups[0].title, "白馬八方尾根")
    }

    func testGpxTrackAndRouteRoundTripPreserveSki3dMetadata() throws {
        let ts = epochUtc(2027, 1, 2)
        let track = makeTrack(
            id: "tk-ext",
            title: "八方尾根早鳥滑行",
            activityType: "ski",
            resortId: "hakuba-happo-one",
            startedAtMs: ts,
            category: RecordCategory.resort3d,
            regionName: "長野縣",
            locationLabel: "白馬八方尾根",
            notes: "雪況極佳 & 無風",
            isStarred: true
        )
        let pts = [
            TrackPoint(id: 0, trackId: "tk-ext", seq: 0, timestampMs: ts, lat: 36.700, lon: 137.818, rawGpsEleM: 1800, baroRelEleM: nil, speedMps: 10, accuracyM: 5, isPauseResumeBreak: false),
            TrackPoint(id: 1, trackId: "tk-ext", seq: 1, timestampMs: ts + 5000, lat: 36.698, lon: 137.820, rawGpsEleM: 1750, baroRelEleM: nil, speedMps: 12, accuracyM: 5, isPauseResumeBreak: false),
        ]
        let trackXml = GpxSerializer.serialize(track: track, points: pts)
        let imported = try TrackFileImporter.importData(
            Data(trackXml.utf8),
            fileExtension: "gpx",
            title: "fallback",
            activityType: "hike",
            resorts: sampleResorts
        )
        XCTAssertEqual(imported.track.title, "八方尾根早鳥滑行")
        XCTAssertEqual(imported.track.activityType, "ski")
        XCTAssertEqual(imported.track.category, RecordCategory.resort3d)
        XCTAssertEqual(imported.track.resortId, "hakuba-happo-one")
        XCTAssertEqual(imported.track.regionName, "長野縣")
        XCTAssertEqual(imported.track.locationLabel, "白馬八方尾根")
        XCTAssertEqual(imported.track.notes, "雪況極佳 & 無風")
        XCTAssertTrue(imported.track.isStarred)

        let wps = [
            RouteWaypoint(id: "w1", lat: 36.5758, lon: 137.6194, ele: 3003, name: "雄山", note: "神社"),
            RouteWaypoint(id: "w2", lat: 36.5800, lon: 137.6210, ele: 3015, name: "大汝山"),
        ]
        let route = RouteRecord(
            id: "rt-ext",
            title: "立山雄山縱走",
            activityType: "hike",
            resortId: nil,
            waypointsJson: RouteRecord.encodeWaypoints(wps),
            totalDistance3dM: 1200,
            ascentM: 100,
            descentM: 80,
            verticalDropM: 0,
            estimatedDurationSec: 3600,
            createdAtMs: ts,
            updatedAtMs: ts,
            category: RecordCategory.explore,
            regionName: "富山縣",
            locationLabel: "立山（大汝山）",
            notes: "攜帶冰爪",
            isStarred: true
        )
        let routeXml = RouteGpxSerializer.serialize(route: route)
        let parsedRoute = RouteGpxSerializer.parseGpxRoute(data: Data(routeXml.utf8))
        XCTAssertEqual(parsedRoute.title, "立山雄山縱走")
        XCTAssertEqual(parsedRoute.categoryHint, RecordCategory.explore)
        XCTAssertEqual(parsedRoute.activityTypeHint, "hike")
        XCTAssertNil(parsedRoute.resortIdHint)
        XCTAssertEqual(parsedRoute.regionNameHint, "富山縣")
        XCTAssertEqual(parsedRoute.locationLabelHint, "立山（大汝山）")
        XCTAssertEqual(parsedRoute.notesHint, "攜帶冰爪")
        XCTAssertTrue(parsedRoute.isStarredHint)
        XCTAssertEqual(parsedRoute.waypoints.count, 2)
    }

    func testBatchZipExporterCreatesCategorizedFoldersAndExtractsCleanly() throws {
        let tsSki = epochUtc(2027, 1, 2)
        let tsHike = epochUtc(2026, 10, 12)

        let ski1 = makeTrack(
            id: "s1", title: "白馬八方尾根", activityType: "ski", resortId: "hakuba-happo-one",
            startedAtMs: tsSki, category: RecordCategory.resort3d, regionName: "長野縣", locationLabel: "白馬八方尾根"
        )
        let ski2Dup = makeTrack(
            id: "s2", title: "白馬八方尾根", activityType: "ski", resortId: "hakuba-happo-one",
            startedAtMs: tsSki, category: RecordCategory.resort3d, regionName: "長野縣", locationLabel: "白馬八方尾根"
        )
        let hike1 = makeTrack(
            id: "h1", title: "立山縱走", activityType: "hike", resortId: nil,
            startedAtMs: tsHike, category: RecordCategory.explore, regionName: "富山縣", locationLabel: "立山"
        )
        let pts = [
            TrackPoint(id: 0, trackId: "s1", seq: 0, timestampMs: tsSki, lat: 36.700, lon: 137.818, rawGpsEleM: 1500, baroRelEleM: nil, speedMps: 8, accuracyM: 5, isPauseResumeBreak: false),
            TrackPoint(id: 1, trackId: "s1", seq: 1, timestampMs: tsSki + 2000, lat: 36.699, lon: 137.819, rawGpsEleM: 1480, baroRelEleM: nil, speedMps: 9, accuracyM: 5, isPauseResumeBreak: false),
        ]

        let zipData = GpxBatchZipExporter.buildTracksZipData(items: [(ski1, pts), (ski2Dup, pts), (hike1, pts)], timeZone: utc)
        let extractDir = FileManager.default.temporaryDirectory.appendingPathComponent("zip-tracks-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: extractDir) }

        try ZipExtractor.extract(data: zipData, to: extractDir)

        let p1 = extractDir.appendingPathComponent("3D雪場/2026-27/長野縣_白馬八方尾根/2027-01-02_白馬八方尾根.gpx")
        let p2 = extractDir.appendingPathComponent("3D雪場/2026-27/長野縣_白馬八方尾根/2027-01-02_白馬八方尾根_2.gpx")
        let p3 = extractDir.appendingPathComponent("探索登山規劃/2026/富山縣_立山/2026-10-12_立山縱走.gpx")
        XCTAssertTrue(FileManager.default.fileExists(atPath: p1.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: p2.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: p3.path))

        let reparsed = try TrackFileImporter.importData(
            try Data(contentsOf: p1),
            fileExtension: "gpx",
            title: "fallback",
            activityType: "hike",
            resorts: sampleResorts
        )
        XCTAssertEqual(reparsed.track.category, RecordCategory.resort3d)
        XCTAssertEqual(reparsed.track.resortId, "hakuba-happo-one")

        // Verify routes ZIP export & extraction
        let wps = [
            RouteWaypoint(id: "a", lat: 36.700, lon: 137.818, ele: 1800, name: "Top"),
            RouteWaypoint(id: "b", lat: 36.695, lon: 137.825, ele: 1200, name: "Mid"),
        ]
        let routeSki = RouteRecord(
            id: "rs1", title: "八方黑線規劃", activityType: "ski", resortId: "hakuba-happo-one",
            waypointsJson: RouteRecord.encodeWaypoints(wps),
            totalDistance3dM: 1000, ascentM: 0, descentM: 600, verticalDropM: 600,
            estimatedDurationSec: 180, createdAtMs: tsSki, updatedAtMs: tsSki,
            category: RecordCategory.resort3d, regionName: "長野縣", locationLabel: "白馬八方尾根"
        )
        let routeZip = GpxBatchZipExporter.buildRoutesZipData(items: [(routeSki, wps)], timeZone: utc)
        let routeExtractDir = FileManager.default.temporaryDirectory.appendingPathComponent("zip-routes-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: routeExtractDir) }
        try ZipExtractor.extract(data: routeZip, to: routeExtractDir)

        let rp = routeExtractDir.appendingPathComponent("3D雪場/規劃路線/2026-27/長野縣_白馬八方尾根/2027-01-02_八方黑線規劃.gpx")
        XCTAssertTrue(FileManager.default.fileExists(atPath: rp.path))
        let reparsedRoute = RouteGpxSerializer.parseGpxRoute(data: try Data(contentsOf: rp))
        XCTAssertEqual(reparsedRoute.categoryHint, RecordCategory.resort3d)
        XCTAssertEqual(reparsedRoute.resortIdHint, "hakuba-happo-one")
    }

    func testDatabaseMigratesLegacySchemaAndSupportsBatchOperations() async {
        let dbURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("skiresort3d-legacy-\(UUID().uuidString).sqlite")
        defer { try? FileManager.default.removeItem(at: dbURL) }

        // Manually build legacy schema without source/category/region_name/location_label/notes/is_starred/updated_at_ms
        var rawDb: OpaquePointer?
        XCTAssertEqual(sqlite3_open(dbURL.path, &rawDb), SQLITE_OK)
        let legacySql = """
        CREATE TABLE tracks (
            id TEXT PRIMARY KEY, title TEXT NOT NULL, activity_type TEXT NOT NULL, resort_id TEXT,
            start_time_ms INTEGER NOT NULL, end_time_ms INTEGER, is_recording INTEGER NOT NULL,
            point_count INTEGER NOT NULL, total_distance_m REAL NOT NULL, ski_descent_distance_m REAL NOT NULL,
            ski_vertical_drop_m REAL NOT NULL, ski_run_count INTEGER NOT NULL, lift_ascent_m REAL NOT NULL,
            walk_ascent_m REAL NOT NULL, hike_ascent_m REAL NOT NULL, hike_descent_m REAL NOT NULL,
            duration_sec INTEGER NOT NULL, moving_sec INTEGER NOT NULL, max_speed_kmh REAL NOT NULL,
            avg_speed_kmh REAL NOT NULL, min_ele_m REAL, max_ele_m REAL, dem_corrected INTEGER NOT NULL
        );
        CREATE TABLE routes (
            id TEXT PRIMARY KEY, title TEXT NOT NULL, activity_type TEXT NOT NULL, resort_id TEXT,
            waypoints_json TEXT NOT NULL, total_distance_3d_m REAL NOT NULL, ascent_m REAL NOT NULL,
            descent_m REAL NOT NULL, vertical_drop_m REAL NOT NULL, estimated_duration_sec INTEGER NOT NULL,
            created_at_ms INTEGER NOT NULL
        );
        INSERT INTO tracks VALUES ('legacy-ski','Legacy Ski','ski','niseko-united',1000,2000,0,1,100,100,50,1,0,0,0,0,10,10,30,20,900,950,0);
        INSERT INTO tracks VALUES ('legacy-hike','Legacy Hike','hike',NULL,3000,4000,0,1,200,0,0,0,0,0,80,0,20,20,5,4,500,580,0);
        INSERT INTO routes VALUES ('legacy-r1','Legacy Resort Route','ski','niseko-united','[]',500,0,100,100,60,5000);
        """
        XCTAssertEqual(sqlite3_exec(rawDb, legacySql, nil, nil, nil), SQLITE_OK)
        sqlite3_close(rawDb)

        // Open with SkiResortDatabase -> migration runs automatically
        let db = SkiResortDatabase(databaseURL: dbURL)
        let migratedTracks = await db.fetchTracks()
        XCTAssertEqual(migratedTracks.count, 2)
        XCTAssertEqual(migratedTracks.first(where: { $0.id == "legacy-ski" })?.category, RecordCategory.resort3d)
        XCTAssertEqual(migratedTracks.first(where: { $0.id == "legacy-hike" })?.category, RecordCategory.explore)

        let migratedRoutes = await db.fetchRoutes()
        XCTAssertEqual(migratedRoutes.count, 1)
        XCTAssertEqual(migratedRoutes.first?.category, RecordCategory.resort3d)
        XCTAssertEqual(migratedRoutes.first?.updatedAtMs, 5000)

        // Verify track point survives updateTrackMeta & batchUpdateTracksOrganization (no CASCADE wipe)
        await db.insertPoint(
            TrackPoint(
                id: 0, trackId: "legacy-ski", seq: 0, timestampMs: 1000, lat: 42.86, lon: 140.67,
                rawGpsEleM: 950, baroRelEleM: nil, speedMps: 5, accuracyM: 4, isPauseResumeBreak: false
            )
        )
        await db.updateTrackMeta(
            id: "legacy-ski",
            title: "Renamed Ski",
            category: RecordCategory.resort3d,
            resortId: "hakuba-happo-one",
            regionName: "長野縣",
            locationLabel: "白馬八方尾根",
            notes: "Nice snow"
        )
        await db.setTrackStarred(id: "legacy-ski", isStarred: true)
        let ptsAfterMeta = await db.fetchPoints(trackId: "legacy-ski")
        XCTAssertEqual(ptsAfterMeta.count, 1)

        await db.batchUpdateTracksOrganization(
            ids: ["legacy-hike"],
            category: RecordCategory.explore,
            resortId: nil,
            regionName: "富山縣",
            locationLabel: "立山"
        )
        let afterTracks = await db.fetchTracks()
        let updatedSki = afterTracks.first(where: { $0.id == "legacy-ski" })
        let updatedHike = afterTracks.first(where: { $0.id == "legacy-hike" })
        XCTAssertEqual(updatedSki?.title, "Renamed Ski")
        XCTAssertEqual(updatedSki?.isStarred, true)
        XCTAssertEqual(updatedSki?.notes, "Nice snow")
        XCTAssertEqual(updatedHike?.regionName, "富山縣")
        XCTAssertEqual(updatedHike?.locationLabel, "立山")

        // Verify batchUpdateRoutesOrganization preserves updatedAtMs
        await db.batchUpdateRoutesOrganization(
            ids: ["legacy-r1"],
            category: RecordCategory.explore,
            resortId: nil,
            regionName: "富山縣",
            locationLabel: "立山"
        )
        let updatedRoute = await db.fetchRoutes().first(where: { $0.id == "legacy-r1" })
        XCTAssertEqual(updatedRoute?.category, RecordCategory.explore)
        XCTAssertNil(updatedRoute?.resortId)
        XCTAssertEqual(updatedRoute?.regionName, "富山縣")
        XCTAssertEqual(updatedRoute?.locationLabel, "立山")
        XCTAssertEqual(updatedRoute?.updatedAtMs, 5000)

        await db.deleteTracks(ids: ["legacy-ski", "legacy-hike"])
        let remainingTracks = await db.fetchTracks()
        XCTAssertTrue(remainingTracks.isEmpty)
        let remainingPts = await db.fetchPoints(trackId: "legacy-ski")
        XCTAssertTrue(remainingPts.isEmpty)
    }

    func testWebWptOnlyRouteImportAndOutOfOrderTrackSortingAndZipFallback() throws {
        // Web <wpt>-only planned route GPX with <ski3d:*> metadata
        let webWptGpx = """
        <?xml version="1.0" encoding="UTF-8"?>
        <gpx version="1.1" creator="3D Ski Resort Route Planner" xmlns="http://www.topografix.com/GPX/1/1" xmlns:ski3d="https://skiresort3d.app/gpx/1">
          <metadata>
            <name>Web Wpt &amp; Route</name>
            <extensions>
              <ski3d:category>explore</ski3d:category>
              <ski3d:activityType>hike</ski3d:activityType>
              <ski3d:regionName>富山縣</ski3d:regionName>
              <ski3d:locationLabel>立山</ski3d:locationLabel>
              <ski3d:starred>true</ski3d:starred>
            </extensions>
          </metadata>
          <wpt lat="36.5758" lon="137.6194"><ele>3003</ele><name>Oyama</name><desc>Summit shrine</desc></wpt>
          <wpt lat="36.5800" lon="137.6210"><ele>3015</ele><name>Onanji</name></wpt>
        </gpx>
        """
        let parsedRoute = RouteGpxSerializer.parseGpxRoute(data: Data(webWptGpx.utf8))
        XCTAssertEqual(parsedRoute.title, "Web Wpt & Route")
        XCTAssertEqual(parsedRoute.categoryHint, RecordCategory.explore)
        XCTAssertEqual(parsedRoute.regionNameHint, "富山縣")
        XCTAssertEqual(parsedRoute.locationLabelHint, "立山")
        XCTAssertTrue(parsedRoute.isStarredHint)
        XCTAssertEqual(parsedRoute.waypoints.count, 2)
        XCTAssertEqual(parsedRoute.waypoints[0].name, "Oyama")
        XCTAssertEqual(parsedRoute.waypoints[0].note, "Summit shrine")

        // Out-of-order timestamps + invalid coordinates must be sorted & filtered
        let unorderedGpx = """
        <?xml version="1.0" encoding="UTF-8"?>
        <gpx version="1.1"><trk><name>OutOfOrder</name><trkseg>
          <trkpt lat="36.698" lon="137.820"><ele>1700</ele><time>2027-01-02T01:05:00Z</time></trkpt>
          <trkpt lat="95.0" lon="137.820"><ele>1700</ele><time>2027-01-02T01:02:00Z</time></trkpt>
          <trkpt lat="36.700" lon="200.0"><ele>1700</ele><time>2027-01-02T01:03:00Z</time></trkpt>
          <trkpt lat="36.700" lon="137.818"><ele>1800</ele><time>2027-01-02T01:00:00Z</time></trkpt>
        </trkseg></trk></gpx>
        """
        let imported = try TrackFileImporter.importData(
            Data(unorderedGpx.utf8),
            fileExtension: "gpx",
            title: "fallback",
            resorts: sampleResorts
        )
        XCTAssertEqual(imported.points.count, 2)
        XCTAssertLessThan(imported.points[0].timestampMs, imported.points[1].timestampMs)
        XCTAssertEqual(imported.track.startTimeMs, imported.points[0].timestampMs)
        XCTAssertEqual(imported.track.endTimeMs, imported.points[1].timestampMs)

        // Legacy resortId-only item should use resortMap fallback instead of 未分類地點
        let resortMap = Dictionary(uniqueKeysWithValues: sampleResorts.map { ($0.id, $0) })
        let legacyTrack = makeTrack(
            id: "legacy-zip-1",
            title: "../bad/path",
            activityType: "ski",
            resortId: "hakuba-happo-one",
            startedAtMs: epochUtc(2027, 1, 2),
            category: RecordCategory.resort3d,
            regionName: nil,
            locationLabel: nil
        )
        let entryPath = GpxBatchZipExporter.buildTrackZipEntryPath(
            track: legacyTrack,
            timeZone: utc,
            resortMap: resortMap
        )
        XCTAssertTrue(entryPath.contains("3D雪場/2026-27/長野縣_白馬八方尾根/"))
        XCTAssertFalse(entryPath.contains(".."))
        XCTAssertFalse(entryPath.contains("未分類地點"))
    }
}
