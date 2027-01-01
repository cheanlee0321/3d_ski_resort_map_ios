import XCTest
@testable import SkiResort3D

final class BleAndTeamTests: XCTestCase {
    func testSafetyRopePacketRoundTripAndCrc() {
        let hash = SafetyRopePacket.computeTeamHash(ropeCode: "snow01")
        let pkt = SafetyRopePacket(
            teamHash: hash,
            memberSlot: 3,
            seq: 42,
            ttl: 2,
            isCaptain: false,
            sosAlert: true,
            waitForMe: true,
            hasGps: true,
            lat: 42.862123,
            lon: 140.699456,
            eleM: 1125,
            ageSec: 7,
            batteryPct: 84
        )
        let encoded = pkt.encode()
        XCTAssertEqual(encoded.count, 24)
        let decoded = SafetyRopePacket.decode(encoded)
        XCTAssertNotNil(decoded)
        XCTAssertEqual(decoded?.teamHash, hash)
        XCTAssertEqual(decoded?.memberSlot, 3)
        XCTAssertEqual(decoded?.seq, 42)
        XCTAssertEqual(decoded?.sosAlert, true)
        XCTAssertEqual(decoded?.waitForMe, true)
        XCTAssertEqual(decoded?.eleM, 1125)
        XCTAssertEqual(decoded?.batteryPct, 84)
        XCTAssertEqual(decoded?.lat ?? 0, 42.862123, accuracy: 0.000001)

        // Corrupt 1 byte -> must fail CRC8
        var corrupted = encoded
        corrupted[10] ^= 0xFF
        XCTAssertNil(SafetyRopePacket.decode(corrupted))
    }

    func testSafetyRopeStateMachineDedupAndProximity() {
        let hash = SafetyRopePacket.computeTeamHash(ropeCode: "TEAM99")
        let sm = SafetyRopeStateMachine(expectedTeamHash: hash)
        let pkt = SafetyRopePacket(
            teamHash: hash, memberSlot: 1, seq: 1, ttl: 3,
            isCaptain: false, sosAlert: false, waitForMe: false, hasGps: true,
            lat: 42.862, lon: 140.699, eleM: 1000, ageSec: 0, batteryPct: 90
        )
        let myLoc = BridgeLocationPayload(lat: 42.862, lon: 140.699, ele: 1000, heading: 0, accuracy: 5)
        XCTAssertTrue(sm.ingest(packet: pkt, rssi: -65, nowMs: 1000, myLocation: myLoc))
        XCTAssertFalse(sm.ingest(packet: pkt, rssi: -65, nowMs: 2000, myLocation: myLoc))
        XCTAssertEqual(sm.sortedPeers().first?.proximity, .near)
    }

    func testTeamTrackMergerBuildsMultiReplayPayload() {
        let p1 = TrackPoint(id: 1, trackId: "a", seq: 0, timestampMs: 1000, lat: 42.86, lon: 140.70, rawGpsEleM: 1000, baroRelEleM: nil, speedMps: 5, accuracyM: 5, isPauseResumeBreak: false)
        let p2 = TrackPoint(id: 2, trackId: "b", seq: 0, timestampMs: 2000, lat: 42.861, lon: 140.701, rawGpsEleM: 980, baroRelEleM: nil, speedMps: 6, accuracyM: 5, isPauseResumeBreak: false)
        let merged = TeamTrackMerger.merge(title: "Group Run", tracks: [("m1", "A", "#00B4D8", [p1]), ("m2", "B", "#FF6B6B", [p2])])
        XCTAssertEqual(merged?.contract, "multi-replay-v1")
        XCTAssertEqual(merged?.participants.count, 2)
        XCTAssertEqual(merged?.startMs, 1000)
        XCTAssertEqual(merged?.endMs, 2000)
    }

    func testTeamQrParseJoinCode() {
        XCTAssertEqual(TeamQrHelper.parseJoinCode(from: "skiresort3d://join/ab12cd"), "AB12CD")
        XCTAssertEqual(TeamQrHelper.parseJoinCode(from: "xy78zw"), "XY78ZW")
        XCTAssertNil(TeamQrHelper.parseJoinCode(from: "https://example.com"))
    }

    @MainActor
    func testLocalDemoTeamBackendMultiRoomSwitchAndLeave() {
        let backend = LocalDemoTeamBackend()
        let roomA = backend.createRoom(name: "Alpha", myName: "Me", location: nil)
        let roomB = backend.joinRoom(code: "DEMO26", myName: "Me", location: nil)

        XCTAssertEqual(backend.joinedRooms.count, 2)
        XCTAssertEqual(backend.activeRoom?.inviteCode, roomB.inviteCode)

        // Re-joining an existing room code switches without duplicating
        let rejoinedA = backend.joinRoom(code: roomA.inviteCode.lowercased(), myName: "Me", location: nil)
        XCTAssertEqual(rejoinedA.inviteCode, roomA.inviteCode)
        XCTAssertEqual(backend.joinedRooms.count, 2)
        XCTAssertEqual(backend.activeRoom?.inviteCode, roomA.inviteCode)

        // Explicit select switches back to room B
        let selectedB = backend.selectRoom(code: "DEMO26")
        XCTAssertEqual(selectedB?.inviteCode, roomB.inviteCode)
        XCTAssertEqual(backend.activeRoom?.inviteCode, roomB.inviteCode)
        XCTAssertNil(backend.selectRoom(code: "NOPE00"))

        // Pasting full deep link normalizes and deduplicates against existing DEMO26 room
        let rejoinedBLink = backend.joinRoom(code: "skiresort3d://join/demo26", myName: "Me", location: nil)
        XCTAssertEqual(rejoinedBLink.inviteCode, "DEMO26")
        XCTAssertEqual(backend.joinedRooms.count, 2)
        XCTAssertEqual(backend.activeRoom?.inviteCode, "DEMO26")

        // Leaving active room auto-switches to remaining room
        backend.leaveRoom()
        XCTAssertEqual(backend.joinedRooms.count, 1)
        XCTAssertEqual(backend.activeRoom?.inviteCode, roomA.inviteCode)

        // Leaving last room clears active room and members
        backend.leaveRoom()
        XCTAssertTrue(backend.joinedRooms.isEmpty)
        XCTAssertNil(backend.activeRoom)
        XCTAssertTrue(backend.members.isEmpty)
    }
}
