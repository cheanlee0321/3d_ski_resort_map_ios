import SwiftUI
import UniformTypeIdentifiers

struct RecordsView: View {
    @EnvironmentObject private var viewModel: MainViewModel
    @State private var selectedActivity: RecordingActivityType = .ski
    @State private var subTab: Int = 0 // 0 = Tracks, 1 = Routes
    @State private var trackFilter = RecordFilterState()
    @State private var routeFilter = RecordFilterState()
    @State private var collapsedGroupKeys: Set<String> = []
    @State private var selectedIds: Set<String> = []
    @State private var isSelectionMode = false

    @State private var selectedTrack: TrackRecord?
    @State private var editingRoute: RouteRecord?
    @State private var showBatchEditSheet = false
    @State private var showBatchDeleteConfirm = false
    @State private var showTrackFileImporter = false
    @State private var showRouteFileImporter = false

    private var activeFilter: RecordFilterState {
        subTab == 0 ? trackFilter : routeFilter
    }

    private func updateActiveFilter(_ transform: (inout RecordFilterState) -> Void) {
        if subTab == 0 {
            transform(&trackFilter)
        } else {
            transform(&routeFilter)
        }
    }

    var body: some View {
        let s = viewModel.strings
        let lang = viewModel.settingsStore.settings.language.resolvedCode
        let units = viewModel.settingsStore.settings.unitSystem
        let resorts = viewModel.catalog.resorts
        let resortMap = Dictionary(uniqueKeysWithValues: resorts.map { ($0.id, $0) })

        let resort3dCount: Int = subTab == 0
            ? viewModel.savedTracks.filter { RecordOrganizer.effectiveCategory(track: $0) == RecordCategory.resort3d }.count
            : viewModel.savedRoutes.filter { RecordOrganizer.effectiveCategory(route: $0) == RecordCategory.resort3d }.count
        let exploreCount: Int = subTab == 0
            ? viewModel.savedTracks.filter { RecordOrganizer.effectiveCategory(track: $0) == RecordCategory.explore }.count
            : viewModel.savedRoutes.filter { RecordOrganizer.effectiveCategory(route: $0) == RecordCategory.explore }.count
        let totalActiveCount = subTab == 0 ? viewModel.savedTracks.count : viewModel.savedRoutes.count

        let availablePeriods: [String] = subTab == 0
            ? RecordOrganizer.availableTrackPeriods(tracks: viewModel.savedTracks, categoryFilter: trackFilter.category)
            : RecordOrganizer.availableRoutePeriods(routes: viewModel.savedRoutes, categoryFilter: routeFilter.category)

        let filteredTracks = RecordOrganizer.filterTracks(
            tracks: viewModel.savedTracks,
            filter: trackFilter,
            resortMap: resortMap,
            languageCode: lang
        )
        let trackGroups = RecordOrganizer.groupTracks(
            tracks: filteredTracks,
            filter: trackFilter,
            resortMap: resortMap,
            languageCode: lang,
            unclassifiedLocationLabel: s.unclassifiedLocation,
            seasonLabelFormatter: { s.seasonLabel($0) },
            yearMonthLabelFormatter: { y, m in s.yearMonthLabel(y, m) }
        )

        let filteredRoutes = RecordOrganizer.filterRoutes(
            routes: viewModel.savedRoutes,
            filter: routeFilter,
            resortMap: resortMap,
            languageCode: lang
        )
        let routeGroups = RecordOrganizer.groupRoutes(
            routes: filteredRoutes,
            filter: routeFilter,
            resortMap: resortMap,
            languageCode: lang,
            unclassifiedLocationLabel: s.unclassifiedLocation,
            seasonLabelFormatter: { s.seasonLabel($0) },
            yearMonthLabelFormatter: { y, m in s.yearMonthLabel(y, m) }
        )

        let visibleItemIds: Set<String> = subTab == 0
            ? Set(filteredTracks.map(\.id))
            : Set(filteredRoutes.map(\.id))
        let visibleGroupKeys: Set<String> = subTab == 0
            ? Set(trackGroups.map(\.key))
            : Set(routeGroups.map(\.key))

        NavigationStack {
            VStack(spacing: 0) {
                // Status toast banner
                if let toast = viewModel.recordsStatusMessage {
                    HStack(spacing: 8) {
                        Text(toast)
                            .font(.caption.weight(.semibold))
                            .foregroundColor(.white)
                            .lineLimit(2)
                        Spacer()
                        Button {
                            viewModel.recordsStatusMessage = nil
                        } label: {
                            Image(systemName: "xmark")
                                .font(.caption.weight(.bold))
                                .foregroundColor(.white.opacity(0.85))
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Color.accentColor)
                }

                // Sub-tab switcher: Tracks | Routes
                Picker("", selection: $subTab) {
                    Text("\(s.tracksSubTab) (\(viewModel.savedTracks.count))").tag(0)
                    Text("\(s.routesSubTab) (\(viewModel.savedRoutes.count))").tag(1)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 14)
                .padding(.top, 8)
                .padding(.bottom, 6)
                .onChange(of: subTab) { _ in
                    selectedIds.removeAll()
                    isSelectionMode = false
                }

                // Organization filter bar
                RecordsFilterBar(
                    filter: Binding(
                        get: { activeFilter },
                        set: { next in
                            if subTab == 0 {
                                trackFilter = next
                            } else {
                                routeFilter = next
                            }
                        }
                    ),
                    isTracksTab: subTab == 0,
                    totalCount: totalActiveCount,
                    resort3dCount: resort3dCount,
                    exploreCount: exploreCount,
                    availablePeriods: availablePeriods,
                    strings: s
                )
                .padding(.horizontal, 14)
                .padding(.bottom, 6)

                List {
                    if subTab == 0 && !isSelectionMode {
                        Section {
                            RecordingControlSection(
                                selectedActivity: $selectedActivity,
                                units: units,
                                strings: s,
                                onImportTrack: { showTrackFileImporter = true }
                            )
                        }
                    }

                    if subTab == 0 {
                        if viewModel.savedTracks.isEmpty {
                            Section {
                                RecordsEmptyStateView(title: s.noTracks, bodyText: "")
                            }
                        } else if trackGroups.isEmpty {
                            Section {
                                RecordsEmptyStateView(
                                    title: s.noMatchingRecordsTitle,
                                    bodyText: s.noMatchingRecordsBody,
                                    actionLabel: s.resetFiltersBtn
                                ) {
                                    trackFilter = RecordFilterState(groupBy: trackFilter.groupBy)
                                }
                            }
                        } else {
                            if !isSelectionMode {
                                Text(s.longPressHint)
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                                    .listRowBackground(Color.clear)
                                    .listRowInsets(EdgeInsets(top: 2, leading: 16, bottom: 0, trailing: 16))
                            }

                            ForEach(trackGroups) { group in
                                let isCollapsed = collapsedGroupKeys.contains(group.key)
                                Section {
                                    if !isCollapsed {
                                        ForEach(group.items) { track in
                                            let locInfo = RecordOrganizer.resolveDisplayLocation(
                                                resortId: track.resortId,
                                                regionName: track.regionName,
                                                locationLabel: track.locationLabel,
                                                resortMap: resortMap,
                                                languageCode: lang
                                            )
                                            TrackRowCard(
                                                track: track,
                                                placeLabel: RecordOrganizer.buildPlaceLabel(region: locInfo.region, location: locInfo.location),
                                                units: units,
                                                strings: s,
                                                isSelectionMode: isSelectionMode,
                                                isSelected: selectedIds.contains(track.id),
                                                onTap: {
                                                    if isSelectionMode {
                                                        toggleSelection(track.id)
                                                    } else {
                                                        selectedTrack = track
                                                    }
                                                },
                                                onLongPress: {
                                                    isSelectionMode = true
                                                    selectedIds.insert(track.id)
                                                },
                                                onToggleStar: {
                                                    Task { await viewModel.toggleTrackStar(track) }
                                                },
                                                onQuickReplay: {
                                                    Task { await viewModel.launchReplay(track: track) }
                                                }
                                            )
                                            .swipeActions(edge: .trailing) {
                                                if !isSelectionMode {
                                                    Button(role: .destructive) {
                                                        Task { await viewModel.deleteTrack(id: track.id) }
                                                    } label: {
                                                        Label(s.deleteTrack, systemImage: "trash")
                                                    }
                                                }
                                            }
                                        }
                                    }
                                } header: {
                                    RecordGroupHeader(
                                        title: group.title,
                                        subtitle: group.subtitle,
                                        summary: trackGroupSummary(group, units: units, strings: s),
                                        isCollapsed: isCollapsed
                                    ) {
                                        toggleGroup(group.key)
                                    }
                                }
                            }
                        }
                    } else {
                        if viewModel.savedRoutes.isEmpty {
                            Section {
                                RecordsEmptyStateView(title: s.noRoutes, bodyText: "")
                            }
                        } else if routeGroups.isEmpty {
                            Section {
                                RecordsEmptyStateView(
                                    title: s.noMatchingRecordsTitle,
                                    bodyText: s.noMatchingRecordsBody,
                                    actionLabel: s.resetFiltersBtn
                                ) {
                                    routeFilter = RecordFilterState(groupBy: routeFilter.groupBy)
                                }
                            }
                        } else {
                            if !isSelectionMode {
                                Text(s.longPressHint)
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                                    .listRowBackground(Color.clear)
                                    .listRowInsets(EdgeInsets(top: 2, leading: 16, bottom: 0, trailing: 16))
                            }

                            ForEach(routeGroups) { group in
                                let isCollapsed = collapsedGroupKeys.contains(group.key)
                                Section {
                                    if !isCollapsed {
                                        ForEach(group.items) { route in
                                            let locInfo = RecordOrganizer.resolveDisplayLocation(
                                                resortId: route.resortId,
                                                regionName: route.regionName,
                                                locationLabel: route.locationLabel,
                                                resortMap: resortMap,
                                                languageCode: lang
                                            )
                                            RouteRowCard(
                                                route: route,
                                                placeLabel: RecordOrganizer.buildPlaceLabel(region: locInfo.region, location: locInfo.location),
                                                units: units,
                                                strings: s,
                                                isSelectionMode: isSelectionMode,
                                                isSelected: selectedIds.contains(route.id),
                                                onTap: {
                                                    if isSelectionMode {
                                                        toggleSelection(route.id)
                                                    } else {
                                                        editingRoute = route
                                                    }
                                                },
                                                onLongPress: {
                                                    isSelectionMode = true
                                                    selectedIds.insert(route.id)
                                                },
                                                onToggleStar: {
                                                    Task { await viewModel.toggleRouteStar(route) }
                                                },
                                                onNavigate: {
                                                    viewModel.startNavigation(route: route)
                                                },
                                                onEdit: {
                                                    editingRoute = route
                                                },
                                                onShare: {
                                                    viewModel.exportRouteGpx(route)
                                                }
                                            )
                                            .swipeActions(edge: .trailing) {
                                                if !isSelectionMode {
                                                    Button(role: .destructive) {
                                                        Task { await viewModel.deleteRoute(id: route.id) }
                                                    } label: {
                                                        Label(s.batchDeleteBtn, systemImage: "trash")
                                                    }
                                                }
                                            }
                                        }
                                    }
                                } header: {
                                    RecordGroupHeader(
                                        title: group.title,
                                        subtitle: group.subtitle,
                                        summary: routeGroupSummary(group, units: units, strings: s),
                                        isCollapsed: isCollapsed
                                    ) {
                                        toggleGroup(group.key)
                                    }
                                }
                            }
                        }
                    }
                }
                .listStyle(.insetGrouped)
            }
            .navigationTitle(isSelectionMode ? s.batchSelectedCount(selectedIds.count) : s.tabRecords)
            .navigationBarTitleDisplayMode(isSelectionMode ? .inline : .large)
            .toolbar {
                if isSelectionMode {
                    ToolbarItem(placement: .navigationBarLeading) {
                        Button(s.cancel) {
                            selectedIds.removeAll()
                            isSelectionMode = false
                        }
                    }
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button(s.selectAll) {
                            if selectedIds.count == visibleItemIds.count {
                                selectedIds.removeAll()
                            } else {
                                selectedIds = visibleItemIds
                            }
                        }
                    }
                } else {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        HStack(spacing: 12) {
                            Menu {
                                Button {
                                    if subTab == 0 {
                                        showTrackFileImporter = true
                                    } else {
                                        showRouteFileImporter = true
                                    }
                                } label: {
                                    Label(subTab == 0 ? s.importTrackFile : s.importRouteGpx, systemImage: "square.and.arrow.down")
                                }

                                Button {
                                    Task {
                                        if subTab == 0 {
                                            await viewModel.autoClassifyAllTracks()
                                        } else {
                                            await viewModel.autoClassifyAllRoutes()
                                        }
                                    }
                                } label: {
                                    Label(s.autoClassifyBtn, systemImage: "sparkles")
                                }

                                Button {
                                    Task {
                                        if subTab == 0 {
                                            await viewModel.exportTracksZip(ids: visibleItemIds)
                                        } else {
                                            await viewModel.exportRoutesZip(ids: visibleItemIds)
                                        }
                                    }
                                } label: {
                                    Label(s.exportAllZipBtn, systemImage: "doc.zipper")
                                }
                                .disabled(visibleItemIds.isEmpty)

                                if !visibleItemIds.isEmpty {
                                    Button {
                                        isSelectionMode = true
                                    } label: {
                                        Label(s.selectModeBtn, systemImage: "checklist")
                                    }
                                }

                                if visibleGroupKeys.count > 1 {
                                    Divider()
                                    Button(s.expandAll) {
                                        collapsedGroupKeys.subtract(visibleGroupKeys)
                                    }
                                    Button(s.collapseAll) {
                                        collapsedGroupKeys.formUnion(visibleGroupKeys)
                                    }
                                }
                            } label: {
                                Image(systemName: "ellipsis.circle")
                            }

                            Button {
                                viewModel.showSettings = true
                            } label: {
                                Image(systemName: "gearshape")
                            }
                        }
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if isSelectionMode {
                    BatchActionBar(
                        selectedCount: selectedIds.count,
                        strings: s,
                        onClassify: {
                            showBatchEditSheet = true
                        },
                        onExportZip: {
                            let ids = selectedIds
                            selectedIds.removeAll()
                            isSelectionMode = false
                            Task {
                                if subTab == 0 {
                                    await viewModel.exportTracksZip(ids: ids)
                                } else {
                                    await viewModel.exportRoutesZip(ids: ids)
                                }
                            }
                        },
                        onDelete: {
                            showBatchDeleteConfirm = true
                        }
                    )
                }
            }
            .onChange(of: availablePeriods) { periods in
                if let pf = activeFilter.periodFilter, !periods.contains(pf) {
                    updateActiveFilter { $0.periodFilter = nil }
                }
            }
            .onChange(of: visibleItemIds) { ids in
                let pruned = selectedIds.intersection(ids)
                if pruned != selectedIds {
                    selectedIds = pruned
                }
            }
            .onChange(of: viewModel.recordsStatusMessage) { message in
                guard message != nil else { return }
                Task {
                    try? await Task.sleep(nanoseconds: 3_500_000_000)
                    if viewModel.recordsStatusMessage == message {
                        viewModel.recordsStatusMessage = nil
                    }
                }
            }
            .sheet(item: $selectedTrack) { track in
                TrackDetailSheet(trackId: track.id)
                    .environmentObject(viewModel)
            }
            .sheet(item: $editingRoute) { route in
                RecordCategoryLocationSheet(
                    dialogTitle: s.editMetaTitle,
                    isBatchMode: false,
                    initialTitle: route.title,
                    initialCategory: RecordOrganizer.effectiveCategory(route: route),
                    initialResortId: route.resortId,
                    initialRegionName: route.regionName,
                    initialLocationLabel: route.locationLabel,
                    initialNotes: route.notes,
                    resorts: resorts,
                    languageCode: lang,
                    strings: s
                ) { result in
                    Task { await viewModel.updateRouteMeta(routeId: route.id, result: result) }
                }
            }
            .sheet(isPresented: $showBatchEditSheet) {
                let sampleTrack = subTab == 0 ? viewModel.savedTracks.first(where: { selectedIds.contains($0.id) }) : nil
                let sampleRoute = subTab == 1 ? viewModel.savedRoutes.first(where: { selectedIds.contains($0.id) }) : nil
                RecordCategoryLocationSheet(
                    dialogTitle: s.batchEditTitle(selectedIds.count),
                    isBatchMode: true,
                    initialTitle: "",
                    initialCategory: sampleTrack.map { RecordOrganizer.effectiveCategory(track: $0) }
                        ?? sampleRoute.map { RecordOrganizer.effectiveCategory(route: $0) }
                        ?? RecordCategory.resort3d,
                    initialResortId: sampleTrack?.resortId ?? sampleRoute?.resortId,
                    initialRegionName: sampleTrack?.regionName ?? sampleRoute?.regionName,
                    initialLocationLabel: sampleTrack?.locationLabel ?? sampleRoute?.locationLabel,
                    initialNotes: nil,
                    resorts: resorts,
                    languageCode: lang,
                    strings: s
                ) { result in
                    let ids = selectedIds
                    selectedIds.removeAll()
                    isSelectionMode = false
                    Task {
                        if subTab == 0 {
                            await viewModel.batchUpdateTracks(ids: ids, result: result)
                        } else {
                            await viewModel.batchUpdateRoutes(ids: ids, result: result)
                        }
                    }
                }
            }
            .confirmationDialog(
                s.batchDeleteConfirmTitle(selectedIds.count),
                isPresented: $showBatchDeleteConfirm,
                titleVisibility: .visible
            ) {
                Button(s.batchDeleteBtn, role: .destructive) {
                    let ids = selectedIds
                    selectedIds.removeAll()
                    isSelectionMode = false
                    Task {
                        if subTab == 0 {
                            await viewModel.batchDeleteTracks(ids: ids)
                        } else {
                            await viewModel.batchDeleteRoutes(ids: ids)
                        }
                    }
                }
                Button(s.cancel, role: .cancel) {}
            } message: {
                Text(s.batchDeleteConfirmBody)
            }
            .fileImporter(
                isPresented: $showTrackFileImporter,
                allowedContentTypes: [.xml, .data],
                allowsMultipleSelection: false
            ) { result in
                if case .success(let urls) = result, let first = urls.first {
                    viewModel.importTrackFile(url: first)
                }
            }
            .fileImporter(
                isPresented: $showRouteFileImporter,
                allowedContentTypes: [.xml, .data],
                allowsMultipleSelection: false
            ) { result in
                if case .success(let urls) = result, let first = urls.first {
                    viewModel.importRouteFile(url: first)
                }
            }
            .alert(
                "Import Error",
                isPresented: Binding(
                    get: { viewModel.importErrorMessage != nil },
                    set: { if !$0 { viewModel.importErrorMessage = nil } }
                )
            ) {
                Button(s.confirm, role: .cancel) {}
            } message: {
                Text(viewModel.importErrorMessage ?? "")
            }
        }
    }

    private func toggleSelection(_ id: String) {
        if selectedIds.contains(id) {
            selectedIds.remove(id)
        } else {
            selectedIds.insert(id)
        }
    }

    private func toggleGroup(_ key: String) {
        if collapsedGroupKeys.contains(key) {
            collapsedGroupKeys.remove(key)
        } else {
            collapsedGroupKeys.insert(key)
        }
    }

    private func trackGroupSummary(_ group: TrackGroup, units: UnitSystem, strings: AppStrings) -> String {
        var parts = [
            strings.itemCountLabel(group.items.count),
            UnitFormatter.formatDistance(group.totalDistanceM, units: units),
        ]
        if group.totalRuns > 0 || group.totalVerticalDropM >= 10.0 {
            parts.append("\(group.totalRuns) \(strings.runs)")
            parts.append("-\(UnitFormatter.formatElevation(group.totalVerticalDropM, units: units))")
        } else if group.totalAscentM >= 10.0 {
            parts.append("+\(UnitFormatter.formatElevation(group.totalAscentM, units: units))")
        }
        return parts.joined(separator: " · ")
    }

    private func routeGroupSummary(_ group: RouteGroup, units: UnitSystem, strings: AppStrings) -> String {
        var parts = [
            strings.itemCountLabel(group.items.count),
            UnitFormatter.formatDistance(group.totalDistanceM, units: units),
        ]
        if group.totalAscentM >= 10.0 {
            parts.append("+\(UnitFormatter.formatElevation(group.totalAscentM, units: units))")
        }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Filter Bar

private struct RecordsFilterBar: View {
    @Binding var filter: RecordFilterState
    let isTracksTab: Bool
    let totalCount: Int
    let resort3dCount: Int
    let exploreCount: Int
    let availablePeriods: [String]
    let strings: AppStrings

    var body: some View {
        VStack(spacing: 8) {
            // Category filter
            Picker("", selection: Binding(
                get: { filter.category },
                set: { next in
                    filter.category = next
                    filter.periodFilter = nil
                }
            )) {
                Text("\(strings.categoryAll) (\(totalCount))").tag(RecordCategoryFilter.all)
                Text("\(strings.categoryResort3d) (\(resort3dCount))").tag(RecordCategoryFilter.resort3d)
                Text("\(strings.categoryExploreShort) (\(exploreCount))").tag(RecordCategoryFilter.explore)
            }
            .pickerStyle(.segmented)

            // Search box
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundColor(.secondary)
                    .font(.subheadline)
                TextField(strings.searchRecordsPlaceholder, text: $filter.query)
                    .font(.subheadline)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                if !filter.query.isEmpty {
                    Button {
                        filter.query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Color(.secondarySystemBackground))
            .cornerRadius(10)

            // Group-by + Period + Starred + Source chips
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    FilterChipButton(
                        title: strings.groupByDate,
                        systemImage: "calendar",
                        isSelected: filter.groupBy == .date
                    ) {
                        filter.groupBy = .date
                    }

                    FilterChipButton(
                        title: strings.groupByLocation,
                        systemImage: "mappin.and.ellipse",
                        isSelected: filter.groupBy == .location
                    ) {
                        filter.groupBy = .location
                    }

                    if !availablePeriods.isEmpty {
                        let periodLabel: String = {
                            guard let pf = filter.periodFilter else { return strings.periodAll }
                            return filter.category == .resort3d ? strings.seasonLabel(pf) : pf
                        }()
                        Menu {
                            Button(strings.periodAll) { filter.periodFilter = nil }
                            ForEach(availablePeriods, id: \.self) { period in
                                Button(filter.category == .resort3d ? strings.seasonLabel(period) : period) {
                                    filter.periodFilter = period
                                }
                            }
                        } label: {
                            FilterChipLabel(
                                title: periodLabel,
                                systemImage: "chevron.down",
                                isSelected: filter.periodFilter != nil,
                                trailingIcon: true
                            )
                        }
                    }

                    FilterChipButton(
                        title: strings.starredOnly,
                        systemImage: filter.starredOnly ? "star.fill" : "star",
                        isSelected: filter.starredOnly,
                        tint: .orange
                    ) {
                        filter.starredOnly.toggle()
                    }

                    if isTracksTab {
                        let srcLabel: String = {
                            switch filter.sourceFilter {
                            case .all: return strings.sourceAll
                            case .recorded: return strings.sourceRecorded
                            case .imported: return strings.sourceImported
                            }
                        }()
                        Menu {
                            Button(strings.sourceAll) { filter.sourceFilter = .all }
                            Button(strings.sourceRecorded) { filter.sourceFilter = .recorded }
                            Button(strings.sourceImported) { filter.sourceFilter = .imported }
                        } label: {
                            FilterChipLabel(
                                title: srcLabel,
                                systemImage: "chevron.down",
                                isSelected: filter.sourceFilter != .all,
                                trailingIcon: true
                            )
                        }
                    }
                }
            }
        }
    }
}

private struct FilterChipButton: View {
    let title: String
    let systemImage: String
    let isSelected: Bool
    var tint: Color = .accentColor
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            FilterChipLabel(title: title, systemImage: systemImage, isSelected: isSelected, tint: tint)
        }
        .buttonStyle(.plain)
    }
}

