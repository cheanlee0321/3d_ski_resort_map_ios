import Foundation

struct NavigationState: Equatable {
    var isActive: Bool = false
    var route: RouteRecord? = nil
    var waypoints: [RouteWaypoint] = []
    var targetIndex: Int = 0
    var distanceToNextM: Double = 0
    var bearingToNextDeg: Double = 0
    var relativeArrowDeg: Double = 0
    var remainingDistanceM: Double = 0
    var remainingEtaSec: Int64 = 0
    var offRouteDistanceM: Double = 0
    var isOffRoute: Bool = false
    var isArrived: Bool = false
    var liveAvgSpeedKmh: Double? = nil
}

/// Pure Swift port of Android's NavigationEngine (off-route detection, 20 m arrival progression, dual-mode ETA).
enum NavigationEngine {
    static let arrivalRadiusM: Double = 20.0
    static let defaultOffRouteM: Double = 50.0
    static let defaultSkiSpeedKmh: Double = 20.0
    static let defaultHikeBaseKmh: Double = 3.8
    private static let hikeClimbPenaltySecPerM: Double = 6.0
    private static let hikeSteepDescentSecPerM: Double = 1.5

    static func initialBearingDeg(lat1: Double, lon1: Double, lat2: Double, lon2: Double) -> Double {
        let phi1 = lat1 * .pi / 180.0
        let phi2 = lat2 * .pi / 180.0
        let dLam = (lon2 - lon1) * .pi / 180.0
        let y = sin(dLam) * cos(phi2)
        let x = cos(phi1) * sin(phi2) - sin(phi1) * cos(phi2) * cos(dLam)
        let deg = atan2(y, x) * 180.0 / .pi
        return (deg + 360.0).truncatingRemainder(dividingBy: 360.0)
    }

    static func relativeTurnAngleDeg(bearingToTargetDeg: Double, userHeadingDeg: Double?) -> Double {
        guard let heading = userHeadingDeg, heading.isFinite else { return bearingToTargetDeg }
        var diff = bearingToTargetDeg - heading
        while diff > 180.0 { diff -= 360.0 }
        while diff < -180.0 { diff += 360.0 }
        return diff
    }

    static func distanceToPolylineMeters(lat: Double, lon: Double, waypoints: [RouteWaypoint]) -> Double {
        guard !waypoints.isEmpty else { return 0 }
        if waypoints.count == 1 {
            return GeoUtils.haversineDistanceMeters(lat1: lat, lon1: lon, lat2: waypoints[0].lat, lon2: waypoints[0].lon)
        }
        let mPerDegLat = 110_950.0
        let mPerDegLon = 111_320.0 * cos(lat * .pi / 180.0)

        var minDist = Double.infinity
        for i in 1..<waypoints.count {
            let a = waypoints[i - 1]
            let b = waypoints[i]
            let ax = (a.lon - lon) * mPerDegLon
            let ay = (a.lat - lat) * mPerDegLat
            let bx = (b.lon - lon) * mPerDegLon
            let by = (b.lat - lat) * mPerDegLat
            let vx = bx - ax
            let vy = by - ay
            let lenSq = vx * vx + vy * vy
            let d: Double
            if lenSq < 1e-6 {
                d = hypot(ax, ay)
            } else {
                let t = min(max(-(ax * vx + ay * vy) / lenSq, 0.0), 1.0)
                d = hypot(ax + vx * t, ay + vy * t)
            }
            if d < minDist { minDist = d }
        }
        return minDist
    }

    static func estimateRouteMetrics(waypoints: [RouteWaypoint], activityType: String) -> RouteMetrics {
        guard waypoints.count >= 2 else {
            return RouteMetrics(totalDistance3dM: 0, ascentM: 0, descentM: 0, verticalDropM: 0, estimatedDurationSec: 0)
        }
        var dist3d = 0.0
        var ascent = 0.0
        var descent = 0.0
        for i in 1..<waypoints.count {
            let a = waypoints[i - 1]
            let b = waypoints[i]
            let h = GeoUtils.haversineDistanceMeters(lat1: a.lat, lon1: a.lon, lat2: b.lat, lon2: b.lon)
            let dEle = b.ele - a.ele
            dist3d += hypot(h, dEle)
            if dEle > 0 { ascent += dEle } else { descent += -dEle }
        }
        let drop = max(0.0, waypoints[0].ele - waypoints[waypoints.count - 1].ele, descent)
        let eta = estimateRemainingSeconds(
            remainingDistM: dist3d,
            remainingAscentM: ascent,
            remainingDescentM: descent,
            activityType: activityType,
            liveAvgSpeedKmh: nil
        )
        return RouteMetrics(
            totalDistance3dM: dist3d,
            ascentM: ascent,
            descentM: descent,
            verticalDropM: drop,
            estimatedDurationSec: eta
        )
    }

