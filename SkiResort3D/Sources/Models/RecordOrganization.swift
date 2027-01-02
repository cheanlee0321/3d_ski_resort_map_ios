import Foundation

enum RecordCategory {
    static let resort3d = "resort3d"
    static let explore = "explore"

    static func normalize(_ raw: String?, resortId: String? = nil) -> String {
        let cleaned = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch cleaned {
        case resort3d, "resort", "resort_3d", "ski_resort":
            return resort3d
        case explore, "hike", "mountain", "planner":
            return explore
        default:
            if let resortId, !resortId.isEmpty {
                return resort3d
            }
            return explore
        }
    }
}

enum RecordCategoryFilter: String, CaseIterable, Identifiable {
    case all
    case resort3d
    case explore

    var id: String { rawValue }
}

enum RecordGroupBy: String, CaseIterable, Identifiable {
    case date
    case location

    var id: String { rawValue }
}

enum RecordSourceFilter: String, CaseIterable, Identifiable {
    case all
    case recorded
    case imported

    var id: String { rawValue }
}

struct RecordFilterState: Equatable {
    var category: RecordCategoryFilter = .all
    var groupBy: RecordGroupBy = .date
    var query: String = ""
    var periodFilter: String? = nil // nil = all; e.g. "2026/27" (season) or "2026" (year)
    var sourceFilter: RecordSourceFilter = .all
    var starredOnly: Bool = false
}

struct RecordMetaEditResult: Equatable {
    var title: String
    var category: String
    var resortId: String?
    var regionName: String?
    var locationLabel: String?
    var notes: String?
}

struct TrackGroup: Identifiable, Equatable {
    let key: String
    let title: String
    let subtitle: String?
    let items: [TrackRecord]
    let totalDistanceM: Double
    let totalVerticalDropM: Double
    let totalAscentM: Double
    let totalRuns: Int

    var id: String { key }
}

struct RouteGroup: Identifiable, Equatable {
    let key: String
    let title: String
    let subtitle: String?
    let items: [RouteRecord]
    let totalDistanceM: Double
    let totalAscentM: Double
    let totalDescentM: Double

    var id: String { key }
}

