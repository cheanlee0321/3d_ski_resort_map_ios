import SwiftUI

struct LaunchSplashOverlay: View {
    let onFinished: () -> Void

    private let fadeInDuration: Double = 0.5
    private let holdDuration: Double = 0.5
    private let fadeOutDuration: Double = 0.5

    @State private var logoOpacity: Double = 0.0

    var body: some View {
        ZStack {
            Color(red: 245.0 / 255.0, green: 249.0 / 255.0, blue: 253.0 / 255.0)
                .ignoresSafeArea()

            Image("BrandLogo")
                .resizable()
                .scaledToFit()
                .frame(maxWidth: 240)
                .padding(.horizontal, 24)
                .opacity(logoOpacity)
        }
        .allowsHitTesting(true)
        .task {
            withAnimation(.easeInOut(duration: fadeInDuration)) {
                logoOpacity = 1.0
            }
            try? await Task.sleep(nanoseconds: UInt64((fadeInDuration + holdDuration) * 1_000_000_000))
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: fadeOutDuration)) {
                logoOpacity = 0.0
            }
            try? await Task.sleep(nanoseconds: UInt64(fadeOutDuration * 1_000_000_000))
            guard !Task.isCancelled else { return }
            onFinished()
        }
    }
}
