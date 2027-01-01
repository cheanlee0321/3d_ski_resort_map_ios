import Foundation

struct ComputedTrackStats {
    let updatedTrack: TrackRecord
    let filteredElevations: [Double?]
    let segments: [TrackSegment]
}

/// Pure Swift dual-mode (ski / hike) elevation filtering, segmentation, and statistics engine.
enum TrackStatsCalculator {
    private static let hikeHysteresisM = 3.0
    private static let gapResetMs: Int64 = 30_000
    private static let gpsLpfAlpha = 0.25
    private static let baroComplementaryWeight = 0.85
    private static let minSkiSegSec = 12.0
    private static let minHikeSegSec = 15.0
    private static let minValidRunDropM = 15.0
    private static let minValidRunDistM = 80.0

    static func compute(
        track: TrackRecord,
        points: [TrackPoint],
        demGrid: ResortDemGrid? = nil
    ) -> ComputedTrackStats {
        guard !points.isEmpty else {
            var empty = track
            empty.pointCount = 0
            empty.totalDistanceM = 0
            empty.skiDescentDistanceM = 0
            empty.skiVerticalDropM = 0
            empty.skiRunCount = 0
            empty.liftAscentM = 0
            empty.walkAscentM = 0
            empty.hikeAscentM = 0
            empty.hikeDescentM = 0
            empty.durationSec = 0
            empty.movingSec = 0
            empty.maxSpeedKmh = 0
            empty.avgSpeedKmh = 0
            empty.minEleM = nil
            empty.maxEleM = nil
            empty.demCorrected = false
            return ComputedTrackStats(updatedTrack: empty, filteredElevations: [], segments: [])
        }

        let (filteredEles, demUsed) = filterElevations(points: points, demGrid: demGrid)

        let n = points.count
        var stepHDist = [Double](repeating: 0, count: n)
        var step3dDist = [Double](repeating: 0, count: n)
        var stepDtSec = [Double](repeating: 0, count: n)
        var instantSpeedMps = [Double](repeating: 0, count: n)
        var windowHSpeed = [Double](repeating: 0, count: n)
        var windowVSpeed = [Double](repeating: 0, count: n)

        for i in 1..<n {
            let prev = points[i - 1]
            let curr = points[i]
            let dt = Double(curr.timestampMs - prev.timestampMs) / 1000.0
            let isBreak = curr.isPauseResumeBreak || (curr.timestampMs - prev.timestampMs) > gapResetMs
            if isBreak || dt <= 0 {
                stepDtSec[i] = 0
                continue
            }
            let hDist = GeoUtils.haversineDistanceMeters(lat1: prev.lat, lon1: prev.lon, lat2: curr.lat, lon2: curr.lon)
            let dEle: Double
            if let e0 = filteredEles[i - 1], let e1 = filteredEles[i] {
                dEle = e1 - e0
            } else {
                dEle = 0
            }
            stepHDist[i] = hDist
            step3dDist[i] = hypot(hDist, dEle)
            stepDtSec[i] = dt

            let rawSpd: Double
            if let s = curr.speedMps, s.isFinite, s >= 0 {
                rawSpd = s
            } else {
                rawSpd = hDist / dt
            }
            instantSpeedMps[i] = min(max(rawSpd, 0), 50.0)
        }

        for i in 0..<n {
            let tCurr = points[i].timestampMs
            var j = i
            var distSum = 0.0
            while j > 0 {
                let p = points[j]
                if p.isPauseResumeBreak || (p.timestampMs - points[j - 1].timestampMs) > gapResetMs { break }
                let span = Double(tCurr - points[j - 1].timestampMs) / 1000.0
                distSum += stepHDist[j]
                j -= 1
                if span >= 5.0 { break }
            }
            let totalDt = Double(points[i].timestampMs - points[j].timestampMs) / 1000.0
            if totalDt > 0.5 {
                windowHSpeed[i] = distSum / totalDt
                if let eStart = filteredEles[j], let eEnd = filteredEles[i] {
                    windowVSpeed[i] = (eEnd - eStart) / totalDt
                }
            } else {
                windowHSpeed[i] = instantSpeedMps[i]
                windowVSpeed[i] = 0
            }
        }

        let totalDistM = step3dDist.reduce(0, +)
        let spanSec = max(0, (points[n - 1].timestampMs - points[0].timestampMs) / 1000)
        let totalDurationSec = max(Int64(stepDtSec.reduce(0, +)), spanSec)
        let validEles = filteredEles.compactMap { $0 }
        let minEle = validEles.min()
        let maxEle = validEles.max()
        let maxSpeedKmh = (instantSpeedMps.max() ?? 0) * 3.6

        if track.activityType == "hike" {
            return computeHikeMode(
                track: track,
                points: points,
                filteredEles: filteredEles,
                demUsed: demUsed,
                step3dDist: step3dDist,
                stepDtSec: stepDtSec,
                instantSpeedMps: instantSpeedMps,
                windowHSpeed: windowHSpeed,
                totalDistM: totalDistM,
                totalDurationSec: totalDurationSec,
                minEle: minEle,
                maxEle: maxEle,
                maxSpeedKmh: maxSpeedKmh
            )
        } else {
            return computeSkiMode(
                track: track,
                points: points,
                filteredEles: filteredEles,
                demUsed: demUsed,
                step3dDist: step3dDist,
                stepDtSec: stepDtSec,
                instantSpeedMps: instantSpeedMps,
                windowHSpeed: windowHSpeed,
                windowVSpeed: windowVSpeed,
                totalDistM: totalDistM,
                totalDurationSec: totalDurationSec,
                minEle: minEle,
                maxEle: maxEle,
                maxSpeedKmh: maxSpeedKmh
            )
        }
    }

