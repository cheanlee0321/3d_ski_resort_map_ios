import Foundation
import Combine

protocol TeamBackend: AnyObject {
    var activeRoom: TeamRoom? { get }
    var joinedRooms: [TeamRoom] { get }
    var members: [TeamMember] { get }
    func createRoom(name: String, myName: String, location: BridgeLocationPayload?) -> TeamRoom
    func joinRoom(code: String, myName: String, location: BridgeLocationPayload?) -> TeamRoom
    func selectRoom(code: String) -> TeamRoom?
    func leaveRoom()
    func updateMyLocation(_ location: BridgeLocationPayload)
    func publishRoute(_ route: RouteRecord)
}

/// Offline-ready demo backend allowing full Team UI, QR sharing, and 3D WebView teammate overlay testing without Firebase setup.
@MainActor
final class LocalDemoTeamBackend: ObservableObject, TeamBackend {
    @Published private(set) var activeRoom: TeamRoom?
    @Published private(set) var joinedRooms: [TeamRoom] = []
    @Published private(set) var members: [TeamMember] = []

    private let palette = ["#00B4D8", "#FF6B6B", "#52B788", "#FFB703"]
    private var simTimer: Timer?
    private let myId = "ios-me"
    private var membersByCode: [String: [TeamMember]] = [:]

    func createRoom(name: String, myName: String, location: BridgeLocationPayload?) -> TeamRoom {
        saveCurrentMembers()
        let existingCodes = Set(joinedRooms.map { $0.inviteCode })
        var code = Self.generateInviteCode()
        while existingCodes.contains(code) {
            code = Self.generateInviteCode()
        }
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedMyName = myName.trimmingCharacters(in: .whitespacesAndNewlines)
        let room = TeamRoom(inviteCode: code, name: trimmedName.isEmpty ? "Ski Squad" : trimmedName, leaderId: myId, publishedRoute: nil)
        joinedRooms.append(room)
        setupDemoRoom(room, myName: trimmedMyName.isEmpty ? "Me" : trimmedMyName, location: location)
        return room
    }

    func joinRoom(code: String, myName: String, location: BridgeLocationPayload?) -> TeamRoom {
        let trimmedCode = code.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized: String
        if trimmedCode.lowercased().hasPrefix("team_") && FirebaseRestTeamClient.isSafeId(trimmedCode) {
            normalized = trimmedCode.lowercased()
        } else {
            normalized = TeamQrHelper.parseJoinCode(from: trimmedCode)
                ?? trimmedCode.uppercased()
        }
        let trimmedMyName = myName.trimmingCharacters(in: .whitespacesAndNewlines)
        if let existing = joinedRooms.first(where: { $0.inviteCode == normalized }) {
            return selectRoom(code: existing.inviteCode) ?? existing
        }
        saveCurrentMembers()
        let room = TeamRoom(inviteCode: normalized, name: "Team \(normalized)", leaderId: "demo-1", publishedRoute: nil)
        joinedRooms.append(room)
        setupDemoRoom(room, myName: trimmedMyName.isEmpty ? "Me" : trimmedMyName, location: location)
        return room
    }

    @discardableResult
    func selectRoom(code: String) -> TeamRoom? {
        let normalized = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard let target = joinedRooms.first(where: { $0.inviteCode == normalized }) else {
            return nil
        }
        if activeRoom?.inviteCode == target.inviteCode {
            return activeRoom
        }
        saveCurrentMembers()
        activeRoom = target
        members = membersByCode[target.inviteCode] ?? []
        ensureSimTimer()
        return target
    }

    func leaveRoom() {
        guard let leavingCode = activeRoom?.inviteCode else { return }
        joinedRooms.removeAll { $0.inviteCode == leavingCode }
        membersByCode.removeValue(forKey: leavingCode)
        if let next = joinedRooms.first {
            activeRoom = next
            members = membersByCode[next.inviteCode] ?? []
            ensureSimTimer()
        } else {
            simTimer?.invalidate()
            simTimer = nil
            activeRoom = nil
            members = []
        }
    }

    func updateMyLocation(_ location: BridgeLocationPayload) {
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        if let idx = members.firstIndex(where: { $0.id == myId }) {
            members[idx].lat = location.lat
            members[idx].lon = location.lon
            members[idx].ele = location.ele
            members[idx].heading = location.heading
            members[idx].updatedAtMs = now
            saveCurrentMembers()
        }
    }

