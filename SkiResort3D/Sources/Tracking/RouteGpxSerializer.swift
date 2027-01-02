import Foundation

struct ParsedGpxRoute: Equatable {
    let title: String?
    let activityTypeHint: String?
    let waypoints: [RouteWaypoint]
    let categoryHint: String?
    let resortIdHint: String?
    let regionNameHint: String?
    let locationLabelHint: String?
    let notesHint: String?
    let isStarredHint: Bool
}

enum RouteGpxSerializer {
    static func buildStructuredFileName(
        route: RouteRecord,
        timeZone: TimeZone = .current
    ) -> String {
        let dateStr = RecordOrganizer.dateKey(epochMs: route.updatedAtMs, timeZone: timeZone)
        let cat = RecordOrganizer.effectiveCategory(route: route)
        let catLabel = cat == RecordCategory.resort3d ? "3D雪場路線" : "探索登山路線"
        let locPart = route.locationLabel.map { GpxSerializer.sanitizeFileSegment($0, maxLen: 24) } ?? ""
        let titlePart = GpxSerializer.sanitizeFileSegment(route.title, maxLen: 32)
        let tail: String
        if !locPart.isEmpty && !titlePart.isEmpty && !titlePart.contains(locPart) {
            tail = "\(locPart)_\(titlePart)"
        } else if !titlePart.isEmpty {
            tail = titlePart
        } else if !locPart.isEmpty {
            tail = locPart
        } else {
            tail = "route_\(String(route.id.prefix(8)))"
        }
        return "\(dateStr)_\(catLabel)_\(tail).gpx"
    }

    static func serialize(route: RouteRecord) -> String {
        let iso = ISO8601DateFormatter()
        let waypoints = route.waypoints.filter { $0.lat.isFinite && $0.lon.isFinite }
        let effectiveCat = RecordOrganizer.effectiveCategory(route: route)
        var lines: [String] = [
            #"<?xml version="1.0" encoding="UTF-8"?>"#,
            #"<gpx version="1.1" creator="SkiResort3D-iOS" xmlns="http://www.topografix.com/GPX/1/1" xmlns:ski3d="\#(GpxSerializer.ski3dNamespace)">"#,
            "  <metadata>",
            "    <name>\(GpxSerializer.escapeXML(route.title))</name>",
            "    <time>\(iso.string(from: Date(timeIntervalSince1970: Double(route.updatedAtMs) / 1000.0)))</time>",
            "    <extensions>",
            "      <ski3d:category>\(GpxSerializer.escapeXML(effectiveCat))</ski3d:category>",
            "      <ski3d:activityType>\(GpxSerializer.escapeXML(route.activityType))</ski3d:activityType>",
        ]
        if let rid = route.resortId, !rid.isEmpty {
            lines.append("      <ski3d:resortId>\(GpxSerializer.escapeXML(rid))</ski3d:resortId>")
        }
        if let region = route.regionName, !region.isEmpty {
            lines.append("      <ski3d:regionName>\(GpxSerializer.escapeXML(region))</ski3d:regionName>")
        }
        if let loc = route.locationLabel, !loc.isEmpty {
            lines.append("      <ski3d:locationLabel>\(GpxSerializer.escapeXML(loc))</ski3d:locationLabel>")
        }
        if let notes = route.notes, !notes.isEmpty {
            lines.append("      <ski3d:notes>\(GpxSerializer.escapeXML(notes))</ski3d:notes>")
        }
        if route.isStarred {
            lines.append("      <ski3d:starred>true</ski3d:starred>")
        }
        lines.append("    </extensions>")
        lines.append("  </metadata>")
        lines.append("  <rte>")
        lines.append("    <name>\(GpxSerializer.escapeXML(route.title))</name>")
        lines.append("    <type>\(GpxSerializer.escapeXML(route.activityType))</type>")
        for (idx, wp) in waypoints.enumerated() {
            lines.append(String(format: "    <rtept lat=\"%.7f\" lon=\"%.7f\">", wp.lat, wp.lon))
            if wp.ele.isFinite {
                lines.append(String(format: "      <ele>%.2f</ele>", wp.ele))
            }
            let name = (wp.name?.isEmpty == false) ? wp.name! : "P\(idx + 1)"
            lines.append("      <name>\(GpxSerializer.escapeXML(name))</name>")
            if let note = wp.note, !note.isEmpty {
                lines.append("      <desc>\(GpxSerializer.escapeXML(note))</desc>")
            }
            lines.append("    </rtept>")
        }
        lines.append("  </rte>")

        if waypoints.count >= 2 {
            lines.append("  <trk>")
            lines.append("    <name>\(GpxSerializer.escapeXML(route.title))</name>")
            lines.append("    <type>\(GpxSerializer.escapeXML(route.activityType))</type>")
            lines.append("    <trkseg>")
            for wp in waypoints {
                lines.append(String(format: "      <trkpt lat=\"%.7f\" lon=\"%.7f\">", wp.lat, wp.lon))
                if wp.ele.isFinite {
                    lines.append(String(format: "        <ele>%.2f</ele>", wp.ele))
                }
                lines.append("      </trkpt>")
            }
            lines.append("    </trkseg>")
            lines.append("  </trk>")
        }

        lines.append("</gpx>")
        return lines.joined(separator: "\n")
    }

