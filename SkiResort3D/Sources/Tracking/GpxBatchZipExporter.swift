import Foundation
import Compression

/// Pure Swift ZIP archive builder for batch GPX export organized by:
///   - 3D雪場/<season>/<region_location>/<date>_<title>.gpx
///   - 探索登山規劃/<year>/<region_location>/<date>_<title>.gpx
///   - Routes placed under 規劃路線/ inside each category folder.
/// Uses Apple's Compression framework (raw DEFLATE, method 8) with Stored (method 0) fallback
/// and UTF-8 filename flag (0x0800) so both macOS/Windows Explorer and `ZipExtractor` read cleanly.
enum GpxBatchZipExporter {
    private static let localHeaderSignature: UInt32 = 0x0403_4B50
    private static let centralDirSignature: UInt32 = 0x0201_4B50
    private static let eocdSignature: UInt32 = 0x0605_4B50
    private static let utf8Flag: UInt16 = 0x0800

    private static func buildPlaceFolder(regionName: String?, locationLabel: String?) -> String {
        let reg = regionName.map { GpxSerializer.sanitizeFileSegment($0, maxLen: 20) } ?? ""
        let loc = locationLabel.map { GpxSerializer.sanitizeFileSegment($0, maxLen: 28) } ?? ""
        if !reg.isEmpty && !loc.isEmpty && reg != loc {
            return "\(reg)_\(loc)"
        } else if !loc.isEmpty {
            return loc
        } else if !reg.isEmpty {
            return reg
        } else {
            return "未分類地點"
        }
    }

