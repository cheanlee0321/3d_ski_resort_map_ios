import Foundation
import Combine
import SwiftUI

enum MainTab: Hashable {
    case resorts
    case explore
    case records
    case team
    case tutorials
}

struct ActiveResortSession: Identifiable, Equatable {
    let id: String
    let resort: ResortItem
    let from: String?
    let replayTrack: ReplayTrackPayload?
    let multiReplay: BridgeMultiReplayPayload?

    init(
        id: String,
        resort: ResortItem,
        from: String? = nil,
        replayTrack: ReplayTrackPayload? = nil,
        multiReplay: BridgeMultiReplayPayload? = nil
    ) {
        self.id = id
        self.resort = resort
        self.from = from
        self.replayTrack = replayTrack
        self.multiReplay = multiReplay
    }

    static func == (lhs: ActiveResortSession, rhs: ActiveResortSession) -> Bool {
        lhs.id == rhs.id && lhs.from == rhs.from && lhs.replayTrack == rhs.replayTrack && lhs.multiReplay == rhs.multiReplay
    }
}

@MainActor
final class MainViewModel: ObservableObject {
    @Published var selectedTab: MainTab = .resorts
    @Published var catalog: IOSResortCatalog
    @Published var remoteManifest: RemotePacksManifest?
    @Published var downloadStatuses: [String: PackDownloadStatus] = [:]
    @Published var updatablePackIds: Set<String> = []
    @Published var pendingPackPrompt: ResortItem?
    @Published var activeResortSession: ActiveResortSession?
    @Published var savedTracks: [TrackRecord] = []
    @Published var savedRoutes: [RouteRecord] = []
    @Published var showSettings = false
    @Published var showSosSheet = false
    @Published var showWatchSheet = false
    @Published var showArPeakFinder = false
    @Published var showSkiPlanPanel = false
    @Published var planInteractionMode: PlanInteractionMode = .browse
    @Published var skiPlanWaypoints: [RouteWaypoint] = []
    @Published var navigationState = NavigationState()
    @Published var availableUpdate: RemoteIOSVersion?
    @Published var showUpdateAlert = false
    @Published var updateStatusMessage: String?
    @Published var importErrorMessage: String?
    @Published var recordsStatusMessage: String?
    @Published var showReliveMediaPicker = false
    @Published var shareExportItems: [URL]?
    @Published private(set) var remoteFirebasePeers: [FirebaseLiveLocation] = []
    @Published private(set) var firebaseSyncError: String?

    let settingsStore: SettingsStore
    let packRepository: PackRepository
    let packDownloadManager: PackDownloadManager
    let updateManager: AppUpdateManager
    let database: SkiResortDatabase
    let locationManager: LocationRecordingManager
    let webViewPool: WebViewPool
    let watchSessionManager: WatchSessionManager
    let bleSafetyRope: BleSafetyRopeManager
    let teamBackend: LocalDemoTeamBackend
    let firebaseTeamClient = FirebaseRestTeamClient()
    let reliveExportBridge = ReliveExportBridge()

    private var cancellables = Set<AnyCancellable>()
    private var downloadTasks: [String: Task<Void, Never>] = [:]
    private var firebaseSyncTask: Task<Void, Never>?
    private var resolvedFirebaseTeamIds: [String: String] = [:]
    private var lastFirebaseConfigKey: String = ""
    private var isAppInForeground: Bool = true
    private var lastPublishedFirebaseLocation: (teamId: String, lat: Double, lon: Double, atMs: Int64)?
    private let myFirebaseUid: String = {
        let key = "skiresort3d.ios.teamUid.v1"
        if let existing = UserDefaults.standard.string(forKey: key), !existing.isEmpty {
            return existing
        }
        let generated = "ios-\(UUID().uuidString.prefix(8))"
        UserDefaults.standard.set(generated, forKey: key)
        return generated
    }()

    private func activeFirebaseUid(authToken: String) -> String {
        FirebaseRestTeamClient.extractUidFromJwt(authToken) ?? myFirebaseUid
    }

    var isFirebaseTeamConfigured: Bool {
        !settingsStore.settings.firebaseDatabaseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var strings: AppStrings {
        settingsStore.strings
    }

    init(
        settingsStore: SettingsStore? = nil,
        packRepository: PackRepository = .shared,
        database: SkiResortDatabase = .shared
    ) {
        self.settingsStore = settingsStore ?? SettingsStore()
        self.packRepository = packRepository
        self.packDownloadManager = PackDownloadManager(repository: packRepository)
        self.updateManager = AppUpdateManager()
        self.database = database
        self.locationManager = LocationRecordingManager(database: database, packRepository: packRepository)
        self.webViewPool = WebViewPool()
        self.watchSessionManager = WatchSessionManager()
        self.bleSafetyRope = BleSafetyRopeManager()
        self.teamBackend = LocalDemoTeamBackend()
        self.catalog = packRepository.loadCatalog()
        self.remoteManifest = packDownloadManager.getCachedManifest()

        recomputeUpdatablePacks()

        let initSettings = self.settingsStore.settings
        self.lastFirebaseConfigKey = "\(initSettings.firebaseDatabaseURL.trimmingCharacters(in: .whitespacesAndNewlines))|\(initSettings.firebaseAuthToken.trimmingCharacters(in: .whitespacesAndNewlines))"

        self.settingsStore.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)

        self.settingsStore.$settings
            .receive(on: DispatchQueue.main)
            .sink { [weak self] next in
                guard let self else { return }
                let trimmedURL = next.firebaseDatabaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
                let trimmedToken = next.firebaseAuthToken.trimmingCharacters(in: .whitespacesAndNewlines)
                let configKey = "\(trimmedURL)|\(trimmedToken)"
                guard configKey != self.lastFirebaseConfigKey else { return }
                self.lastFirebaseConfigKey = configKey
                self.firebaseSyncTask?.cancel()
                self.firebaseSyncTask = nil
                self.resolvedFirebaseTeamIds.removeAll()
                self.lastPublishedFirebaseLocation = nil
                self.remoteFirebasePeers = []
                self.firebaseSyncError = nil
                if !trimmedURL.isEmpty, let roomCode = self.teamBackend.activeRoom?.inviteCode {
                    self.startFirebaseSyncIfConfigured(teamId: roomCode)
                }
                self.pushUnifiedTeammates()
            }
            .store(in: &cancellables)

        self.watchSessionManager.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.objectWillChange.send()
            }
            .store(in: &cancellables)