    private static func filterElevations(points: [TrackPoint], demGrid: ResortDemGrid?) -> ([Double?], Bool) {
        var demUsed = false
        var out: [Double?] = []
        out.reserveCapacity(points.count)

        var lastFiltered: Double?
        var lastBaro: Double?

        for p in points {
            if let demGrid, demGrid.isInsideNear(lat: p.lat, lon: p.lon),
               let demEle = demGrid.sampleElevationMeters(lat: p.lat, lon: p.lon) {
                demUsed = true
                out.append(demEle)
                lastFiltered = demEle
                lastBaro = p.baroRelEleM
                continue
            }

            let gpsEle = p.rawGpsEleM
            let baroEle = p.baroRelEleM
            if let prev = lastFiltered {
                if let baroEle, let prevBaro = lastBaro {
                    let baroPred = prev + (baroEle - prevBaro)
                    if let gpsEle {
                        let fused = baroComplementaryWeight * baroPred + (1.0 - baroComplementaryWeight) * gpsEle
                        out.append(fused)
                        lastFiltered = fused
                    } else {
                        out.append(baroPred)
                        lastFiltered = baroPred
                    }
                    lastBaro = baroEle
                } else if let gpsEle {
                    let lpf = prev + gpsLpfAlpha * (gpsEle - prev)
                    out.append(lpf)
                    lastFiltered = lpf
                    lastBaro = baroEle
                } else {
                    out.append(prev)
                }
            } else {
                let initial = gpsEle
                out.append(initial)
                lastFiltered = initial
                lastBaro = baroEle
            }
        }
        return (out, demUsed)
    }

