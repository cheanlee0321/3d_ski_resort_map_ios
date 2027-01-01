import Foundation

enum TeamTrackMerger {
    static func merge(
        title: String,
        tracks: [(memberId: String, name: String, color: String, points: [TrackPoint])]
    ) -> BridgeMultiReplayPayload? {
        var participants: [BridgeMultiReplayParticipant] = []
        var minMs = Int64.max
        var maxMs = Int64.min

        for entry in tracks {
            guard !entry.points.isEmpty else { continue }
            var pts: [[Double]] = []
            pts.reserveCapacity(entry.points.count)
            var lastTs = Int64.min
            for p in entry.points.sorted(by: { $0.timestampMs < $1.timestampMs }) {
                let ts = p.timestampMs > lastTs ? p.timestampMs : (lastTs + 1)
                lastTs = ts
                if ts < minMs { minMs = ts }
                if ts > maxMs { maxMs = ts }
                pts.append([Double(ts), p.lat, p.lon])
            }
            participants.append(
                BridgeMultiReplayParticipant(
                    id: entry.memberId,
                    name: entry.name,
                    color: entry.color,
                    points: pts
                )
            )
        }

        guard !participants.isEmpty, minMs <= maxMs else { return nil }
        return BridgeMultiReplayPayload(
            contract: "multi-replay-v1",
            title: title,
            startMs: minMs,
            endMs: maxMs,
            participants: participants
        )
    }
}