private struct FilterChipLabel: View {
    let title: String
    let systemImage: String
    let isSelected: Bool
    var tint: Color = .accentColor
    var trailingIcon: Bool = false

    var body: some View {
        HStack(spacing: 4) {
            if !trailingIcon {
                Image(systemName: systemImage)
                    .font(.caption2.weight(.semibold))
            }
            Text(title)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
            if trailingIcon {
                Image(systemName: systemImage)
                    .font(.caption2.weight(.semibold))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .foregroundColor(isSelected ? tint : .primary)
        .background(isSelected ? tint.opacity(0.14) : Color(.secondarySystemBackground))
        .cornerRadius(16)
    }
}

// MARK: - Recording Section

private struct RecordingControlSection: View {
    @EnvironmentObject private var viewModel: MainViewModel
    @Binding var selectedActivity: RecordingActivityType
    let units: UnitSystem
    let strings: AppStrings
    let onImportTrack: () -> Void

    var body: some View {
        let loc = viewModel.locationManager
        if loc.recordingState == .idle {
            Picker("", selection: $selectedActivity) {
                Text(strings.skiMode).tag(RecordingActivityType.ski)
                Text(strings.hikeMode).tag(RecordingActivityType.hike)
            }
            .pickerStyle(.segmented)

            Button {
                viewModel.startRecording(activityType: selectedActivity)
            } label: {
                Label(strings.startRecording, systemImage: "record.circle.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)

            Button(action: onImportTrack) {
                Label(strings.importTrackFile, systemImage: "square.and.arrow.down")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
        } else {
            VStack(spacing: 12) {
                HStack {
                    Circle()
                        .fill(loc.recordingState == .recording ? Color.red : Color.orange)
                        .frame(width: 10, height: 10)
                    Text(loc.recordingState == .recording ? strings.recordingActive : strings.recordingPaused)
                        .font(.headline)
                    Spacer()
                    Text(UnitFormatter.formatDuration(loc.liveElapsedSec))
                        .font(.headline.monospacedDigit())
                }

                HStack {
                    StatMiniCell(label: strings.distance, value: UnitFormatter.formatDistance(loc.liveDistanceM, units: units))
                    Spacer()
                    StatMiniCell(label: strings.maxSpeed, value: UnitFormatter.formatSpeed(loc.liveSpeedKmh, units: units))
                    Spacer()
                    StatMiniCell(
                        label: strings.elevationRange,
                        value: loc.liveElevationM.map { UnitFormatter.formatElevation($0, units: units) } ?? "--"
                    )
                }

                HStack(spacing: 12) {
                    Button {
                        if loc.recordingState == .recording {
                            loc.pauseRecording()
                        } else {
                            loc.resumeRecording()
                        }
                    } label: {
                        Label(
                            loc.recordingState == .recording ? strings.pauseRecording : strings.resumeRecording,
                            systemImage: loc.recordingState == .recording ? "pause.fill" : "play.fill"
                        )
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)

                    Button(role: .destructive) {
                        Task { await viewModel.stopRecording() }
                    } label: {
                        Label(strings.stopRecording, systemImage: "stop.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .padding(.vertical, 4)
        }
    }
}

// MARK: - Group Header & Empty State

private struct RecordGroupHeader: View {
    let title: String
    let subtitle: String?
    let summary: String
    let isCollapsed: Bool
    let onToggle: () -> Void

    var body: some View {
        Button(action: onToggle) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        if let subtitle, !subtitle.isEmpty {
                            Text(subtitle)
                                .font(.caption2.weight(.bold))
                                .foregroundColor(.accentColor)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.accentColor.opacity(0.12))
                                .cornerRadius(4)
                        }
                        Text(title)
                            .font(.subheadline.weight(.bold))
                            .foregroundColor(.primary)
                            .lineLimit(1)
                    }
                    Text(summary)
                        .font(.caption2.monospacedDigit())
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .textCase(nil)
    }
}

private struct RecordsEmptyStateView: View {
    let title: String
    let bodyText: String
    var actionLabel: String? = nil
    var onAction: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 8) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundColor(.primary)
            if !bodyText.isEmpty {
                Text(bodyText)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
            }
            if let actionLabel, let onAction {
                Button(actionLabel, action: onAction)
                    .font(.caption.weight(.semibold))
                    .buttonStyle(.bordered)
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 18)
    }
}

// MARK: - Track & Route Row Cards

private struct TrackRowCard: View {
    let track: TrackRecord
    let placeLabel: String?
    let units: UnitSystem
    let strings: AppStrings
    let isSelectionMode: Bool
    let isSelected: Bool
    let onTap: () -> Void
    let onLongPress: () -> Void
    let onToggleStar: () -> Void
    let onQuickReplay: () -> Void

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy/MM/dd HH:mm"
        return f
    }()

    var body: some View {
        let isResortCat = RecordOrganizer.effectiveCategory(track: track) == RecordCategory.resort3d
        let dateStr = Self.dateFormatter.string(from: Date(timeIntervalSince1970: Double(track.startTimeMs) / 1000.0))

        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                if isSelectionMode {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .foregroundColor(isSelected ? .accentColor : .secondary)
                        .font(.body)
                }
                CategoryBadgeView(isResort3d: isResortCat, strings: strings)
                Text(track.activityType == "hike" ? strings.hikeMode : strings.skiMode)
                    .font(.caption2.weight(.bold))
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color(.tertiarySystemFill))
                    .cornerRadius(4)
                if track.source == "imported" {
                    Text(strings.importedBadge)
                        .font(.caption2.weight(.bold))
                        .foregroundColor(.orange)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.orange.opacity(0.14))
                        .cornerRadius(4)
                }
                Spacer()
                Text(dateStr)
                    .font(.caption2.monospacedDigit())
                    .foregroundColor(.secondary)
                if !isSelectionMode {
                    Button(action: onToggleStar) {
                        Image(systemName: track.isStarred ? "star.fill" : "star")
                            .font(.subheadline)
                            .foregroundColor(track.isStarred ? .orange : .secondary)
                    }
                    .buttonStyle(.plain)
                }
            }

            Text(track.title)
                .font(.subheadline.weight(.semibold))
                .foregroundColor(.primary)
                .lineLimit(1)

            if let placeLabel {
                LocationPillView(label: placeLabel)
            }

            if let notes = track.notes, !notes.isEmpty {
                Text(notes)
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }

            HStack(spacing: 10) {
                Text(UnitFormatter.formatDistance(track.totalDistanceM, units: units))
                if track.activityType == "ski" {
                    Text("\(track.skiRunCount) \(strings.runs) · -\(UnitFormatter.formatElevation(track.skiVerticalDropM, units: units))")
                } else {
                    Text("+\(UnitFormatter.formatElevation(track.hikeAscentM, units: units)) / -\(UnitFormatter.formatElevation(track.hikeDescentM, units: units))")
                }
                Text(UnitFormatter.formatDuration(track.durationSec))
                Spacer()
                if !isSelectionMode && track.pointCount >= 2 {
                    Button(action: onQuickReplay) {
                        Label(strings.play3DReplay, systemImage: "play.fill")
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.accentColor.opacity(0.14))
                            .foregroundColor(.accentColor)
                            .cornerRadius(12)
                    }
                    .buttonStyle(.plain)
                }
            }
            .font(.caption.monospacedDigit())
            .foregroundColor(.secondary)
        }
        .padding(.vertical, 3)
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
        .onLongPressGesture(minimumDuration: 0.45, perform: onLongPress)
        .listRowBackground(isSelected ? Color.accentColor.opacity(0.10) : Color(.secondarySystemGroupedBackground))
    }
}

