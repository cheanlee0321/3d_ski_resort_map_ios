import SwiftUI

struct ResortsListView: View {
    @EnvironmentObject private var viewModel: MainViewModel
    @State private var searchText = ""
    @State private var resortToDelete: ResortItem?

    var body: some View {
        let lang = viewModel.settingsStore.settings.language.resolvedCode
        let s = viewModel.strings
        let filteredResorts = viewModel.catalog.resorts.filter { $0.matchesSearch(searchText) }
        let grouped = Dictionary(grouping: filteredResorts, by: { $0.regionName })
        let orderedPrefectures = viewModel.catalog.prefectures.filter { grouped[$0.regionName] != nil }

        NavigationStack {
            List {
                if searchText.isEmpty, let nearest = viewModel.nearestResort() {
                    Section {
                        Button {
                            viewModel.openResort(id: nearest.resort.id, from: "nearest")
                        } label: {
                            HStack {
                                Image(systemName: "location.circle.fill")
                                    .font(.title2)
                                    .foregroundColor(.accentColor)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(s.nearestResort)
                                        .font(.caption.weight(.semibold))
                                        .foregroundColor(.secondary)
                                    Text(nearest.resort.localizedName(for: lang))
                                        .font(.headline)
                                        .foregroundColor(.primary)
                                }
                                Spacer()
                                Text(UnitFormatter.formatDistance(nearest.distanceKm * 1000, units: viewModel.settingsStore.settings.unitSystem))
                                    .font(.subheadline.monospacedDigit())
                                    .foregroundColor(.secondary)
                                Image(systemName: "chevron.right")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                }

                if orderedPrefectures.isEmpty {
                    Text(s.noResults)
                        .foregroundColor(.secondary)
                } else {
                    ForEach(orderedPrefectures) { pref in
                        let resorts = grouped[pref.regionName] ?? []
                        Section("\(pref.localizedName(for: lang)) (\(resorts.count))") {
                            ForEach(resorts) { resort in
                                ResortRowView(
                                    resort: resort,
                                    onTap: {
                                        viewModel.openResort(id: resort.id, from: "list")
                                    },
                                    onUpdateTap: {
                                        viewModel.pendingPackPrompt = resort
                                    },
                                    onDeleteTap: {
                                        resortToDelete = resort
                                    }
                                )
                            }
                        }
                    }
                }
            }
            .searchable(text: $searchText, prompt: s.searchPlaceholder)
            .navigationTitle("\(s.tabResorts) (\(viewModel.catalog.totalResorts))")
            .refreshable {
                await viewModel.refreshRemoteManifest(force: true)
                viewModel.refreshCatalog()
            }
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        viewModel.showSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                }
            }
            .confirmationDialog(
                s.confirmDeletePack,
                isPresented: Binding(
                    get: { resortToDelete != nil },
                    set: { if !$0 { resortToDelete = nil } }
                ),
                presenting: resortToDelete
            ) { resort in
                Button(s.deletePack, role: .destructive) {
                    viewModel.deletePack(resortId: resort.id)
                }
                Button(s.cancel, role: .cancel) {}
            }
        }
    }
}

private struct ResortRowView: View {
    @EnvironmentObject private var viewModel: MainViewModel
    let resort: ResortItem
    let onTap: () -> Void
    let onUpdateTap: () -> Void
    let onDeleteTap: () -> Void

    var body: some View {
        let lang = viewModel.settingsStore.settings.language.resolvedCode
        let s = viewModel.strings
        let units = viewModel.settingsStore.settings.unitSystem
        let isOffline = viewModel.packRepository.isPackAvailableOffline(resortId: resort.id)
        let isUpdatable = viewModel.updatablePackIds.contains(resort.id)
        let sizeText = viewModel.estimatedPackSizeText(resortId: resort.id)
        let status = viewModel.downloadStatuses[resort.id] ?? .idle

        HStack(spacing: 12) {
            Button(action: onTap) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(resort.localizedName(for: lang))
                            .font(.body.weight(.semibold))
                            .foregroundColor(.primary)
                        if resort.isBackcountry {
                            Text(s.backcountryBadge)
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.orange.opacity(0.2))
                                .foregroundColor(.orange)
                                .clipShape(Capsule())
                        }
                    }