    private static func computeHikeMode(
        track: TrackRecord,
        points: [TrackPoint],
        filteredEles: [Double?],
        demUsed: Bool,
        step3dDist: [Double],
        stepDtSec: [Double],
        instantSpeedMps: [Double],
        windowHSpeed: [Double],
        totalDistM: Double,
        totalDurationSec: Int64,
        minEle: Double?,
        maxEle: Double?,
        maxSpeedKmh: Double
    ) -> ComputedTrackStats {
        var ascent = 0.0
        var descent = 0.0
        var anchorEle: Double?
        for ele in filteredEles {
            guard let ele else { continue }
            guard let anchor = anchorEle else {
                anchorEle = ele
                continue
            }
            let diff = ele - anchor
            if diff >= hikeHysteresisM {
                ascent += diff
                anchorEle = ele
            } else if diff <= -hikeHysteresisM {
                descent += -diff
                anchorEle = ele
            }
        }

        var rawKinds = [String](repeating: "rest", count: points.count)
        for i in 0..<points.count {
            rawKinds[i] = windowHSpeed[i] >= 0.35 ? "moving" : "rest"
        }
        let (segments, segActiveSec) = buildSegments(
            trackId: track.id,
            points: points,
            filteredEles: filteredEles,
            kinds: rawKinds,
            step3dDist: step3dDist,
            stepDtSec: stepDtSec,
            instantSpeedMps: instantSpeedMps,
            minDurationSec: minHikeSegSec
        )

        var movingSecDouble = 0.0
        for (idx, seg) in segments.enumerated() where seg.kind == "moving" {
            movingSecDouble += segActiveSec[idx]
        }
        let movingSec = Int64(movingSecDouble.rounded())
        let avgSpeedKmh = movingSecDouble > 0 ? (totalDistM / movingSecDouble) * 3.6 : 0

        var updated = track
        updated.pointCount = points.count
        updated.totalDistanceM = totalDistM
        updated.hikeAscentM = ascent
        updated.hikeDescentM = descent
        updated.durationSec = totalDurationSec
        updated.movingSec = movingSec
        updated.maxSpeedKmh = maxSpeedKmh
        updated.avgSpeedKmh = avgSpeedKmh
        updated.minEleM = minEle
        updated.maxEleM = maxEle
        updated.demCorrected = demUsed
        return ComputedTrackStats(updatedTrack: updated, filteredElevations: filteredEles, segments: segments)
    }

    private static func computeSkiMode(
        track: TrackRecord,
        points: [TrackPoint],
        filteredEles: [Double?],
        demUsed: Bool,
        step3dDist: [Double],
        stepDtSec: [Double],
        instantSpeedMps: [Double],
        windowHSpeed: [Double],
        windowVSpeed: [Double],
        totalDistM: Double,
        totalDurationSec: Int64,
        minEle: Double?,
        maxEle: Double?,
        maxSpeedKmh: Double
    ) -> ComputedTrackStats {
        var kinds = [String](repeating: "idle", count: points.count)
        for i in 0..<points.count {
            let h = windowHSpeed[i]
            let v = windowVSpeed[i]
            if v < -0.4 && h >= 2.2 {
                kinds[i] = "run"
            } else if v > 0.35 && h >= 1.2 && h <= 8.5 {
                kinds[i] = "lift"
            } else if h >= 0.6 {
                kinds[i] = "walk"
            } else {
                kinds[i] = "idle"
            }
        }

        let (segments, segActiveSec) = buildSegments(
            trackId: track.id,
            points: points,
            filteredEles: filteredEles,
            kinds: kinds,
            step3dDist: step3dDist,
            stepDtSec: stepDtSec,
            instantSpeedMps: instantSpeedMps,
            minDurationSec: minSkiSegSec
        )

        var skiDescentDist = 0.0
        var skiDrop = 0.0
        var runCount = 0
        var liftAscent = 0.0
        var walkAscent = 0.0
        var movingSecDouble = 0.0
        var validRunDurSec = 0.0

        for (idx, seg) in segments.enumerated() {
            let dur = segActiveSec[idx]
            switch seg.kind {
            case "run":
                if -seg.eleDeltaM >= minValidRunDropM && seg.distanceM >= minValidRunDistM {
                    runCount += 1
                    skiDescentDist += seg.distanceM
                    skiDrop += -seg.eleDeltaM
                    validRunDurSec += dur
                }
                movingSecDouble += dur
            case "lift":
                if seg.eleDeltaM > 0 { liftAscent += seg.eleDeltaM }
                movingSecDouble += dur
            case "walk":
                if seg.eleDeltaM > 0 { walkAscent += seg.eleDeltaM }
                movingSecDouble += dur
            default:
                break
            }
        }

        let movingSec = Int64(movingSecDouble.rounded())
        let avgSpeedKmh = validRunDurSec > 0 ? (skiDescentDist / validRunDurSec) * 3.6 : 0

        var updated = track
        updated.pointCount = points.count
        updated.totalDistanceM = totalDistM
        updated.skiDescentDistanceM = skiDescentDist
        updated.skiVerticalDropM = skiDrop
        updated.skiRunCount = runCount
        updated.liftAscentM = liftAscent
        updated.walkAscentM = walkAscent
        updated.durationSec = totalDurationSec
        updated.movingSec = movingSec
        updated.maxSpeedKmh = maxSpeedKmh
        updated.avgSpeedKmh = avgSpeedKmh
        updated.minEleM = minEle
        updated.maxEleM = maxEle
        updated.demCorrected = demUsed
        return ComputedTrackStats(updatedTrack: updated, filteredElevations: filteredEles, segments: segments)
    }

