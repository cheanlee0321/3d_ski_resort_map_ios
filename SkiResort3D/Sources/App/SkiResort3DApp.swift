import SwiftUI

@main
struct SkiResort3DApp: App {
    @StateObject private var viewModel = MainViewModel()
    @State private var showLaunchSplash = true

    var body: some Scene {
        WindowGroup {
            ZStack {
                ContentView()
                    .environmentObject(viewModel)
                    .onOpenURL { url in
                        viewModel.handleIncomingURL(url)
                    }
                if showLaunchSplash {
                    LaunchSplashOverlay {
                        showLaunchSplash = false
                    }
                    .zIndex(100)
                }
            }
        }
    }
}
