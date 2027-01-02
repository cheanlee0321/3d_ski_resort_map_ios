import Foundation
import CoreLocation
import CoreMotion
import Combine

enum RecordingState: Equatable {
    case idle
    case recording
    case paused
}

/// Manages CoreLocation GPS/heading + CMAltimeter barometer updates and dual-mode track recording.
@MainActor
final class LocationRecordingManager: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var authorizationStatus: CLAuthorizationStatus = .notDetermined
    @Published private(set) var userLocation: BridgeLocationPayload?
    @Published private(set) var recordingState: RecordingState = .idle
    @Published private(set) var activeTrack: TrackRecord?
    @Published private(set) var livePointCount: Int = 0
    @Published private(set) var liveDistanceM: Double = 0
    @Published private(set) var liveSpeedKmh: Double = 0
    @Published private(set) var liveElevationM: Double?
    @Published private(set) var liveElapsedSec: Int64 = 0

    private let locationManager = CLLocationManager()
    private let altimeter = CMAltimeter()
    private let database: SkiResortDatabase
    private let packRepository: PackRepository

    private var lastBaroRelEleM: Double?
    private var lastHeadingDeg: Double?
    private var lastRecordedLocation: CLLocation?
    private var pendingBreakFlag = false
    private var recordingTimer: Timer?
    private var seqCounter = 0
    private var pendingDbTask: Task<Void, Never>?

    private func enqueueDbWrite(_ work: @escaping @Sendable () async -> Void) {
        let prev = pendingDbTask
        pendingDbTask = Task {
            await prev?.value
            await work()
        }
    }

    init(database: SkiResortDatabase = .shared, packRepository: PackRepository = .shared) {
        self.database = database
        self.packRepository = packRepository
        super.init()
        locationManager.delegate = self
        locationManager.activityType = .fitness
        locationManager.pausesLocationUpdatesAutomatically = false
        locationManager.distanceFilter = kCLDistanceFilterNone
        authorizationStatus = locationManager.authorizationStatus
    }

    func requestLocationPermission() {
        switch locationManager.authorizationStatus {
        case .notDetermined:
            locationManager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse:
            locationManager.startUpdatingLocation()
            locationManager.startUpdatingHeading()
        case .authorizedAlways:
            locationManager.startUpdatingLocation()
            locationManager.startUpdatingHeading()
        default:
            break
        }
    }

    func applyPowerMode(_ mode: RecordingPowerMode) {
        switch mode {
        case .standard:
            locationManager.desiredAccuracy = kCLLocationAccuracyBest
            locationManager.distanceFilter = kCLDistanceFilterNone
        case .batterySaver:
            locationManager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
            locationManager.distanceFilter = 5.0
        }
    }

    func startLocationUpdates() {
        if authorizationStatus == .authorizedWhenInUse || authorizationStatus == .authorizedAlways {
            locationManager.startUpdatingLocation()
            locationManager.startUpdatingHeading()
        }
    }

    func startRecording(
        activityType: RecordingActivityType,
        resortId: String?,
        resortTitle: String?,
        powerMode: RecordingPowerMode,
        regionName: String? = nil,
        category: String? = nil
    ) {
        guard recordingState == .idle else { return }
        requestLocationPermission()
        if authorizationStatus == .authorizedWhenInUse {
            locationManager.requestAlwaysAuthorization()
        }
        applyPowerMode(powerMode)
        locationManager.allowsBackgroundLocationUpdates = true
        locationManager.showsBackgroundLocationIndicator = true
        locationManager.startUpdatingLocation()

        if CMAltimeter.isRelativeAltitudeAvailable() {
            altimeter.startRelativeAltitudeUpdates(to: .main) { [weak self] data, _ in
                if let rel = data?.relativeAltitude.doubleValue {
                    self?.lastBaroRelEleM = rel
                }
            }
        }

        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        let prefix = activityType == .ski ? "Ski" : "Hike"
        let title = resortTitle.map { "\(prefix) · \($0) · \(formatter.string(from: Date()))" }
            ?? "\(prefix) · \(formatter.string(from: Date()))"

        let resolvedCat = RecordCategory.normalize(category, resortId: resortId)
        let track = TrackRecord(
            id: UUID().uuidString,
            title: title,
            activityType: activityType.rawValue,
            resortId: resortId,
            startTimeMs: nowMs,
            endTimeMs: nil,
            isRecording: true,
            pointCount: 0,
            totalDistanceM: 0,
            skiDescentDistanceM: 0,
            skiVerticalDropM: 0,
            skiRunCount: 0,
            liftAscentM: 0,
            walkAscentM: 0,
            hikeAscentM: 0,
            hikeDescentM: 0,
            durationSec: 0,
            movingSec: 0,
            maxSpeedKmh: 0,
            avgSpeedKmh: 0,
            minEleM: nil,
            maxEleM: nil,
            demCorrected: false,
            source: "recorded",
            category: resolvedCat,
            regionName: regionName,
            locationLabel: resortTitle
        )

        activeTrack = track
        recordingState = .recording
        seqCounter = 0
        livePointCount = 0
        liveDistanceM = 0
        liveSpeedKmh = 0
        liveElapsedSec = 0
        lastRecordedLocation = nil
        pendingBreakFlag = false

        let db = self.database
        enqueueDbWrite {
            await db.upsertTrack(track)
        }

        recordingTimer?.invalidate()
        recordingTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.recordingState == .recording, let start = self.activeTrack?.startTimeMs else { return }
                self.liveElapsedSec = max(0, (Int64(Date().timeIntervalSince1970 * 1000) - start) / 1000)
            }
        }
    }

    func pauseRecording() {
        guard recordingState == .recording else { return }
        recordingState = .paused
        pendingBreakFlag = true
    }

    func resumeRecording() {
        guard recordingState == .paused else { return }
        recordingState = .recording
        pendingBreakFlag = true
    }

    func stopRecording(resorts: [ResortItem] = []) async -> TrackRecord? {
        guard var track = activeTrack else { return nil }
        recordingState = .idle
        recordingTimer?.invalidate()
        recordingTimer = nil
        altimeter.stopRelativeAltitudeUpdates()
        locationManager.allowsBackgroundLocationUpdates = false
        locationManager.showsBackgroundLocationIndicator = false

        track.endTimeMs = Int64(Date().timeIntervalSince1970 * 1000)
        track.isRecording = false
        activeTrack = nil
        livePointCount = 0
        liveDistanceM = 0
        liveSpeedKmh = 0
        liveElapsedSec = 0
        lastRecordedLocation = nil

        await pendingDbTask?.value
        let points = await database.fetchPoints(trackId: track.id)
        if (track.locationLabel == nil || track.locationLabel?.isEmpty == true
            || track.regionName == nil || track.regionName?.isEmpty == true),
           !points.isEmpty {
            let resolved = await RecordLocationResolver.resolveWithGeocoder(
                coords: points.map { ($0.lat, $0.lon) },
                resorts: resorts,
                categoryHint: track.resortId != nil ? track.category : nil,
                resortIdHint: track.resortId,
                regionNameHint: track.regionName,
                locationLabelHint: track.locationLabel
            )
            track.category = resolved.category
            track.resortId = resolved.resortId
            track.regionName = resolved.regionName
            track.locationLabel = resolved.locationLabel
            if let loc = resolved.locationLabel, !loc.isEmpty,
               (track.title.hasPrefix("Ski · ") || track.title.hasPrefix("Hike · ")) {
                let fmt = DateFormatter()
                fmt.dateFormat = "MM/dd HH:mm"
                let d = Date(timeIntervalSince1970: Double(track.startTimeMs) / 1000.0)
                track.title = "\(loc) · \(fmt.string(from: d))"
            }
        }
        let demGrid = track.resortId.flatMap { ResortDemGrid.load(resortId: $0, repository: packRepository) }
        let computed = TrackStatsCalculator.compute(track: track, points: points, demGrid: demGrid)

        await database.upsertTrack(computed.updatedTrack)
        await database.replaceSegments(trackId: track.id, segments: computed.segments)
        return computed.updatedTrack
    }

    // MARK: - CLLocationManagerDelegate

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            self.authorizationStatus = status
            if status == .authorizedWhenInUse || status == .authorizedAlways {
                self.locationManager.startUpdatingLocation()
                self.locationManager.startUpdatingHeading()
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        let heading = newHeading.trueHeading >= 0 ? newHeading.trueHeading : newHeading.magneticHeading
        guard heading >= 0 else { return }
        Task { @MainActor in
            self.lastHeadingDeg = heading
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let latest = locations.last else { return }
        Task { @MainActor in
            let ele = latest.verticalAccuracy >= 0 ? latest.altitude : nil
            let acc = latest.horizontalAccuracy >= 0 ? latest.horizontalAccuracy : nil
            self.userLocation = BridgeLocationPayload(
                lat: latest.coordinate.latitude,
                lon: latest.coordinate.longitude,
                ele: ele,
                heading: self.lastHeadingDeg,
                accuracy: acc
            )
            self.liveElevationM = ele
            if latest.speed >= 0 {
                self.liveSpeedKmh = latest.speed * 3.6
            }

            if self.recordingState == .recording, let track = self.activeTrack {
                var batch: [TrackPoint] = []
                for loc in locations {
                    if loc.horizontalAccuracy < 0 || loc.horizontalAccuracy > 65 { continue }
                    let tsMs = Int64(loc.timestamp.timeIntervalSince1970 * 1000)
                    let pt = TrackPoint(
                        id: 0,
                        trackId: track.id,
                        seq: self.seqCounter,
                        timestampMs: tsMs,
                        lat: loc.coordinate.latitude,
                        lon: loc.coordinate.longitude,
                        rawGpsEleM: loc.verticalAccuracy >= 0 ? loc.altitude : nil,
                        baroRelEleM: self.lastBaroRelEleM,
                        speedMps: loc.speed >= 0 ? loc.speed : nil,
                        accuracyM: loc.horizontalAccuracy,
                        isPauseResumeBreak: self.pendingBreakFlag
                    )
                    self.pendingBreakFlag = false
                    self.seqCounter += 1
                    self.livePointCount = self.seqCounter
                    if let prev = self.lastRecordedLocation, !pt.isPauseResumeBreak {
                        self.liveDistanceM += loc.distance(from: prev)
                    }
                    self.lastRecordedLocation = loc
                    batch.append(pt)
                }
                if !batch.isEmpty {
                    let db = self.database
                    self.enqueueDbWrite {
                        for pt in batch {
                            await db.insertPoint(pt)
                        }
                    }
                }
            }
        }
    }
}
