import XCTest
@testable import SkiResort3D

final class NavigationAndImporterTests: XCTestCase {
    func testBearingAndRelativeTurnAngle() {
        let east = NavigationEngine.initialBearingDeg(lat1: 42.86, lon1: 140.69, lat2: 42.86, lon2: 140.70)
        XCTAssertEqual(east, 90.0, accuracy: 0.5)
        XCTAssertEqual(NavigationEngine.relativeTurnAngleDeg(bearingToTargetDeg: 10, userHeadingDeg: 350), 20.0, accuracy: 0.001)
        XCTAssertEqual(NavigationEngine.relativeTurnAngleDeg(bearingToTargetDeg: 350, userHeadingDeg: 10), -20.0, accuracy: 0.001)
    }

    func testNavigationAutoAdvanceAndOffRoute() {
        let wps = [
            RouteWaypoint(id: "w1", lat: 42.8600, lon: 140.7000, ele: 1000),
            RouteWaypoint(id: "w2", lat: 42.8650, lon: 140.7000, ele: 800),
        ]
        let route = RouteRecord(
            id: "r1",
            title: "Test Ski Run",
            activityType: "ski",
            resortId: "niseko-united",
            waypointsJson: RouteRecord.encodeWaypoints(wps),
            totalDistance3dM: 580,
            ascentM: 0,
            descentM: 200,
            verticalDropM: 200,
            estimatedDurationSec: 105,
            createdAtMs: 0
        )
        var state = NavigationEngine.start(route: route, waypoints: wps)
        // At w1 -> auto-advance to w2
        state = NavigationEngine.update(state: state, location: BridgeLocationPayload(lat: 42.8600, lon: 140.7000, ele: 1000, heading: 0, accuracy: 5))
        XCTAssertEqual(state.targetIndex, 1)
        XCTAssertFalse(state.isOffRoute)

        // 150m east -> off-route
        state = NavigationEngine.update(state: state, location: BridgeLocationPayload(lat: 42.8625, lon: 140.7020, ele: 900, heading: 0, accuracy: 5))
        XCTAssertTrue(state.isOffRoute)
        XCTAssertGreaterThan(state.offRouteDistanceM, 50.0)
    }

    func testGpxAndTcxImport() throws {
        let gpx = """
        <?xml version="1.0" encoding="UTF-8"?>
        <gpx version="1.1"><trk><trkseg>
          <trkpt lat="42.862" lon="140.699"><ele>1000</ele><time>2026-12-30T01:00:00Z</time></trkpt>
          <trkpt lat="42.861" lon="140.699"><ele>960</ele><time>2026-12-30T01:00:10Z</time></trkpt>
        </trkseg></trk></gpx>
        """.data(using: .utf8)!
        let importedGpx = try TrackFileImporter.importData(gpx, fileExtension: "gpx", title: "Sample", activityType: "ski")
        XCTAssertEqual(importedGpx.points.count, 2)
        XCTAssertGreaterThan(importedGpx.track.totalDistanceM, 100.0)

        let tcx = """
        <TrainingCenterDatabase><Activities><Activity><Lap><Track>
          <Trackpoint><Time>2026-12-30T01:00:00Z</Time><Position><LatitudeDegrees>36.7</LatitudeDegrees><LongitudeDegrees>137.8</LongitudeDegrees></Position><AltitudeMeters>1500</AltitudeMeters></Trackpoint>
          <Trackpoint><Time>2026-12-30T01:00:20Z</Time><Position><LatitudeDegrees>36.701</LatitudeDegrees><LongitudeDegrees>137.8</LongitudeDegrees></Position><AltitudeMeters>1510</AltitudeMeters></Trackpoint>
        </Track></Lap></Activity></Activities></TrainingCenterDatabase>
        """.data(using: .utf8)!
        let importedTcx = try TrackFileImporter.importData(tcx, fileExtension: "tcx", title: "Hike", activityType: "hike")
        XCTAssertEqual(importedTcx.points.count, 2)
    }

    func testRouteGpxSerialization() {
        let wps = [RouteWaypoint(id: "w1", lat: 42.86, lon: 140.70, ele: 900, name: "Top")]
        let route = RouteRecord(
            id: "r2",
            title: "Morning Run",
            activityType: "ski",
            resortId: "niseko-united",
            waypointsJson: RouteRecord.encodeWaypoints(wps),
            totalDistance3dM: 0, ascentM: 0, descentM: 0, verticalDropM: 0, estimatedDurationSec: 0, createdAtMs: 0
        )
        let xml = RouteGpxSerializer.serialize(route: route)
        XCTAssertTrue(xml.contains("<rtept lat=\"42.8600000\" lon=\"140.7000000\">"))
        XCTAssertTrue(xml.contains("<name>Top</name>"))
    }