    static func buildTrackZipEntryPath(
        track: TrackRecord,
        timeZone: TimeZone = .current,
        resortMap: [String: ResortItem] = [:]
    ) -> String {
        let cat = RecordOrganizer.effectiveCategory(track: track)
        let dateStr = RecordOrganizer.dateKey(epochMs: track.startTimeMs, timeZone: timeZone)
        let fallbackResort = track.resortId.flatMap { resortMap[$0] }
        let effectiveRegion = (track.regionName?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            ? track.regionName
            : fallbackResort?.regionName
        let effectiveLoc = (track.locationLabel?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            ? track.locationLabel
            : fallbackResort?.nameZh
        let placeFolder = buildPlaceFolder(regionName: effectiveRegion, locationLabel: effectiveLoc)
        let sanitizedTitle = GpxSerializer.sanitizeFileSegment(track.title, maxLen: 36)
        let titleSeg = sanitizedTitle.isEmpty ? "track_\(String(track.id.prefix(8)))" : sanitizedTitle
        let fileName = "\(dateStr)_\(titleSeg).gpx"
        if cat == RecordCategory.resort3d {
            let seasonFolder = RecordOrganizer.seasonKey(epochMs: track.startTimeMs, timeZone: timeZone)
                .replacingOccurrences(of: "/", with: "-")
            return "3D雪場/\(seasonFolder)/\(placeFolder)/\(fileName)"
        } else {
            let yearFolder = RecordOrganizer.yearKey(epochMs: track.startTimeMs, timeZone: timeZone)
            return "探索登山規劃/\(yearFolder)/\(placeFolder)/\(fileName)"
        }
    }

    static func buildRouteZipEntryPath(
        route: RouteRecord,
        timeZone: TimeZone = .current,
        resortMap: [String: ResortItem] = [:]
    ) -> String {
        let cat = RecordOrganizer.effectiveCategory(route: route)
        let dateStr = RecordOrganizer.dateKey(epochMs: route.updatedAtMs, timeZone: timeZone)
        let fallbackResort = route.resortId.flatMap { resortMap[$0] }
        let effectiveRegion = (route.regionName?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            ? route.regionName
            : fallbackResort?.regionName
        let effectiveLoc = (route.locationLabel?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            ? route.locationLabel
            : fallbackResort?.nameZh
        let placeFolder = buildPlaceFolder(regionName: effectiveRegion, locationLabel: effectiveLoc)
        let sanitizedTitle = GpxSerializer.sanitizeFileSegment(route.title, maxLen: 36)
        let titleSeg = sanitizedTitle.isEmpty ? "route_\(String(route.id.prefix(8)))" : sanitizedTitle
        let fileName = "\(dateStr)_\(titleSeg).gpx"
        if cat == RecordCategory.resort3d {
            let seasonFolder = RecordOrganizer.seasonKey(epochMs: route.updatedAtMs, timeZone: timeZone)
                .replacingOccurrences(of: "/", with: "-")
            return "3D雪場/規劃路線/\(seasonFolder)/\(placeFolder)/\(fileName)"
        } else {
            let yearFolder = RecordOrganizer.yearKey(epochMs: route.updatedAtMs, timeZone: timeZone)
            return "探索登山規劃/規劃路線/\(yearFolder)/\(placeFolder)/\(fileName)"
        }
    }

    private static func uniqueEntryPath(_ rawPath: String, usedPaths: inout Set<String>) -> String {
        if usedPaths.insert(rawPath).inserted {
            return rawPath
        }
        let base = rawPath.hasSuffix(".gpx") ? String(rawPath.dropLast(4)) : rawPath
        var idx = 2
        while true {
            let candidate = "\(base)_\(idx).gpx"
            if usedPaths.insert(candidate).inserted {
                return candidate
            }
            idx += 1
        }
    }

    static func buildTracksZipData(
        items: [(TrackRecord, [TrackPoint])],
        timeZone: TimeZone = .current,
        resortMap: [String: ResortItem] = [:]
    ) -> Data {
        var used = Set<String>()
        var entries: [(path: String, payload: Data)] = []
        entries.reserveCapacity(items.count)
        for (track, points) in items {
            let path = uniqueEntryPath(
                buildTrackZipEntryPath(track: track, timeZone: timeZone, resortMap: resortMap),
                usedPaths: &used
            )
            let xml = GpxSerializer.serialize(track: track, points: points)
            entries.append((path, Data(xml.utf8)))
        }
        return buildZipArchive(entries: entries)
    }

    static func buildRoutesZipData(
        items: [(RouteRecord, [RouteWaypoint])],
        timeZone: TimeZone = .current,
        resortMap: [String: ResortItem] = [:]
    ) -> Data {
        var used = Set<String>()
        var entries: [(path: String, payload: Data)] = []
        entries.reserveCapacity(items.count)
        for (route, _) in items {
            let path = uniqueEntryPath(
                buildRouteZipEntryPath(route: route, timeZone: timeZone, resortMap: resortMap),
                usedPaths: &used
            )
            let xml = RouteGpxSerializer.serialize(route: route)
            entries.append((path, Data(xml.utf8)))
        }
        return buildZipArchive(entries: entries)
    }

    static func writeTracksZipFile(
        items: [(TrackRecord, [TrackPoint])],
        timeZone: TimeZone = .current
    ) throws -> URL {
        let stamp = RecordOrganizer.dateKey(
            epochMs: Int64(Date().timeIntervalSince1970 * 1000),
            timeZone: timeZone
        ).replacingOccurrences(of: "-", with: "")
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("SkiResort3D_Tracks_\(stamp).zip")
        let data = buildTracksZipData(items: items, timeZone: timeZone)
        try data.write(to: url, options: .atomic)
        return url
    }

    static func writeRoutesZipFile(
        items: [(RouteRecord, [RouteWaypoint])],
        timeZone: TimeZone = .current
    ) throws -> URL {
        let stamp = RecordOrganizer.dateKey(
            epochMs: Int64(Date().timeIntervalSince1970 * 1000),
            timeZone: timeZone
        ).replacingOccurrences(of: "-", with: "")
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("SkiResort3D_Routes_\(stamp).zip")
        let data = buildRoutesZipData(items: items, timeZone: timeZone)
        try data.write(to: url, options: .atomic)
        return url
    }

    // MARK: - Minimal Pure-Swift ZIP Writer

    private struct CentralDirEntry {
        let nameData: Data
        let method: UInt16
        let crc: UInt32
        let compressedSize: UInt32
        let uncompressedSize: UInt32
        let localHeaderOffset: UInt32
    }

    private static func buildZipArchive(entries: [(path: String, payload: Data)]) -> Data {
        var archive = Data()
        var centralEntries: [CentralDirEntry] = []
        centralEntries.reserveCapacity(entries.count)

        for entry in entries {
            let nameData = Data(entry.path.utf8)
            let rawData = entry.payload
            let crc = crc32(rawData)
            let uncompressedSize = UInt32(rawData.count)

            let method: UInt16
            let compressedData: Data
            if !rawData.isEmpty, let deflated = rawDeflate(rawData), deflated.count < rawData.count {
                method = 8
                compressedData = deflated
            } else {
                method = 0
                compressedData = rawData
            }
            let compressedSize = UInt32(compressedData.count)
            let localHeaderOffset = UInt32(archive.count)

            // Local file header (30 bytes + filename)
            appendUInt32LE(&archive, localHeaderSignature)
            appendUInt16LE(&archive, 20)              // version needed to extract (2.0)
            appendUInt16LE(&archive, utf8Flag)        // general purpose bit flag (UTF-8)
            appendUInt16LE(&archive, method)          // compression method (0 = stored, 8 = deflate)
            appendUInt16LE(&archive, 0)               // last mod file time
            appendUInt16LE(&archive, 0x0021)          // last mod file date (1980-01-01)
            appendUInt32LE(&archive, crc)
            appendUInt32LE(&archive, compressedSize)
            appendUInt32LE(&archive, uncompressedSize)
            appendUInt16LE(&archive, UInt16(nameData.count))
            appendUInt16LE(&archive, 0)               // extra field length
            archive.append(nameData)
            archive.append(compressedData)

            centralEntries.append(
                CentralDirEntry(
                    nameData: nameData,
                    method: method,
                    crc: crc,
                    compressedSize: compressedSize,
                    uncompressedSize: uncompressedSize,
                    localHeaderOffset: localHeaderOffset
                )
            )
        }

        let centralDirOffset = UInt32(archive.count)
        for ce in centralEntries {
            // Central directory file header (46 bytes + filename)
            appendUInt32LE(&archive, centralDirSignature)
            appendUInt16LE(&archive, 20)              // version made by
            appendUInt16LE(&archive, 20)              // version needed to extract
            appendUInt16LE(&archive, utf8Flag)        // general purpose bit flag (UTF-8)
            appendUInt16LE(&archive, ce.method)
            appendUInt16LE(&archive, 0)               // mod time
            appendUInt16LE(&archive, 0x0021)          // mod date
            appendUInt32LE(&archive, ce.crc)
            appendUInt32LE(&archive, ce.compressedSize)
            appendUInt32LE(&archive, ce.uncompressedSize)
            appendUInt16LE(&archive, UInt16(ce.nameData.count))
            appendUInt16LE(&archive, 0)               // extra field length
            appendUInt16LE(&archive, 0)               // file comment length
            appendUInt16LE(&archive, 0)               // disk number start
            appendUInt16LE(&archive, 0)               // internal file attributes
            appendUInt32LE(&archive, 0)               // external file attributes
            appendUInt32LE(&archive, ce.localHeaderOffset)
            archive.append(ce.nameData)
        }
        let centralDirSize = UInt32(archive.count) - centralDirOffset
        let entryCount = UInt16(min(centralEntries.count, Int(UInt16.max)))

        // End of central directory record (22 bytes)
        appendUInt32LE(&archive, eocdSignature)
        appendUInt16LE(&archive, 0)                   // disk number
        appendUInt16LE(&archive, 0)                   // disk with central dir
        appendUInt16LE(&archive, entryCount)          // entries on this disk
        appendUInt16LE(&archive, entryCount)          // total entries
        appendUInt32LE(&archive, centralDirSize)
        appendUInt32LE(&archive, centralDirOffset)
        appendUInt16LE(&archive, 0)                   // comment length
        return archive
    }

    private static func rawDeflate(_ input: Data) -> Data? {
        guard !input.isEmpty else { return Data() }
        let capacity = input.count
        var output = Data(count: capacity)
        let encodedSize = input.withUnsafeBytes { srcRaw -> Int in
            output.withUnsafeMutableBytes { dstRaw -> Int in
                guard let srcPtr = srcRaw.bindMemory(to: UInt8.self).baseAddress,
                      let dstPtr = dstRaw.bindMemory(to: UInt8.self).baseAddress else {
                    return 0
                }
                return compression_encode_buffer(
                    dstPtr,
                    capacity,
                    srcPtr,
                    input.count,
                    nil,
                    COMPRESSION_ZLIB
                )
            }
        }
        guard encodedSize > 0 else { return nil }
        output.removeSubrange(encodedSize..<output.count)
        return output
    }

    private static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data {
            crc ^= UInt32(byte)
            for _ in 0..<8 {
                let mask = UInt32(bitPattern: -Int32(crc & 1))
                crc = (crc >> 1) ^ (0xEDB8_8320 & mask)
            }
        }
        return ~crc
    }

    private static func appendUInt16LE(_ data: inout Data, _ value: UInt16) {
        data.append(UInt8(value & 0xFF))
        data.append(UInt8((value >> 8) & 0xFF))
    }

    private static func appendUInt32LE(_ data: inout Data, _ value: UInt32) {
        data.append(UInt8(value & 0xFF))
        data.append(UInt8((value >> 8) & 0xFF))
        data.append(UInt8((value >> 16) & 0xFF))
        data.append(UInt8((value >> 24) & 0xFF))
    }
}
