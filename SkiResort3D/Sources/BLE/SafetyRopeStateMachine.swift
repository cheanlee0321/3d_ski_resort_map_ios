import Foundation

enum RopeProximity: String, Equatable {
    case near
    case caution
    case far
    case lost
}

struct SafetyRopePeer: Identifiable, Equatable {
    var id: Int { memberSlot }
    let memberSlot: Int
    var lastSeq: Int
    var lastSeenMs: Int64
    var rssi: Int
    var distanceM: Double?
    var packet: SafetyRopePacket
    var proximity: RopeProximity
}

final class SafetyRopeStateMachine {
    private(set) var peers: [Int: SafetyRopePeer] = [:]
    let expectedTeamHash: UInt32
    let mySlot: Int?
    let cautionDistanceM: Double
    let farDistanceM: Double
    let lostTimeoutMs: Int64

    init(
        expectedTeamHash: UInt32,
        mySlot: Int? = nil,
        cautionDistanceM: Double = 80.0,
        farDistanceM: Double = 200.0,
        lostTimeoutMs: Int64 = 45_000
    ) {
        self.expectedTeamHash = expectedTeamHash
        self.mySlot = mySlot
        self.cautionDistanceM = cautionDistanceM
        self.farDistanceM = farDistanceM
        self.lostTimeoutMs = lostTimeoutMs
    }

    @discardableResult
    func ingest(
        packet: SafetyRopePacket,
        rssi: Int,
        nowMs: Int64,
        myLocation: BridgeLocationPayload?
    ) -> Bool {
        guard packet.teamHash == expectedTeamHash else { return false }
        if let mySlot, packet.memberSlot == mySlot { return false }
        if let existing = peers[packet.memberSlot], (nowMs - existing.lastSeenMs) < 10_000 {
            let delta = (packet.seq - existing.lastSeq) & 0xFF
            if delta == 0 || delta >= 128 {
                return false
            }
        }

        let distanceM: Double?
        if packet.hasGps, let myLoc = myLocation {
            distanceM = GeoUtils.haversineDistanceMeters(lat1: myLoc.lat, lon1: myLoc.lon, lat2: packet.lat, lon2: packet.lon)
        } else {
            distanceM = nil
        }

        let proximity = classify(distanceM: distanceM, rssi: rssi)
        peers[packet.memberSlot] = SafetyRopePeer(
            memberSlot: packet.memberSlot,
            lastSeq: packet.seq,
            lastSeenMs: nowMs,
            rssi: rssi,
            distanceM: distanceM,
            packet: packet,
            proximity: proximity
        )
        return true
    }

    func pruneStale(nowMs: Int64) {
        for (slot, var peer) in peers {
            if (nowMs - peer.lastSeenMs) > lostTimeoutMs {
                peer.proximity = .lost
                peers[slot] = peer
            }
        }
    }

    func sortedPeers() -> [SafetyRopePeer] {
        peers.values.sorted { lhs, rhs in
            if lhs.packet.sosAlert != rhs.packet.sosAlert { return lhs.packet.sosAlert }
            return lhs.memberSlot < rhs.memberSlot
        }
    }

    private func classify(distanceM: Double?, rssi: Int) -> RopeProximity {
        if let d = distanceM {
            if d <= cautionDistanceM { return .near }
            if d <= farDistanceM { return .caution }
            return .far
        }
        if rssi >= -75 { return .near }
        if rssi >= -88 { return .caution }
        return .far
    }
}
