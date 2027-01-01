import Foundation

struct RouteWaypoint: Identifiable, Codable, Equatable {
    let id: String
    let lat: Double
    let lon: Double
    let ele: Double
    var name: String?
    var note: String?

    init(
        id: String = UUID().uuidString,
        lat: Double,
        lon: Double,
        ele: Double = 0,
        name: String? = nil,
        note: String? = nil
    ) {
        self.id = id
        self.lat = lat
        self.lon = lon
        self.ele = ele
        self.name = name
        self.note = note
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        self.lat = try c.decode(Double.self, forKey: .lat)
        self.lon = try c.decode(Double.self, forKey: .lon)
        self.ele = try c.decodeIfPresent(Double.self, forKey: .ele) ?? 0
        self.name = try c.decodeIfPresent(String.self, forKey: .name)
        self.note = try c.decodeIfPresent(String.self, forKey: .note)
    }
}

struct RouteMetrics: Equatable {
    let totalDistance3dM: Double
    let ascentM: Double
    let descentM: Double
    let verticalDropM: Double
    let estimatedDurationSec: Int64
}

struct RouteRecord: Identifiable, Codable, Equatable {
    let id: String
    var title: String
    var activityType: String // "ski" | "hike"
    var resortId: String?
    var waypointsJson: String
    var totalDistance3dM: Double
    var ascentM: Double
    var descentM: Double
    var verticalDropM: Double
    var estimatedDurationSec: Int64
    var createdAtMs: Int64

    var waypoints: [RouteWaypoint] {
        guard let data = waypointsJson.data(using: .utf8),
              let decoded = try? JSONDecoder().decode([RouteWaypoint].self, from: data) else {
            return []
        }
        return decoded
    }

    static func encodeWaypoints(_ waypoints: [RouteWaypoint]) -> String {
        guard let data = try? JSONEncoder().encode(waypoints),
              let json = String(data: data, encoding: .utf8) else {
            return "[]"
        }
        return json
    }
}

struct BridgeNavOverlayPayload: Codable, Equatable {
    let routeId: String
    let title: String
    let activityType: String
    let waypoints: [RouteWaypoint]
    let activeWaypointIndex: Int
}

struct ReliveProjectRecord: Identifiable, Codable, Equatable {
    let id: String
    var title: String
    var payloadJson: String
    var updatedAtMs: Int64
}

enum PlanInteractionMode: String, CaseIterable, Identifiable {
    case browse
    case tap
    case draw

    var id: String { rawValue }
}
