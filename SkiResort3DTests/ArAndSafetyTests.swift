import XCTest
@testable import SkiResort3D

final class ArAndSafetyTests: XCTestCase {
    func testArPeakMathCurvatureAndProjection() {
        let yotei = ArPeak(id: "mt-yotei", nameZh: "羊蹄山", nameJa: "羊蹄山", nameEn: "Mt. Yotei", lat: 42.8267, lon: 140.8114, elevationM: 1898)
        let pose = ObserverPose(lat: 42.862, lon: 140.699, elevationM: 1000, azimuthDeg: 113, pitchDeg: 4)
        let projected = ArPeakMath.projectPeaks(peaks: [yotei], pose: pose)
        XCTAssertEqual(projected.count, 1)
        XCTAssertGreaterThan(projected[0].distanceM, 9000)
        XCTAssertLessThan(projected[0].distanceM, 11000)
        XCTAssertTrue(projected[0].screenX > 0.2 && projected[0].screenX < 0.8)
    }

    func testSosMessageBuilderDecimalDmsAndTrilingual() {
        XCTAssertEqual(SosMessageBuilder.formatDecimal(lat: 42.862, lon: 140.699), "42.862000, 140.699000")
        XCTAssertTrue(SosMessageBuilder.formatDms(42.862, isLat: true).hasSuffix("N"))
        XCTAssertTrue(SosMessageBuilder.formatDms(140.699, isLat: false).hasSuffix("E"))

        let zh = SosMessageBuilder.buildSosMessage(
            resortName: "二世谷", lat: 42.862, lon: 140.699, elevationM: 1000,
            accuracyM: 8, batteryPct: 72, timestampMs: 1_700_000_000_000, localeCode: "zh-TW"
        )
        let ja = SosMessageBuilder.buildSosMessage(
            resortName: "ニセコ", lat: 42.862, lon: 140.699, elevationM: 1000,
            accuracyM: 8, batteryPct: 72, timestampMs: 1_700_000_000_000, localeCode: "ja"
        )
        let en = SosMessageBuilder.buildSosMessage(
            resortName: "Niseko", lat: 42.862, lon: 140.699, elevationM: 1000,
            accuracyM: 8, batteryPct: 72, timestampMs: 1_700_000_000_000, localeCode: "en"
        )
        XCTAssertTrue(zh.contains("SOS 緊急求助"))
        XCTAssertTrue(ja.contains("SOS 緊急救助要請"))
        XCTAssertTrue(en.contains("[SOS EMERGENCY]"))
        XCTAssertTrue(en.contains("https://maps.google.com/?q=42.862000,140.699000"))
    }
}
