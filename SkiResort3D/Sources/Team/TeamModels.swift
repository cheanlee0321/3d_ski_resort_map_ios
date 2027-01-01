import Foundation

struct TeamMember: Identifiable, Codable, Equatable {
    let id: String
    var name: String
    var color: String
    var lat: Double
    var lon: Double
    var ele: Double?
    var heading: Double?
    var updatedAtMs: Int64
    var isLeader: Bool
}

struct TeamRoom: Codable, Equatable {
    let inviteCode: String
    var name: String
    var leaderId: String
    var publishedRoute: RouteRecord?
}

struct BridgeTeammatePayload: Codable, Equatable {
    let id: String
    let name: String
    let color: String
    let lat: Double
    let lon: Double
    let ele: Double?
    let heading: Double?
    let updatedAt: Int64
}

struct BridgeMultiReplayParticipant: Codable, Equatable {
    let id: String
    let name: String
    let color: String
    let points: [[Double]] // [epochMs, lat, lon]
}

/// Matches `multi-replay-v1` in 3d_ski_resort_map_web/src/core/androidBridge.ts.
struct BridgeMultiReplayPayload: Codable, Equatable {
    let contract: String
    let title: String
    let startMs: Int64
    let endMs: Int64
    let participants: [BridgeMultiReplayParticipant]
}
