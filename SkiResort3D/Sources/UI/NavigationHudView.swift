import SwiftUI
import UIKit

struct NavigationHudView: View {
    let navState: NavigationState
    let units: UnitSystem
    let strings: AppStrings
    let onNextWaypoint: () -> Void
    let onStop: () -> Void

    @State private var isExpanded = true
    @State private var lastOffRouteAlert = false

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 12) {
                Image(systemName: "arrow.up")
                    .font(.headline.weight(.bold))
                    .foregroundColor(navState.isArrived ? .green : (navState.isOffRoute ? .red : .accentColor))
                    .rotationEffect(.degrees(navState.isArrived ? 0 : navState.relativeArrowDeg))
                    .frame(width: 28, height: 28)
                    .background(Color.primary.opacity(0.08))
                    .clipShape(Circle())

                VStack(alignment: .leading, spacing: 2) {
                    Text(navState.route?.title ?? "")
                        .font(.caption.weight(.bold))
                        .lineLimit(1)
                    if navState.isArrived {
                        Text(strings.navArrived)
                            .font(.caption2.weight(.semibold))
                            .foregroundColor(.green)
                    } else {
                        Text("\(strings.navNextWp) \(navState.targetIndex + 1)/\(navState.waypoints.count) · \(UnitFormatter.formatDistance(navState.distanceToNextM, units: units))")
                            .font(.caption2.monospacedDigit())
                            .foregroundColor(.secondary)
                    }
                }

                Spacer()

                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { isExpanded.toggle() }
                } label: {
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.semibold))
                        .padding(6)
                }

                Button(action: onStop) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title3)
                        .foregroundColor(.secondary)
                }
            }

            if isExpanded {
                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(strings.navRemaining)
                            .font(.caption2)
                            .foregroundColor(.secondary)
                        Text(UnitFormatter.formatDistance(navState.remainingDistanceM, units: units))
                            .font(.caption.weight(.semibold).monospacedDigit())
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(strings.navEta)
                            .font(.caption2)
                            .foregroundColor(.secondary)
                        Text(UnitFormatter.formatDuration(navState.remainingEtaSec))
                            .font(.caption.weight(.semibold).monospacedDigit())
                    }
                    Spacer()
                    if !navState.isArrived && navState.targetIndex < navState.waypoints.count - 1 {
                        Button(strings.navSkipWp, action: onNextWaypoint)
                            .font(.caption.weight(.semibold))
                            .buttonStyle(.bordered)
                    }
                }
            }

            if navState.isOffRoute {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                    Text("\(strings.navOffRoute) (\(UnitFormatter.formatDistance(navState.offRouteDistanceM, units: units)))")
                        .font(.caption2.weight(.bold))
                }
                .foregroundColor(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .frame(maxWidth: .infinity)
                .background(Color.red)
                .clipShape(Capsule())
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .shadow(radius: 6)
        .onChange(of: navState.isOffRoute) { offRoute in
            if offRoute && !lastOffRouteAlert {
                let generator = UINotificationFeedbackGenerator()
                generator.notificationOccurred(.warning)
            }
            lastOffRouteAlert = offRoute
        }
    }
}
