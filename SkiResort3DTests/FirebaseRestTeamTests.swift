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
}
