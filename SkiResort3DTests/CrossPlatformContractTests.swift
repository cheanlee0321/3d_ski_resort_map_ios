import XCTest
@testable import SkiResort3D

final class CrossPlatformContractTests: XCTestCase {
    func testSafetyRopePacketGoldenLayout() {
        let hash: UInt32 = 0x12345678
        let packet = SafetyRopePacket(
            teamHash: hash,
            memberSlot: 5,
            seq: 0xAB,
            ttl: 3,
            isCaptain: true,
            sosAlert: true,
            waitForMe: true,
            hasGps: true,
            lat: 42.862000,
            lon: 140.699000,
            eleM: 1200,
            ageSec: 12,
            batteryPct: 80
        )
        let bytes = [UInt8](packet.encode())
        XCTAssertEqual(bytes.count, 24)
        // Magic "SR"
        XCTAssertEqual(bytes[0], 0x53)
        XCTAssertEqual(bytes[1], 0x52)
        // Big-endian teamHash
        XCTAssertEqual(bytes[2], 0x12)
        XCTAssertEqual(bytes[3], 0x34)
        XCTAssertEqual(bytes[4], 0x56)
        XCTAssertEqual(bytes[5], 0x78)
        // Slot, seq, ttl, flags (all 4 bits set -> 0x0F)
        XCTAssertEqual(bytes[6], 5)
        XCTAssertEqual(bytes[7], 0xAB)
        XCTAssertEqual(bytes[8], 3)
        XCTAssertEqual(bytes[9], 0x0F)
        // CRC-8 integrity check
        XCTAssertEqual(bytes[23], SafetyRopePacket.crc8(bytes, count: 23))
    }

    func testRemotePacksManifestDecoding() throws {
        let sample = """
        {
          "schemaVersion": 1,
          "tag": "maps-v1",
          "baseUrl": "https://github.com/cheanlee0321/3d_ski_resort_map_android-releases/releases/download/maps-v1/",
          "totalPacks": 81,
          "packs": {
            "niseko-united": {
              "file": "niseko-united.zip",
              "sizeBytes": 8123456,
              "sha256": "deadbeef"
            }
          }
        }
        """.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(RemotePacksManifest.self, from: sample)
        XCTAssertEqual(decoded.tag, "maps-v1")
        XCTAssertEqual(decoded.totalPacks, 81)
        XCTAssertEqual(decoded.packs["niseko-united"]?.file, "niseko-united.zip")
        XCTAssertEqual(decoded.packs["niseko-united"]?.sizeBytes, 8_123_456)
        XCTAssertEqual(decoded.packs["niseko-united"]?.sha256, "deadbeef")
    }

    func testReplayTrackStrictMonotonicTimestamps() {
        let track = TrackRecord(
            id: "t-dup", title: "Dup", activityType: "ski", resortId: "niseko-united",
            startTimeMs: 1000, endTimeMs: 1000, isRecording: false, pointCount: 3,
            totalDistanceM: 0, skiDescentDistanceM: 0, skiVerticalDropM: 0, skiRunCount: 0,
            liftAscentM: 0, walkAscentM: 0, hikeAscentM: 0, hikeDescentM: 0,
            durationSec: 0, movingSec: 0, maxSpeedKmh: 0, avgSpeedKmh: 0,
            minEleM: nil, maxEleM: nil, demCorrected: false
        )
        let pts = [
            TrackPoint(id: 1, trackId: "t-dup", seq: 0, timestampMs: 1000, lat: 42.86, lon: 140.70, rawGpsEleM: 1000, baroRelEleM: nil, speedMps: nil, accuracyM: nil, isPauseResumeBreak: false),
            TrackPoint(id: 2, trackId: "t-dup", seq: 1, timestampMs: 1000, lat: 42.86, lon: 140.70, rawGpsEleM: 990, baroRelEleM: nil, speedMps: nil, accuracyM: nil, isPauseResumeBreak: false),
            TrackPoint(id: 3, trackId: "t-dup", seq: 2, timestampMs: 1000, lat: 42.86, lon: 140.70, rawGpsEleM: 980, baroRelEleM: nil, speedMps: nil, accuracyM: nil, isPauseResumeBreak: false),
        ]
        let payload = ReplayTrackPayload.build(track: track, points: pts, segments: [])
        XCTAssertEqual(payload.contract, "ride-replay-v1")
        XCTAssertEqual(payload.points.count, 3)
        XCTAssertTrue(payload.points[1][0] > payload.points[0][0])
        XCTAssertTrue(payload.points[2][0] > payload.points[1][0])
    }

    func testBundledCatalogContractWhenPresent() {
        let catalog = PackRepository.shared.loadCatalog(forceRefresh: true)
        // Skip only in minimal CI runs with empty placeholder catalog
        guard catalog.totalResorts > 0 else { return }
        XCTAssertGreaterThanOrEqual(catalog.totalResorts, 81)
        XCTAssertGreaterThanOrEqual(catalog.prefectures.count, 16)
        let bcIds = Set(catalog.resorts.filter(\.isBackcountry).map(\.id))
        for expected in ["sandanyama", "asahidake", "kurodake", "hakkoda", "gassan"] {
            XCTAssertTrue(bcIds.contains(expected), "Missing BC resort \(expected)")
        }
    }

    func testAppSettingsAndRouteWaypointDecodePartialLegacyJson() throws {
        // Older persisted AppSettings missing newer keys must still decode with defaults
        let emptySettings = try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8))
        XCTAssertEqual(emptySettings.language, AppSettings().language)
        let partialSettings = try JSONDecoder().decode(AppSettings.self, from: Data("{\"language\":\"ja\"}".utf8))
        XCTAssertEqual(partialSettings.language, .ja)

        // Web-originated RouteWaypoint omitting id and ele must decode without dropping the ski plan
        let partialWps = try JSONDecoder().decode([RouteWaypoint].self, from: Data("[{\"lat\":42.86,\"lon\":140.70}]".utf8))
        XCTAssertEqual(partialWps.count, 1)
        XCTAssertFalse(partialWps[0].id.isEmpty)
        XCTAssertEqual(partialWps[0].ele, 0.0, accuracy: 0.001)
    }
}
