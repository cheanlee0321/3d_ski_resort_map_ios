import SwiftUI

struct SkiPlanPanelView: View {
    let mode: PlanInteractionMode
    let waypoints: [RouteWaypoint]
    let units: UnitSystem
    let strings: AppStrings
    let onModeChange: (PlanInteractionMode) -> Void
    let onUndo: () -> Void
    let onReverse: () -> Void
    let onClear: () -> Void
    let onSave: () -> Void
    let onClose: () -> Void

    var body: some View {
        let metrics = NavigationEngine.estimateRouteMetrics(waypoints: waypoints, activityType: "ski")

        VStack(spacing: 10) {
            HStack {
                Text(strings.planTitle)
                    .font(.subheadline.weight(.bold))
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(.secondary)
                }
            }

            Picker("", selection: Binding(get: { mode }, set: onModeChange)) {
                Text(strings.planBrowse).tag(PlanInteractionMode.browse)
                Text(strings.planTap).tag(PlanInteractionMode.tap)
                Text(strings.planDraw).tag(PlanInteractionMode.draw)
            }
            .pickerStyle(.segmented)

            if waypoints.count >= 2 {
                ElevationProfileCanvas(waypoints: waypoints)
                    .frame(height: 64)
                    .padding(.horizontal, 4)

                HStack(spacing: 12) {
                    Text(UnitFormatter.formatDistance(metrics.totalDistance3dM, units: units))
                    Text("-\(UnitFormatter.formatElevation(metrics.descentM, units: units))")
                    Text("+\(UnitFormatter.formatElevation(metrics.ascentM, units: units))")
                    Text(UnitFormatter.formatDuration(metrics.estimatedDurationSec))
                }
                .font(.caption.monospacedDigit())
                .foregroundColor(.secondary)
            } else {
                Text(strings.planEmptyHint)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            HStack(spacing: 8) {
                Button(strings.planUndo, action: onUndo)
                    .disabled(waypoints.isEmpty)
                Button(strings.planReverse, action: onReverse)
                    .disabled(waypoints.count < 2)
                Button(strings.planClear, role: .destructive, action: onClear)
                    .disabled(waypoints.isEmpty)
                Spacer()
                Button(strings.planSave, action: onSave)
                    .buttonStyle(.borderedProminent)
                    .disabled(waypoints.count < 2)
            }
            .font(.caption.weight(.semibold))
        }
        .padding(14)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .shadow(radius: 8)
    }
}

private struct ElevationProfileCanvas: View {
    let waypoints: [RouteWaypoint]

    var body: some View {
        Canvas { context, size in
            guard waypoints.count >= 2 else { return }
            let eles = waypoints.map(\.ele)
            let minE = eles.min() ?? 0
            let maxE = eles.max() ?? (minE + 1)
            let range = max(maxE - minE, 1.0)

            var line = Path()
            var fill = Path()
            for (i, ele) in eles.enumerated() {
                let x = size.width * CGFloat(i) / CGFloat(eles.count - 1)
                let y = size.height * (1.0 - CGFloat((ele - minE) / range))
                if i == 0 {
                    line.move(to: CGPoint(x: x, y: y))
                    fill.move(to: CGPoint(x: x, y: size.height))
                    fill.addLine(to: CGPoint(x: x, y: y))
                } else {
                    line.addLine(to: CGPoint(x: x, y: y))
                    fill.addLine(to: CGPoint(x: x, y: y))
                }
            }
            fill.addLine(to: CGPoint(x: size.width, y: size.height))
            fill.closeSubpath()

            context.fill(fill, with: .color(.accentColor.opacity(0.22)))
            context.stroke(line, with: .color(.accentColor), lineWidth: 2)
        }
    }
}
