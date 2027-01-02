import Foundation

enum GpxSerializer {
    static let ski3dNamespace = "https://skiresort3d.app/gpx/1"

    static func sanitizeFileSegment(_ raw: String, maxLen: Int = 36) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        var result = ""
        var lastWasUnderscore = false
        for scalar in trimmed.unicodeScalars {
            let v = scalar.value
            let isSafe = (v >= 0x30 && v <= 0x39) // 0-9
                || (v >= 0x41 && v <= 0x5A) // A-Z
                || (v >= 0x61 && v <= 0x7A) // a-z
                || v == 0x5F || v == 0x2D // _ -
                || (v >= 0x3040 && v <= 0x30FF) // Hiragana & Katakana
                || (v >= 0x3400 && v <= 0x9FFF) // CJK Unified Ideographs + Ext A
            if isSafe {
                result.unicodeScalars.append(scalar)
                lastWasUnderscore = (v == 0x5F)
            } else if !lastWasUnderscore && !result.isEmpty {
                result.append("_")
                lastWasUnderscore = true
            }
        }
        while result.hasPrefix("_") { result.removeFirst() }
        while result.hasSuffix("_") { result.removeLast() }
        if result.count > maxLen {
            result = String(result.prefix(maxLen))
            while result.hasSuffix("_") { result.removeLast() }
        }
        return result
    }

    static func buildStructuredFileName(
        track: TrackRecord,
        timeZone: TimeZone = .current
    ) -> String {
        let dateStr = RecordOrganizer.dateKey(epochMs: track.startTimeMs, timeZone: timeZone)
        let cat = RecordOrganizer.effectiveCategory(track: track)
        let catLabel = cat == RecordCategory.resort3d ? "3D雪場" : "探索登山"
        let locPart = track.locationLabel.map { sanitizeFileSegment($0, maxLen: 24) } ?? ""
        let titlePart = sanitizeFileSegment(track.title, maxLen: 32)
        let tail: String
        if !locPart.isEmpty && !titlePart.isEmpty && !titlePart.contains(locPart) {
            tail = "\(locPart)_\(titlePart)"
        } else if !titlePart.isEmpty {
            tail = titlePart
        } else if !locPart.isEmpty {
            tail = locPart
        } else {
            tail = "track_\(String(track.id.prefix(8)))"
        }
        return "\(dateStr)_\(catLabel)_\(tail).gpx"
    }

    static func serialize(track: TrackRecord, points: [TrackPoint]) -> String {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let effectiveCat = RecordOrganizer.effectiveCategory(track: track)

        var lines: [String] = []
        lines.append(#"<?xml version="1.0" encoding="UTF-8"?>"#)
        lines.append(
            #"<gpx version="1.1" creator="SkiResort3D-iOS" xmlns="http://www.topografix.com/GPX/1/1" xmlns:ski3d="\#(ski3dNamespace)">"#
        )
        lines.append("  <metadata>")
        lines.append("    <name>\(escapeXML(track.title))</name>")
        let startDate = Date(timeIntervalSince1970: Double(track.startTimeMs) / 1000.0)
        lines.append("    <time>\(iso.string(from: startDate))</time>")
        lines.append("    <extensions>")
        lines.append("      <ski3d:category>\(escapeXML(effectiveCat))</ski3d:category>")
        lines.append("      <ski3d:activityType>\(escapeXML(track.activityType))</ski3d:activityType>")
        if let rid = track.resortId, !rid.isEmpty {
            lines.append("      <ski3d:resortId>\(escapeXML(rid))</ski3d:resortId>")
        }
        if let region = track.regionName, !region.isEmpty {
            lines.append("      <ski3d:regionName>\(escapeXML(region))</ski3d:regionName>")
        }
        if let loc = track.locationLabel, !loc.isEmpty {
            lines.append("      <ski3d:locationLabel>\(escapeXML(loc))</ski3d:locationLabel>")
        }
        if let notes = track.notes, !notes.isEmpty {
            lines.append("      <ski3d:notes>\(escapeXML(notes))</ski3d:notes>")
        }
        if track.isStarred {
            lines.append("      <ski3d:starred>true</ski3d:starred>")
        }
        lines.append("    </extensions>")
        lines.append("  </metadata>")
        lines.append("  <trk>")
        lines.append("    <name>\(escapeXML(track.title))</name>")
        lines.append("    <type>\(escapeXML(track.activityType))</type>")
        lines.append("    <trkseg>")

        for (index, pt) in points.enumerated() {
            if pt.isPauseResumeBreak && index > 0 {
                lines.append("    </trkseg>")
                lines.append("    <trkseg>")
            }
            lines.append(String(format: "      <trkpt lat=\"%.7f\" lon=\"%.7f\">", pt.lat, pt.lon))
            if let ele = pt.rawGpsEleM {
                lines.append(String(format: "        <ele>%.2f</ele>", ele))
            }
            let tsDate = Date(timeIntervalSince1970: Double(pt.timestampMs) / 1000.0)
            lines.append("        <time>\(iso.string(from: tsDate))</time>")
            lines.append("      </trkpt>")
        }

        lines.append("    </trkseg>")
        lines.append("  </trk>")
        lines.append("</gpx>")
        return lines.joined(separator: "\n")
    }

    static func writeTemporaryFile(track: TrackRecord, points: [TrackPoint]) throws -> URL {
        let filename = buildStructuredFileName(track: track)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
        let xml = serialize(track: track, points: points)
        try xml.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    static func escapeXML(_ value: String) -> String {
        value
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }
}