    static func estimateRemainingSeconds(
        remainingDistM: Double,
        remainingAscentM: Double = 0,
        remainingDescentM: Double = 0,
        activityType: String,
        liveAvgSpeedKmh: Double? = nil
    ) -> Int64 {
        guard remainingDistM > 1.0 else { return 0 }
        if activityType == "ski" {
            let spdKmh: Double
            if let live = liveAvgSpeedKmh, live.isFinite, live >= 3.0 {
                spdKmh = live
            } else {
                spdKmh = defaultSkiSpeedKmh
            }
            return Int64((remainingDistM / (spdKmh / 3.6)).rounded())
        } else {
            if let live = liveAvgSpeedKmh, live.isFinite, live >= 0.8 {
                return Int64((remainingDistM / (live / 3.6)).rounded())
            }
            let flatSec = remainingDistM / (defaultHikeBaseKmh / 3.6)
            let climbSec = max(0, remainingAscentM) * hikeClimbPenaltySecPerM
            let descSec = max(0, remainingDescentM) * hikeSteepDescentSecPerM * 0.25
            return Int64((flatSec + climbSec + descSec).rounded())
        }
    }

    static func start(route: RouteRecord, waypoints: [RouteWaypoint]) -> NavigationState {
        guard !waypoints.isEmpty else { return NavigationState() }
        let metrics = estimateRouteMetrics(waypoints: waypoints, activityType: route.activityType)
        return NavigationState(
            isActive: true,
            route: route,
            waypoints: waypoints,
            targetIndex: 0,
            distanceToNextM: 0,
            bearingToNextDeg: 0,
            relativeArrowDeg: 0,
            remainingDistanceM: metrics.totalDistance3dM,
            remainingEtaSec: metrics.estimatedDurationSec,
            offRouteDistanceM: 0,
            isOffRoute: false,
            isArrived: false,
            liveAvgSpeedKmh: nil
        )
    }

    static func update(
        state: NavigationState,
        location: BridgeLocationPayload,
        liveAvgSpeedKmh: Double? = nil,
        offRouteThresholdM: Double = defaultOffRouteM
    ) -> NavigationState {
        guard state.isActive, let route = state.route, !state.waypoints.isEmpty else {
            return state
        }

        var next = state
        var idx = min(max(state.targetIndex, 0), state.waypoints.count - 1)
        var target = state.waypoints[idx]
        var distToNext = GeoUtils.haversineDistanceMeters(
            lat1: location.lat, lon1: location.lon,
            lat2: target.lat, lon2: target.lon
        )

        // Auto-advance through waypoints within arrival radius
        while distToNext <= arrivalRadiusM && idx < state.waypoints.count - 1 {
            idx += 1
            target = state.waypoints[idx]
            distToNext = GeoUtils.haversineDistanceMeters(
                lat1: location.lat, lon1: location.lon,
                lat2: target.lat, lon2: target.lon
            )
        }

        let arrived = idx == state.waypoints.count - 1 && distToNext <= arrivalRadiusM
        let bearing = initialBearingDeg(lat1: location.lat, lon1: location.lon, lat2: target.lat, lon2: target.lon)
        let relArrow = relativeTurnAngleDeg(bearingToTargetDeg: bearing, userHeadingDeg: location.heading)
        let offRouteDist = distanceToPolylineMeters(lat: location.lat, lon: location.lon, waypoints: state.waypoints)
        let isOffRoute = !arrived && offRouteDist > offRouteThresholdM

        var remDist = distToNext
        var remAsc = max(0, target.ele - (location.ele ?? target.ele))
        var remDesc = max(0, (location.ele ?? target.ele) - target.ele)
        if idx < state.waypoints.count - 1 {
            for i in (idx + 1)..<state.waypoints.count {
                let a = state.waypoints[i - 1]
                let b = state.waypoints[i]
                let h = GeoUtils.haversineDistanceMeters(lat1: a.lat, lon1: a.lon, lat2: b.lat, lon2: b.lon)
                let dEle = b.ele - a.ele
                remDist += hypot(h, dEle)
                if dEle > 0 { remAsc += dEle } else { remDesc += -dEle }
            }
        }

        let eta = arrived ? 0 : estimateRemainingSeconds(
            remainingDistM: remDist,
            remainingAscentM: remAsc,
            remainingDescentM: remDesc,
            activityType: route.activityType,
            liveAvgSpeedKmh: liveAvgSpeedKmh
        )

        next.targetIndex = idx
        next.distanceToNextM = distToNext
        next.bearingToNextDeg = bearing
        next.relativeArrowDeg = relArrow
        next.remainingDistanceM = arrived ? 0 : remDist
        next.remainingEtaSec = eta
        next.offRouteDistanceM = offRouteDist
        next.isOffRoute = isOffRoute
        next.isArrived = arrived
        next.liveAvgSpeedKmh = liveAvgSpeedKmh
        return next
    }

    static func advanceWaypoint(state: NavigationState) -> NavigationState {
        guard state.isActive, !state.waypoints.isEmpty else { return state }
        var next = state
        next.targetIndex = min(state.targetIndex + 1, state.waypoints.count - 1)
        return next
    }

    static func stop() -> NavigationState {
        NavigationState()
    }
}
