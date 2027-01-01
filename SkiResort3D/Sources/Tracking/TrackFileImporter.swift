import Foundation

struct ImportedTrackResult {
    let track: TrackRecord
    let points: [TrackPoint]
    let segments: [TrackSegment]
}

enum TrackImportError: Error, LocalizedError {
    case unsupportedFormat(String)
    case noPointsFound

    var errorDescription: String? {
        switch self {
        case .unsupportedFormat(let ext): return "Unsupported track format: .\(ext)"
        case .noPointsFound: return "No valid GPS points found in file"
        }
    }
}

/// Pure Swift importer for GPX, TCX, and basic FIT binary track files.
enum TrackFileImporter {
    static func importFile(at url: URL, activityType: String = "ski", demGrid: ResortDemGrid? = nil) throws -> ImportedTrackResult {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: url)
        let title = url.deletingPathExtension().lastPathComponent
        let ext = url.pathExtension.lowercased()
        return try importData(data, fileExtension: ext, title: title, activityType: activityType, demGrid: demGrid)
    }

    static func importData(
        _ data: Data,
        fileExtension: String,
        title: String,
        activityType: String = "ski",
        demGrid: ResortDemGrid? = nil
    ) throws -> ImportedTrackResult {
        let ext = fileExtension.lowercased()
        let trackId = UUID().uuidString
        let rawPoints: [TrackPoint]
        switch ext {
        case "gpx":
            rawPoints = parseGpx(data: data, trackId: trackId)
        case "tcx":
            rawPoints = parseTcx(data: data, trackId: trackId)
        case "fit":
            rawPoints = parseFit(data: data, trackId: trackId)
        default:
            throw TrackImportError.unsupportedFormat(ext)
        }
        guard !rawPoints.isEmpty else {
            throw TrackImportError.noPointsFound
        }

        let baseTrack = TrackRecord(
            id: trackId,
            title: title.isEmpty ? "Imported Track" : title,
            activityType: activityType,
            resortId: demGrid?.resortId,
            startTimeMs: rawPoints.first?.timestampMs ?? Int64(Date().timeIntervalSince1970 * 1000),
            endTimeMs: rawPoints.last?.timestampMs,
            isRecording: false,
            pointCount: rawPoints.count,
            totalDistanceM: 0,
            skiDescentDistanceM: 0,
            skiVerticalDropM: 0,
            skiRunCount: 0,
            liftAscentM: 0,
            walkAscentM: 0,
            hikeAscentM: 0,
            hikeDescentM: 0,
            durationSec: 0,
            movingSec: 0,
            maxSpeedKmh: 0,
            avgSpeedKmh: 0,
            minEleM: nil,
            maxEleM: nil,
            demCorrected: false
        )
        let computed = TrackStatsCalculator.compute(track: baseTrack, points: rawPoints, demGrid: demGrid)
        return ImportedTrackResult(track: computed.updatedTrack, points: rawPoints, segments: computed.segments)
    }

    static func parseGpx(data: Data, trackId: String) -> [TrackPoint] {
        let delegate = SimpleGpxParser(trackId: trackId)
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.parse()
        return delegate.points
    }

    static func parseTcx(data: Data, trackId: String) -> [TrackPoint] {
        let delegate = SimpleTcxParser(trackId: trackId)
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.parse()
        return delegate.points
    }

    /// Minimal FIT decoder extracting Record messages (global mesg 20) with lat/lon semicircles and altitude.
    static func parseFit(data: Data, trackId: String) -> [TrackPoint] {
        guard data.count >= 14 else { return [] }
        let headerSize = Int(data[0])
        guard headerSize >= 12, headerSize <= data.count else { return [] }
        let sig = String(data: data.subdata(in: 8..<12), encoding: .ascii)
        guard sig == ".FIT" else { return [] }

        let dataSize = Int(readU32LE(data, at: 4))
        let end = min(headerSize + dataSize, data.count)
        let fitEpochMs: Int64 = 631_065_600_000 // 1989-12-31T00:00:00Z
        let semicirclesToDeg = 180.0 / 2_147_483_648.0

        struct FieldDef { let num: UInt8; let size: Int; let type: UInt8 }
        struct MesgDef { let globalNum: UInt16; let bigEndian: Bool; let fields: [FieldDef]; let devDataSize: Int }

        var defs: [UInt8: MesgDef] = [:]
        var points: [TrackPoint] = []
        var cursor = headerSize
        var lastTsMs = Int64(Date().timeIntervalSince1970 * 1000)

        while cursor < end {
            let recordHeader = data[cursor]
            cursor += 1
            if (recordHeader & 0x80) != 0 {
                // Compressed timestamp header (skip gracefully if undefined)
                let localNum = (recordHeader >> 5) & 0x03
                guard let def = defs[localNum] else { break }
                let totalBytes = def.fields.reduce(0) { $0 + $1.size } + def.devDataSize
                cursor += totalBytes
                continue
            }
            let isDefinition = (recordHeader & 0x40) != 0
            let localNum = recordHeader & 0x0F
            let hasDevData = (recordHeader & 0x20) != 0

            if isDefinition {
                guard cursor + 5 <= end else { break }
                let arch = data[cursor + 1]
                let bigEndian = arch != 0
                let globalNum = bigEndian ? readU16BE(data, at: cursor + 2) : readU16LE(data, at: cursor + 2)
                let numFields = Int(data[cursor + 4])
                cursor += 5
                var fields: [FieldDef] = []
                for _ in 0..<numFields {
                    guard cursor + 3 <= end else { break }
                    fields.append(FieldDef(num: data[cursor], size: Int(data[cursor + 1]), type: data[cursor + 2]))
                    cursor += 3
                }
                var devDataSize = 0
                if hasDevData, cursor < end {
                    let numDev = Int(data[cursor])
                    cursor += 1
                    for _ in 0..<numDev {
                        guard cursor + 3 <= end else { break }
                        devDataSize += Int(data[cursor + 1])
                        cursor += 3
                    }
                }
                defs[localNum] = MesgDef(globalNum: globalNum, bigEndian: bigEndian, fields: fields, devDataSize: devDataSize)
            } else {
                guard let def = defs[localNum] else { break }
                var lat: Double?
                var lon: Double?
                var ele: Double?
                var spd: Double?
                var tsMs: Int64?
                for field in def.fields {
                    guard cursor + field.size <= end else { cursor = end; break }
                    if def.globalNum == 20 {
                        if field.num == 0 && field.size == 4 {
                            let raw = def.bigEndian ? readI32BE(data, at: cursor) : readI32LE(data, at: cursor)
                            if raw != Int32.max { lat = Double(raw) * semicirclesToDeg }
                        } else if field.num == 1 && field.size == 4 {
                            let raw = def.bigEndian ? readI32BE(data, at: cursor) : readI32LE(data, at: cursor)
                            if raw != Int32.max { lon = Double(raw) * semicirclesToDeg }
                        } else if field.num == 2 && field.size == 2 {
                            let raw = def.bigEndian ? readU16BE(data, at: cursor) : readU16LE(data, at: cursor)
                            if raw != UInt16.max { ele = Double(raw) / 5.0 - 500.0 }
                        } else if field.num == 6 && field.size == 2 {
                            let raw = def.bigEndian ? readU16BE(data, at: cursor) : readU16LE(data, at: cursor)
                            if raw != UInt16.max { spd = Double(raw) / 1000.0 }
                        } else if field.num == 253 && field.size == 4 {
                            let raw = def.bigEndian ? readU32BE(data, at: cursor) : readU32LE(data, at: cursor)
                            if raw != UInt32.max { tsMs = fitEpochMs + Int64(raw) * 1000 }
                        }
                    }
                    cursor += field.size
                }
                if def.devDataSize > 0 {
                    cursor = min(end, cursor + def.devDataSize)
                }
                if let lat, let lon, lat.isFinite, lon.isFinite, abs(lat) <= 90, abs(lon) <= 180 {
                    let t = tsMs ?? (lastTsMs + 1000)
                    lastTsMs = t
                    points.append(
                        TrackPoint(
                            id: 0,
                            trackId: trackId,
                            seq: points.count,
                            timestampMs: t,
                            lat: lat,
                            lon: lon,
                            rawGpsEleM: ele,
                            baroRelEleM: nil,
                            speedMps: spd,
                            accuracyM: nil,
                            isPauseResumeBreak: false
                        )
                    )
                }
            }
        }
        return points
    }

    private static func readU16LE(_ d: Data, at i: Int) -> UInt16 {
        UInt16(d[i]) | (UInt16(d[i + 1]) << 8)
    }
    private static func readU16BE(_ d: Data, at i: Int) -> UInt16 {
        (UInt16(d[i]) << 8) | UInt16(d[i + 1])
    }
    private static func readU32LE(_ d: Data, at i: Int) -> UInt32 {
        UInt32(d[i]) | (UInt32(d[i + 1]) << 8) | (UInt32(d[i + 2]) << 16) | (UInt32(d[i + 3]) << 24)
    }
    private static func readU32BE(_ d: Data, at i: Int) -> UInt32 {
        (UInt32(d[i]) << 24) | (UInt32(d[i + 1]) << 16) | (UInt32(d[i + 2]) << 8) | UInt32(d[i + 3])
    }
    private static func readI32LE(_ d: Data, at i: Int) -> Int32 {
        Int32(bitPattern: readU32LE(d, at: i))
    }
    private static func readI32BE(_ d: Data, at i: Int) -> Int32 {
        Int32(bitPattern: readU32BE(d, at: i))
    }
}

