import Foundation

enum GeoUtils {
    private static let earthRadiusKm = 6371.0

    static func haversineDistanceKm(lat1: Double, lon1: Double, lat2: Double, lon2: Double) -> Double {
        let dLat = (lat2 - lat1) * .pi / 180.0
        let dLon = (lon2 - lon1) * .pi / 180.0
        let rLat1 = lat1 * .pi / 180.0
        let rLat2 = lat2 * .pi / 180.0

        let sinLat = sin(dLat / 2.0)
        let sinLon = sin(dLon / 2.0)
        let a = sinLat * sinLat + cos(rLat1) * cos(rLat2) * sinLon * sinLon
        let c = 2.0 * atan2(sqrt(a), sqrt(max(0.0, 1.0 - a)))
        return earthRadiusKm * c
    }

    static func haversineDistanceMeters(lat1: Double, lon1: Double, lat2: Double, lon2: Double) -> Double {
        haversineDistanceKm(lat1: lat1, lon1: lon1, lat2: lat2, lon2: lon2) * 1000.0
    }

    static func bearingDegrees(lat1: Double, lon1: Double, lat2: Double, lon2: Double) -> Double {
        let rLat1 = lat1 * .pi / 180.0
        let rLat2 = lat2 * .pi / 180.0
        let dLon = (lon2 - lon1) * .pi / 180.0
        let y = sin(dLon) * cos(rLat2)
        let x = cos(rLat1) * sin(rLat2) - sin(rLat1) * cos(rLat2) * cos(dLon)
        let deg = atan2(y, x) * 180.0 / .pi
        return (deg + 360.0).truncatingRemainder(dividingBy: 360.0)
    }

    static func findNearestResort(lat: Double, lon: Double, resorts: [ResortItem]) -> (resort: ResortItem, distanceKm: Double)? {
        guard !resorts.isEmpty else { return nil }
        var bestResort = resorts[0]
        var bestDist = haversineDistanceKm(lat1: lat, lon1: lon, lat2: bestResort.lat, lon2: bestResort.lon)
        for resort in resorts.dropFirst() {
            let d = haversineDistanceKm(lat1: lat, lon1: lon, lat2: resort.lat, lon2: resort.lon)
            if d < bestDist {
                bestDist = d
                bestResort = resort
            }
        }
        return (bestResort, bestDist)
    }
}