                    Text("\(UnitFormatter.formatElevation(resort.botEle, units: units)) – \(UnitFormatter.formatElevation(resort.topEle, units: units))")
                        .font(.caption)
                        .foregroundColor(.secondary)

                    if case .downloading(let progress, _, _) = status {
                        HStack(spacing: 8) {
                            ProgressView(value: progress)
                                .frame(width: 90)
                            Text("\(Int(progress * 100))%")
                                .font(.caption2.monospacedDigit())
                        }
                    } else if case .extracting = status {
                        Text(s.extracting)
                            .font(.caption2)
                            .foregroundColor(.blue)
                    } else if !isUpdatable {
                        if isOffline {
                            Label(s.offlineReady, systemImage: "checkmark.circle.fill")
                                .font(.caption2)
                                .foregroundColor(.green)
                        } else {
                            Label(
                                sizeText.map { "\(s.downloadable) (\($0))" } ?? s.downloadable,
                                systemImage: "arrow.down.circle"
                            )
                            .font(.caption2)
                            .foregroundColor(.accentColor)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isUpdatable && {
                if case .downloading = status { return false }
                if case .extracting = status { return false }
                return true
            }() {
                Button(action: onUpdateTap) {
                    Label(
                        sizeText.map { "\(s.updateAvailable) (\($0))" } ?? s.updateAvailable,
                        systemImage: "arrow.triangle.2.circlepath"
                    )
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.blue.opacity(0.15))
                    .foregroundColor(.blue)
                    .clipShape(Capsule())
                }
                .buttonStyle(.borderless)
            } else {
                Button(action: onTap) {
                    Image(systemName: isOffline ? "cube.fill" : "arrow.down.to.line")
                        .foregroundColor(isOffline ? .accentColor : .secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .swipeActions(edge: .trailing) {
            if viewModel.packRepository.isPackDownloaded(resortId: resort.id) {
                Button(role: .destructive, action: onDeleteTap) {
                    Label(s.deletePack, systemImage: "trash")
                }
            }
        }
    }
}

struct PackDownloadSheet: View {
    @EnvironmentObject private var viewModel: MainViewModel
    @Environment(\.dismiss) private var dismiss
    let resort: ResortItem

    var body: some View {
        let lang = viewModel.settingsStore.settings.language.resolvedCode
        let s = viewModel.strings
        let status = viewModel.downloadStatuses[resort.id] ?? .idle
        let sizeText = viewModel.estimatedPackSizeText(resortId: resort.id)
        let isUpdate = viewModel.updatablePackIds.contains(resort.id)

        NavigationStack {
            VStack(spacing: 20) {
                Image(systemName: "cube.transparent.fill")
                    .font(.system(size: 52))
                    .foregroundColor(.accentColor)

                Text(resort.localizedName(for: lang))
                    .font(.title2.weight(.bold))

                if let sizeText {
                    Text(sizeText)
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }

                switch status {
                case .idle:
                    Button {
                        viewModel.startPackDownload(resort: resort, openAfter: true)
                    } label: {
                        Text(isUpdate ? s.updatePack : s.downloadAndOpen)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                    }
                    .buttonStyle(.borderedProminent)
                    .padding(.horizontal)

                case .downloading(let progress, let downloaded, let total):
                    VStack(spacing: 8) {
                        ProgressView(value: progress)
                            .padding(.horizontal)
                        Text("\(s.downloading) \(UnitFormatter.formatBytes(downloaded)) / \(UnitFormatter.formatBytes(total)) (\(Int(progress * 100))%)")
                            .font(.caption.monospacedDigit())
                            .foregroundColor(.secondary)
                        Button(s.cancel, role: .cancel) {
                            viewModel.cancelPackDownload(resortId: resort.id)
                        }
                    }

                case .extracting:
                    VStack(spacing: 12) {
                        ProgressView()
                        Text(s.extracting)
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }

                case .error(let msg):
                    VStack(spacing: 12) {
                        Text(msg)
                            .font(.caption)
                            .foregroundColor(.red)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal)
                        Button(s.retry) {
                            viewModel.startPackDownload(resort: resort, openAfter: true)
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }

                Spacer()
            }
            .padding(.top, 32)
            .navigationTitle(s.packDownloadTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(s.close) {
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium])
    }
}