private struct RouteRowCard: View {
    let route: RouteRecord
    let placeLabel: String?
    let units: UnitSystem
    let strings: AppStrings
    let isSelectionMode: Bool
    let isSelected: Bool
    let onTap: () -> Void
    let onLongPress: () -> Void
    let onToggleStar: () -> Void
    let onNavigate: () -> Void
    let onEdit: () -> Void
    let onShare: () -> Void

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy/MM/dd"
        return f
    }()

    var body: some View {
        let isResortCat = RecordOrganizer.effectiveCategory(route: route) == RecordCategory.resort3d
        let dateStr = Self.dateFormatter.string(from: Date(timeIntervalSince1970: Double(route.updatedAtMs) / 1000.0))

        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                if isSelectionMode {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .foregroundColor(isSelected ? .accentColor : .secondary)
                        .font(.body)
                }
                CategoryBadgeView(isResort3d: isResortCat, strings: strings)
                Text(route.activityType == "hike" ? strings.hikeMode : strings.skiMode)
                    .font(.caption2.weight(.bold))
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color(.tertiarySystemFill))
                    .cornerRadius(4)
                Spacer()
                Text(dateStr)
                    .font(.caption2.monospacedDigit())
                    .foregroundColor(.secondary)
                if !isSelectionMode {
                    Button(action: onToggleStar) {
                        Image(systemName: route.isStarred ? "star.fill" : "star")
                            .font(.subheadline)
                            .foregroundColor(route.isStarred ? .orange : .secondary)
                    }
                    .buttonStyle(.plain)
                }
            }

            Text(route.title)
                .font(.subheadline.weight(.semibold))
                .foregroundColor(.primary)
                .lineLimit(1)

            if let placeLabel {
                LocationPillView(label: placeLabel)
            }

            if let notes = route.notes, !notes.isEmpty {
                Text(notes)
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }

            HStack(spacing: 10) {
                Text(UnitFormatter.formatDistance(route.totalDistance3dM, units: units))
                Text("+\(UnitFormatter.formatElevation(route.ascentM, units: units)) / -\(UnitFormatter.formatElevation(route.descentM, units: units))")
                Text("~\(UnitFormatter.formatDuration(route.estimatedDurationSec))")
            }
            .font(.caption.monospacedDigit())
            .foregroundColor(.secondary)

            if !isSelectionMode {
                HStack(spacing: 12) {
                    Button(action: onNavigate) {
                        Label(strings.startNavigation, systemImage: "location.north.fill")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)

                    Spacer()

                    Button(action: onEdit) {
                        Image(systemName: "pencil")
                            .foregroundColor(.secondary)
                    }
                    .buttonStyle(.plain)

                    Button(action: onShare) {
                        Image(systemName: "square.and.arrow.up")
                            .foregroundColor(.accentColor)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 2)
            }
        }
        .padding(.vertical, 3)
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
        .onLongPressGesture(minimumDuration: 0.45, perform: onLongPress)
        .listRowBackground(isSelected ? Color.accentColor.opacity(0.10) : Color(.secondarySystemGroupedBackground))
    }
}

