import Foundation

struct TrackRecord: Identifiable, Codable, Equatable {
    let id: String
    var title: String
    var activityType: String // "ski" | "hike"
    var resortId: String?
    var startTimeMs: Int64
    var endTimeMs: Int64?
    var isRecording: Bool
    var pointCount: Int
    var totalDistanceM: Double
    var skiDescentDistanceM: Double
    var skiVerticalDropM: Double
    var skiRunCount: Int
    var liftAscentM: Double
    var walkAscentM: Double
    var hikeAscentM: Double
    var hikeDescentM: Double
    var durationSec: Int64
    var movingSec: Int64
    var maxSpeedKmh: Double
    var avgSpeedKmh: Double
    var minEleM: Double?
    var maxEleM: Double?
    var demCorrected: Bool
}

struct TrackPoint: Identifiable, Codable, Equatable {
    let id: Int64
    let trackId: String
    let seq: Int
    let timestampMs: Int64
    let lat: Double
    let lon: Double
    let rawGpsEleM: Double?
    let baroRelEleM: Double?
    let speedMps: Double?
    let accuracyM: Double?
    let isPauseResumeBreak: Bool
}

struct TrackSegment: Identifiable, Codable, Equatable {
    let id: Int64
    let trackId: String
    let seq: Int
    let kind: String // "run" | "lift" | "walk" | "idle" | "moving" | "rest"
    let startTimeMs: Int64
    let endTimeMs: Int64
    let startSeq: Int
    let endSeq: Int
    let distanceM: Double
    let eleDeltaM: Double
    let maxSpeedKmh: Double
    let avgSpeedKmh: Double
}

struct BridgeLocationPayload: Codable, Equatable {
    let lat: Double
    let lon: Double
    let ele: Double?
    let heading: Double?
    let accuracy: Double?
}

struct ReplaySegmentPayload: Codable, Equatable {
    let n: Int
    let kind: String // "run" | "lift"
    let start: Int64
    let end: Int64
    let difficulty: String?
}

struct ReplayMediaPayload: Codable, Equatable {
    let id: String
    let t: Int64
    let kind: String
}

/// Matches 3d_ski_resort_map_web/src/core/androidBridge.ts `ride-replay-v1`.
struct ReplayTrackPayload: Codable, Equatable {
    let contract: String
    let timezone: String
    let resortSlugs: [String]
    let points: [[Double]] // [epochMs, lat, lon] strictly increasing timestamps
    let segments: [ReplaySegmentPayload]
    let media: [ReplayMediaPayload]

    static func build(
        track: TrackRecord,
        points: [TrackPoint],
        segments: [TrackSegment]
    ) -> ReplayTrackPayload {
        var strictlyIncreasingPoints: [[Double]] = []
        strictlyIncreasingPoints.reserveCapacity(points.count)
        var lastTs: Int64 = Int64.min
        for p in points {
            let ts = p.timestampMs > lastTs ? p.timestampMs : (lastTs + 1)
            lastTs = ts
            strictlyIncreasingPoints.append([Double(ts), p.lat, p.lon])
        }

        let replaySegments: [ReplaySegmentPayload] = segments.enumerated().compactMap { idx, seg in
            guard seg.kind == "run" || seg.kind == "lift" else { return nil }
            return ReplaySegmentPayload(
                n: idx + 1,
                kind: seg.kind,
                start: seg.startTimeMs,
                end: seg.endTimeMs,
                difficulty: nil
            )
        }

        return ReplayTrackPayload(
            contract: "ride-replay-v1",
            timezone: TimeZone.current.identifier,
            resortSlugs: track.resortId.map { [$0] } ?? [],
            points: strictlyIncreasingPoints,
            segments: replaySegments,
            media: []
        )
    }
}
