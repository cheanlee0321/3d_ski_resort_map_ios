import Foundation
import CoreLocation

struct ResolvedRecordLocation: Equatable {
    let category: String // RecordCategory.resort3d | RecordCategory.explore
    let resortId: String?
    let regionName: String?
    let locationLabel: String?
}

/// Three-layer offline-first location & category resolver for GPX tracks and routes:
///  Layer 1 (Offline): Match 3D Ski Resort catalog within resortMatchRadiusKm -> category = "resort3d"
///  Layer 2 (Offline): Match curated Japan peaks database within peakMatchRadiusKm -> category = "explore"
///  Layer 3 (Online, optional): CLGeocoder reverse-lookup for regionName + locationLabel
enum RecordLocationResolver {
    static let resortMatchRadiusKm = 4.5
    static let peakMatchRadiusKm = 8.0

    static func computeCentroid(_ coords: [(Double, Double)]) -> (Double, Double)? {
        let valid = coords.filter { lat, lon in
            lat.isFinite && lon.isFinite && lat >= -90.0 && lat <= 90.0 && lon >= -180.0 && lon <= 180.0
        }
        guard !valid.isEmpty else { return nil }
        let count = Double(valid.count)
        let latSum = valid.reduce(0.0) { $0 + $1.0 }
        let lonSum = valid.reduce(0.0) { $0 + $1.1 }
        return (latSum / count, lonSum / count)
    }

    static func resolveOffline(
        lat: Double,
        lon: Double,
        resorts: [ResortItem],
        categoryHint: String? = nil,
        resortIdHint: String? = nil,
        regionNameHint: String? = nil,
        locationLabelHint: String? = nil,
        peaks: [ArPeak] = ArPeakRepository.iconicJapanPeaks
    ) -> ResolvedRecordLocation {
        let cleanRegionHint = regionNameHint?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty
        let cleanLocationHint = locationLabelHint?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty

        // 1. Honor explicit resortId hint if valid
        if let rid = resortIdHint?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty,
           let hintedResort = resorts.first(where: { $0.id == rid }) {
            let cat = categoryHint != nil
                ? RecordCategory.normalize(categoryHint, resortId: hintedResort.id)
                : RecordCategory.resort3d
            return ResolvedRecordLocation(
                category: cat,
                resortId: cat == RecordCategory.resort3d ? hintedResort.id : nil,
                regionName: cleanRegionHint ?? hintedResort.regionName.nonEmpty,
                locationLabel: cleanLocationHint ?? hintedResort.nameZh.nonEmpty
            )
        }

        // 2. If category explicitly marked explore with explicit location, respect it without overriding into resort3d
        let normalizedHint = categoryHint?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty.map {
            RecordCategory.normalize($0, resortId: nil)
        }
        if normalizedHint == RecordCategory.explore, let loc = cleanLocationHint {
            return ResolvedRecordLocation(
                category: RecordCategory.explore,
                resortId: nil,
                regionName: cleanRegionHint,
                locationLabel: loc
            )
        }

        // Layer 1 (Offline): Match 3D ski resort catalog
        if lat.isFinite && lon.isFinite && normalizedHint != RecordCategory.explore,
           let nearest = GeoUtils.findNearestResort(lat: lat, lon: lon, resorts: resorts),
           nearest.distanceKm <= resortMatchRadiusKm {
            return ResolvedRecordLocation(
                category: RecordCategory.resort3d,
                resortId: nearest.resort.id,
                regionName: cleanRegionHint ?? nearest.resort.regionName.nonEmpty,
                locationLabel: cleanLocationHint ?? nearest.resort.nameZh.nonEmpty
            )
        }

        // Layer 2 (Offline): Match curated Japan peaks database
        if lat.isFinite && lon.isFinite {
            var bestPeak: ArPeak?
            var bestDistKm = peakMatchRadiusKm
            for peak in peaks {
                let d = GeoUtils.haversineDistanceKm(lat1: lat, lon1: lon, lat2: peak.lat, lon2: peak.lon)
                if d <= bestDistKm {
                    bestDistKm = d
                    bestPeak = peak
                }
            }
            if let bestPeak {
                return ResolvedRecordLocation(
                    category: RecordCategory.explore,
                    resortId: nil,
                    regionName: cleanRegionHint,
                    locationLabel: cleanLocationHint ?? bestPeak.nameZh.nonEmpty
                )
            }
        }

        // Fallback: explore with whatever hints exist
        return ResolvedRecordLocation(
            category: normalizedHint ?? RecordCategory.explore,
            resortId: nil,
            regionName: cleanRegionHint,
            locationLabel: cleanLocationHint
        )
    }

    static func resolveWithGeocoder(
        coords: [(Double, Double)],
        resorts: [ResortItem],
        categoryHint: String? = nil,
        resortIdHint: String? = nil,
        regionNameHint: String? = nil,
        locationLabelHint: String? = nil
    ) async -> ResolvedRecordLocation {
        let anchor = computeCentroid(coords) ?? coords.first
        let offline: ResolvedRecordLocation
        if let anchor {
            offline = resolveOffline(
                lat: anchor.0,
                lon: anchor.1,
                resorts: resorts,
                categoryHint: categoryHint,
                resortIdHint: resortIdHint,
                regionNameHint: regionNameHint,
                locationLabelHint: locationLabelHint
            )
        } else {
            offline = ResolvedRecordLocation(
                category: RecordCategory.normalize(categoryHint, resortId: resortIdHint),
                resortId: resortIdHint?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty,
                regionName: regionNameHint?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty,
                locationLabel: locationLabelHint?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty
            )
        }

        guard let anchor,
              offline.regionName == nil || offline.locationLabel == nil else {
            return offline
        }

        let geo = await reverseGeocodeSafe(lat: anchor.0, lon: anchor.1)
        return ResolvedRecordLocation(
            category: offline.category,
            resortId: offline.resortId,
            regionName: offline.regionName ?? geo?.0,
            locationLabel: offline.locationLabel ?? geo?.1
        )
    }

    private static func reverseGeocodeSafe(lat: Double, lon: Double) async -> (String?, String?)? {
        let geocoder = CLGeocoder()
        let location = CLLocation(latitude: lat, longitude: lon)
        guard let placemark = try? await geocoder.reverseGeocodeLocation(location).first else {
            return nil
        }
        let region = placemark.administrativeArea?.nonEmpty ?? placemark.country?.nonEmpty
        let placeCandidates: [String?] = [
            placemark.locality?.nonEmpty,
            placemark.subAdministrativeArea?.nonEmpty,
            placemark.subLocality?.nonEmpty,
            placemark.name.flatMap { name in
                let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty, trimmed.contains(where: { !$0.isNumber && $0 != "-" }) else { return nil }
                return trimmed
            },
        ]
        let place = placeCandidates.compactMap { $0 }.first
        if region == nil && place == nil { return nil }
        return (region, place ?? region)
    }
}

private extension String {
    var nonEmpty: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