private final class SimpleGpxParser: NSObject, XMLParserDelegate {
    let trackId: String
    private var trkPoints: [TrackPoint] = []
    private var rtePoints: [TrackPoint] = []
    var points: [TrackPoint] {
        trkPoints.isEmpty ? rtePoints : trkPoints
    }
    private var inPoint = false
    private var currentPointTag = ""
    private var pendingBreak = false
    private var curLat: Double?
    private var curLon: Double?
    private var curEle: Double?
    private var curTimeMs: Int64?
    private var currentElement = ""
    private var textBuffer = ""
    private let iso = ISO8601DateFormatter()
    private let isoFrac: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    init(trackId: String) {
        self.trackId = trackId
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        currentElement = elementName
        textBuffer = ""
        if elementName == "trkseg" {
            if !trkPoints.isEmpty {
                pendingBreak = true
            }
        } else if elementName == "trkpt" || elementName == "rtept" {
            inPoint = true
            currentPointTag = elementName
            curLat = attributeDict["lat"].flatMap(Double.init)
            curLon = attributeDict["lon"].flatMap(Double.init)
            curEle = nil
            curTimeMs = nil
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if inPoint { textBuffer += string }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let trimmed = textBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
        if inPoint {
            if elementName == "ele" {
                curEle = Double(trimmed)
            } else if elementName == "time" {
                let d = isoFrac.date(from: trimmed) ?? iso.date(from: trimmed)
                if let d { curTimeMs = Int64(d.timeIntervalSince1970 * 1000) }
            } else if elementName == currentPointTag {
                if let lat = curLat, let lon = curLon,
                   lat.isFinite, lon.isFinite, abs(lat) <= 90, abs(lon) <= 180 {
                    if elementName == "trkpt" {
                        let fallbackTs = (trkPoints.last?.timestampMs ?? 1_700_000_000_000) + 1000
                        trkPoints.append(
                            TrackPoint(
                                id: 0,
                                trackId: trackId,
                                seq: trkPoints.count,
                                timestampMs: curTimeMs ?? fallbackTs,
                                lat: lat,
                                lon: lon,
                                rawGpsEleM: curEle,
                                baroRelEleM: nil,
                                speedMps: nil,
                                accuracyM: nil,
                                isPauseResumeBreak: pendingBreak
                            )
                        )
                        pendingBreak = false
                    } else {
                        let fallbackTs = (rtePoints.last?.timestampMs ?? 1_700_000_000_000) + 1000
                        rtePoints.append(
                            TrackPoint(
                                id: 0,
                                trackId: trackId,
                                seq: rtePoints.count,
                                timestampMs: curTimeMs ?? fallbackTs,
                                lat: lat,
                                lon: lon,
                                rawGpsEleM: curEle,
                                baroRelEleM: nil,
                                speedMps: nil,
                                accuracyM: nil,
                                isPauseResumeBreak: false
                            )
                        )
                    }
                }
                inPoint = false
                currentPointTag = ""
            }
        }
        currentElement = ""
        textBuffer = ""
    }
}

private final class SimpleTcxParser: NSObject, XMLParserDelegate {
    let trackId: String
    var points: [TrackPoint] = []
    private var inPoint = false
    private var curLat: Double?
    private var curLon: Double?
    private var curEle: Double?
    private var curTimeMs: Int64?
    private var textBuffer = ""
    private let iso = ISO8601DateFormatter()
    private let isoFrac: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    init(trackId: String) {
        self.trackId = trackId
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        textBuffer = ""
        if elementName == "Trackpoint" {
            inPoint = true
            curLat = nil; curLon = nil; curEle = nil; curTimeMs = nil
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if inPoint { textBuffer += string }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let trimmed = textBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
        if inPoint {
            switch elementName {
            case "LatitudeDegrees": curLat = Double(trimmed)
            case "LongitudeDegrees": curLon = Double(trimmed)
            case "AltitudeMeters": curEle = Double(trimmed)
            case "Time":
                let d = isoFrac.date(from: trimmed) ?? iso.date(from: trimmed)
                if let d { curTimeMs = Int64(d.timeIntervalSince1970 * 1000) }
            case "Trackpoint":
                if let lat = curLat, let lon = curLon,
                   lat.isFinite, lon.isFinite, abs(lat) <= 90, abs(lon) <= 180 {
                    let fallbackTs = (points.last?.timestampMs ?? 1_700_000_000_000) + 1000
                    points.append(
                        TrackPoint(
                            id: 0,
                            trackId: trackId,
                            seq: points.count,
                            timestampMs: curTimeMs ?? fallbackTs,
                            lat: lat,
                            lon: lon,
                            rawGpsEleM: curEle,
                            baroRelEleM: nil,
                            speedMps: nil,
                            accuracyM: nil,
                            isPauseResumeBreak: false
                        )
                    )
                }
                inPoint = false
            default: break
            }
        }
        textBuffer = ""
    }
}
