import Foundation

/// Exact wire schema matching Android's `FirebaseTeamBackend.kt` (`teams/{teamId}/locations/{uid}`).
struct FirebaseLiveLocation: Codable, Equatable, Identifiable {
    var id: String { uid }
    let uid: String
    let displayName: String
    let colorHex: String
    let lat: Double
    let lon: Double
    let ele: Double?
    let headingDeg: Double?
    let speedMps: Double?
    let updatedAtMs: Int64
}

enum FirebaseRestError: Error, LocalizedError {
    case invalidEndpoint(String)
    case httpError(Int)

    var errorDescription: String? {
        switch self {
        case .invalidEndpoint(let msg): return "Invalid Firebase RTDB URL: \(msg)"
        case .httpError(let code): return "Firebase RTDB HTTP \(code)"
        }
    }
}

/// Zero-dependency Firebase Realtime Database REST client for cross-platform iOS <-> Android live team locations.
final class FirebaseRestTeamClient {
    static let defaultIntervalSec: Int = 15
    static let minIntervalSec: Int = 1
    static let maxIntervalSec: Int = 30
    static let intervalOptionsSec: [Int] = [1, 3, 5, 15, 30]
    static let minDisplacementMeters: Double = 10.0
    static let heartbeatIntervalMs: Int64 = 60_000

    static func sanitizeIntervalSec(_ raw: Int) -> Int {
        min(max(raw, minIntervalSec), maxIntervalSec)
    }

    static func shouldPublishLocation(
        lastLat: Double?,
        lastLon: Double?,
        lastPublishedAtMs: Int64?,
        nextLat: Double,
        nextLon: Double,
        nowMs: Int64,
        minDisplacementMeters: Double = minDisplacementMeters,
        heartbeatIntervalMs: Int64 = heartbeatIntervalMs
    ) -> Bool {
        guard nextLat.isFinite && nextLon.isFinite else { return false }
        guard let lastLat, let lastLon, let lastPublishedAtMs, lastPublishedAtMs > 0,
              lastLat.isFinite && lastLon.isFinite else {
            return true
        }
        if nowMs - lastPublishedAtMs >= heartbeatIntervalMs {
            return true
        }
        let distanceMeters = GeoUtils.haversineDistanceMeters(
            lat1: lastLat,
            lon1: lastLon,
            lat2: nextLat,
            lon2: nextLon
        )
        return distanceMeters >= minDisplacementMeters
    }

    private static let safeIdPattern = try! NSRegularExpression(pattern: "^[A-Za-z0-9_-]{1,64}$")
    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    static func isSafeId(_ id: String) -> Bool {
        let range = NSRange(location: 0, length: id.utf16.count)
        return safeIdPattern.firstMatch(in: id, options: [], range: range) != nil
    }

    static func extractUidFromJwt(_ token: String?) -> String? {
        guard let raw = token?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        let segments = raw.split(separator: ".")
        guard segments.count == 3 else { return nil }
        var base64 = String(segments[1])
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let remainder = base64.count % 4
        if remainder != 0 {
            base64 += String(repeating: "=", count: 4 - remainder)
        }
        guard let payloadData = Data(base64Encoded: base64),
              let json = try? JSONSerialization.jsonObject(with: payloadData) as? [String: Any] else {
            return nil
        }
        let candidate = (json["user_id"] as? String) ?? (json["sub"] as? String)
        guard let uid = candidate?.trimmingCharacters(in: .whitespacesAndNewlines),
              !uid.isEmpty,
              isSafeId(uid) else {
            return nil
        }
        return uid
    }

    static func inferProjectId(from baseURL: String) -> String? {
        let trimmed = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let parsed = URL(string: trimmed),
              parsed.scheme?.lowercased() == "https",
              let host = parsed.host?.lowercased() else {
            return nil
        }
        if host.hasSuffix(".firebaseio.com") {
            let sub = String(host.dropLast(".firebaseio.com".count))
            let projectId = sub.hasSuffix("-default-rtdb")
                ? String(sub.dropLast("-default-rtdb".count))
                : sub
            return isSafeId(projectId) ? projectId : nil
        }
        if host.hasSuffix(".firebasedatabase.app") {
            let sub = String(host.dropLast(".firebasedatabase.app".count))
            if let range = sub.range(of: "-default-rtdb.") {
                let projectId = String(sub[..<range.lowerBound])
                return isSafeId(projectId) ? projectId : nil
            }
            if let first = sub.split(separator: ".").first {
                let projectId = String(first)
                return isSafeId(projectId) ? projectId : nil
            }
        }
        return nil
    }

