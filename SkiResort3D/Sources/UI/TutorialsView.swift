import SwiftUI

struct TutorialsView: View {
    @EnvironmentObject private var viewModel: MainViewModel

    var body: some View {
        let lang = viewModel.settingsStore.settings.language.resolvedCode
        let url = PackRepository.buildWebAssetURL(view: .tutorials, localeCode: lang)

        PooledSkiResortWebView(
            slot: .tutorials,
            pool: viewModel.webViewPool,
            url: url,
            callbacks: WebHostCallbacks(
                onRequestOpenResort: { id, from in
                    viewModel.openResort(id: id, from: from)
                },
                onRequestOpenExplore: {
                    viewModel.selectedTab = .explore
                },
                onRequestOpenPortal: {
                    viewModel.selectedTab = .resorts
                }
            )
        )
    }
}