private struct BatchActionBar: View {
    let selectedCount: Int
    let strings: AppStrings
    let onClassify: () -> Void
    let onExportZip: () -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button(action: onClassify) {
                Label(strings.batchEditBtn, systemImage: "pencil")
                    .font(.caption.weight(.bold))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .disabled(selectedCount == 0)

            Button(action: onExportZip) {
                Label(strings.batchExportZipBtn, systemImage: "doc.zipper")
                    .font(.caption.weight(.bold))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(selectedCount == 0)

            Button(role: .destructive, action: onDelete) {
                Image(systemName: "trash")
                    .font(.subheadline.weight(.semibold))
            }
            .buttonStyle(.bordered)
            .disabled(selectedCount == 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial)
    }
}

private struct CategoryBadgeView: View {
    let isResort3d: Bool
    let strings: AppStrings

    var body: some View {
        Text(isResort3d ? strings.categoryResort3d : strings.categoryExploreShort)
            .font(.caption2.weight(.bold))
            .foregroundColor(isResort3d ? .accentColor : .green)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background((isResort3d ? Color.accentColor : Color.green).opacity(0.14))
            .cornerRadius(4)
    }
}

private struct LocationPillView: View {
    let label: String

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "mappin.and.ellipse")
                .font(.caption2)
                .foregroundColor(.accentColor)
            Text(label)
                .font(.caption.weight(.medium))
                .foregroundColor(.primary.opacity(0.85))
                .lineLimit(1)
        }
    }
}

