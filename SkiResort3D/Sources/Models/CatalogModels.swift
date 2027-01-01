import Foundation

struct IOSResortCatalog: Codable, Equatable {
    let schemaVersion: Int
    let packBundleMode: String
    let totalResorts: Int
    var bundledPacks: Int
    let prefectures: [PrefectureItem]
    var resorts: [ResortItem]
}

struct PrefectureItem: Codable, Equatable, Identifiable {
    let regionName: String
    let jaName: String
    let enName: String
    let areaGroup: String
    let jaAreaGroup: String
    let enAreaGroup: String
    let order: Int

    var id: String { regionName }

    func localizedName(for languageCode: String) -> String {
        switch languageCode {
        case "zh-TW": return regionName
        case "ja": return jaName
        default: return enName
        }
    }

    func localizedAreaGroup(for languageCode: String) -> String {
        switch languageCode {
        case "zh-TW": return areaGroup
        case "ja": return jaAreaGroup
        default: return enAreaGroup
        }
    }
}

struct SnowForecastTarget: Codable, Equatable {
    let slug: String
    let label: String?
    let labelZh: String?
    let labelJa: String?
    let labelEn: String?
}

struct ResortItem: Codable, Equatable, Identifiable {
    let id: String
    let nameZh: String
    let nameJa: String
    let nameEn: String
    let subtitle: String
    let regionName: String
    let imagePath: String
    let routeCount: Int
    let aboutResorts: [String]
    let isBackcountry: Bool
    let packUrl: String
    var packBundled: Bool
    let lat: Double
    let lon: Double
    let botEle: Double
    let midEle: Double
    let topEle: Double
    let snowForecastSlugs: [SnowForecastTarget]

    func localizedName(for languageCode: String) -> String {
        switch languageCode {
        case "zh-TW": return nameZh
        case "ja": return nameJa
        default: return nameEn
        }
    }

    func matchesSearch(_ query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if q.isEmpty { return true }
        return id.lowercased().contains(q)
            || nameZh.lowercased().contains(q)
            || nameJa.lowercased().contains(q)
            || nameEn.lowercased().contains(q)
            || regionName.lowercased().contains(q)
            || subtitle.lowercased().contains(q)
    }
}
