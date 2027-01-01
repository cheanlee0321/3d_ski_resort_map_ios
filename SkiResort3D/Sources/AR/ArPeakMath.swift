import Foundation

struct ArPeak: Identifiable, Equatable {
    let id: String
    let nameZh: String
    let nameJa: String
    let nameEn: String
    let lat: Double
    let lon: Double
    let elevationM: Double
    let source: String

    init(
        id: String,
        nameZh: String,
        nameJa: String,
        nameEn: String,
        lat: Double,
        lon: Double,
        elevationM: Double,
        source: String = "index"
    ) {
        self.id = id
        self.nameZh = nameZh
        self.nameJa = nameJa
        self.nameEn = nameEn
        self.lat = lat
        self.lon = lon
        self.elevationM = elevationM
        self.source = source
    }

    func localizedName(localeCode: String) -> String {
        if localeCode.hasPrefix("ja") {
            return !nameJa.isEmpty ? nameJa : (!nameZh.isEmpty ? nameZh : nameEn)
        } else if localeCode.hasPrefix("en") {
            return !nameEn.isEmpty ? nameEn : (!nameJa.isEmpty ? nameJa : nameZh)
        } else {
            return !nameZh.isEmpty ? nameZh : (!nameJa.isEmpty ? nameJa : nameEn)
        }
    }
}

struct ObserverPose: Equatable {
    let lat: Double
    let lon: Double
    let elevationM: Double
    let azimuthDeg: Double
    let pitchDeg: Double
    let hfovDeg: Double
    let vfovDeg: Double

    init(
        lat: Double,
        lon: Double,
        elevationM: Double,
        azimuthDeg: Double,
        pitchDeg: Double,
        hfovDeg: Double = 60.0,
        vfovDeg: Double = 46.0
    ) {
        self.lat = lat
        self.lon = lon
        self.elevationM = elevationM
        self.azimuthDeg = azimuthDeg
        self.pitchDeg = pitchDeg
        self.hfovDeg = hfovDeg
        self.vfovDeg = vfovDeg
    }
}

struct ProjectedPeak: Identifiable, Equatable {
    var id: String { peak.id }
    let peak: ArPeak
    let azimuthDeg: Double
    let altitudeDeg: Double
    let distanceM: Double
    let occluded: Bool
    let screenX: Double
    let screenY: Double
    var labelY: Double
}

/// Pure Swift offline AR Peak Finder astronomy/geodesy/projection engine.
enum ArPeakMath {
    private static let earthRadiusM = 6_371_000.0
    private static let atmosphericRefractionK = 0.13

    static func normalizeAzimuth(_ deg: Double) -> Double {
        var d = deg.truncatingRemainder(dividingBy: 360.0)
        if d < 0 { d += 360.0 }
        return d
    }

    static func signedAngleDeltaDeg(target: Double, reference: Double) -> Double {
        var diff = (target - reference + 540.0).truncatingRemainder(dividingBy: 360.0) - 180.0
        if diff <= -180.0 { diff += 360.0 }
        return diff
    }

    static func distanceAndBearing(lat1: Double, lon1: Double, lat2: Double, lon2: Double) -> (distanceM: Double, bearingDeg: Double) {
        let phi1 = lat1 * .pi / 180.0
        let phi2 = lat2 * .pi / 180.0
        let dPhi = (lat2 - lat1) * .pi / 180.0
        let dLam = (lon2 - lon1) * .pi / 180.0

        let a = sin(dPhi / 2.0) * sin(dPhi / 2.0)
            + cos(phi1) * cos(phi2) * sin(dLam / 2.0) * sin(dLam / 2.0)
        let c = 2.0 * atan2(sqrt(a), sqrt(max(0.0, 1.0 - a)))
        let distanceM = earthRadiusM * c

        let y = sin(dLam) * cos(phi2)
        let x = cos(phi1) * sin(phi2) - sin(phi1) * cos(phi2) * cos(dLam)
        let bearing = normalizeAzimuth(atan2(y, x) * 180.0 / .pi)
        return (distanceM, bearing)
    }

    static func apparentAltitudeDeg(observerEleM: Double, peakEleM: Double, distanceM: Double) -> Double {
        guard distanceM >= 1.0 else { return 0 }
        let curvatureDropM = (1.0 - atmosphericRefractionK) * (distanceM * distanceM) / (2.0 * earthRadiusM)
        let deltaH = peakEleM - observerEleM - curvatureDropM
        return atan2(deltaH, distanceM) * 180.0 / .pi
    }

    static func projectPeaks(
        peaks: [ArPeak],
        pose: ObserverPose,
        maxDistanceM: Double = 120_000.0
    ) -> [ProjectedPeak] {
        let halfH = pose.hfovDeg / 2.0
        let halfV = pose.vfovDeg / 2.0

        var visible: [ProjectedPeak] = []
        for peak in peaks {
            let (dist, bearing) = distanceAndBearing(lat1: pose.lat, lon1: pose.lon, lat2: peak.lat, lon2: peak.lon)
            if dist < 100.0 || dist > maxDistanceM { continue }
            let dAz = signedAngleDeltaDeg(target: bearing, reference: pose.azimuthDeg)
            if abs(dAz) > halfH + 4.0 { continue }

            let alt = apparentAltitudeDeg(observerEleM: pose.elevationM, peakEleM: peak.elevationM, distanceM: dist)
            let dAlt = alt - pose.pitchDeg
            if abs(dAlt) > halfV + 6.0 { continue }

            let screenX = 0.5 + dAz / pose.hfovDeg
            let screenY = 0.5 - dAlt / pose.vfovDeg
            visible.append(
                ProjectedPeak(
                    peak: peak,
                    azimuthDeg: bearing,
                    altitudeDeg: alt,
                    distanceM: dist,
                    occluded: false,
                    screenX: screenX,
                    screenY: screenY,
                    labelY: max(0.08, min(0.88, screenY - 0.05))
                )
            )
        }

        // De-overlap nearby labels vertically
        visible.sort { $0.screenX < $1.screenX }
        if visible.count > 1 {
            for i in 1..<visible.count {
                if abs(visible[i].screenX - visible[i - 1].screenX) < 0.14 &&
                    abs(visible[i].labelY - visible[i - 1].labelY) < 0.06 {
                    visible[i].labelY = max(0.06, visible[i - 1].labelY - 0.065)
                }
            }
        }
        return visible
    }
}
