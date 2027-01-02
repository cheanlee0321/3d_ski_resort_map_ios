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

    func testResortDemGridLoadsNestedSki3dPackV1Manifest() throws {
        let repo = PackRepository.shared
        let tempId = "test-dem-\(UUID().uuidString.prefix(8).lowercased())"
        let packDir = repo.downloadedPackDir(resortId: tempId)
        try FileManager.default.createDirectory(at: packDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: packDir) }

        // Real ski3d-pack-v1 nested manifest schema: terrain.heightmap + terrain.backdrop
        let manifest = """
        {
          "format": "ski3d-pack-v1",
          "origin": { "lat": 42.862, "lon": 140.699 },
          "terrain": {
            "heightmap": { "url": "near.bin", "width": 2, "height": 2, "radius": 500, "scale": 0.1 },
            "backdrop": { "heightmapUrl": "far.bin", "width": 2, "radius": 2000, "scale": 0.1 }
          }
        }
        """
        try Data(manifest.utf8).write(to: packDir.appendingPathComponent("manifest.json"))

        func makeBin(_ values: [UInt16]) -> Data {
            var d = Data()
            for v in values {
                d.append(UInt8(v & 0xFF))
                d.append(UInt8((v >> 8) & 0xFF))
            }
            return d
        }
        // near: 800m everywhere; far: 600m everywhere
        try makeBin([8000, 8000, 8000, 8000]).write(to: packDir.appendingPathComponent("near.bin"))
        try makeBin([6000, 6000, 6000, 6000]).write(to: packDir.appendingPathComponent("far.bin"))

        let grid = ResortDemGrid.load(resortId: tempId, repository: repo)
        XCTAssertNotNil(grid, "ResortDemGrid.load must parse nested ski3d-pack-v1 terrain.heightmap/backdrop schema")
        XCTAssertNotNil(grid?.far)
        XCTAssertEqual(grid?.sampleElevationMeters(lat: 42.862, lon: 140.699) ?? -1, 800.0, accuracy: 0.5)
        // ~1km north of origin -> outside near (500m radius), inside far (2000m radius)
        XCTAssertEqual(grid?.sampleElevationMeters(lat: 42.871, lon: 140.699) ?? -1, 600.0, accuracy: 0.5)
    }
}
