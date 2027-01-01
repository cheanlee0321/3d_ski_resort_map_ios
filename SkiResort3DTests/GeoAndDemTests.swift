import XCTest
@testable import SkiResort3D

final class GeoAndDemTests: XCTestCase {
    func testHaversineDistanceKnownPair() {
        // Niseko to Sapporo is roughly 60-70 km
        let distKm = GeoUtils.haversineDistanceKm(lat1: 42.862, lon1: 140.699, lat2: 43.062, lon2: 141.354)
        XCTAssertGreaterThan(distKm, 55.0)
        XCTAssertLessThan(distKm, 75.0)
    }

    func testHeightGridBilinearInterpolation() {
        let grid = HeightGrid(
            data: [1000, 2000, 3000, 4000],
            width: 2,
            height: 2,
            minX: -10,
            maxX: 10,
            minZ: -10,
            maxZ: 10,
            scaleToMeters: 0.1
        )
        XCTAssertEqual(grid.sampleBilinear(x: 0, z: 0) ?? -1, 250.0, accuracy: 0.001)
        XCTAssertEqual(grid.sampleBilinear(x: -10, z: -10) ?? -1, 100.0, accuracy: 0.001)
        XCTAssertEqual(grid.sampleBilinear(x: 10, z: 10) ?? -1, 400.0, accuracy: 0.001)
        XCTAssertNil(grid.sampleBilinear(x: 11, z: 0))
    }

    func testParseUint16LittleEndian() {
        var data = Data()
        let values: [UInt16] = [1000, 2000, 3000, 4000]
        for v in values {
            data.append(UInt8(v & 0xFF))
            data.append(UInt8((v >> 8) & 0xFF))
        }
        let grid = ResortDemGrid.parseUint16LittleEndian(data: data, width: 2, height: 2, radiusMeters: 100, scaleToMeters: 0.1)
        XCTAssertNotNil(grid)
        XCTAssertEqual(grid?.sampleBilinear(x: 0, z: 0) ?? -1, 250.0, accuracy: 0.001)
    }

    func testResortIdValidation() {
        XCTAssertTrue(PackDownloadManager.isValidResortId("niseko-united"))
        XCTAssertTrue(PackDownloadManager.isValidResortId("hakuba_happo-1"))
        XCTAssertFalse(PackDownloadManager.isValidResortId("../evil"))
        XCTAssertFalse(PackDownloadManager.isValidResortId("UPPER"))
        XCTAssertFalse(PackDownloadManager.isValidResortId(""))
    }
}
