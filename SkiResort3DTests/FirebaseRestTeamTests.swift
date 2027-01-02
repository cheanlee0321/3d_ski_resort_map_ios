import XCTest
@testable import SkiResort3D

final class FirebaseRestTeamTests: XCTestCase {
    func testLocationsEndpointConstructionAndHttpsGuard() {
        let url = FirebaseRestTeamClient.locationsEndpoint(
            baseURL: "https://skiresort-demo.firebaseio.com/",
            teamId: "TEAM01",
            uid: "ios_user_1",
            authToken: "secret-tok"
        )
        XCTAssertEqual(
            url?.absoluteString,
            "https://skiresort-demo.firebaseio.com/teams/TEAM01/locations/ios_user_1.json?auth=secret-tok"
        )

        XCTAssertNil(FirebaseRestTeamClient.locationsEndpoint(baseURL: "http://insecure.firebaseio.com", teamId: "TEAM01"))
        XCTAssertNil(FirebaseRestTeamClient.locationsEndpoint(baseURL: "https://ok.firebaseio.com", teamId: "../evil"))
        XCTAssertNil(FirebaseRestTeamClient.locationsEndpoint(baseURL: "https://ok.firebaseio.com", teamId: "TEAM01", uid: "a/b"))
    }

    func testParseLocationsMapAndNullResponse() throws {
        XCTAssertEqual(try FirebaseRestTeamClient.parseLocationsMap(Data("null".utf8)), [])

        let json = """
        {
          "u1": {
            "uid": "u1",
            "displayName": "Kenji",
            "colorHex": "#FF6B6B",
            "lat": 42.862,
            "lon": 140.699,
            "ele": 1000.0,
            "headingDeg": 180.0,
            "speedMps": 8.5,
            "updatedAtMs": 1700000000000
          }
        }
        """.data(using: .utf8)!
        let parsed = try FirebaseRestTeamClient.parseLocationsMap(json)
        XCTAssertEqual(parsed.count, 1)
        XCTAssertEqual(parsed[0].uid, "u1")
        XCTAssertEqual(parsed[0].displayName, "Kenji")
        XCTAssertEqual(parsed[0].colorHex, "#FF6B6B")
        XCTAssertEqual(parsed[0].headingDeg, 180.0)
    }

    func testFirebaseLiveLocationJsonMatchesAndroidSchema() throws {
        let loc = FirebaseLiveLocation(
            uid: "ios-123",
            displayName: "Che-An",
            colorHex: "#00B4D8",
            lat: 42.86,
            lon: 140.70,
            ele: 950,
            headingDeg: 90,
            speedMps: 10,
            updatedAtMs: 1_700_000_000_123
        )
        let data = try JSONEncoder().encode(loc)
        let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        for key in ["uid", "displayName", "colorHex", "lat", "lon", "ele", "headingDeg", "speedMps", "updatedAtMs"] {
            XCTAssertNotNil(obj?[key], "Missing Android RTDB field '\(key)'")
        }
    }

    func testExtractUidFromJwtAndInferProjectId() async {
        // {"user_id":"firebase_uid_42"} base64url encoded
        let header = Data("{\"alg\":\"RS256\"}".utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        let payload = Data("{\"user_id\":\"firebase_uid_42\"}".utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        let fakeJwt = "\(header).\(payload).sig"
        XCTAssertEqual(FirebaseRestTeamClient.extractUidFromJwt(fakeJwt), "firebase_uid_42")
        XCTAssertNil(FirebaseRestTeamClient.extractUidFromJwt("not-a-jwt"))

        XCTAssertEqual(
            FirebaseRestTeamClient.inferProjectId(from: "https://my-ski-app-default-rtdb.firebaseio.com"),
            "my-ski-app"
        )
        XCTAssertEqual(
            FirebaseRestTeamClient.inferProjectId(from: "https://my-ski-app-default-rtdb.asia-southeast1.firebasedatabase.app"),
            "my-ski-app"
        )
        XCTAssertEqual(
            FirebaseRestTeamClient.inferProjectId(from: "https://my-ski-app.firebaseio.com/"),
            "my-ski-app"
        )

        let client = FirebaseRestTeamClient()
        let directTeamId = await client.resolveTeamId(
            baseURL: "https://my-ski-app.firebaseio.com",
            inviteCode: "TEAM_abc123",
            authToken: nil
        )
        XCTAssertEqual(directTeamId, "team_abc123")
    }

    func testLocationPublishPolicyAndSettingsDefault() throws {
        XCTAssertEqual(FirebaseRestTeamClient.defaultIntervalSec, 15)
        XCTAssertEqual(FirebaseRestTeamClient.intervalOptionsSec, [1, 3, 5, 15, 30])
        XCTAssertEqual(FirebaseRestTeamClient.sanitizeIntervalSec(0), 1)
        XCTAssertEqual(FirebaseRestTeamClient.sanitizeIntervalSec(1), 1)
        XCTAssertEqual(FirebaseRestTeamClient.sanitizeIntervalSec(15), 15)
        XCTAssertEqual(FirebaseRestTeamClient.sanitizeIntervalSec(30), 30)
        XCTAssertEqual(FirebaseRestTeamClient.sanitizeIntervalSec(99), 30)

        let baseLat = 42.8620
        let baseLon = 140.6990
        let baseTs: Int64 = 1_700_000_000_000

        // First fix publishes
        XCTAssertTrue(FirebaseRestTeamClient.shouldPublishLocation(
            lastLat: nil,
            lastLon: nil,
            lastPublishedAtMs: nil,
            nextLat: baseLat,
            nextLon: baseLon,
            nowMs: baseTs
        ))

        // ~3m within < 60s skips
        XCTAssertFalse(FirebaseRestTeamClient.shouldPublishLocation(
            lastLat: baseLat,
            lastLon: baseLon,
            lastPublishedAtMs: baseTs,
            nextLat: baseLat + 0.00003,
            nextLon: baseLon,
            nowMs: baseTs + 15_000
        ))

        // ~15m within < 60s publishes
        XCTAssertTrue(FirebaseRestTeamClient.shouldPublishLocation(
            lastLat: baseLat,
            lastLon: baseLon,
            lastPublishedAtMs: baseTs,
            nextLat: baseLat + 0.00014,
            nextLon: baseLon,
            nowMs: baseTs + 15_000
        ))

        // Stationary at >= 60s heartbeat publishes
        XCTAssertTrue(FirebaseRestTeamClient.shouldPublishLocation(
            lastLat: baseLat,
            lastLon: baseLon,
            lastPublishedAtMs: baseTs,
            nextLat: baseLat + 0.00002,
            nextLon: baseLon,
            nowMs: baseTs + 60_000
        ))

        // Non-finite coordinate skips
        XCTAssertFalse(FirebaseRestTeamClient.shouldPublishLocation(
            lastLat: baseLat,
            lastLon: baseLon,
            lastPublishedAtMs: baseTs,
            nextLat: .nan,
            nextLon: baseLon,
            nowMs: baseTs + 120_000
        ))

        // Legacy AppSettings JSON without teamLocationIntervalSec defaults to 15s
        let decoded = try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8))
        XCTAssertEqual(decoded.teamLocationIntervalSec, 15)
    }
}
