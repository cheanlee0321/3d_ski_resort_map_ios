import SwiftUI
import UniformTypeIdentifiers

struct RecordsView: View {
    @EnvironmentObject private var viewModel: MainViewModel
    @State private var selectedActivity: RecordingActivityType = .ski
    @State private var selectedTrack: TrackRecord?
    @State private var showFileImporter = false

    var body: some View {
        let s = viewModel.strings
        let units = viewModel.settingsStore.settings.unitSystem
        let loc = viewModel.locationManager

        NavigationStack {
            List {
                Section {
                    if loc.recordingState == .idle {
                        Picker("", selection: $selectedActivity) {
                            Text(s.skiMode).tag(RecordingActivityType.ski)
                            Text(s.hikeMode).tag(RecordingActivityType.hike)
                        }
                        .pickerStyle(.segmented)

                        Button {
                            viewModel.startRecording(activityType: selectedActivity)
                        } label: {
                            Label(s.startRecording, systemImage: "record.circle.fill")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.red)

                        Button {
                            showFileImporter = true
                        } label: {
                            Label(s.importTrackFile, systemImage: "square.and.arrow.down")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                    } else {
                        VStack(spacing: 12) {
                            HStack {
                                Circle()
                                    .fill(loc.recordingState == .recording ? Color.red : Color.orange)
                                    .frame(width: 10, height: 10)
                                Text(loc.recordingState == .recording ? s.recordingActive : s.recordingPaused)
                                    .font(.headline)
                                Spacer()
                                Text(UnitFormatter.formatDuration(loc.liveElapsedSec))
                                    .font(.headline.monospacedDigit())
                            }

                            HStack {
                                StatMiniCell(label: s.distance, value: UnitFormatter.formatDistance(loc.liveDistanceM, units: units))
                                Spacer()
                                StatMiniCell(label: s.maxSpeed, value: UnitFormatter.formatSpeed(loc.liveSpeedKmh, units: units))
                                Spacer()
                                StatMiniCell(
                                    label: s.elevationRange,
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
                                        loc.recordingState == .recording ? s.pauseRecording : s.resumeRecording,
                                        systemImage: loc.recordingState == .recording ? "pause.fill" : "play.fill"
                                    )
                                    .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.bordered)

                                Button(role: .destructive) {
                                    Task { await viewModel.stopRecording() }
                                } label: {
                                    Label(s.stopRecording, systemImage: "stop.fill")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.borderedProminent)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }

                if !viewModel.savedRoutes.isEmpty {
                    Section(s.savedRoutes) {
                        ForEach(viewModel.savedRoutes) { route in
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(route.title)
                                        .font(.subheadline.weight(.semibold))
                                    HStack(spacing: 10) {
                                        Text(UnitFormatter.formatDistance(route.totalDistance3dM, units: units))
                                        Text(UnitFormatter.formatDuration(route.estimatedDurationSec))
                                    }
                                    .font(.caption.monospacedDigit())
                                    .foregroundColor(.secondary)
                                }
                                Spacer()
                                Button(s.startNavigation) {
                                    viewModel.startNavigation(route: route)
                                }
                                .font(.caption.weight(.semibold))
                                .buttonStyle(.bordered)
                            }
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    Task { await viewModel.deleteRoute(id: route.id) }
                                } label: {
                                    Label(s.deleteTrack, systemImage: "trash")
                                }
                            }
                        }
                    }
                }

                Section(s.savedTracks) {
                    if viewModel.savedTracks.isEmpty {
                        Text(s.noTracks)
                            .foregroundColor(.secondary)
                    } else {
                        ForEach(viewModel.savedTracks) { track in
                            Button {
                                selectedTrack = track
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Image(systemName: track.activityType == "hike" ? "figure.hiking" : "figure.snowboarding")
                                            .foregroundColor(.accentColor)
                                        Text(track.title)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundColor(.primary)
                                            .lineLimit(1)
                                    }
                                    HStack(spacing: 12) {
                                        Text(UnitFormatter.formatDistance(track.totalDistanceM, units: units))
                                        Text(UnitFormatter.formatDuration(track.durationSec))
                                        if track.activityType == "ski" {
                                            Text("\(track.skiRunCount) \(s.runs)")
                                        } else {
                                            Text("+\(UnitFormatter.formatElevation(track.hikeAscentM, units: units))")
                                        }
                                    }
                                    .font(.caption.monospacedDigit())
                                    .foregroundColor(.secondary)
                                }
                            }
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    Task { await viewModel.deleteTrack(id: track.id) }
                                } label: {
                                    Label(s.deleteTrack, systemImage: "trash")
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle(s.tabRecords)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        viewModel.showSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                }
            }
            .sheet(item: $selectedTrack) { track in
                TrackDetailSheet(track: track)
                    .environmentObject(viewModel)
            }
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: [.xml, .data],
                allowsMultipleSelection: false
            ) { result in
                if case .success(let urls) = result, let first = urls.first {
                    viewModel.importTrackFile(url: first)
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

struct TrackDetailSheet: View {
    @EnvironmentObject private var viewModel: MainViewModel
    @Environment(\.dismiss) private var dismiss
    let track: TrackRecord

    @State private var points: [TrackPoint] = []
    @State private var segments: [TrackSegment] = []
    @State private var exportedGpxURL: URL?

    var body: some View {
        let s = viewModel.strings
        let units = viewModel.settingsStore.settings.unitSystem

        NavigationStack {
            List {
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
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(s.close) { dismiss() }
                }
            }
            .task {
                segments = await viewModel.fetchTrackSegments(trackId: track.id)
                points = await viewModel.fetchTrackPoints(trackId: track.id)
                exportedGpxURL = try? GpxSerializer.writeTemporaryFile(track: track, points: points)
            }
        }
    }
}
