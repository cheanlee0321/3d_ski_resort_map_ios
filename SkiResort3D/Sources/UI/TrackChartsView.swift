import SwiftUI
import Charts

struct TrackChartsView: View {
    let points: [TrackPoint]
    let units: UnitSystem
    let strings: AppStrings

    private struct Sample: Identifiable {
        let id: Int
        let minute: Double
        let ele: Double
        let speedKmh: Double
    }

    private var samples: [Sample] {
        guard let startMs = points.first?.timestampMs, !points.isEmpty else { return [] }
        let strideStep = max(1, points.count / 120)
        var out: [Sample] = []
        var lastRawEleM: Double = 0
        for idx in stride(from: 0, to: points.count, by: strideStep) {
            let p = points[idx]
            let minute = Double(p.timestampMs - startMs) / 60_000.0
            if let ele = p.rawGpsEleM {
                lastRawEleM = ele
            }
            let displayEle = units == .imperial ? lastRawEleM * 3.28084 : lastRawEleM
            let rawSpd = (p.speedMps ?? 0) * 3.6
            let displaySpd = units == .imperial ? rawSpd * 0.621371 : rawSpd
            out.append(Sample(id: idx, minute: minute, ele: displayEle, speedKmh: displaySpd))
        }
        return out
    }

    var body: some View {
        let data = samples
        if data.count >= 2 {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(strings.elevationRange)
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.secondary)
                    Chart(data) { item in
                        AreaMark(
                            x: .value("Time", item.minute),
                            y: .value("Ele", item.ele)
                        )
                        .foregroundStyle(Color.accentColor.opacity(0.2))
                        LineMark(
                            x: .value("Time", item.minute),
                            y: .value("Ele", item.ele)
                        )
                        .foregroundStyle(Color.accentColor)
                    }
                    .frame(height: 120)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(strings.avgSpeed)
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.secondary)
                    Chart(data) { item in
                        LineMark(
                            x: .value("Time", item.minute),
                            y: .value("Speed", item.speedKmh)
                        )
                        .foregroundStyle(Color.orange)
                    }
                    .frame(height: 100)
                }
            }
            .padding(.vertical, 6)
        }
    }
}
