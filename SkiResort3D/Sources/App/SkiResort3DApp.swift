import SwiftUI

@main
struct SkiResort3DApp: App {
    @Environment(\.scenePhase) private var scenePhase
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
            .onChange(of: scenePhase) { newPhase in
                viewModel.setAppForegroundActive(newPhase != .background)
            }
        }
    }
}
