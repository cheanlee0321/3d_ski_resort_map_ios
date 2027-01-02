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

    func testArPeakMathHandlesZeroVisiblePeaksAndDeoverlapsAdjacentPeaks() {
        let pose = ObserverPose(lat: 42.862, lon: 140.699, elevationM: 1000, azimuthDeg: 0, pitchDeg: 0)
        // Regression: 0 peaks or 0 visible peaks must NEVER crash on `1..<visible.count`
        XCTAssertTrue(ArPeakMath.projectPeaks(peaks: [], pose: pose).isEmpty)
        let behindPeak = ArPeak(id: "behind", nameZh: "南峰", nameJa: "南峰", nameEn: "South", lat: 42.76, lon: 140.699, elevationM: 1500)
        XCTAssertTrue(ArPeakMath.projectPeaks(peaks: [behindPeak], pose: pose).isEmpty)

        // Two overlapping peaks straight north should be vertically de-overlapped
        let p1 = ArPeak(id: "p1", nameZh: "峰A", nameJa: "峰A", nameEn: "Peak A", lat: 42.95, lon: 140.699, elevationM: 1600)
        let p2 = ArPeak(id: "p2", nameZh: "峰B", nameJa: "峰B", nameEn: "Peak B", lat: 42.955, lon: 140.700, elevationM: 1610)
        let projected = ArPeakMath.projectPeaks(peaks: [p1, p2], pose: pose)
        XCTAssertEqual(projected.count, 2)
        XCTAssertGreaterThanOrEqual(abs(projected[0].screenY - projected[1].screenY), 0.04)
    }

    func testSosMessageBuilderHandlesNonFiniteCoordinatesWithoutTrapping() {
        XCTAssertEqual(SosMessageBuilder.formatDms(.nan, isLat: true), "--")
        XCTAssertEqual(SosMessageBuilder.formatDms(.infinity, isLat: false), "--")
        let msg = SosMessageBuilder.buildSosMessage(
            resortName: "Niseko", lat: .nan, lon: .infinity, elevationM: .nan,
            accuracyM: nil, batteryPct: 50, timestampMs: 1_700_000_000_000, localeCode: "en"
        )
        XCTAssertFalse(msg.contains("nan"))
        XCTAssertFalse(msg.contains("inf"))
        XCTAssertFalse(msg.contains("maps.google.com"))
    }

    @MainActor
    func testWatchSessionManagerExtendFromExpiredDeadlineMovesIntoFuture() {
        let mgr = WatchSessionManager()
        defer { mgr.stopSession() }

        // Start a session, then persist an expired deadline (30 min ago) via reload
        mgr.startSession(label: "Backcountry", durationMinutes: 10)
        let expired = WatchSession(
            id: "expired-1",
            label: "Backcountry",
            startedAt: Date().addingTimeInterval(-3600),
            deadline: Date().addingTimeInterval(-1800)
        )
        if let data = try? JSONEncoder().encode(expired) {
            UserDefaults.standard.set(data, forKey: "skiresort3d.ios.watch_session.v1")
        }
        let reloaded = WatchSessionManager()
        defer { reloaded.stopSession() }
        XCTAssertLessThan(reloaded.remainingSec, 0)

        reloaded.extendSession(minutes: 15)
        XCTAssertGreaterThan(reloaded.remainingSec, 14 * 60, "Extending an expired session must base off Date(), not past deadline")
    }
}