private struct StatMiniCell: View {
    let label: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption2)
                .foregroundColor(.secondary)
            Text(value)
                .font(.subheadline.weight(.semibold).monospacedDigit())
        }
    }
}

// MARK: - Track Detail Sheet

struct TrackDetailSheet: View {
    @EnvironmentObject private var viewModel: MainViewModel
    @Environment(\.dismiss) private var dismiss
    let trackId: String

    @State private var points: [TrackPoint] = []
    @State private var segments: [TrackSegment] = []
    @State private var exportedGpxURL: URL?
    @State private var showEditMetaSheet = false

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy/MM/dd HH:mm"
        return f
    }()

    var body: some View {
        let s = viewModel.strings
        let lang = viewModel.settingsStore.settings.language.resolvedCode
        let units = viewModel.settingsStore.settings.unitSystem
        let resorts = viewModel.catalog.resorts
        let resortMap = Dictionary(uniqueKeysWithValues: resorts.map { ($0.id, $0) })

        NavigationStack {
            Group {
                if let track = viewModel.savedTracks.first(where: { $0.id == trackId }) {
                    let isResortCat = RecordOrganizer.effectiveCategory(track: track) == RecordCategory.resort3d
                    let locInfo = RecordOrganizer.resolveDisplayLocation(
                        resortId: track.resortId,
                        regionName: track.regionName,
                        locationLabel: track.locationLabel,
                        resortMap: resortMap,
                        languageCode: lang
                    )
                    let placeLabel = RecordOrganizer.buildPlaceLabel(region: locInfo.region, location: locInfo.location)
                        ?? s.unclassifiedLocation
                    let dateStr = Self.dateFormatter.string(from: Date(timeIntervalSince1970: Double(track.startTimeMs) / 1000.0))

                    List {
                        // Classification & Location card
                        Section {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    CategoryBadgeView(isResort3d: isResortCat, strings: s)
                                    Text(dateStr)
                                        .font(.caption.monospacedDigit())
                                        .foregroundColor(.secondary)
                                    Spacer()
                                    Button(s.editMetaBtn) {
                                        showEditMetaSheet = true
                                    }
                                    .font(.caption.weight(.semibold))
                                }
                                LocationPillView(label: placeLabel)
                                if let notes = track.notes, !notes.isEmpty {
                                    Text(notes)
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                        .padding(.top, 2)
                                }
                            }
                            .padding(.vertical, 2)
                        }

                        // Activity mode switcher
                        Section {
                            Picker("", selection: Binding(
                                get: { track.activityType },
                                set: { next in
                                    if next != track.activityType {
                                        Task {
                                            await viewModel.switchTrackActivityType(trackId: track.id, newType: next)
                                            segments = await viewModel.fetchTrackSegments(trackId: track.id)
                                        }
                                    }
                                }
                            )) {
                                Text(s.skiMode).tag("ski")
                                Text(s.hikeMode).tag("hike")
                            }
                            .pickerStyle(.segmented)
                        }

                        // KPIs
                        Section {
                            LabeledContent(s.distance, value: UnitFormatter.formatDistance(track.totalDistanceM, units: units))
                            LabeledContent(s.duration, value: UnitFormatter.formatDuration(track.durationSec))
                            LabeledContent(s.maxSpeed, value: UnitFormatter.formatSpeed(track.maxSpeedKmh, units: units))
                            LabeledContent(s.avgSpeed, value: UnitFormatter.formatSpeed(track.avgSpeedKmh, units: units))
                            if track.activityType == "ski" {
                                LabeledContent(s.runs, value: "\(track.skiRunCount)")
                                LabeledContent(s.verticalDrop, value: UnitFormatter.formatElevation(track.skiVerticalDropM, units: units))
                            } else {
                                LabeledContent(s.ascent, value: UnitFormatter.formatElevation(track.hikeAscentM, units: units))
                                LabeledContent(s.descent, value: UnitFormatter.formatElevation(track.hikeDescentM, units: units))
                            }
                            if let minE = track.minEleM, let maxE = track.maxEleM {
                                LabeledContent(
                                    s.elevationRange,
                                    value: "\(UnitFormatter.formatElevation(minE, units: units)) – \(UnitFormatter.formatElevation(maxE, units: units))"
                                )
                            }
                        }

                        if points.count >= 2 {
                            Section {
                                TrackChartsView(points: points, units: units, strings: s)
                            }
                        }

                        Section {
                            Button {
                                dismiss()
                                Task { await viewModel.launchReplay(track: track) }
                            } label: {
                                Label(s.play3DReplay, systemImage: "cube.fill")
                            }

                            if let gpxURL = exportedGpxURL {
                                ShareLink(item: gpxURL) {
                                    Label(s.exportGpx, systemImage: "square.and.arrow.up")
                                }
                            }
                        }

                        if !segments.isEmpty {
                            Section(s.segments) {
                                ForEach(segments) { seg in
                                    HStack {
                                        Text(s.segmentLabel(seg.kind))
                                            .font(.subheadline.weight(.semibold))
                                        Spacer()
                                        Text(UnitFormatter.formatDistance(seg.distanceM, units: units))
                                            .font(.caption.monospacedDigit())
                                        Text(String(format: "%+.0f m", seg.eleDeltaM))
                                            .font(.caption.monospacedDigit())
                                            .foregroundColor(.secondary)
                                    }
                                }
                            }
                        }
                    }
                    .navigationTitle(track.title)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .navigationBarLeading) {
                            HStack(spacing: 12) {
                                Button {
                                    Task { await viewModel.toggleTrackStar(track) }
                                } label: {
                                    Image(systemName: track.isStarred ? "star.fill" : "star")
                                        .foregroundColor(track.isStarred ? .orange : .secondary)
                                }
                                Button {
                                    showEditMetaSheet = true
                                } label: {
                                    Image(systemName: "pencil")
                                }
                            }
                        }
                        ToolbarItem(placement: .navigationBarTrailing) {
                            Button(s.close) { dismiss() }
                        }
                    }
                    .sheet(isPresented: $showEditMetaSheet) {
                        RecordCategoryLocationSheet(
                            dialogTitle: s.editMetaTitle,
                            isBatchMode: false,
                            initialTitle: track.title,
                            initialCategory: RecordOrganizer.effectiveCategory(track: track),
                            initialResortId: track.resortId,
                            initialRegionName: track.regionName,
                            initialLocationLabel: track.locationLabel,
                            initialNotes: track.notes,
                            resorts: resorts,
                            languageCode: lang,
                            strings: s
                        ) { result in
                            Task {
                                await viewModel.updateTrackMeta(trackId: track.id, result: result)
                                if let refreshed = viewModel.savedTracks.first(where: { $0.id == trackId }) {
                                    exportedGpxURL = try? GpxSerializer.writeTemporaryFile(track: refreshed, points: points)
                                }
                            }
                        }
                    }
                    .task {
                        segments = await viewModel.fetchTrackSegments(trackId: track.id)
                        points = await viewModel.fetchTrackPoints(trackId: track.id)
                        exportedGpxURL = try? GpxSerializer.writeTemporaryFile(track: track, points: points)
                    }
                } else {
                    Text(s.noTracks)
                        .foregroundColor(.secondary)
                        .toolbar {
                            ToolbarItem(placement: .navigationBarTrailing) {
                                Button(s.close) { dismiss() }
                            }
                        }
                }
            }
        }
    }
}
