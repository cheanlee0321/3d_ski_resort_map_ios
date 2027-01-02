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

struct ParsedGpxTrackMetadata: Equatable {
    let title: String?
    let activityTypeHint: String?
    let categoryHint: String?
    let resortIdHint: String?
    let regionNameHint: String?
    let locationLabelHint: String?
    let notesHint: String?
    let isStarredHint: Bool

    static let empty = ParsedGpxTrackMetadata(
        title: nil,
        activityTypeHint: nil,
        categoryHint: nil,
        resortIdHint: nil,
        regionNameHint: nil,
        locationLabelHint: nil,
        notesHint: nil,
        isStarredHint: false
    )
}

/// Pure Swift importer for GPX, TCX, and basic FIT binary track files.
enum TrackFileImporter {
    static func importFile(
        at url: URL,
        activityType: String = "ski",
        demGrid: ResortDemGrid? = nil,
        resorts: [ResortItem] = []
    ) throws -> ImportedTrackResult {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: url)
        let title = url.deletingPathExtension().lastPathComponent
        let ext = url.pathExtension.lowercased()
        return try importData(
            data,
            fileExtension: ext,
            title: title,
            activityType: activityType,
            demGrid: demGrid,
            resorts: resorts
        )
    }

    static func importData(
        _ data: Data,
        fileExtension: String,
        title: String,
        activityType: String = "ski",
        demGrid: ResortDemGrid? = nil,
        resorts: [ResortItem] = []
    ) throws -> ImportedTrackResult {
        let ext = fileExtension.lowercased()
        let trackId = UUID().uuidString
        let rawPoints: [TrackPoint]
        let gpxMeta: ParsedGpxTrackMetadata
        switch ext {
        case "gpx":
            let parsed = parseGpxWithMetadata(data: data, trackId: trackId)
            rawPoints = parsed.points
            gpxMeta = parsed.meta
        case "tcx":
            rawPoints = parseTcx(data: data, trackId: trackId)
            gpxMeta = .empty
        case "fit":
            rawPoints = parseFit(data: data, trackId: trackId)
            gpxMeta = .empty
        default:
            throw TrackImportError.unsupportedFormat(ext)
        }
        guard !rawPoints.isEmpty else {
            throw TrackImportError.noPointsFound
        }

        let sortedPoints: [TrackPoint] = rawPoints
            .sorted { $0.timestampMs < $1.timestampMs }
            .enumerated()
            .map { idx, pt in
                TrackPoint(
                    id: pt.id,
                    trackId: pt.trackId,
                    seq: idx,
                    timestampMs: pt.timestampMs,
                    lat: pt.lat,
                    lon: pt.lon,
                    rawGpsEleM: pt.rawGpsEleM,
                    baroRelEleM: pt.baroRelEleM,
                    speedMps: pt.speedMps,
                    accuracyM: pt.accuracyM,
                    isPauseResumeBreak: pt.isPauseResumeBreak
                )
            }

        let coords = sortedPoints.map { ($0.lat, $0.lon) }
        let anchor = RecordLocationResolver.computeCentroid(coords) ?? coords.first
        let resolved = RecordLocationResolver.resolveOffline(
            lat: anchor?.0 ?? .nan,
            lon: anchor?.1 ?? .nan,
            resorts: resorts,
            categoryHint: gpxMeta.categoryHint,
            resortIdHint: gpxMeta.resortIdHint ?? demGrid?.resortId,
            regionNameHint: gpxMeta.regionNameHint,
            locationLabelHint: gpxMeta.locationLabelHint
        )

        let effectiveTitle = gpxMeta.title?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedTitle = (effectiveTitle?.isEmpty == false ? effectiveTitle! : title)
        let resolvedActivity = gpxMeta.activityTypeHint ?? activityType

        let baseTrack = TrackRecord(
            id: trackId,
            title: resolvedTitle.isEmpty ? "Imported Track" : resolvedTitle,
            activityType: resolvedActivity,
            resortId: resolved.resortId ?? demGrid?.resortId,
            startTimeMs: sortedPoints.first?.timestampMs ?? Int64(Date().timeIntervalSince1970 * 1000),
            endTimeMs: sortedPoints.last?.timestampMs,
            isRecording: false,
            pointCount: sortedPoints.count,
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
            demCorrected: false,
            source: "imported",
            category: resolved.category,
            regionName: resolved.regionName,
            locationLabel: resolved.locationLabel,
            notes: gpxMeta.notesHint,
            isStarred: gpxMeta.isStarredHint
        )
        let computed = TrackStatsCalculator.compute(track: baseTrack, points: sortedPoints, demGrid: demGrid)
        return ImportedTrackResult(track: computed.updatedTrack, points: sortedPoints, segments: computed.segments)
    }

    static func parseGpxWithMetadata(data: Data, trackId: String) -> (points: [TrackPoint], meta: ParsedGpxTrackMetadata) {
        let delegate = SimpleGpxParser(trackId: trackId)
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.parse()
        return (delegate.points, delegate.buildMetadata())
    }

    static func parseGpx(data: Data, trackId: String) -> [TrackPoint] {
        parseGpxWithMetadata(data: data, trackId: trackId).points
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
    private var metaTitle: String?
    private var trkTitle: String?
    private var rteTitle: String?
    private var rawType: String?
    private var extCategory: String?
    private var extActivityType: String?
    private var extResortId: String?
    private var extRegionName: String?
    private var extLocationLabel: String?
    private var extNotes: String?
    private var extStarred = false

    private var inMetadata = false
    private var inExtensions = false
    private var inTrk = false
    private var inRte = false
    private var inPoint = false
    private var currentPointTag = ""
    private var pendingBreak = false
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

    private func localName(_ elementName: String) -> String {
        if let idx = elementName.lastIndex(of: ":") {
            return String(elementName[elementName.index(after: idx)...]).lowercased()
        }
        return elementName.lowercased()
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        let name = localName(elementName)
        textBuffer = ""
        switch name {
        case "metadata":
            inMetadata = true
        case "extensions":
            if inMetadata { inExtensions = true }
        case "trk":
            inTrk = true
        case "rte":
            inRte = true
        case "trkseg":
            if !trkPoints.isEmpty {
                pendingBreak = true
            }
        case "trkpt", "rtept":
            inPoint = true
            currentPointTag = name
            curLat = attributeDict["lat"].flatMap(Double.init)
            curLon = attributeDict["lon"].flatMap(Double.init)
            curEle = nil
            curTimeMs = nil
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        textBuffer += string
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let name = localName(elementName)
        let trimmed = textBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
        if inPoint {
            if name == "ele" {
                curEle = Double(trimmed)
            } else if name == "time" {
                let d = isoFrac.date(from: trimmed) ?? iso.date(from: trimmed)
                if let d { curTimeMs = Int64(d.timeIntervalSince1970 * 1000) }
            } else if name == currentPointTag {
                if let lat = curLat, let lon = curLon,
                   lat.isFinite, lon.isFinite, abs(lat) <= 90, abs(lon) <= 180 {
                    if name == "trkpt" {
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
        } else if inExtensions {
            switch name {
            case "extensions":
                inExtensions = false
            case "category":
                if !trimmed.isEmpty { extCategory = trimmed }
            case "activitytype":
                if !trimmed.isEmpty { extActivityType = trimmed }
            case "resortid":
                if !trimmed.isEmpty { extResortId = trimmed }
            case "regionname":
                if !trimmed.isEmpty { extRegionName = trimmed }
            case "locationlabel":
                if !trimmed.isEmpty { extLocationLabel = trimmed }
            case "notes":
                if !trimmed.isEmpty { extNotes = trimmed }
            case "starred":
                extStarred = trimmed.lowercased() == "true"
            default:
                break
            }
        } else if inMetadata {
            if name == "metadata" {
                inMetadata = false
            } else if name == "name" && !trimmed.isEmpty && metaTitle == nil {
                metaTitle = trimmed
            } else if name == "type" && !trimmed.isEmpty && rawType == nil {
                rawType = trimmed
            }
        } else if inTrk {
            if name == "trk" {
                inTrk = false
            } else if name == "name" && !trimmed.isEmpty && trkTitle == nil {
                trkTitle = trimmed
            } else if name == "type" && !trimmed.isEmpty && rawType == nil {
                rawType = trimmed
            }
        } else if inRte {
            if name == "rte" {
                inRte = false
            } else if name == "name" && !trimmed.isEmpty && rteTitle == nil {
                rteTitle = trimmed
            } else if name == "type" && !trimmed.isEmpty && rawType == nil {
                rawType = trimmed
            }
        }
        textBuffer = ""
    }

    func buildMetadata() -> ParsedGpxTrackMetadata {
        let typeSource = (extActivityType ?? rawType)?.lowercased()
        let typeHint: String?
        if let t = typeSource {
            if t.contains("ski") || t.contains("snowboard") {
                typeHint = "ski"
            } else if t.contains("hike") || t.contains("walk") || t.contains("trail") {
                typeHint = "hike"
            } else {
                typeHint = nil
            }
        } else {
            typeHint = nil
        }
        return ParsedGpxTrackMetadata(
            title: metaTitle ?? trkTitle ?? rteTitle,
            activityTypeHint: typeHint,
            categoryHint: extCategory,
            resortIdHint: extResortId,
            regionNameHint: extRegionName,
            locationLabelHint: extLocationLabel,
            notesHint: extNotes,
            isStarredHint: extStarred
        )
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
