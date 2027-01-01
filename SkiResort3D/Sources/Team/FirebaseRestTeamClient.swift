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
    private static let safeIdPattern = try! NSRegularExpression(pattern: "^[A-Za-z0-9_-]{1,64}$")
    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    static func isSafeId(_ id: String) -> Bool {
        let range = NSRange(location: 0, length: id.utf16.count)
        return safeIdPattern.firstMatch(in: id, options: [], range: range) != nil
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