    static func parseGpxRoute(data: Data) -> ParsedGpxRoute {
        let delegate = SimpleGpxRouteParser()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.parse()
        return delegate.buildResult()
    }

    static func writeTemporaryFile(route: RouteRecord) throws -> URL {
        let filename = buildStructuredFileName(route: route)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
        try serialize(route: route).write(to: url, atomically: true, encoding: .utf8)
        return url
    }
}

private final class SimpleGpxRouteParser: NSObject, XMLParserDelegate {
    private var metaTitle: String?
    private var rteTitle: String?
    private var trkTitle: String?
    private var rawType: String?
    private var extCategory: String?
    private var extActivityType: String?
    private var extResortId: String?
    private var extRegionName: String?
    private var extLocationLabel: String?
    private var extNotes: String?
    private var extStarred = false

    private var rtePoints: [RouteWaypoint] = []
    private var trkPoints: [RouteWaypoint] = []
    private var wptPoints: [RouteWaypoint] = []

    private var inMetadata = false
    private var inExtensions = false
    private var inRte = false
    private var inTrk = false
    private var inPoint = false
    private var currentPointTag = ""
    private var curLat: Double?
    private var curLon: Double?
    private var curEle: Double = 0
    private var curName: String?
    private var curDesc: String?
    private var textBuffer = ""

    private func localName(_ elementName: String) -> String {
        if let idx = elementName.lastIndex(of: ":") {
            return String(elementName[elementName.index(after: idx)...]).lowercased()
        }
        return elementName.lowercased()
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        let name = localName(elementName)
        textBuffer = ""
        switch name {
        case "metadata":
            inMetadata = true
        case "extensions":
            if inMetadata { inExtensions = true }
        case "rte":
            inRte = true
        case "trk":
            inTrk = true
        case "rtept", "trkpt", "wpt":
            inPoint = true
            currentPointTag = name
            curLat = attributeDict["lat"].flatMap(Double.init)
            curLon = attributeDict["lon"].flatMap(Double.init)
            curEle = 0
            curName = nil
            curDesc = nil
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        textBuffer += string
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let name = localName(elementName)
        let trimmed = textBuffer.trimmingCharacters(in: .whitespacesAndNewlines)

        if inPoint {
            switch name {
            case "ele":
                if let val = Double(trimmed), val.isFinite { curEle = val }
            case "name":
                if !trimmed.isEmpty { curName = trimmed }
            case "desc":
                if !trimmed.isEmpty { curDesc = trimmed }
            case currentPointTag:
                if let lat = curLat, let lon = curLon,
                   lat.isFinite, lon.isFinite, abs(lat) <= 90, abs(lon) <= 180 {
                    let idx: Int
                    switch currentPointTag {
                    case "rtept": idx = rtePoints.count
                    case "trkpt": idx = trkPoints.count
                    default: idx = wptPoints.count
                    }
                    let wp = RouteWaypoint(
                        id: UUID().uuidString,
                        lat: lat,
                        lon: lon,
                        ele: curEle,
                        name: curName ?? "P\(idx + 1)",
                        note: curDesc
                    )
                    if currentPointTag == "rtept" {
                        rtePoints.append(wp)
                    } else if currentPointTag == "trkpt" {
                        trkPoints.append(wp)
                    } else {
                        wptPoints.append(wp)
                    }
                }
                inPoint = false
                currentPointTag = ""
            default:
                break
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
        } else if inRte {
            if name == "rte" {
                inRte = false
            } else if name == "name" && !trimmed.isEmpty && rteTitle == nil {
                rteTitle = trimmed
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
        }

        textBuffer = ""
    }

    func buildResult() -> ParsedGpxRoute {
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

        let resolvedWaypoints: [RouteWaypoint]
        if !rtePoints.isEmpty {
            resolvedWaypoints = rtePoints
        } else if !trkPoints.isEmpty {
            resolvedWaypoints = trkPoints
        } else {
            resolvedWaypoints = wptPoints
        }

        return ParsedGpxRoute(
            title: metaTitle ?? rteTitle ?? trkTitle,
            activityTypeHint: typeHint,
            waypoints: resolvedWaypoints,
            categoryHint: extCategory,
            resortIdHint: extResortId,
            regionNameHint: extRegionName,
            locationLabelHint: extLocationLabel,
            notesHint: extNotes,
            isStarredHint: extStarred
        )
    }
}