    func resolveTeamId(baseURL: String, inviteCode: String, authToken: String?) async -> String {
        let trimmed = inviteCode.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.lowercased().hasPrefix("team_") && Self.isSafeId(trimmed) {
            return trimmed.lowercased()
        }
        let upper = trimmed.uppercased()
        guard upper.count == 6,
              upper.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }),
              let projectId = Self.inferProjectId(from: baseURL),
              let url = URL(string: "https://firestore.googleapis.com/v1/projects/\(projectId)/databases/(default)/documents/inviteCodes/\(upper)") else {
            return upper
        }
        var request = URLRequest(url: url, timeoutInterval: 8)
        request.httpMethod = "GET"
        if let token = authToken?.trimmingCharacters(in: .whitespacesAndNewlines), !token.isEmpty {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let fields = obj["fields"] as? [String: Any],
                  let teamIdField = fields["teamId"] as? [String: Any],
                  let resolved = teamIdField["stringValue"] as? String,
                  Self.isSafeId(resolved) else {
                return upper
            }
            return resolved
        } catch {
            return upper
        }
    }

    static func locationsEndpoint(
        baseURL: String,
        teamId: String,
        uid: String? = nil,
        authToken: String? = nil
    ) -> URL? {
        let trimmedBase = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !trimmedBase.isEmpty,
              let parsed = URL(string: trimmedBase),
              parsed.scheme?.lowercased() == "https",
              parsed.host != nil else {
            return nil
        }
        guard isSafeId(teamId) else { return nil }

        var path = "/teams/\(teamId)/locations"
        if let uid {
            guard isSafeId(uid) else { return nil }
            path += "/\(uid)"
        }
        path += ".json"

        var components = URLComponents(url: parsed, resolvingAgainstBaseURL: false)
        components?.path = path
        if let token = authToken?.trimmingCharacters(in: .whitespacesAndNewlines), !token.isEmpty {
            components?.queryItems = [URLQueryItem(name: "auth", value: token)]
        }
        return components?.url
    }

    static func parseLocationsMap(_ data: Data) throws -> [FirebaseLiveLocation] {
        let text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if text.isEmpty || text == "null" {
            return []
        }
        let dict = try JSONDecoder().decode([String: FirebaseLiveLocation].self, from: data)
        return dict.values.sorted { $0.uid < $1.uid }
    }

    func putMyLocation(
        baseURL: String,
        teamId: String,
        location: FirebaseLiveLocation,
        authToken: String? = nil
    ) async throws {
        guard let url = Self.locationsEndpoint(baseURL: baseURL, teamId: teamId, uid: location.uid, authToken: authToken) else {
            throw FirebaseRestError.invalidEndpoint(baseURL)
        }
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.httpMethod = "PUT"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(location)
        let (_, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw FirebaseRestError.httpError(http.statusCode)
        }
    }

    func deleteMyLocation(
        baseURL: String,
        teamId: String,
        uid: String,
        authToken: String? = nil
    ) async throws {
        guard let url = Self.locationsEndpoint(baseURL: baseURL, teamId: teamId, uid: uid, authToken: authToken) else {
            throw FirebaseRestError.invalidEndpoint(baseURL)
        }
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.httpMethod = "DELETE"
        let (_, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw FirebaseRestError.httpError(http.statusCode)
        }
    }

    func fetchLocations(
        baseURL: String,
        teamId: String,
        authToken: String? = nil
    ) async throws -> [FirebaseLiveLocation] {
        guard let url = Self.locationsEndpoint(baseURL: baseURL, teamId: teamId, authToken: authToken) else {
            throw FirebaseRestError.invalidEndpoint(baseURL)
        }
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.httpMethod = "GET"
        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw FirebaseRestError.httpError(http.statusCode)
        }
        return try Self.parseLocationsMap(data)
    }
}