    func publishRoute(_ route: RouteRecord) {
        activeRoom?.publishedRoute = route
        if let active = activeRoom, let idx = joinedRooms.firstIndex(where: { $0.inviteCode == active.inviteCode }) {
            joinedRooms[idx] = active
        }
    }

    func buildBridgePayloads() -> [BridgeTeammatePayload] {
        members.filter { $0.id != myId }.map { m in
            BridgeTeammatePayload(
                id: m.id,
                name: m.name,
                color: m.color,
                lat: m.lat,
                lon: m.lon,
                ele: m.ele,
                heading: m.heading,
                updatedAt: m.updatedAtMs
            )
        }
    }

    func buildDemoMultiReplay(
        anchorLat: Double? = nil,
        anchorLon: Double? = nil,
        anchorEle: Double? = nil
    ) -> BridgeMultiReplayPayload? {
        guard !members.isEmpty else { return nil }
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        var dLat = 0.0
        var dLon = 0.0
        var dEle = 0.0
        if let aLat = anchorLat, let aLon = anchorLon, let first = members.first {
            let distM = GeoUtils.haversineDistanceMeters(lat1: first.lat, lon1: first.lon, lat2: aLat, lon2: aLon)
            if distM > 25_000 {
                dLat = aLat - first.lat
                dLon = aLon - first.lon
                if let aEle = anchorEle {
                    dEle = aEle - (first.ele ?? aEle)
                }
            }
        }
        let tracks: [(memberId: String, name: String, color: String, points: [TrackPoint])] = members.enumerated().map { idx, m in
            let pts: [TrackPoint] = (0...20).map { step in
                let offset = Double(step) * 0.00018
                return TrackPoint(
                    id: Int64(step),
                    trackId: "demo-\(m.id)",
                    seq: step,
                    timestampMs: nowMs + Int64(step * 2000),
                    lat: (m.lat + dLat) - offset + Double(idx) * 0.00005,
                    lon: (m.lon + dLon) + offset * 0.6,
                    rawGpsEleM: (m.ele ?? 1000) + dEle - Double(step * 8),
                    baroRelEleM: nil,
                    speedMps: 9.0,
                    accuracyM: 5.0,
                    isPauseResumeBreak: false
                )
            }
            return (m.id, m.name, m.color, pts)
        }
        return TeamTrackMerger.merge(title: activeRoom?.name ?? "Team Replay", tracks: tracks)
    }

    private func saveCurrentMembers() {
        if let code = activeRoom?.inviteCode {
            membersByCode[code] = members
        }
    }

    private func ensureSimTimer() {
        if simTimer == nil {
            simTimer = Timer.scheduledTimer(withTimeInterval: 5.0, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    self?.stepSimulatedPeers()
                }
            }
        }
    }

    private func setupDemoRoom(_ room: TeamRoom, myName: String, location: BridgeLocationPayload?) {
        activeRoom = room
        let baseLat = location?.lat ?? 42.862
        let baseLon = location?.lon ?? 140.699
        let baseEle = location?.ele ?? 950.0
        let now = Int64(Date().timeIntervalSince1970 * 1000)

        members = [
            TeamMember(id: myId, name: myName.isEmpty ? "Me" : myName, color: palette[0], lat: baseLat, lon: baseLon, ele: baseEle, heading: location?.heading, updatedAtMs: now, isLeader: room.leaderId == myId),
            TeamMember(id: "demo-1", name: "Kenji", color: palette[1], lat: baseLat + 0.0014, lon: baseLon - 0.0011, ele: baseEle + 42, heading: 140, updatedAtMs: now, isLeader: room.leaderId == "demo-1"),
            TeamMember(id: "demo-2", name: "Yuki", color: palette[2], lat: baseLat - 0.0009, lon: baseLon + 0.0016, ele: baseEle - 35, heading: 215, updatedAtMs: now, isLeader: false),
        ]
        membersByCode[room.inviteCode] = members
        ensureSimTimer()
    }

    private func stepSimulatedPeers() {
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        for i in members.indices where members[i].id != myId {
            members[i].lat += Double.random(in: -0.00025...0.00025)
            members[i].lon += Double.random(in: -0.00025...0.00025)
            members[i].updatedAtMs = now
        }
        saveCurrentMembers()
    }

    static func generateInviteCode() -> String {
        let chars = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        return String((0..<6).map { _ in chars.randomElement()! })
    }

    deinit {
        simTimer?.invalidate()
    }
}
