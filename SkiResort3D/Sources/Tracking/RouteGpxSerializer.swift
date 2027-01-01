import Foundation

enum RouteGpxSerializer {
    static func serialize(route: RouteRecord) -> String {
        let iso = ISO8601DateFormatter()
        let waypoints = route.waypoints
        var lines: [String] = [
            #"<?xml version="1.0" encoding="UTF-8"?>"#,
            #"<gpx version="1.1" creator="SkiResort3D-iOS" xmlns="http://www.topografix.com/GPX/1/1">"#,
            "  <metadata>",
            "    <name>\(escapeXML(route.title))</name>",
            "    <time>\(iso.string(from: Date(timeIntervalSince1970: Double(route.createdAtMs) / 1000.0)))</time>",
            "  </metadata>",
            "  <rte>",
            "    <name>\(escapeXML(route.title))</name>",
            "    <type>\(escapeXML(route.activityType))</type>",
        ]
        for wp in waypoints {
            lines.append(String(format: "    <rtept lat=\"%.7f\" lon=\"%.7f\">", wp.lat, wp.lon))
            lines.append(String(format: "      <ele>%.2f</ele>", wp.ele))
            if let name = wp.name, !name.isEmpty {
                lines.append("      <name>\(escapeXML(name))</name>")
            }
            lines.append("    </rtept>")
        }
        lines.append("  </rte>")
        lines.append("</gpx>")
        return lines.joined(separator: "\n")
    }

    static func writeTemporaryFile(route: RouteRecord) throws -> URL {
        let safe = route.title
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let filename = (safe.isEmpty ? "route-\(route.id)" : safe) + ".gpx"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
        try serialize(route: route).write(to: url, atomically: true, encoding: .utf8)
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