enum RecordOrganizer {
    private static func calendar(for timeZone: TimeZone) -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        return cal
    }

    private static func dateComponents(epochMs: Int64, timeZone: TimeZone) -> DateComponents {
        let date = Date(timeIntervalSince1970: Double(epochMs) / 1000.0)
        return calendar(for: timeZone).dateComponents([.year, .month, .day], from: date)
    }

    /// Northern-hemisphere ski season key (Oct–Sep), e.g., 2026-12-21 -> "2026/27", 2027-02-10 -> "2026/27".
    static func seasonKey(epochMs: Int64, timeZone: TimeZone = .current) -> String {
        let comp = dateComponents(epochMs: epochMs, timeZone: timeZone)
        let year = comp.year ?? 1970
        let month = comp.month ?? 1
        let startYear = month >= 10 ? year : year - 1
        let endShort = ((startYear + 1) % 100 + 100) % 100
        return String(format: "%04d/%02d", startYear, endShort)
    }

    static func yearKey(epochMs: Int64, timeZone: TimeZone = .current) -> String {
        let comp = dateComponents(epochMs: epochMs, timeZone: timeZone)
        return String(format: "%04d", comp.year ?? 1970)
    }

    static func yearMonthKey(epochMs: Int64, timeZone: TimeZone = .current) -> String {
        let comp = dateComponents(epochMs: epochMs, timeZone: timeZone)
        return String(format: "%04d-%02d", comp.year ?? 1970, comp.month ?? 1)
    }

    static func dateKey(epochMs: Int64, timeZone: TimeZone = .current) -> String {
        let comp = dateComponents(epochMs: epochMs, timeZone: timeZone)
        return String(format: "%04d-%02d-%02d", comp.year ?? 1970, comp.month ?? 1, comp.day ?? 1)
    }

    static func effectiveCategory(track: TrackRecord) -> String {
        RecordCategory.normalize(track.category, resortId: track.resortId)
    }

    static func effectiveCategory(route: RouteRecord) -> String {
        RecordCategory.normalize(route.category, resortId: route.resortId)
    }

    static func resolveDisplayLocation(
        resortId: String?,
        regionName: String?,
        locationLabel: String?,
        resortMap: [String: ResortItem],
        languageCode: String
    ) -> (region: String?, location: String?) {
        let resort = resortId.flatMap { resortMap[$0] }
        let trimmedLabel = locationLabel?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedLabel: String?
        if let trimmedLabel, !trimmedLabel.isEmpty {
            resolvedLabel = trimmedLabel
        } else {
            resolvedLabel = resort?.localizedName(for: languageCode)
        }
        let trimmedRegion = regionName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedRegion: String?
        if let trimmedRegion, !trimmedRegion.isEmpty {
            resolvedRegion = trimmedRegion
        } else if let r = resort?.regionName, !r.isEmpty {
            resolvedRegion = r
        } else {
            resolvedRegion = nil
        }
        return (resolvedRegion, resolvedLabel)
    }

    static func buildPlaceLabel(region: String?, location: String?) -> String? {
        let reg = region?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let loc = location?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !reg.isEmpty && !loc.isEmpty && reg != loc {
            return "\(reg) · \(loc)"
        } else if !loc.isEmpty {
            return loc
        } else if !reg.isEmpty {
            return reg
        }
        return nil
    }

    static func availableTrackPeriods(
        tracks: [TrackRecord],
        categoryFilter: RecordCategoryFilter,
        timeZone: TimeZone = .current
    ) -> [String] {
        let useSeason = categoryFilter == .resort3d
        var seen = Set<String>()
        for t in tracks where matchesCategory(effectiveCategory(track: t), filter: categoryFilter) {
            let p = useSeason ? seasonKey(epochMs: t.startTimeMs, timeZone: timeZone) : yearKey(epochMs: t.startTimeMs, timeZone: timeZone)
            seen.insert(p)
        }
        return seen.sorted(by: >)
    }

    static func availableRoutePeriods(
        routes: [RouteRecord],
        categoryFilter: RecordCategoryFilter,
        timeZone: TimeZone = .current
    ) -> [String] {
        let useSeason = categoryFilter == .resort3d
        var seen = Set<String>()
        for r in routes where matchesCategory(effectiveCategory(route: r), filter: categoryFilter) {
            let p = useSeason ? seasonKey(epochMs: r.updatedAtMs, timeZone: timeZone) : yearKey(epochMs: r.updatedAtMs, timeZone: timeZone)
            seen.insert(p)
        }
        return seen.sorted(by: >)
    }

    static func filterTracks(
        tracks: [TrackRecord],
        filter: RecordFilterState,
        resortMap: [String: ResortItem],
        languageCode: String,
        timeZone: TimeZone = .current
    ) -> [TrackRecord] {
        let q = filter.query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let useSeason = filter.category == .resort3d
        return tracks.filter { t in
            if !matchesCategory(effectiveCategory(track: t), filter: filter.category) { return false }
            if filter.starredOnly && !t.isStarred { return false }
            switch filter.sourceFilter {
            case .recorded:
                if t.source != "recorded" { return false }
            case .imported:
                if t.source != "imported" { return false }
            case .all:
                break
            }
            if let pf = filter.periodFilter, !pf.isEmpty {
                let period = useSeason ? seasonKey(epochMs: t.startTimeMs, timeZone: timeZone) : yearKey(epochMs: t.startTimeMs, timeZone: timeZone)
                if period != pf { return false }
            }
            if !q.isEmpty {
                let (region, label) = resolveDisplayLocation(
                    resortId: t.resortId,
                    regionName: t.regionName,
                    locationLabel: t.locationLabel,
                    resortMap: resortMap,
                    languageCode: languageCode
                )
                let resort = t.resortId.flatMap { resortMap[$0] }
                let haystack = [
                    t.title,
                    region ?? "",
                    label ?? "",
                    t.notes ?? "",
                    resort?.nameZh ?? "",
                    resort?.nameJa ?? "",
                    resort?.nameEn ?? "",
                    dateKey(epochMs: t.startTimeMs, timeZone: timeZone),
                ].joined(separator: " ").lowercased()
                if !haystack.contains(q) { return false }
            }
            return true
        }
    }

    static func filterRoutes(
        routes: [RouteRecord],
        filter: RecordFilterState,
        resortMap: [String: ResortItem],
        languageCode: String,
        timeZone: TimeZone = .current
    ) -> [RouteRecord] {
        let q = filter.query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let useSeason = filter.category == .resort3d
        return routes.filter { r in
            if !matchesCategory(effectiveCategory(route: r), filter: filter.category) { return false }
            if filter.starredOnly && !r.isStarred { return false }
            if let pf = filter.periodFilter, !pf.isEmpty {
                let period = useSeason ? seasonKey(epochMs: r.updatedAtMs, timeZone: timeZone) : yearKey(epochMs: r.updatedAtMs, timeZone: timeZone)
                if period != pf { return false }
            }
            if !q.isEmpty {
                let (region, label) = resolveDisplayLocation(
                    resortId: r.resortId,
                    regionName: r.regionName,
                    locationLabel: r.locationLabel,
                    resortMap: resortMap,
                    languageCode: languageCode
                )
                let resort = r.resortId.flatMap { resortMap[$0] }
                let haystack = [
                    r.title,
                    region ?? "",
                    label ?? "",
                    r.notes ?? "",
                    resort?.nameZh ?? "",
                    resort?.nameJa ?? "",
                    resort?.nameEn ?? "",
                    dateKey(epochMs: r.updatedAtMs, timeZone: timeZone),
                ].joined(separator: " ").lowercased()
                if !haystack.contains(q) { return false }
            }
            return true
        }
    }

    static func groupTracks(
        tracks: [TrackRecord],
        filter: RecordFilterState,
        resortMap: [String: ResortItem],
        languageCode: String,
        unclassifiedLocationLabel: String,
        seasonLabelFormatter: (String) -> String,
        yearMonthLabelFormatter: (Int, Int) -> String,
        timeZone: TimeZone = .current
    ) -> [TrackGroup] {
        guard !tracks.isEmpty else { return [] }
        let sorted = tracks.sorted { $0.startTimeMs > $1.startTimeMs }
        var order: [String] = []
        var buckets: [String: [TrackRecord]] = [:]
        var titles: [String: (String, String?)] = [:]

        switch filter.groupBy {
        case .date:
            let useSeason = filter.category == .resort3d
            for t in sorted {
                let comp = dateComponents(epochMs: t.startTimeMs, timeZone: timeZone)
                let y = comp.year ?? 1970
                let m = comp.month ?? 1
                let ymKey = String(format: "%04d-%02d", y, m)
                let season = seasonKey(epochMs: t.startTimeMs, timeZone: timeZone)
                let key = useSeason ? "date:\(season):\(ymKey)" : "date:\(ymKey)"
                if buckets[key] == nil {
                    order.append(key)
                    buckets[key] = []
                    let ymTitle = yearMonthLabelFormatter(y, m)
                    titles[key] = useSeason ? ("\(seasonLabelFormatter(season)) · \(ymTitle)", nil) : (ymTitle, nil)
                }
                buckets[key]?.append(t)
            }

        case .location:
            for t in sorted {
                let (region, label) = resolveDisplayLocation(
                    resortId: t.resortId,
                    regionName: t.regionName,
                    locationLabel: t.locationLabel,
                    resortMap: resortMap,
                    languageCode: languageCode
                )
                let regText = region ?? ""
                let locText = label ?? ""
                let isUnclassified = locText.isEmpty && regText.isEmpty
                let key: String
                if let rid = t.resortId, !rid.isEmpty {
                    key = "loc:resort:\(rid)"
                } else if !isUnclassified {
                    key = "loc:\(regText)|\(locText)"
                } else {
                    key = "loc:__unclassified__"
                }
                if buckets[key] == nil {
                    order.append(key)
                    buckets[key] = []
                    let title: String
                    if !locText.isEmpty {
                        title = locText
                    } else if !regText.isEmpty {
                        title = regText
                    } else {
                        title = unclassifiedLocationLabel
                    }
                    let subtitle = (!locText.isEmpty && !regText.isEmpty && regText != locText) ? regText : nil
                    titles[key] = (title, subtitle)
                }
                buckets[key]?.append(t)
            }
            order.sort { lhs, rhs in
                let lUnc = lhs == "loc:__unclassified__"
                let rUnc = rhs == "loc:__unclassified__"
                if lUnc != rUnc { return !lUnc }
                let lTs = buckets[lhs]?.first?.startTimeMs ?? 0
                let rTs = buckets[rhs]?.first?.startTimeMs ?? 0
                return lTs > rTs
            }
        }

        return order.compactMap { key -> TrackGroup? in
            guard let list = buckets[key] else { return nil }
            let meta = titles[key] ?? (key, nil)
            return TrackGroup(
                key: key,
                title: meta.0,
                subtitle: meta.1,
                items: list,
                totalDistanceM: list.reduce(0.0) { $0 + $1.totalDistanceM },
                totalVerticalDropM: list.reduce(0.0) { $0 + $1.skiVerticalDropM },
                totalAscentM: list.reduce(0.0) { $0 + $1.hikeAscentM },
                totalRuns: list.reduce(0) { $0 + $1.skiRunCount }
            )
        }
    }

    static func groupRoutes(
        routes: [RouteRecord],
        filter: RecordFilterState,
        resortMap: [String: ResortItem],
        languageCode: String,
        unclassifiedLocationLabel: String,
        seasonLabelFormatter: (String) -> String,
        yearMonthLabelFormatter: (Int, Int) -> String,
        timeZone: TimeZone = .current
    ) -> [RouteGroup] {
        guard !routes.isEmpty else { return [] }
        let sorted = routes.sorted { $0.updatedAtMs > $1.updatedAtMs }
        var order: [String] = []
        var buckets: [String: [RouteRecord]] = [:]
        var titles: [String: (String, String?)] = [:]

        switch filter.groupBy {
        case .date:
            let useSeason = filter.category == .resort3d
            for r in sorted {
                let comp = dateComponents(epochMs: r.updatedAtMs, timeZone: timeZone)
                let y = comp.year ?? 1970
                let m = comp.month ?? 1
                let ymKey = String(format: "%04d-%02d", y, m)
                let season = seasonKey(epochMs: r.updatedAtMs, timeZone: timeZone)
                let key = useSeason ? "rdate:\(season):\(ymKey)" : "rdate:\(ymKey)"
                if buckets[key] == nil {
                    order.append(key)
                    buckets[key] = []
                    let ymTitle = yearMonthLabelFormatter(y, m)
                    titles[key] = useSeason ? ("\(seasonLabelFormatter(season)) · \(ymTitle)", nil) : (ymTitle, nil)
                }
                buckets[key]?.append(r)
            }

        case .location:
            for r in sorted {
                let (region, label) = resolveDisplayLocation(
                    resortId: r.resortId,
                    regionName: r.regionName,
                    locationLabel: r.locationLabel,
                    resortMap: resortMap,
                    languageCode: languageCode
                )
                let regText = region ?? ""
                let locText = label ?? ""
                let isUnclassified = locText.isEmpty && regText.isEmpty
                let key: String
                if let rid = r.resortId, !rid.isEmpty {
                    key = "rloc:resort:\(rid)"
                } else if !isUnclassified {
                    key = "rloc:\(regText)|\(locText)"
                } else {
                    key = "rloc:__unclassified__"
                }
                if buckets[key] == nil {
                    order.append(key)
                    buckets[key] = []
                    let title: String
                    if !locText.isEmpty {
                        title = locText
                    } else if !regText.isEmpty {
                        title = regText
                    } else {
                        title = unclassifiedLocationLabel
                    }
                    let subtitle = (!locText.isEmpty && !regText.isEmpty && regText != locText) ? regText : nil
                    titles[key] = (title, subtitle)
                }
                buckets[key]?.append(r)
            }
            order.sort { lhs, rhs in
                let lUnc = lhs == "rloc:__unclassified__"
                let rUnc = rhs == "rloc:__unclassified__"
                if lUnc != rUnc { return !lUnc }
                let lTs = buckets[lhs]?.first?.updatedAtMs ?? 0
                let rTs = buckets[rhs]?.first?.updatedAtMs ?? 0
                return lTs > rTs
            }
        }

        return order.compactMap { key -> RouteGroup? in
            guard let list = buckets[key] else { return nil }
            let meta = titles[key] ?? (key, nil)
            return RouteGroup(
                key: key,
                title: meta.0,
                subtitle: meta.1,
                items: list,
                totalDistanceM: list.reduce(0.0) { $0 + $1.totalDistance3dM },
                totalAscentM: list.reduce(0.0) { $0 + $1.ascentM },
                totalDescentM: list.reduce(0.0) { $0 + $1.descentM }
            )
        }
    }

    private static func matchesCategory(_ category: String, filter: RecordCategoryFilter) -> Bool {
        switch filter {
        case .all: return true
        case .resort3d: return category == RecordCategory.resort3d
        case .explore: return category == RecordCategory.explore
        }
    }
}
