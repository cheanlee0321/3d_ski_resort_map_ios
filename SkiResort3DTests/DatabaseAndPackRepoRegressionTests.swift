import XCTest
@testable import SkiResort3D

final class DatabaseAndPackRepoRegressionTests: XCTestCase {
    private func makeTempDatabase() -> (SkiResortDatabase, URL) {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("skiresort3d-test-\(UUID().uuidString).sqlite")
        return (SkiResortDatabase(databaseURL: url), url)
    }

    func testTracksCascadeDeletePointsAndSegments() async {
        let (db, url) = makeTempDatabase()
        defer { try? FileManager.default.removeItem(at: url) }

        let track = TrackRecord(
            id: "track-1",
            title: "Morning Niseko",
            activityType: "ski",
            resortId: "niseko-united",
            startTimeMs: 1_700_000_000_000,
            endTimeMs: 1_700_000_060_000,
            isRecording: false,
            pointCount: 2,
            totalDistanceM: 500,
            skiDescentDistanceM: 500,
            skiVerticalDropM: 120,
            skiRunCount: 1,
            liftAscentM: 0,
            walkAscentM: 0,
            hikeAscentM: 0,
            hikeDescentM: 0,
            durationSec: 60,
            movingSec: 60,
            maxSpeedKmh: 45,
            avgSpeedKmh: 30,
            minEleM: 880,
            maxEleM: 1000,
            demCorrected: true
        )
        await db.upsertTrack(track)
        await db.insertPoint(TrackPoint(id: 0, trackId: "track-1", seq: 0, timestampMs: 1_700_000_000_000, lat: 42.862, lon: 140.699, rawGpsEleM: 1000, baroRelEleM: 0, speedMps: 10, accuracyM: 4, isPauseResumeBreak: false))
        await db.insertPoint(TrackPoint(id: 0, trackId: "track-1", seq: 1, timestampMs: 1_700_000_060_000, lat: 42.858, lon: 140.699, rawGpsEleM: 880, baroRelEleM: -120, speedMps: 12, accuracyM: 4, isPauseResumeBreak: false))
        await db.replaceSegments(trackId: "track-1", segments: [
            TrackSegment(id: 0, trackId: "track-1", seq: 0, kind: "run", startTimeMs: 1_700_000_000_000, endTimeMs: 1_700_000_060_000, startSeq: 0, endSeq: 1, distanceM: 500, eleDeltaM: -120, maxSpeedKmh: 45, avgSpeedKmh: 30),
        ])

        let fetchedTracks = await db.fetchTracks()
        let fetchedPoints = await db.fetchPoints(trackId: "track-1")
        let fetchedSegments = await db.fetchSegments(trackId: "track-1")
        XCTAssertEqual(fetchedTracks.count, 1)
        XCTAssertEqual(fetchedPoints.count, 2)
        XCTAssertEqual(fetchedSegments.count, 1)

        // Critical regression: re-upserting an existing track (e.g., saving final stats)
        // must use ON CONFLICT DO UPDATE and NEVER fire ON DELETE CASCADE to wipe points/segments!
        var updatedTrack = track
        updatedTrack.title = "Morning Niseko (Updated)"
        updatedTrack.totalDistanceM = 620
        updatedTrack.skiRunCount = 2
        await db.upsertTrack(updatedTrack)

        let tracksAfterUpsert = await db.fetchTracks()
        let pointsAfterUpsert = await db.fetchPoints(trackId: "track-1")
        let segmentsAfterUpsert = await db.fetchSegments(trackId: "track-1")
        XCTAssertEqual(tracksAfterUpsert.count, 1)
        XCTAssertEqual(tracksAfterUpsert.first?.title, "Morning Niseko (Updated)")
        XCTAssertEqual(tracksAfterUpsert.first?.totalDistanceM ?? 0, 620, accuracy: 0.01)
        XCTAssertEqual(pointsAfterUpsert.count, 2, "Re-upserting track wiped track_points via CASCADE!")
        XCTAssertEqual(segmentsAfterUpsert.count, 1, "Re-upserting track wiped track_segments via CASCADE!")

        // Regression: replaceSegments must ROLLBACK (not commit partial delete) when an FK violation occurs
        await db.replaceSegments(trackId: "track-1", segments: [
            TrackSegment(id: 0, trackId: "nonexistent-track-fk", seq: 0, kind: "run", startTimeMs: 0, endTimeMs: 1000, startSeq: 0, endSeq: 1, distanceM: 10, eleDeltaM: -5, maxSpeedKmh: 20, avgSpeedKmh: 15),
        ])
        let segmentsAfterFailedReplace = await db.fetchSegments(trackId: "track-1")
        XCTAssertEqual(segmentsAfterFailedReplace.count, 1, "Failed replaceSegments must roll back prior segments")

        await db.deleteTrack(id: "track-1")
        let afterTracks = await db.fetchTracks()
        let afterPoints = await db.fetchPoints(trackId: "track-1")
        let afterSegments = await db.fetchSegments(trackId: "track-1")
        XCTAssertTrue(afterTracks.isEmpty)
        XCTAssertTrue(afterPoints.isEmpty)
        XCTAssertTrue(afterSegments.isEmpty)
    }

    func testRoutesAndReliveProjectsCrud() async {
        let (db, url) = makeTempDatabase()
        defer { try? FileManager.default.removeItem(at: url) }

        let wps = [
            RouteWaypoint(id: "w1", lat: 42.862, lon: 140.699, ele: 1000, name: "Top"),
            RouteWaypoint(id: "w2", lat: 42.858, lon: 140.699, ele: 850, name: "Base"),
        ]
        let route = RouteRecord(
            id: "route-1",
            title: "Powder Line",
            activityType: "ski",
            resortId: "niseko-united",
            waypointsJson: RouteRecord.encodeWaypoints(wps),
            totalDistance3dM: 470,
            ascentM: 0,
            descentM: 150,
            verticalDropM: 150,
            estimatedDurationSec: 85,
            createdAtMs: 1_700_000_000_000
        )
        await db.upsertRoute(route)
        let routes = await db.fetchRoutes()
        XCTAssertEqual(routes.count, 1)
        XCTAssertEqual(routes.first?.waypoints.count, 2)

        await db.deleteRoute(id: "route-1")
        let routesAfterDelete = await db.fetchRoutes()
        XCTAssertTrue(routesAfterDelete.isEmpty)

        let project = ReliveProjectRecord(id: "relive-1", title: "Trip Video", payloadJson: "{\"ok\":true}", updatedAtMs: 1_700_000_000_000)
        await db.upsertReliveProject(project)
        let projects = await db.fetchReliveProjects()
        XCTAssertEqual(projects.count, 1)
        XCTAssertEqual(projects.first?.title, "Trip Video")

        await db.deleteReliveProject(id: "relive-1")
        let projectsAfterDelete = await db.fetchReliveProjects()
        XCTAssertTrue(projectsAfterDelete.isEmpty)
    }

    func testPackRepositoryPathTraversalRejected() {
        let repo = PackRepository.shared
        XCTAssertNil(repo.readPackAsset(resortId: "../evil", relativePath: "near.bin"))
        XCTAssertNil(repo.readPackAsset(resortId: "niseko-united", relativePath: "../../etc/passwd"))
        XCTAssertNil(repo.readPackAsset(resortId: "niseko-united", relativePath: ""))
    }
}
