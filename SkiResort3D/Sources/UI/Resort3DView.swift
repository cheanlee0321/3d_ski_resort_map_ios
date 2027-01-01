import SwiftUI

struct Resort3DView: View {
    @EnvironmentObject private var viewModel: MainViewModel
    let session: ActiveResortSession
    @State private var isPlayingReplay = true
    @State private var replayRate: Double = 1.0

    var body: some View {
        let lang = viewModel.settingsStore.settings.language.resolvedCode
        let units = viewModel.settingsStore.settings.unitSystem
        let s = viewModel.strings
        let url = PackRepository.buildWebAssetURL(
            view: .resort,
            resortId: session.resort.id,
            from: session.from,
            localeCode: lang
        )

        ZStack {
            PooledSkiResortWebView(
                slot: .resort,
                pool: viewModel.webViewPool,
                url: url,
                callbacks: WebHostCallbacks(
                    onRequestOpenResort: { id, from in
                        viewModel.openResort(id: id, from: from)
                    },
                    onRequestOpenExplore: {
                        viewModel.activeResortSession = nil
                        viewModel.selectedTab = .explore
                    },
                    onRequestOpenPortal: {
                        viewModel.activeResortSession = nil
                        viewModel.selectedTab = .resorts
                    },
                    onOpenSkiPlan: {
                        viewModel.showSkiPlanPanel = true
                    },
                    onSkiPlanChanged: { json in
                        viewModel.updateSkiPlanFromWeb(json: json)
                    },
                    onSkiPlanImported: { title, json in
                        viewModel.importSkiPlanFromWeb(title: title, json: json)
                    },
                    onCloseReplay: {
                        viewModel.webViewPool.pushReplay(nil)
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
            .ignoresSafeArea()

            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    Button {
                        viewModel.activeResortSession = nil
                    } label: {
                        Label(s.back, systemImage: "chevron.left")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(.ultraThinMaterial)
                            .clipShape(Capsule())
                    }

                    Text(session.resort.localizedName(for: lang))
                        .font(.subheadline.weight(.bold))
                        .lineLimit(1)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(.ultraThinMaterial)
                        .clipShape(Capsule())

                    Spacer()

                    Button {
                        viewModel.showSkiPlanPanel.toggle()
                    } label: {
                        Image(systemName: "point.topleft.down.curvedto.point.bottomright.up")
                            .font(.subheadline)
                            .padding(8)
                            .background(.ultraThinMaterial)
                            .clipShape(Circle())
                    }

                    Button {
                        viewModel.showArPeakFinder = true
                    } label: {
                        Image(systemName: "camera.viewfinder")
                            .font(.subheadline)
                            .padding(8)
                            .background(.ultraThinMaterial)
                            .clipShape(Circle())
                    }

                    Button {
                        viewModel.showSosSheet = true
                    } label: {
                        Image(systemName: "sos.circle.fill")
                            .font(.subheadline)
                            .foregroundColor(.red)
                            .padding(8)
                            .background(.ultraThinMaterial)
                            .clipShape(Circle())
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 8)

                if viewModel.navigationState.isActive {
                    NavigationHudView(
                        navState: viewModel.navigationState,
                        units: units,
                        strings: s,
                        onNextWaypoint: { viewModel.advanceNavigationWaypoint() },
                        onStop: { viewModel.stopNavigation() }
                    )
                    .padding(.horizontal, 12)
                }

                Spacer()

                if viewModel.showSkiPlanPanel {
                    SkiPlanPanelView(
                        mode: viewModel.planInteractionMode,
                        waypoints: viewModel.skiPlanWaypoints,
                        units: units,
                        strings: s,
                        onModeChange: { viewModel.setPlanMode($0) },
                        onUndo: { viewModel.sendSkiPlanAction("undo") },
                        onReverse: { viewModel.sendSkiPlanAction("reverse") },
                        onClear: { viewModel.sendSkiPlanAction("clear") },
                        onSave: { viewModel.saveCurrentSkiPlan() },
                        onClose: {
                            viewModel.setPlanMode(.browse)
                            viewModel.showSkiPlanPanel = false
                        }
                    )
                    .padding(.horizontal, 12)
                    .padding(.bottom, 16)
                } else if session.replayTrack != nil || session.multiReplay != nil {
                    HStack(spacing: 20) {
                        Button {
                            isPlayingReplay.toggle()
                            viewModel.webViewPool.controlReplay(action: isPlayingReplay ? "play" : "pause")
                        } label: {
                            Image(systemName: isPlayingReplay ? "pause.fill" : "play.fill")
                                .font(.title3)
                        }

                        Button {
                            replayRate = replayRate >= 4.0 ? 1.0 : replayRate * 2.0
                            viewModel.webViewPool.controlReplay(action: "rate", value: replayRate)
                        } label: {
                            Text("\(Int(replayRate))x")
                                .font(.subheadline.weight(.bold).monospacedDigit())
                        }

                        Button {
                            viewModel.webViewPool.pushReplay(nil)
                            viewModel.webViewPool.pushMultiReplay(nil)
                            viewModel.activeResortSession = nil
                        } label: {
                            Image(systemName: "xmark")
                                .font(.subheadline.weight(.bold))
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 12)
                    .background(.ultraThinMaterial)
                    .clipShape(Capsule())
                    .padding(.bottom, 24)
                }
            }
        }
        .onDisappear {
            if session.replayTrack != nil || session.multiReplay != nil {
                viewModel.webViewPool.pushReplay(nil)
                viewModel.webViewPool.pushMultiReplay(nil)
            }
        }
    }
}