    func testEstimateRouteMetricsUphillHasZeroVerticalDrop() {
        let uphill = [
            RouteWaypoint(id: "w1", lat: 42.860, lon: 140.700, ele: 900),
            RouteWaypoint(id: "w2", lat: 42.865, lon: 140.700, ele: 1200),
            RouteWaypoint(id: "w3", lat: 42.870, lon: 140.700, ele: 1500),
        ]
        let metrics = NavigationEngine.estimateRouteMetrics(waypoints: uphill, activityType: "hike")
        XCTAssertEqual(metrics.ascentM, 600.0, accuracy: 0.1)
        XCTAssertEqual(metrics.descentM, 0.0, accuracy: 0.1)
        XCTAssertEqual(metrics.verticalDropM, 0.0, accuracy: 0.1, "Pure uphill route must not report ascent as vertical drop")
    }

    func testGpxMultiSegmentSetsPauseBreakIgnoresRteptAndInvalidCoords() throws {
        let gpx = """
        <?xml version="1.0" encoding="UTF-8"?>
        <gpx version="1.1">
          <rte>
            <rtept lat="35.000" lon="135.000"><ele>100</ele></rtept>
          </rte>
          <trk>
            <trkseg>
              <trkpt lat="42.862" lon="140.699"><ele>1000</ele><time>2026-12-30T01:00:00Z</time></trkpt>
              <trkpt lat="95.0" lon="140.699"><ele>990</ele><time>2026-12-30T01:00:05Z</time></trkpt>
              <trkpt lat="42.861" lon="140.699"><ele>960</ele><time>2026-12-30T01:00:10Z</time></trkpt>
            </trkseg>
            <trkseg>
              <trkpt lat="42.859" lon="140.699"><ele>900</ele><time>2026-12-30T01:15:00Z</time></trkpt>
            </trkseg>
          </trk>
        </gpx>
        """.data(using: .utf8)!
        let imported = try TrackFileImporter.importData(gpx, fileExtension: "gpx", title: "MultiSeg", activityType: "ski")
        XCTAssertEqual(imported.points.count, 3, "Must ignore rtept and drop out-of-range lat=95")
        XCTAssertFalse(imported.points[0].isPauseResumeBreak)
        XCTAssertFalse(imported.points[1].isPauseResumeBreak)
        XCTAssertTrue(imported.points[2].isPauseResumeBreak, "First point of second <trkseg> must set isPauseResumeBreak")
    }

    func testFitImporterHandlesDeveloperDataFieldsWithoutStreamMisalignment() throws {
        // Construct minimal valid FIT binary with header flag 0x20 (developer fields present)
        // Record globalNum = 20, fields: timestamp(253, 4B), lat(0, 4B), lon(1, 4B) + 1 dev field (4B)
        var body = Data()
        // Definition message: header 0x60 = 0x40 (def) | 0x20 (dev fields) | localType 0
        body.append(contentsOf: [0x60, 0x00, 0x00]) // reserved=0, arch=0 (little-endian)
        body.append(contentsOf: [20, 0])            // globalNum = 20 (record)
        body.append(3)                              // 3 standard fields
        body.append(contentsOf: [253, 4, 0x86])     // timestamp (uint32)
        body.append(contentsOf: [0, 4, 0x85])       // position_lat (sint32)
        body.append(contentsOf: [1, 4, 0x85])       // position_long (sint32)
        body.append(1)                              // 1 developer field
        body.append(contentsOf: [0, 4, 0])          // fieldNum=0, size=4 bytes, devIdx=0

        func appendLE32(_ v: UInt32) {
            body.append(UInt8(v & 0xFF))
            body.append(UInt8((v >> 8) & 0xFF))
            body.append(UInt8((v >> 16) & 0xFF))
            body.append(UInt8((v >> 24) & 0xFF))
        }
        let semiPerDeg = Double(1 << 31) / 180.0
        for i in 0..<2 {
            body.append(0x00) // data message localType 0
            appendLE32(UInt32(1_000_000 + i * 10))
            let latSemi = Int32((42.862 - Double(i) * 0.002) * semiPerDeg)
            let lonSemi = Int32((140.699 + Double(i) * 0.001) * semiPerDeg)
            appendLE32(UInt32(bitPattern: latSemi))
            appendLE32(UInt32(bitPattern: lonSemi))
            appendLE32(0xDEADBEEF) // 4-byte developer field payload
        }

        var fit = Data()
        fit.append(14)   // header size
        fit.append(0x20) // protocol version
        fit.append(contentsOf: [0x00, 0x08]) // profile version
        let dataSize = UInt32(body.count)
        fit.append(UInt8(dataSize & 0xFF))
        fit.append(UInt8((dataSize >> 8) & 0xFF))
        fit.append(UInt8((dataSize >> 16) & 0xFF))
        fit.append(UInt8((dataSize >> 24) & 0xFF))
        fit.append(contentsOf: Data(".FIT".utf8))
        fit.append(contentsOf: [0x00, 0x00]) // header CRC (optional 0)
        fit.append(body)
        fit.append(contentsOf: [0x00, 0x00]) // file CRC

        let imported = try TrackFileImporter.importData(fit, fileExtension: "fit", title: "Garmin Dev", activityType: "ski")
        XCTAssertEqual(imported.points.count, 2, "FIT parser must advance past developer field bytes to decode record #2")
        XCTAssertEqual(imported.points[0].lat, 42.862, accuracy: 0.001)
        XCTAssertEqual(imported.points[1].lat, 42.860, accuracy: 0.001)
    }
}
