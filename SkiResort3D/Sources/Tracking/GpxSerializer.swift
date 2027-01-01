import Foundation

enum GpxSerializer {
    static func serialize(track: TrackRecord, points: [TrackPoint]) -> String {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        var lines: [String] = []
        lines.append(#"<?xml version="1.0" encoding="UTF-8"?>"#)
        lines.append(#"<gpx version="1.1" creator="SkiResort3D-iOS" xmlns="http://www.topografix.com/GPX/1/1">"#)
        lines.append("  <metadata>")
        lines.append("    <name>\(escapeXML(track.title))</name>")
        let startDate = Date(timeIntervalSince1970: Double(track.startTimeMs) / 1000.0)
        lines.append("    <time>\(iso.string(from: startDate))</time>")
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
        let safeTitle = track.title
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let filename = (safeTitle.isEmpty ? "track-\(track.id)" : safeTitle) + ".gpx"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
        let xml = serialize(track: track, points: points)
        try xml.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    private static func escapeXML(_ value: String) -> String {
        value
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }
}
