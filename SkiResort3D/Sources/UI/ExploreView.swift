import SwiftUI

struct ExploreView: View {
    @EnvironmentObject private var viewModel: MainViewModel

    var body: some View {
        let lang = viewModel.settingsStore.settings.language.resolvedCode
        let units = viewModel.settingsStore.settings.unitSystem
        let s = viewModel.strings
        let url = PackRepository.buildWebAssetURL(view: .explore, localeCode: lang)

        ZStack(alignment: .top) {
            PooledSkiResortWebView(
                slot: .explore,
                pool: viewModel.webViewPool,
                url: url,
                callbacks: WebHostCallbacks(
                    onRequestOpenResort: { id, from in
                        viewModel.openResort(id: id, from: from)
                    },
                    onRequestOpenPortal: {
                        viewModel.selectedTab = .resorts
                    },
                    onCloseReplay: {
                        viewModel.webViewPool.pushReplay(nil, slot: .explore)
                        viewModel.webViewPool.pushMultiReplay(nil)
                    },
                    onOpenWatch: {
                        viewModel.showWatchSheet = true
                    },
                    onOpenSos: {
                        viewModel.showSosSheet = true
                    },
                    onSaveReliveProject: { json in
                        viewModel.saveReliveProjectFromWeb(json: json)
                    },
                    onDeleteReliveProject: { id in
                        viewModel.deleteReliveProjectFromWeb(id: id)
                    },
                    onPickReliveMedia: {
                        viewModel.showReliveMediaPicker = true
                    },
                    onReliveExportStart: { meta in
                        viewModel.handleReliveExportStart(meta)
                    },
                    onReliveExportChunk: { chunk in
                        viewModel.handleReliveExportChunk(chunk)
                    },
                    onReliveExportFinish: {
                        viewModel.handleReliveExportFinish()
                    }
                )
            )
            .ignoresSafeArea(edges: .top)

            if viewModel.navigationState.isActive {
                NavigationHudView(
                    navState: viewModel.navigationState,
                    units: units,
                    strings: s,
                    onNextWaypoint: { viewModel.advanceNavigationWaypoint() },
                    onStop: { viewModel.stopNavigation() }
                )
                .padding(.horizontal, 12)
                .padding(.top, 8)
            }
        }
    }
}