        self.watchSessionManager.$activeSession
            .receive(on: DispatchQueue.main)
            .sink { [weak self] session in
                self?.webViewPool.pushWatchActive(session != nil)
                self?.objectWillChange.send()
            }
            .store(in: &cancellables)

        self.locationManager.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.objectWillChange.send()
            }
            .store(in: &cancellables)

        self.teamBackend.$members
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                self.pushUnifiedTeammates()
                self.objectWillChange.send()
            }
            .store(in: &cancellables)

        self.bleSafetyRope.$peers
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                self.pushUnifiedTeammates()
                self.objectWillChange.send()
            }
            .store(in: &cancellables)

        self.teamBackend.$joinedRooms
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.objectWillChange.send()
            }
            .store(in: &cancellables)

        self.locationManager.$userLocation
            .receive(on: DispatchQueue.main)
            .sink { [weak self] loc in
                guard let self else { return }
                self.webViewPool.updateLocation(loc)
                self.bleSafetyRope.updateLocation(loc)
                if let loc {
                    self.teamBackend.updateMyLocation(loc)
                    if self.navigationState.isActive {
                        let next = NavigationEngine.update(state: self.navigationState, location: loc)
                        self.navigationState = next
                        self.syncNavOverlayToWeb()
                    }
                }
            }
            .store(in: &cancellables)

        self.webViewPool.onPageFinished = { [weak self] slot in
            guard let self else { return }
            self.webViewPool.updateLocation(self.locationManager.userLocation, slot: slot)
        }
    }

    func onAppear() {
        locationManager.requestLocationPermission()
        Task {
            await loadTracks()
            await loadRoutes()
            await refreshRemoteManifest(force: false)
            await checkForAppUpdate(auto: true)
        }
    }

    func handleIncomingURL(_ url: URL) {
        guard url.scheme?.lowercased() == "skiresort3d",
              let host = url.host?.lowercased() else { return }
        if host == "resort", let resortId = url.pathComponents.dropFirst().first {
            openResort(id: resortId, from: "deeplink")
        } else if host == "explore" {
            selectedTab = .explore
        } else if host == "join", let code = TeamQrHelper.parseJoinCode(from: url.absoluteString) {
            joinTeam(code: code)
            selectedTab = .team
        }
    }

    func refreshCatalog() {
        catalog = packRepository.loadCatalog(forceRefresh: true)
        recomputeUpdatablePacks()
    }

    func refreshRemoteManifest(force: Bool) async {
        do {
            let manifest = try await packDownloadManager.fetchManifest(forceRefresh: force)
            remoteManifest = manifest
            recomputeUpdatablePacks()
        } catch {
            // Silent offline fallback
        }
    }

    func recomputeUpdatablePacks() {
        guard let manifest = remoteManifest else {
            updatablePackIds = []
            return
        }
        var updatable = Set<String>()
        for resort in catalog.resorts {
            if packDownloadManager.hasUpdateAvailable(resortId: resort.id, manifest: manifest) {
                updatable.insert(resort.id)
            }
        }
        updatablePackIds = updatable
    }

    func nearestResort() -> (resort: ResortItem, distanceKm: Double)? {
        guard let loc = locationManager.userLocation else { return nil }
        return GeoUtils.findNearestResort(lat: loc.lat, lon: loc.lon, resorts: catalog.resorts)
    }

    private var pendingPackOpenFrom: String?
    private var pendingPackReplay: ReplayTrackPayload?
    private var pendingPackMultiReplay: BridgeMultiReplayPayload?
    private var downloadTokens: [String: UUID] = [:]

    func openResort(
        id: String,
        from: String? = nil,
        replay: ReplayTrackPayload? = nil,
        multiReplay: BridgeMultiReplayPayload? = nil
    ) {
        guard let resort = catalog.resorts.first(where: { $0.id == id }) else { return }
        if packRepository.isPackAvailableOffline(resortId: resort.id) {
            webViewPool.pushReplay(replay)
            webViewPool.pushMultiReplay(multiReplay)
            activeResortSession = ActiveResortSession(
                id: resort.id,
                resort: resort,
                from: from,
                replayTrack: replay,
                multiReplay: multiReplay
            )
        } else {
            pendingPackOpenFrom = from
            pendingPackReplay = replay
            pendingPackMultiReplay = multiReplay
            pendingPackPrompt = resort
        }
    }

    func startPackDownload(resort: ResortItem, openAfter: Bool = true) {
        let token = UUID()
        downloadTokens[resort.id] = token
        let previousTask = downloadTasks[resort.id]
        previousTask?.cancel()
        downloadTasks[resort.id] = Task {
            _ = await previousTask?.value
            guard !Task.isCancelled, self.downloadTokens[resort.id] == token else { return }
            do {
                try await packDownloadManager.downloadPack(resortId: resort.id) { [weak self] status in
                    guard let self, self.downloadTokens[resort.id] == token else { return }
                    self.downloadStatuses[resort.id] = status
                }
                guard self.downloadTokens[resort.id] == token else { return }
                webViewPool.invalidateResort(resortId: resort.id)
                refreshCatalog()
                let reopenFrom = pendingPackPrompt?.id == resort.id ? pendingPackOpenFrom : "list"
                let reopenReplay = pendingPackPrompt?.id == resort.id ? pendingPackReplay : nil
                let reopenMulti = pendingPackPrompt?.id == resort.id ? pendingPackMultiReplay : nil
                if pendingPackPrompt?.id == resort.id {
                    pendingPackPrompt = nil
                    pendingPackOpenFrom = nil
                    pendingPackReplay = nil
                    pendingPackMultiReplay = nil
                }
                if openAfter {
                    openResort(id: resort.id, from: reopenFrom ?? "list", replay: reopenReplay, multiReplay: reopenMulti)
                }
            } catch {
                // Status updated to .error if token still matches
            }
        }
    }

    func cancelPackDownload(resortId: String) {
        downloadTokens[resortId] = UUID()
        downloadTasks[resortId]?.cancel()
        downloadTasks[resortId] = nil
        downloadStatuses[resortId] = .idle
    }

    func deletePack(resortId: String) {
        _ = packDownloadManager.deleteDownloadedPack(resortId: resortId)
        webViewPool.invalidateResort(resortId: resortId)
        refreshCatalog()
    }

    // MARK: - Tracks & File Import

    func loadTracks() async {
        savedTracks = await database.fetchTracks()
    }

    func fetchTrackPoints(trackId: String) async -> [TrackPoint] {
        await database.fetchPoints(trackId: trackId)
    }

    func fetchTrackSegments(trackId: String) async -> [TrackSegment] {
        await database.fetchSegments(trackId: trackId)
    }

    func deleteTrack(id: String) async {
        await database.deleteTrack(id: id)
        await loadTracks()
    }

    func importTrackFile(url: URL) {
        Task {
            do {
                let imported = try TrackFileImporter.importFile(
                    at: url,
                    activityType: settingsStore.settings.defaultActivityType.rawValue,
                    resorts: catalog.resorts
                )
                var track = imported.track
                if track.locationLabel == nil || track.regionName == nil {
                    let resolved = await RecordLocationResolver.resolveWithGeocoder(
                        coords: imported.points.map { ($0.lat, $0.lon) },
                        resorts: catalog.resorts,
                        categoryHint: track.category,
                        resortIdHint: track.resortId,
                        regionNameHint: track.regionName,
                        locationLabelHint: track.locationLabel
                    )
                    track.category = resolved.category
                    track.resortId = resolved.resortId
                    track.regionName = resolved.regionName
                    track.locationLabel = resolved.locationLabel
                }
                await database.upsertTrack(track)
                for pt in imported.points {
                    await database.insertPoint(pt)
                }
                await database.replaceSegments(trackId: track.id, segments: imported.segments)
                await loadTracks()
            } catch {
                importErrorMessage = error.localizedDescription
            }
        }
    }

    func updateTrackMeta(trackId: String, result: RecordMetaEditResult) async {
        await database.updateTrackMeta(
            id: trackId,
            title: result.title.isEmpty ? (savedTracks.first(where: { $0.id == trackId })?.title ?? "Track") : result.title,
            category: result.category,
            resortId: result.resortId,
            regionName: result.regionName,
            locationLabel: result.locationLabel,
            notes: result.notes
        )
        await loadTracks()
    }

    func toggleTrackStar(_ track: TrackRecord) async {
        await database.setTrackStarred(id: track.id, isStarred: !track.isStarred)
        await loadTracks()
    }

    func switchTrackActivityType(trackId: String, newType: String) async {
        guard var track = savedTracks.first(where: { $0.id == trackId }) else { return }
        track.activityType = newType
        let points = await database.fetchPoints(trackId: trackId)
        let demGrid = track.resortId.flatMap { ResortDemGrid.load(resortId: $0, repository: packRepository) }
        let computed = TrackStatsCalculator.compute(track: track, points: points, demGrid: demGrid)
        await database.upsertTrack(computed.updatedTrack)
        await database.replaceSegments(trackId: trackId, segments: computed.segments)
        await loadTracks()
    }

    func batchUpdateTracks(ids: Set<String>, result: RecordMetaEditResult) async {
        let list = Array(ids)
        guard !list.isEmpty else { return }
        await database.batchUpdateTracksOrganization(
            ids: list,
            category: result.category,
            resortId: result.resortId,
            regionName: result.regionName,
            locationLabel: result.locationLabel
        )
        await loadTracks()
        recordsStatusMessage = strings.batchUpdatedToast(list.count)
    }

    func batchDeleteTracks(ids: Set<String>) async {
        let list = Array(ids)
        guard !list.isEmpty else { return }
        await database.deleteTracks(ids: list)
        await loadTracks()
        recordsStatusMessage = strings.batchDeletedToast(list.count)
    }

    func exportTracksZip(ids: Set<String>) async {
        let list = savedTracks.filter { ids.contains($0.id) }
        guard !list.isEmpty else { return }
        var items: [(TrackRecord, [TrackPoint])] = []
        items.reserveCapacity(list.count)
        for track in list {
            let pts = await database.fetchPoints(trackId: track.id)
            items.append((track, pts))
        }
        do {
            let url = try GpxBatchZipExporter.writeTracksZipFile(items: items)
            shareExportItems = [url]
            recordsStatusMessage = strings.zipExportedToast(items.count)
        } catch {
            recordsStatusMessage = strings.zipExportFailedToast
        }
    }

    func autoClassifyAllTracks() async {
        let all = await database.fetchTracks()
        var updatedCount = 0
        for var track in all {
            let needsUpdate = (track.locationLabel?.isEmpty ?? true)
                || (track.regionName?.isEmpty ?? true)
                || (track.resortId != nil && track.category != RecordCategory.resort3d)
            guard needsUpdate else { continue }
            let pts = await database.fetchPoints(trackId: track.id)
            guard !pts.isEmpty || track.resortId != nil else { continue }
            let explicitExploreHint: String? = (
                track.category == RecordCategory.explore
                    && track.resortId == nil
                    && ((track.locationLabel?.isEmpty == false) || (track.regionName?.isEmpty == false))
            ) ? RecordCategory.explore : nil
            let resolved = await RecordLocationResolver.resolveWithGeocoder(
                coords: pts.map { ($0.lat, $0.lon) },
                resorts: catalog.resorts,
                categoryHint: explicitExploreHint,
                resortIdHint: track.resortId,
                regionNameHint: track.regionName,
                locationLabelHint: track.locationLabel
            )
            if resolved.category != track.category
                || resolved.resortId != track.resortId
                || resolved.regionName != track.regionName
                || resolved.locationLabel != track.locationLabel {
                track.category = resolved.category
                track.resortId = resolved.resortId
                track.regionName = resolved.regionName
                track.locationLabel = resolved.locationLabel
                await database.upsertTrack(track)
                updatedCount += 1
            }
        }
        await loadTracks()
        recordsStatusMessage = strings.autoClassifiedToast(updatedCount)
    }

    // MARK: - Routes & Ski Plan

    func loadRoutes() async {
        savedRoutes = await database.fetchRoutes()
    }

    func deleteRoute(id: String) async {
        await database.deleteRoute(id: id)
        await loadRoutes()
    }

    func importRouteFile(url: URL) {
        Task {
            do {
                let accessed = url.startAccessingSecurityScopedResource()
                defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                let data = try Data(contentsOf: url)
                let fallbackTitle = url.deletingPathExtension().lastPathComponent
                let parsed = RouteGpxSerializer.parseGpxRoute(data: data)
                guard parsed.waypoints.count >= 2 else {
                    throw TrackImportError.noPointsFound
                }
                let resolved = await RecordLocationResolver.resolveWithGeocoder(
                    coords: parsed.waypoints.map { ($0.lat, $0.lon) },
                    resorts: catalog.resorts,
                    categoryHint: parsed.categoryHint,
                    resortIdHint: parsed.resortIdHint,
                    regionNameHint: parsed.regionNameHint,
                    locationLabelHint: parsed.locationLabelHint
                )
                let activity = parsed.activityTypeHint ?? (resolved.category == RecordCategory.resort3d ? "ski" : "hike")
                let metrics = NavigationEngine.estimateRouteMetrics(waypoints: parsed.waypoints, activityType: activity)
                let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
                let titleText = (parsed.title?.isEmpty == false ? parsed.title! : fallbackTitle)
                let route = RouteRecord(
                    id: UUID().uuidString,
                    title: titleText.isEmpty ? "Imported Route" : titleText,
                    activityType: activity,
                    resortId: resolved.resortId,
                    waypointsJson: RouteRecord.encodeWaypoints(parsed.waypoints),
                    totalDistance3dM: metrics.totalDistance3dM,
                    ascentM: metrics.ascentM,
                    descentM: metrics.descentM,
                    verticalDropM: metrics.verticalDropM,
                    estimatedDurationSec: metrics.estimatedDurationSec,
                    createdAtMs: nowMs,
                    updatedAtMs: nowMs,
                    category: resolved.category,
                    regionName: resolved.regionName,
                    locationLabel: resolved.locationLabel,
                    notes: parsed.notesHint,
                    isStarred: parsed.isStarredHint
                )
                await database.upsertRoute(route)
                await loadRoutes()
            } catch {
                importErrorMessage = error.localizedDescription
            }
        }
    }

    func updateRouteMeta(routeId: String, result: RecordMetaEditResult) async {
        await database.updateRouteMeta(
            id: routeId,
            title: result.title.isEmpty ? (savedRoutes.first(where: { $0.id == routeId })?.title ?? "Route") : result.title,
            category: result.category,
            resortId: result.resortId,
            regionName: result.regionName,
            locationLabel: result.locationLabel,
            notes: result.notes
        )
        await loadRoutes()
    }

    func toggleRouteStar(_ route: RouteRecord) async {
        await database.setRouteStarred(id: route.id, isStarred: !route.isStarred)
        await loadRoutes()
    }

    func batchUpdateRoutes(ids: Set<String>, result: RecordMetaEditResult) async {
        let list = Array(ids)
        guard !list.isEmpty else { return }
        await database.batchUpdateRoutesOrganization(
            ids: list,
            category: result.category,
            resortId: result.resortId,
            regionName: result.regionName,
            locationLabel: result.locationLabel
        )
        await loadRoutes()
        recordsStatusMessage = strings.batchUpdatedToast(list.count)
    }

    func batchDeleteRoutes(ids: Set<String>) async {
        let list = Array(ids)
        guard !list.isEmpty else { return }
        await database.deleteRoutes(ids: list)
        if let activeRouteId = navigationState.route?.id, ids.contains(activeRouteId) {
            stopNavigation()
        }
        await loadRoutes()
        recordsStatusMessage = strings.batchDeletedToast(list.count)
    }

    func exportRoutesZip(ids: Set<String>) async {
        let list = savedRoutes.filter { ids.contains($0.id) }
        guard !list.isEmpty else { return }
        let items = list.map { ($0, $0.waypoints) }
        do {
            let url = try GpxBatchZipExporter.writeRoutesZipFile(items: items)
            shareExportItems = [url]
            recordsStatusMessage = strings.zipExportedToast(items.count)
        } catch {
            recordsStatusMessage = strings.zipExportFailedToast
        }
    }

    func exportRouteGpx(_ route: RouteRecord) {
        if let url = try? RouteGpxSerializer.writeTemporaryFile(route: route) {
            shareExportItems = [url]
        } else {
            recordsStatusMessage = strings.zipExportFailedToast
        }
    }

    func autoClassifyAllRoutes() async {
        let all = await database.fetchRoutes()
        var updatedCount = 0
        for var route in all {
            let needsUpdate = (route.locationLabel?.isEmpty ?? true)
                || (route.regionName?.isEmpty ?? true)
                || (route.resortId != nil && route.category != RecordCategory.resort3d)
            guard needsUpdate else { continue }
            let wps = route.waypoints
            guard !wps.isEmpty || route.resortId != nil else { continue }
            let explicitExploreHint: String? = (
                route.category == RecordCategory.explore
                    && route.resortId == nil
                    && ((route.locationLabel?.isEmpty == false) || (route.regionName?.isEmpty == false))
            ) ? RecordCategory.explore : nil
            let resolved = await RecordLocationResolver.resolveWithGeocoder(
                coords: wps.map { ($0.lat, $0.lon) },
                resorts: catalog.resorts,
                categoryHint: explicitExploreHint,
                resortIdHint: route.resortId,
                regionNameHint: route.regionName,
                locationLabelHint: route.locationLabel
            )
            if resolved.category != route.category
                || resolved.resortId != route.resortId
                || resolved.regionName != route.regionName
                || resolved.locationLabel != route.locationLabel {
                route.category = resolved.category
                route.resortId = resolved.resortId
                route.regionName = resolved.regionName
                route.locationLabel = resolved.locationLabel
                await database.upsertRoute(route)
                updatedCount += 1
            }
        }
        await loadRoutes()
        recordsStatusMessage = strings.autoClassifiedToast(updatedCount)
    }

    @discardableResult
    func updateSkiPlanFromWeb(json: String) -> Bool {
        guard let data = json.data(using: .utf8),
              let parsed = try? JSONDecoder().decode([RouteWaypoint].self, from: data) else { return false }
        skiPlanWaypoints = parsed
        return true
    }

    func importSkiPlanFromWeb(title: String, json: String) {
        guard updateSkiPlanFromWeb(json: json) else { return }
        saveCurrentSkiPlan(title: title)
    }

    func setPlanMode(_ mode: PlanInteractionMode) {
        planInteractionMode = mode
        webViewPool.setPlanInteractionMode(mode)
    }

    func sendSkiPlanAction(_ action: String) {
        webViewPool.sendSkiPlanAction(action)
    }

    func saveCurrentSkiPlan(title: String? = nil) {
        guard skiPlanWaypoints.count >= 2 else { return }
        let metrics = NavigationEngine.estimateRouteMetrics(waypoints: skiPlanWaypoints, activityType: "ski")
        let routeTitle = (title?.isEmpty == false ? title! : nil)
            ?? activeResortSession.map { "\($0.resort.localizedName(for: settingsStore.settings.language.resolvedCode)) Plan" }
            ?? "Ski Plan"
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let activeResort = activeResortSession?.resort
        let route = RouteRecord(
            id: UUID().uuidString,
            title: routeTitle,
            activityType: "ski",
            resortId: activeResort?.id,
            waypointsJson: RouteRecord.encodeWaypoints(skiPlanWaypoints),
            totalDistance3dM: metrics.totalDistance3dM,
            ascentM: metrics.ascentM,
            descentM: metrics.descentM,
            verticalDropM: metrics.verticalDropM,
            estimatedDurationSec: metrics.estimatedDurationSec,
            createdAtMs: nowMs,
            updatedAtMs: nowMs,
            category: activeResort != nil ? RecordCategory.resort3d : RecordCategory.explore,
            regionName: activeResort?.regionName,
            locationLabel: activeResort?.localizedName(for: settingsStore.settings.language.resolvedCode)
        )
        Task {
            await database.upsertRoute(route)
            await loadRoutes()
        }
    }

    func startNavigation(route: RouteRecord) {
        let wps = route.waypoints
        guard !wps.isEmpty else { return }
        navigationState = NavigationEngine.start(route: route, waypoints: wps)
        if let loc = locationManager.userLocation {
            navigationState = NavigationEngine.update(state: navigationState, location: loc)
        }
        syncNavOverlayToWeb()
        if RecordOrganizer.effectiveCategory(route: route) == RecordCategory.resort3d,
           let rid = route.resortId {
            openResort(id: rid, from: "nav")
        } else {
            selectedTab = .explore
        }
    }

    func advanceNavigationWaypoint() {
        navigationState = NavigationEngine.advanceWaypoint(state: navigationState)
        if let loc = locationManager.userLocation, navigationState.isActive {
            navigationState = NavigationEngine.update(state: navigationState, location: loc)
        }
        syncNavOverlayToWeb()
    }

    func stopNavigation() {
        navigationState = NavigationEngine.stop()
        webViewPool.pushNavigationRoute(nil)
    }

    private func syncNavOverlayToWeb() {
        guard navigationState.isActive, let route = navigationState.route else {
            webViewPool.pushNavigationRoute(nil)
            return
        }
        webViewPool.pushNavigationRoute(
            BridgeNavOverlayPayload(
                routeId: route.id,
                title: route.title,
                activityType: route.activityType,
                waypoints: navigationState.waypoints,
                activeWaypointIndex: navigationState.targetIndex
            )
        )
    }

    // MARK: - Relive Projects

    func saveReliveProjectFromWeb(json: String) {
        let obj = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any]
        let id = (obj?["id"] as? String) ?? UUID().uuidString
        let title = (obj?["title"] as? String) ?? "3D Replay Project"
        let record = ReliveProjectRecord(
            id: id,
            title: title,
            payloadJson: json,
            updatedAtMs: Int64(Date().timeIntervalSince1970 * 1000)
        )
        Task { await database.upsertReliveProject(record) }
    }

    func deleteReliveProjectFromWeb(id: String) {
        guard !id.isEmpty else { return }
        Task { await database.deleteReliveProject(id: id) }
    }

    func handleReliveExportStart(_ metaJson: String) {
        reliveExportBridge.start(metaJson: metaJson)
    }

    func handleReliveExportChunk(_ base64Chunk: String) {
        reliveExportBridge.appendBase64Chunk(base64Chunk)
    }

    func handleReliveExportFinish() {
        if let result = reliveExportBridge.finish(), !result.files.isEmpty {
            shareExportItems = result.files
        }
    }

    func handlePickedReliveMedia(data: Data, filename: String, kind: String) {
        let safeName = ReliveExportBridge.sanitizeFileName(filename, fallback: "media.bin")
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = caches.appendingPathComponent("relive-media", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let fileURL = dir.appendingPathComponent(safeName)
            try data.write(to: fileURL, options: .atomic)
            let localURL = "skiresort://app/relive-media/\(safeName)"
            webViewPool.pushPickedReliveMedia(url: localURL, kind: kind, filename: safeName)
        } catch {
            importErrorMessage = error.localizedDescription
        }
    }

    // MARK: - Team

    private func pushUnifiedTeammates() {
        var merged: [String: BridgeTeammatePayload] = [:]
        if isFirebaseTeamConfigured {
            if teamBackend.activeRoom != nil {
                for peer in remoteFirebasePeers {
                    merged[peer.uid] = BridgeTeammatePayload(
                        id: peer.uid,
                        name: peer.displayName,
                        color: peer.colorHex,
                        lat: peer.lat,
                        lon: peer.lon,
                        ele: peer.ele,
                        heading: peer.headingDeg,
                        updatedAt: peer.updatedAtMs
                    )
                }
            }
        } else {
            for peer in teamBackend.buildBridgePayloads() {
                merged[peer.id] = peer
            }
        }

        for peer in bleSafetyRope.peers where peer.packet.hasGps {
            let bleId = "ble-slot-\(peer.memberSlot)"
            if let existing = merged[bleId], existing.updatedAt >= peer.lastSeenMs {
                continue
            }
            merged[bleId] = BridgeTeammatePayload(
                id: bleId,
                name: "BLE #\(peer.memberSlot)",
                color: "#0891b2",
                lat: peer.packet.lat,
                lon: peer.packet.lon,
                ele: Double(peer.packet.eleM),
                heading: nil,
                updatedAt: peer.lastSeenMs
            )
        }

        let list = Array(merged.values).sorted { $0.id < $1.id }
        webViewPool.pushTeammates(list)
    }

    func setTeamLocationInterval(sec: Int) {
        let clamped = FirebaseRestTeamClient.sanitizeIntervalSec(sec)
        guard settingsStore.settings.teamLocationIntervalSec != clamped else { return }
        settingsStore.settings.teamLocationIntervalSec = clamped
        if firebaseSyncTask != nil, let roomCode = teamBackend.activeRoom?.inviteCode {
            startFirebaseSyncIfConfigured(teamId: roomCode)
        }
    }

    func setAppForegroundActive(_ active: Bool) {
        guard isAppInForeground != active else { return }
        isAppInForeground = active
        if active, isFirebaseTeamConfigured, let roomCode = teamBackend.activeRoom?.inviteCode {
            startFirebaseSyncIfConfigured(teamId: roomCode)
        }
    }

    private func stopSyncAndClearFirebaseLocation(for roomCode: String) {
        let prevTask = firebaseSyncTask
        firebaseSyncTask?.cancel()
        firebaseSyncTask = nil
        lastPublishedFirebaseLocation = nil
        let dbURL = settingsStore.settings.firebaseDatabaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !dbURL.isEmpty else { return }
        let token = settingsStore.settings.firebaseAuthToken
        let uid = activeFirebaseUid(authToken: token)
        let targetTeamId = resolvedFirebaseTeamIds[roomCode] ?? roomCode
        Task {
            await prevTask?.value
            try? await firebaseTeamClient.deleteMyLocation(baseURL: dbURL, teamId: targetTeamId, uid: uid, authToken: token)
        }
    }

    func createTeam(name: String) {
        if let oldCode = teamBackend.activeRoom?.inviteCode {
            stopSyncAndClearFirebaseLocation(for: oldCode)
        }
        remoteFirebasePeers = []
        firebaseSyncError = nil
        let room = teamBackend.createRoom(name: name, myName: "Me", location: locationManager.userLocation)
        pushUnifiedTeammates()
        startFirebaseSyncIfConfigured(teamId: room.inviteCode)
    }

    func joinTeam(code: String) {
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized: String
        if trimmed.lowercased().hasPrefix("team_") && FirebaseRestTeamClient.isSafeId(trimmed) {
            normalized = trimmed.lowercased()
        } else if let parsed = TeamQrHelper.parseJoinCode(from: trimmed) {
            normalized = parsed
        } else {
            firebaseSyncError = "Enter a valid 6-character invite code or team ID"
            return
        }
        if let oldCode = teamBackend.activeRoom?.inviteCode, oldCode != normalized {
            stopSyncAndClearFirebaseLocation(for: oldCode)
        }
        remoteFirebasePeers = []
        firebaseSyncError = nil
        let room = teamBackend.joinRoom(code: normalized, myName: "Me", location: locationManager.userLocation)
        pushUnifiedTeammates()
        startFirebaseSyncIfConfigured(teamId: room.inviteCode)
    }

    func selectTeam(code: String) {
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = trimmed.lowercased().hasPrefix("team_") && FirebaseRestTeamClient.isSafeId(trimmed)
            ? trimmed.lowercased()
            : trimmed.uppercased()
        guard teamBackend.activeRoom?.inviteCode != normalized else { return }
        guard teamBackend.joinedRooms.contains(where: { $0.inviteCode == normalized }) else { return }
        if let oldCode = teamBackend.activeRoom?.inviteCode {
            stopSyncAndClearFirebaseLocation(for: oldCode)
        }
        remoteFirebasePeers = []
        firebaseSyncError = nil
        guard let room = teamBackend.selectRoom(code: normalized) else { return }
        pushUnifiedTeammates()
        startFirebaseSyncIfConfigured(teamId: room.inviteCode)
    }

    func leaveTeam() {
        let oldCode = teamBackend.activeRoom?.inviteCode
        remoteFirebasePeers = []
        firebaseSyncError = nil
        if let code = oldCode {
            stopSyncAndClearFirebaseLocation(for: code)
            resolvedFirebaseTeamIds.removeValue(forKey: code)
        } else {
            firebaseSyncTask?.cancel()
            firebaseSyncTask = nil
            lastPublishedFirebaseLocation = nil
        }
        teamBackend.leaveRoom()
        if let nextRoom = teamBackend.activeRoom {
            pushUnifiedTeammates()
            startFirebaseSyncIfConfigured(teamId: nextRoom.inviteCode)
        } else {
            pushUnifiedTeammates()
        }
    }

    private func startFirebaseSyncIfConfigured(teamId: String) {
        firebaseSyncTask?.cancel()
        let dbURL = settingsStore.settings.firebaseDatabaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !dbURL.isEmpty else { return }
        let authToken = settingsStore.settings.firebaseAuthToken
        let uid = activeFirebaseUid(authToken: authToken)
        firebaseSyncTask = Task { [weak self] in
            guard let self else { return }
            let rtdbTeamId: String
            if let cached = self.resolvedFirebaseTeamIds[teamId] {
                rtdbTeamId = cached
            } else {
                let resolved = await self.firebaseTeamClient.resolveTeamId(baseURL: dbURL, inviteCode: teamId, authToken: authToken)
                guard !Task.isCancelled else { return }
                self.resolvedFirebaseTeamIds[teamId] = resolved
                rtdbTeamId = resolved
            }
            while !Task.isCancelled {
                if let loc = self.locationManager.userLocation {
                    let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
                    let last = self.lastPublishedFirebaseLocation.flatMap { $0.teamId == rtdbTeamId ? $0 : nil }
                    let shouldSend = FirebaseRestTeamClient.shouldPublishLocation(
                        lastLat: last?.lat,
                        lastLon: last?.lon,
                        lastPublishedAtMs: last?.atMs,
                        nextLat: loc.lat,
                        nextLon: loc.lon,
                        nowMs: nowMs
                    )
                    if shouldSend {
                        let payload = FirebaseLiveLocation(
                            uid: uid,
                            displayName: "iOS",
                            colorHex: "#00B4D8",
                            lat: loc.lat,
                            lon: loc.lon,
                            ele: loc.ele,
                            headingDeg: loc.heading,
                            speedMps: nil,
                            updatedAtMs: nowMs
                        )
                        do {
                            try await self.firebaseTeamClient.putMyLocation(baseURL: dbURL, teamId: rtdbTeamId, location: payload, authToken: authToken)
                            if !Task.isCancelled {
                                self.lastPublishedFirebaseLocation = (teamId: rtdbTeamId, lat: loc.lat, lon: loc.lon, atMs: nowMs)
                            }
                        } catch {
                            if !Task.isCancelled {
                                self.firebaseSyncError = error.localizedDescription
                            }
                        }
                    }
                }
                if self.isAppInForeground {
                    do {
                        let remote = try await self.firebaseTeamClient.fetchLocations(baseURL: dbURL, teamId: rtdbTeamId, authToken: authToken)
                        if !Task.isCancelled {
                            self.remoteFirebasePeers = remote.filter { $0.uid != uid }
                            self.firebaseSyncError = nil
                            self.pushUnifiedTeammates()
                        }
                    } catch {
                        if !Task.isCancelled {
                            self.firebaseSyncError = error.localizedDescription
                        }
                    }
                }
                let sleepSec = UInt64(FirebaseRestTeamClient.sanitizeIntervalSec(self.settingsStore.settings.teamLocationIntervalSec))
                try? await Task.sleep(nanoseconds: sleepSec * 1_000_000_000)
            }
        }
    }

    func launchTeamMultiReplay() {
        let nearestOffline = nearestResort().flatMap { candidate in
            packRepository.isPackAvailableOffline(resortId: candidate.resort.id) ? candidate.resort.id : nil
        }
        let firstOffline = catalog.resorts.first(where: { packRepository.isPackAvailableOffline(resortId: $0.id) })?.id
        let targetResortId = activeResortSession?.resort.id ?? nearestOffline ?? firstOffline ?? catalog.resorts.first?.id
        let targetResort = targetResortId.flatMap { rid in catalog.resorts.first(where: { $0.id == rid }) }
        guard let payload = teamBackend.buildDemoMultiReplay(
            anchorLat: targetResort?.lat,
            anchorLon: targetResort?.lon,
            anchorEle: targetResort?.midEle
        ) else { return }
        if let rid = targetResortId {
            openResort(id: rid, from: "multi-replay", multiReplay: payload)
        }
    }

    // MARK: - Recording & Replay

    func startRecording(activityType: RecordingActivityType) {
        let resort: ResortItem? = activeResortSession?.resort ?? nearestResort().flatMap { cand in
            cand.distanceKm <= RecordLocationResolver.resortMatchRadiusKm ? cand.resort : nil
        }
        locationManager.startRecording(
            activityType: activityType,
            resortId: resort?.id,
            resortTitle: resort?.localizedName(for: settingsStore.settings.language.resolvedCode),
            powerMode: settingsStore.settings.powerMode,
            regionName: resort?.regionName,
            category: resort != nil ? RecordCategory.resort3d : RecordCategory.explore
        )
    }

    func stopRecording() async {
        _ = await locationManager.stopRecording(resorts: catalog.resorts)
        await loadTracks()
    }

    func launchReplay(track: TrackRecord) async {
        let points = await database.fetchPoints(trackId: track.id)
        let segments = await database.fetchSegments(trackId: track.id)
        guard !points.isEmpty else { return }
        let payload = ReplayTrackPayload.build(track: track, points: points, segments: segments)

        if RecordOrganizer.effectiveCategory(track: track) == RecordCategory.resort3d,
           let rid = track.resortId,
           !rid.isEmpty {
            openResort(id: rid, from: "replay", replay: payload)
        } else {
            webViewPool.pushReplay(payload, slot: .explore)
            selectedTab = .explore
        }
    }

    // MARK: - Updates

    func checkForAppUpdate(auto: Bool) async {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        if auto && (nowMs - settingsStore.settings.lastUpdateCheckAtMs) < AppUpdateManager.autoCheckIntervalMs {
            return
        }
        settingsStore.settings.lastUpdateCheckAtMs = nowMs
        do {
            let remote = try await updateManager.fetchLatestVersion()
            let currentBuild = AppUpdateManager.currentBuildNumber
            if AppUpdateManager.isUpdateAvailable(remote: remote, currentBuildNumber: currentBuild) {
                if auto && remote.buildNumber == settingsStore.settings.skippedUpdateBuildNumber {
                    return
                }
                availableUpdate = remote
                showUpdateAlert = true
                updateStatusMessage = nil
            } else if !auto {
                updateStatusMessage = strings.upToDate
            }
        } catch {
            if !auto {
                updateStatusMessage = error.localizedDescription
            }
        }
    }

    func skipCurrentUpdate() {
        if let build = availableUpdate?.buildNumber {
            settingsStore.settings.skippedUpdateBuildNumber = build
        }
        showUpdateAlert = false
    }

    func openUpdateReleasePage() {
        guard let update = availableUpdate else { return }
        let candidate = !update.releaseUrl.isEmpty ? update.releaseUrl : update.ipaUrl
        if AppUpdateManager.isTrustedURL(candidate), let url = URL(string: candidate) {
            UIApplication.shared.open(url)
        }
    }

    func estimatedPackSizeText(resortId: String) -> String? {
        guard let entry = remoteManifest?.packs[resortId] else { return nil }
        return UnitFormatter.formatBytes(entry.sizeBytes)
    }

    func totalOfflineStorageText() -> String {
        UnitFormatter.formatBytes(packRepository.totalDownloadedBytes())
    }
}
