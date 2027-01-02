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
    var source: String // "recorded" | "imported"
    var category: String // "resort3d" | "explore"
    var regionName: String?
    var locationLabel: String?
    var notes: String?
    var isStarred: Bool

    init(
        id: String,
        title: String,
        activityType: String,
        resortId: String?,
        startTimeMs: Int64,
        endTimeMs: Int64?,
        isRecording: Bool,
        pointCount: Int,
        totalDistanceM: Double,
        skiDescentDistanceM: Double,
        skiVerticalDropM: Double,
        skiRunCount: Int,
        liftAscentM: Double,
        walkAscentM: Double,
        hikeAscentM: Double,
        hikeDescentM: Double,
        durationSec: Int64,
        movingSec: Int64,
        maxSpeedKmh: Double,
        avgSpeedKmh: Double,
        minEleM: Double?,
        maxEleM: Double?,
        demCorrected: Bool,
        source: String = "recorded",
        category: String? = nil,
        regionName: String? = nil,
        locationLabel: String? = nil,
        notes: String? = nil,
        isStarred: Bool = false
    ) {
        self.id = id
        self.title = title
        self.activityType = activityType
        self.resortId = resortId
        self.startTimeMs = startTimeMs
        self.endTimeMs = endTimeMs
        self.isRecording = isRecording
        self.pointCount = pointCount
        self.totalDistanceM = totalDistanceM
        self.skiDescentDistanceM = skiDescentDistanceM
        self.skiVerticalDropM = skiVerticalDropM
        self.skiRunCount = skiRunCount
        self.liftAscentM = liftAscentM
        self.walkAscentM = walkAscentM
        self.hikeAscentM = hikeAscentM
        self.hikeDescentM = hikeDescentM
        self.durationSec = durationSec
        self.movingSec = movingSec
        self.maxSpeedKmh = maxSpeedKmh
        self.avgSpeedKmh = avgSpeedKmh
        self.minEleM = minEleM
        self.maxEleM = maxEleM
        self.demCorrected = demCorrected
        self.source = source
        self.category = RecordCategory.normalize(category, resortId: resortId)
        self.regionName = regionName
        self.locationLabel = locationLabel
        self.notes = notes
        self.isStarred = isStarred
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let resortId = try c.decodeIfPresent(String.self, forKey: .resortId)
        self.id = try c.decode(String.self, forKey: .id)
        self.title = try c.decode(String.self, forKey: .title)
        self.activityType = try c.decode(String.self, forKey: .activityType)
        self.resortId = resortId
        self.startTimeMs = try c.decode(Int64.self, forKey: .startTimeMs)
        self.endTimeMs = try c.decodeIfPresent(Int64.self, forKey: .endTimeMs)
        self.isRecording = try c.decode(Bool.self, forKey: .isRecording)
        self.pointCount = try c.decode(Int.self, forKey: .pointCount)
        self.totalDistanceM = try c.decode(Double.self, forKey: .totalDistanceM)
        self.skiDescentDistanceM = try c.decode(Double.self, forKey: .skiDescentDistanceM)
        self.skiVerticalDropM = try c.decode(Double.self, forKey: .skiVerticalDropM)
        self.skiRunCount = try c.decode(Int.self, forKey: .skiRunCount)
        self.liftAscentM = try c.decode(Double.self, forKey: .liftAscentM)
        self.walkAscentM = try c.decode(Double.self, forKey: .walkAscentM)
        self.hikeAscentM = try c.decode(Double.self, forKey: .hikeAscentM)
        self.hikeDescentM = try c.decode(Double.self, forKey: .hikeDescentM)
        self.durationSec = try c.decode(Int64.self, forKey: .durationSec)
        self.movingSec = try c.decode(Int64.self, forKey: .movingSec)
        self.maxSpeedKmh = try c.decode(Double.self, forKey: .maxSpeedKmh)
        self.avgSpeedKmh = try c.decode(Double.self, forKey: .avgSpeedKmh)
        self.minEleM = try c.decodeIfPresent(Double.self, forKey: .minEleM)
        self.maxEleM = try c.decodeIfPresent(Double.self, forKey: .maxEleM)
        self.demCorrected = try c.decode(Bool.self, forKey: .demCorrected)
        self.source = try c.decodeIfPresent(String.self, forKey: .source) ?? "recorded"
        let decodedCategory = try c.decodeIfPresent(String.self, forKey: .category)
        self.category = RecordCategory.normalize(decodedCategory, resortId: resortId)
        self.regionName = try c.decodeIfPresent(String.self, forKey: .regionName)
        self.locationLabel = try c.decodeIfPresent(String.self, forKey: .locationLabel)
        self.notes = try c.decodeIfPresent(String.self, forKey: .notes)
        self.isStarred = try c.decodeIfPresent(Bool.self, forKey: .isStarred) ?? false
    }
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
