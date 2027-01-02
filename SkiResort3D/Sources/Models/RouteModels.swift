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
    var updatedAtMs: Int64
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
        waypointsJson: String,
        totalDistance3dM: Double,
        ascentM: Double,
        descentM: Double,
        verticalDropM: Double,
        estimatedDurationSec: Int64,
        createdAtMs: Int64,
        updatedAtMs: Int64? = nil,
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
        self.waypointsJson = waypointsJson
        self.totalDistance3dM = totalDistance3dM
        self.ascentM = ascentM
        self.descentM = descentM
        self.verticalDropM = verticalDropM
        self.estimatedDurationSec = estimatedDurationSec
        self.createdAtMs = createdAtMs
        self.updatedAtMs = updatedAtMs ?? createdAtMs
        self.category = RecordCategory.normalize(category, resortId: resortId)
        self.regionName = regionName
        self.locationLabel = locationLabel
        self.notes = notes
        self.isStarred = isStarred
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let resortId = try c.decodeIfPresent(String.self, forKey: .resortId)
        let created = try c.decode(Int64.self, forKey: .createdAtMs)
        self.id = try c.decode(String.self, forKey: .id)
        self.title = try c.decode(String.self, forKey: .title)
        self.activityType = try c.decode(String.self, forKey: .activityType)
        self.resortId = resortId
        self.waypointsJson = try c.decode(String.self, forKey: .waypointsJson)
        self.totalDistance3dM = try c.decode(Double.self, forKey: .totalDistance3dM)
        self.ascentM = try c.decode(Double.self, forKey: .ascentM)
        self.descentM = try c.decode(Double.self, forKey: .descentM)
        self.verticalDropM = try c.decode(Double.self, forKey: .verticalDropM)
        self.estimatedDurationSec = try c.decode(Int64.self, forKey: .estimatedDurationSec)
        self.createdAtMs = created
        self.updatedAtMs = try c.decodeIfPresent(Int64.self, forKey: .updatedAtMs) ?? created
        let decodedCategory = try c.decodeIfPresent(String.self, forKey: .category)
        self.category = RecordCategory.normalize(decodedCategory, resortId: resortId)
        self.regionName = try c.decodeIfPresent(String.self, forKey: .regionName)
        self.locationLabel = try c.decodeIfPresent(String.self, forKey: .locationLabel)
        self.notes = try c.decodeIfPresent(String.self, forKey: .notes)
        self.isStarred = try c.decodeIfPresent(Bool.self, forKey: .isStarred) ?? false
    }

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
