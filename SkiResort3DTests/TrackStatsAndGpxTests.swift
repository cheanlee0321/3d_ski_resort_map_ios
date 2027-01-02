import XCTest
@testable import SkiResort3D

final class TrackStatsAndGpxTests: XCTestCase {
    private func makeTrack(type: String) -> TrackRecord {
        TrackRecord(
            id: "t1",
            title: "Test Track",
            activityType: type,
            resortId: "niseko-united",
            startTimeMs: 0,
            endTimeMs: 120_000,
            isRecording: false,
            pointCount: 0,
            totalDistanceM: 0,
            skiDescentDistanceM: 0,
            skiVerticalDropM: 0,
            skiRunCount: 0,
            liftAscentM: 0,
            walkAscentM: 0,
            hikeAscentM: 0,
            hikeDescentM: 0,
            durationSec: 0,
            movingSec: 0,
            maxSpeedKmh: 0,
            avgSpeedKmh: 0,
            minEleM: nil,
            maxEleM: nil,
            demCorrected: false
        )
    }

    func testSkiModeCountsRun() {
        var points: [TrackPoint] = []
        for i in 0...60 {
            let lat = 42.862 - Double(i) * 0.0001
            let ele = 1000.0 - Double(i) * 2.0
            points.append(
                TrackPoint(
                    id: Int64(i),
                    trackId: "t1",
                    seq: i,
                    timestampMs: Int64(i * 1000),
                    lat: lat,
                    lon: 140.699,
                    rawGpsEleM: ele,
                    baroRelEleM: nil,
                    speedMps: 11.0,
                    accuracyM: 5.0,
                    isPauseResumeBreak: false
                )
            )
        }
        let result = TrackStatsCalculator.compute(track: makeTrack(type: "ski"), points: points)
        XCTAssertEqual(result.updatedTrack.skiRunCount, 1)
        XCTAssertGreaterThan(result.updatedTrack.skiVerticalDropM, 80.0)
        XCTAssertGreaterThan(result.updatedTrack.totalDistanceM, 500.0)
    }

    func testHikeModeHysteresisAscent() {
        var points: [TrackPoint] = []
        for i in 0...40 {
            points.append(
                TrackPoint(
                    id: Int64(i),
                    trackId: "t1",
                    seq: i,
                    timestampMs: Int64(i * 2000),
                    lat: 36.7 + Double(i) * 0.00002,
                    lon: 137.8,
                    rawGpsEleM: 1200.0 + Double(i) * 1.5,
                    baroRelEleM: nil,
                    speedMps: 1.0,
                    accuracyM: 5.0,
                    isPauseResumeBreak: false
                )
            )
        }
        let result = TrackStatsCalculator.compute(track: makeTrack(type: "hike"), points: points)
        XCTAssertGreaterThan(result.updatedTrack.hikeAscentM, 40.0)
    }

    func testGpxSerializerIncludesMetadataAndPoints() {
        let track = makeTrack(type: "ski")
        let pt = TrackPoint(
            id: 1,
            trackId: "t1",
            seq: 0,
            timestampMs: 1_700_000_000_000,
            lat: 42.862,
            lon: 140.699,
            rawGpsEleM: 888.5,
            baroRelEleM: nil,
            speedMps: 5.0,
            accuracyM: 4.0,
            isPauseResumeBreak: false
        )
        let xml = GpxSerializer.serialize(track: track, points: [pt])
        XCTAssertTrue(xml.contains("<gpx version=\"1.1\""))
        XCTAssertTrue(xml.contains("<name>Test Track</name>"))
        XCTAssertTrue(xml.contains("lat=\"42.8620000\" lon=\"140.6990000\""))
        XCTAssertTrue(xml.contains("<ele>888.50</ele>"))
    }

    func testPauseBreakSplitsRunsAndExcludesPauseFromMovingSecAndAvgSpeed() {
        var points: [TrackPoint] = []
        // Run 1: 40s downhill (~440m, -80m ele, ~11 m/s = ~39.6 km/h)
        for i in 0...40 {
            points.append(
                TrackPoint(
                    id: Int64(i),
                    trackId: "t1",
                    seq: i,
                    timestampMs: Int64(i * 1000),
                    lat: 42.865 - Double(i) * 0.0001,
                    lon: 140.699,
                    rawGpsEleM: 1100.0 - Double(i) * 2.0,
                    baroRelEleM: nil,
                    speedMps: 11.0,
                    accuracyM: 4.0,
                    isPauseResumeBreak: false
                )
            )
        }
        // 15-minute lunch pause (900_000 ms), then Run 2 marked with isPauseResumeBreak = true
        let pauseOffsetMs: Int64 = 940_000
        for i in 0...40 {
            let seq = 41 + i
            points.append(
                TrackPoint(
                    id: Int64(seq),
                    trackId: "t1",
                    seq: seq,
                    timestampMs: pauseOffsetMs + Int64(i * 1000),
                    lat: 42.865 - Double(i) * 0.0001,
                    lon: 140.701,
                    rawGpsEleM: 1100.0 - Double(i) * 2.0,
                    baroRelEleM: nil,
                    speedMps: 11.0,
                    accuracyM: 4.0,
                    isPauseResumeBreak: i == 0
                )
            )
        }

        let result = TrackStatsCalculator.compute(track: makeTrack(type: "ski"), points: points)
        XCTAssertEqual(result.updatedTrack.skiRunCount, 2, "Pause break must split two runs instead of merging them")
        XCTAssertLessThan(result.updatedTrack.movingSec, 120, "15-min pause must not inflate movingSec")
        XCTAssertGreaterThan(result.updatedTrack.avgSpeedKmh, 25.0, "15-min pause must not crush avgSpeedKmh")
    }
}
