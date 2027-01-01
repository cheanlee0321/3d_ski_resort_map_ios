import Foundation

enum SosMessageBuilder {
    static func formatDecimal(lat: Double, lon: Double) -> String {
        String(format: "%.6f, %.6f", lat, lon)
    }

    static func formatDms(_ coord: Double, isLat: Bool) -> String {
        guard coord.isFinite else { return "--" }
        let dir = isLat ? (coord >= 0 ? "N" : "S") : (coord >= 0 ? "E" : "W")
        let absVal = abs(coord)
        let totalTenths = Int64((absVal * 36_000.0).rounded())
        let deg = totalTenths / 36_000
        let min = (totalTenths % 36_000) / 600
        let sec = Double(totalTenths % 600) / 10.0
        return String(format: "%d°%02d'%04.1f\"%@", deg, min, sec, dir)
    }

    static func formatTimestamp(_ timestampMs: Int64, timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss z"
        return formatter.string(from: Date(timeIntervalSince1970: Double(timestampMs) / 1000.0))
    }

    static func googleMapsURL(lat: Double, lon: Double) -> String {
        String(format: "https://maps.google.com/?q=%.6f,%.6f", lat, lon)
    }

    static func buildSosMessage(
        resortName: String?,
        lat: Double?,
        lon: Double?,
        elevationM: Double?,
        accuracyM: Double?,
        batteryPct: Int?,
        timestampMs: Int64,
        localeCode: String,
        watchShareURL: String? = nil,
        timeZone: TimeZone = .current
    ) -> String {
        let timeText = formatTimestamp(timestampMs, timeZone: timeZone)
        let hasFix = (lat?.isFinite == true) && (lon?.isFinite == true)
        let eleText = elevationM.map { String(format: "%.0f m", $0) }
        let accText = accuracyM.map { String(format: "±%.0f m", $0) }
        let batText = batteryPct.map { "\(min(max($0, 0), 100))%" }

        var lines: [String] = []
        switch localeCode {
        case "ja":
            lines.append("【SOS 緊急救助要請】")
            if let resortName, !resortName.isEmpty { lines.append("場所: \(resortName)") }
            if hasFix, let lat, let lon {
                lines.append("座標 (WGS84): \(formatDecimal(lat: lat, lon: lon))")
                lines.append("DMS: \(formatDms(lat, isLat: true)) \(formatDms(lon, isLat: false))")
                if let eleText { lines.append("標高: \(eleText)") }
                if let accText { lines.append("GPS精度: \(accText)") }
                lines.append("地図: \(googleMapsURL(lat: lat, lon: lon))")
            } else {
                lines.append("GPS: 未測位（位置情報を取得できません）")
            }
            if let batText { lines.append("バッテリー: \(batText)") }
            lines.append("時刻: \(timeText)")
            if let watchShareURL, !watchShareURL.isEmpty {
                lines.append("リアルタイム見守り: \(watchShareURL)")
            }

        case "en":
            lines.append("[SOS EMERGENCY]")
            if let resortName, !resortName.isEmpty { lines.append("Location: \(resortName)") }
            if hasFix, let lat, let lon {
                lines.append("Coords (WGS84): \(formatDecimal(lat: lat, lon: lon))")
                lines.append("DMS: \(formatDms(lat, isLat: true)) \(formatDms(lon, isLat: false))")
                if let eleText { lines.append("Elevation: \(eleText)") }
                if let accText { lines.append("Accuracy: \(accText)") }
                lines.append("Map: \(googleMapsURL(lat: lat, lon: lon))")
            } else {
                lines.append("GPS: No GPS fix available")
            }
            if let batText { lines.append("Battery: \(batText)") }
            lines.append("Time: \(timeText)")
            if let watchShareURL, !watchShareURL.isEmpty {
                lines.append("Live watch link: \(watchShareURL)")
            }

        default:
            lines.append("【SOS 緊急求助】")
            if let resortName, !resortName.isEmpty { lines.append("位置：\(resortName)") }
            if hasFix, let lat, let lon {
                lines.append("座標 (WGS84)：\(formatDecimal(lat: lat, lon: lon))")
                lines.append("度分秒：\(formatDms(lat, isLat: true)) \(formatDms(lon, isLat: false))")
                if let eleText { lines.append("海拔：\(eleText)") }
                if let accText { lines.append("GPS 精度：\(accText)") }
                lines.append("地圖：\(googleMapsURL(lat: lat, lon: lon))")
            } else {
                lines.append("GPS：尚未定位（無法取得座標）")
            }
            if let batText { lines.append("電量：\(batText)") }
            lines.append("時間：\(timeText)")
            if let watchShareURL, !watchShareURL.isEmpty {
                lines.append("即時留守連結：\(watchShareURL)")
            }
        }
        return lines.joined(separator: "\n")
    }

    private static let nullOrNil: Double? = nil
}
