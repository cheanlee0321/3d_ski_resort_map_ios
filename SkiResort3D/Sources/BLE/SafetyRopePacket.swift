import Foundation
import CryptoKit

/// Byte-for-byte 24-byte big-endian BLE Safety Rope packet compatible with Android (`0x5352` "SR").
struct SafetyRopePacket: Equatable {
    let teamHash: UInt32
    let memberSlot: Int
    let seq: Int
    let ttl: Int
    let isCaptain: Bool
    let sosAlert: Bool
    let waitForMe: Bool
    let hasGps: Bool
    let lat: Double
    let lon: Double
    let eleM: Int
    let ageSec: Int
    let batteryPct: Int?

    static let manufacturerId: UInt16 = 0x5352
    static let packetSize = 24
    static let maxTtl = 3
    static let magic0: UInt8 = 0x53 // 'S'
    static let magic1: UInt8 = 0x52 // 'R'
    static let batteryUnknown: UInt8 = 255

    static let flagCaptain: UInt8 = 0x01
    static let flagSos: UInt8 = 0x02
    static let flagWait: UInt8 = 0x04
    static let flagHasGps: UInt8 = 0x08

    func encode() -> Data {
        var bytes = [UInt8](repeating: 0, count: Self.packetSize)
        bytes[0] = Self.magic0
        bytes[1] = Self.magic1

        bytes[2] = UInt8((teamHash >> 24) & 0xFF)
        bytes[3] = UInt8((teamHash >> 16) & 0xFF)
        bytes[4] = UInt8((teamHash >> 8) & 0xFF)
        bytes[5] = UInt8(teamHash & 0xFF)

        bytes[6] = UInt8(memberSlot & 0x0F)
        bytes[7] = UInt8(seq & 0xFF)
        bytes[8] = UInt8(min(max(ttl, 0), Self.maxTtl))

        let validGps = hasGps && lat.isFinite && lon.isFinite
        var flags: UInt8 = 0
        if isCaptain { flags |= Self.flagCaptain }
        if sosAlert { flags |= Self.flagSos }
        if waitForMe { flags |= Self.flagWait }
        if validGps { flags |= Self.flagHasGps }
        bytes[9] = flags

        let latE6 = validGps ? Int32((min(max(lat, -90.0), 90.0) * 1_000_000.0).rounded()) : 0
        let lonE6 = validGps ? Int32((min(max(lon, -180.0), 180.0) * 1_000_000.0).rounded()) : 0
        writeInt32BE(&bytes, at: 10, value: latE6)
        writeInt32BE(&bytes, at: 14, value: lonE6)

        let clampedEle = Int16(min(max(eleM, -500), 9000))
        let eleU = UInt16(bitPattern: clampedEle)
        bytes[18] = UInt8((eleU >> 8) & 0xFF)
        bytes[19] = UInt8(eleU & 0xFF)

        let clampedAge = UInt16(min(max(ageSec, 0), 65535))
        bytes[20] = UInt8((clampedAge >> 8) & 0xFF)
        bytes[21] = UInt8(clampedAge & 0xFF)

        bytes[22] = batteryPct.map { UInt8(min(max($0, 0), 100)) } ?? Self.batteryUnknown
        bytes[23] = Self.crc8(bytes, count: 23)
        return Data(bytes)
    }

    static func decode(_ data: Data) -> SafetyRopePacket? {
        guard data.count == packetSize else { return nil }
        let bytes = [UInt8](data)
        guard bytes[0] == magic0, bytes[1] == magic1 else { return nil }
        guard bytes[23] == crc8(bytes, count: 23) else { return nil }

        let teamHash = (UInt32(bytes[2]) << 24) | (UInt32(bytes[3]) << 16) | (UInt32(bytes[4]) << 8) | UInt32(bytes[5])
        let slot = Int(bytes[6])
        guard (0...15).contains(slot) else { return nil }
        let seq = Int(bytes[7])
        let ttl = min(max(Int(bytes[8]), 0), maxTtl)
        let flags = bytes[9]
        let latE6 = readInt32BE(bytes, at: 10)
        let lonE6 = readInt32BE(bytes, at: 14)
        let eleU = (UInt16(bytes[18]) << 8) | UInt16(bytes[19])
        let eleM = Int(Int16(bitPattern: eleU))
        let ageSec = Int((UInt16(bytes[20]) << 8) | UInt16(bytes[21]))
        let batRaw = Int(bytes[22])
        let battery = (0...100).contains(batRaw) ? batRaw : nil

        return SafetyRopePacket(
            teamHash: teamHash,
            memberSlot: slot,
            seq: seq,
            ttl: ttl,
            isCaptain: (flags & flagCaptain) != 0,
            sosAlert: (flags & flagSos) != 0,
            waitForMe: (flags & flagWait) != 0,
            hasGps: (flags & flagHasGps) != 0,
            lat: Double(latE6) / 1_000_000.0,
            lon: Double(lonE6) / 1_000_000.0,
            eleM: eleM,
            ageSec: ageSec,
            batteryPct: battery
        )
    }

    static func computeTeamHash(ropeCode: String) -> UInt32 {
        let normalized = ropeCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let digest = Array(SHA256.hash(data: Data(normalized.utf8)))
        return (UInt32(digest[0]) << 24) | (UInt32(digest[1]) << 16) | (UInt32(digest[2]) << 8) | UInt32(digest[3])
    }

    static func crc8(_ bytes: [UInt8], count: Int) -> UInt8 {
        var crc: UInt8 = 0
        for i in 0..<count {
            crc ^= bytes[i]
            for _ in 0..<8 {
                if (crc & 0x80) != 0 {
                    crc = (crc << 1) ^ 0x07
                } else {
                    crc <<= 1
                }
            }
        }
        return crc
    }

    private func writeInt32BE(_ bytes: inout [UInt8], at idx: Int, value: Int32) {
        let u = UInt32(bitPattern: value)
        bytes[idx] = UInt8((u >> 24) & 0xFF)
        bytes[idx + 1] = UInt8((u >> 16) & 0xFF)
        bytes[idx + 2] = UInt8((u >> 8) & 0xFF)
        bytes[idx + 3] = UInt8(u & 0xFF)
    }

    private static func readInt32BE(_ bytes: [UInt8], at idx: Int) -> Int32 {
        let u = (UInt32(bytes[idx]) << 24)
            | (UInt32(bytes[idx + 1]) << 16)
            | (UInt32(bytes[idx + 2]) << 8)
            | UInt32(bytes[idx + 3])
        return Int32(bitPattern: u)
    }
}
