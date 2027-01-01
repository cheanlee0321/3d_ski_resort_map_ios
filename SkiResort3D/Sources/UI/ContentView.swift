import SwiftUI
import PhotosUI

struct ContentView: View {
    @EnvironmentObject private var viewModel: MainViewModel
    @State private var pickedPhotoItem: PhotosPickerItem?

    var body: some View {
        let s = viewModel.strings

        ZStack(alignment: .bottom) {
            TabView(selection: $viewModel.selectedTab) {
                ResortsListView()
                    .tabItem {
                        Label(s.tabResorts, systemImage: "mountain.2.fill")
                    }
                    .tag(MainTab.resorts)

                ExploreView()
                    .tabItem {
                        Label(s.tabExplore, systemImage: "map.fill")
                    }
                    .tag(MainTab.explore)

                RecordsView()
                    .tabItem {
                        Label(s.tabRecords, systemImage: "waveform.path.ecg")
                    }
                    .tag(MainTab.records)

                TeamView()
                    .tabItem {
                        Label(s.tabTeam, systemImage: "person.3.fill")
                    }
                    .tag(MainTab.team)

                TutorialsView()
                    .tabItem {
                        Label(s.tabTutorials, systemImage: "book.fill")
                    }
                    .tag(MainTab.tutorials)
            }

            if viewModel.locationManager.recordingState != .idle && viewModel.selectedTab != .records {
                RecordingBannerView()
                    .padding(.horizontal, 12)
                    .padding(.bottom, 58)
            }
        }
        .fullScreenCover(item: $viewModel.activeResortSession) { session in
            Resort3DView(session: session)
                .environmentObject(viewModel)
        }
        .sheet(isPresented: $viewModel.showSettings) {
            SettingsView()
                .environmentObject(viewModel)
        }
        .sheet(item: $viewModel.pendingPackPrompt) { resort in
            PackDownloadSheet(resort: resort)
                .environmentObject(viewModel)
        }
        .sheet(
            isPresented: Binding(
                get: { viewModel.showSosSheet && viewModel.activeResortSession == nil },
                set: { if !$0 { viewModel.showSosSheet = false } }
            )
        ) {
            SosSheet()
                .environmentObject(viewModel)
        }
        .sheet(
            isPresented: Binding(
                get: { viewModel.showWatchSheet && viewModel.activeResortSession == nil },
                set: { if !$0 { viewModel.showWatchSheet = false } }
            )
        ) {
            WatchSessionSheet()
                .environmentObject(viewModel)
        }
        .fullScreenCover(
            isPresented: Binding(
                get: { viewModel.showArPeakFinder && viewModel.activeResortSession == nil },
                set: { if !$0 { viewModel.showArPeakFinder = false } }
            )
        ) {
            ArPeakFinderView()
                .environmentObject(viewModel)
        }
        .sheet(
            isPresented: Binding(
                get: { viewModel.shareExportItems != nil && viewModel.activeResortSession == nil },
                set: { if !$0 { viewModel.shareExportItems = nil } }
            )
        ) {
            if let items = viewModel.shareExportItems {
                ActivityShareSheet(items: items)
            }
        }
        .photosPicker(
            isPresented: Binding(
                get: { viewModel.showReliveMediaPicker && viewModel.activeResortSession == nil },
                set: { if !$0 { viewModel.showReliveMediaPicker = false } }
            ),
            selection: $pickedPhotoItem,
            matching: .any(of: [.images, .videos])
        )
        .onChange(of: pickedPhotoItem) { newItem in
            guard let newItem else { return }
            let isVideo = newItem.supportedContentTypes.contains { $0.conforms(to: .movie) }
            let ext = isVideo ? "mp4" : "jpg"
            let kind = isVideo ? "video" : "photo"
            let filename = "relive-\(Int64(Date().timeIntervalSince1970 * 1000)).\(ext)"
            Task {
                if let data = try? await newItem.loadTransferable(type: Data.self) {
                    viewModel.handlePickedReliveMedia(data: data, filename: filename, kind: kind)
                }
                pickedPhotoItem = nil
            }
        }
        .alert(s.updateFoundTitle, isPresented: $viewModel.showUpdateAlert, presenting: viewModel.availableUpdate) { _ in
            Button(s.openReleasePage) {
                viewModel.openUpdateReleasePage()
            }
            Button(s.skipVersion, role: .destructive) {
                viewModel.skipCurrentUpdate()
            }
            Button(s.later, role: .cancel) {}
        } message: { update in
            Text("v\(update.versionName) (build \(update.buildNumber))\n\(update.releaseNotes)")
        }
        .onAppear {
            viewModel.onAppear()
        }
    }
}

private struct RecordingBannerView: View {
    @EnvironmentObject private var viewModel: MainViewModel

    var body: some View {
        let loc = viewModel.locationManager
        let units = viewModel.settingsStore.settings.unitSystem
        let s = viewModel.strings

        Button {
            viewModel.selectedTab = .records
        } label: {
            HStack(spacing: 12) {
                Circle()
                    .fill(loc.recordingState == .recording ? Color.red : Color.orange)
                    .frame(width: 10, height: 10)
                Text(loc.recordingState == .recording ? s.recordingActive : s.recordingPaused)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text(UnitFormatter.formatDuration(loc.liveElapsedSec))
                    .font(.subheadline.monospacedDigit())
                Text(UnitFormatter.formatDistance(loc.liveDistanceM, units: units))
                    .font(.subheadline.monospacedDigit())
            }
            .foregroundColor(.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Color.black.opacity(0.85))
            .clipShape(Capsule())
            .shadow(radius: 6)
        }
    }
}