    private static func buildSegments(
        trackId: String,
        points: [TrackPoint],
        filteredEles: [Double?],
        kinds: [String],
        step3dDist: [Double],
        stepDtSec: [Double],
        instantSpeedMps: [Double],
        minDurationSec: Double
    ) -> ([TrackSegment], [Double]) {
        guard !points.isEmpty else { return ([], []) }

        func isBreakAt(_ i: Int) -> Bool {
            guard i > 0 else { return false }
            return points[i].isPauseResumeBreak || (points[i].timestampMs - points[i - 1].timestampMs) > gapResetMs
        }

        var rawRanges: [(kind: String, start: Int, end: Int)] = []
        var segStart = 0
        var currentKind = kinds[0]

        for i in 1..<points.count {
            if kinds[i] != currentKind || isBreakAt(i) {
                rawRanges.append((currentKind, segStart, i - 1))
                segStart = i
                currentKind = kinds[i]
            }
        }
        rawRanges.append((currentKind, segStart, points.count - 1))

        // Absorb very short flicker segments into previous range (never across pause/gap breaks)
        var merged: [(kind: String, start: Int, end: Int)] = []
        for range in rawRanges {
            let dur = Double(points[range.end].timestampMs - points[range.start].timestampMs) / 1000.0
            if dur < minDurationSec, let last = merged.last, !isBreakAt(range.start) {
                merged[merged.count - 1] = (last.kind, last.start, range.end)
            } else {
                merged.append(range)
            }
        }

        // Coalesce adjacent ranges with identical kind (never across pause/gap breaks)
        var coalesced: [(kind: String, start: Int, end: Int)] = []
        for range in merged {
            if let last = coalesced.last, last.kind == range.kind, !isBreakAt(range.start) {
                coalesced[coalesced.count - 1] = (last.kind, last.start, range.end)
            } else {
                coalesced.append(range)
            }
        }

        var outSegments: [TrackSegment] = []
        var outActiveSec: [Double] = []
        outSegments.reserveCapacity(coalesced.count)
        outActiveSec.reserveCapacity(coalesced.count)

        for (idx, range) in coalesced.enumerated() {
            var dist = 0.0
            var durSec = 0.0
            var maxSpdMps = 0.0
            for i in range.start...range.end {
                if i > range.start {
                    dist += step3dDist[i]
                    durSec += stepDtSec[i]
                }
                if instantSpeedMps[i] > maxSpdMps {
                    maxSpdMps = instantSpeedMps[i]
                }
            }
            let eStart = filteredEles[range.start] ?? 0
            let eEnd = filteredEles[range.end] ?? eStart
            let avgKmh = durSec > 0 ? (dist / durSec) * 3.6 : 0
            outSegments.append(
                TrackSegment(
                    id: 0,
                    trackId: trackId,
                    seq: idx,
                    kind: range.kind,
                    startTimeMs: points[range.start].timestampMs,
                    endTimeMs: points[range.end].timestampMs,
                    startSeq: points[range.start].seq,
                    endSeq: points[range.end].seq,
                    distanceM: dist,
                    eleDeltaM: eEnd - eStart,
                    maxSpeedKmh: maxSpdMps * 3.6,
                    avgSpeedKmh: avgKmh
                )
            )
            outActiveSec.append(durSec)
        }
        return (outSegments, outActiveSec)
    }
}
