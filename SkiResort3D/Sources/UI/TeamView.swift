import SwiftUI

struct TeamView: View {
    @EnvironmentObject private var viewModel: MainViewModel
    @State private var roomNameInput = ""
    @State private var joinCodeInput = ""
    @State private var showQrScanner = false
    @State private var showQrShare = false
    @State private var showAddTeamSheet = false
    @State private var pendingQrScanFromSheet = false
    @State private var qrErrorMessage: String?

    var body: some View {
        let s = viewModel.strings
        let units = viewModel.settingsStore.settings.unitSystem
        let backend = viewModel.teamBackend

        NavigationStack {
            List {
                // Quick Safety & AR Tools
                Section(s.safetyToolsTitle) {
                    Button {
                        viewModel.showArPeakFinder = true
                    } label: {
                        Label(s.arTitle, systemImage: "camera.viewfinder")
                    }

                    Button {
                        viewModel.showWatchSheet = true
                    } label: {
                        HStack {
                            Label(s.watchTitle, systemImage: "timer")
                            Spacer()
                            if viewModel.watchSessionManager.isActive {
                                Text(s.watchActive)
                                    .font(.caption.weight(.semibold))
                                    .foregroundColor(.green)
                            }
                        }
                    }

                    Button(role: .destructive) {
                        viewModel.showSosSheet = true
                    } label: {
                        Label(s.sosTitle, systemImage: "sos.circle.fill")
                    }
                }

                // Team Live Sharing (Local Demo Mode)
                Section(s.teamTitle) {
                    if let room = backend.activeRoom {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(backend.joinedRooms, id: \.inviteCode) { squad in
                                    let isSelected = squad.inviteCode == room.inviteCode
                                    Button {
                                        viewModel.selectTeam(code: squad.inviteCode)
                                    } label: {
                                        Text(squad.name)
                                            .font(.caption.weight(isSelected ? .bold : .medium))
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 6)
                                            .background(isSelected ? Color.accentColor : Color.secondary.opacity(0.14))
                                            .foregroundColor(isSelected ? .white : .primary)
                                            .clipShape(Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }

                                Button {
                                    showAddTeamSheet = true
                                } label: {
                                    Label(s.teamAddOrJoin, systemImage: "plus")
                                        .font(.caption.weight(.semibold))
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .background(Color.accentColor.opacity(0.12))
                                        .foregroundColor(.accentColor)
                                        .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.vertical, 2)
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(room.name)
                                    .font(.headline)
                                Spacer()
                                Text(room.inviteCode)
                                    .font(.caption.weight(.bold).monospaced())
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Color.accentColor.opacity(0.15))
                                    .clipShape(Capsule())
                            }
                            HStack(spacing: 12) {
                                Button {
                                    showQrShare = true
                                } label: {
                                    Label(s.teamShowQr, systemImage: "qrcode")
                                }
                                .buttonStyle(.bordered)
                                Button {
                                    viewModel.launchTeamMultiReplay()
                                } label: {
                                    Label(s.teamMultiReplay, systemImage: "play.circle")
                                }
                                .buttonStyle(.bordered)
                                Spacer()
                                Button(s.teamLeave, role: .destructive) {
                                    viewModel.leaveTeam()
                                }
                            }
                            .font(.caption)
                        }

                        if viewModel.isFirebaseTeamConfigured {
                            HStack(spacing: 8) {
                                Text("Interval")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 6) {
                                        ForEach(FirebaseRestTeamClient.intervalOptionsSec, id: \.self) { sec in
                                            let isSelected = viewModel.settingsStore.settings.teamLocationIntervalSec == sec
                                            Button {
                                                viewModel.setTeamLocationInterval(sec: sec)
                                            } label: {
                                                Text("\(sec)s")
                                                    .font(.caption.weight(isSelected ? .bold : .medium))
                                                    .padding(.horizontal, 10)
                                                    .padding(.vertical, 5)
                                                    .background(isSelected ? Color.accentColor : Color.secondary.opacity(0.14))
                                                    .foregroundColor(isSelected ? .white : .primary)
                                                    .clipShape(Capsule())
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                }
                            }
                            if let syncErr = viewModel.firebaseSyncError {
                                Text(syncErr)
                                    .font(.caption)
                                    .foregroundColor(.orange)
                            }
                            HStack {
                                Circle()
                                    .fill(Color(hex: "#00B4D8"))
                                    .frame(width: 10, height: 10)
                                Text("Me")
                                    .font(.subheadline.weight(.medium))
                                Spacer()
                                Text(viewModel.locationManager.userLocation != nil ? "Live" : "—")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            TimelineView(.periodic(from: .now, by: 15)) { context in
                                let nowMs = Int64(context.date.timeIntervalSince1970 * 1000)
                                ForEach(viewModel.remoteFirebasePeers) { peer in
                                    let hasTimestamp = peer.updatedAtMs > 0
                                    let ageMs = hasTimestamp ? max(0, nowMs - peer.updatedAtMs) : 0
                                    let isLive = !hasTimestamp || ageMs < 90_000
                                    let statusText = !hasTimestamp ? "Live" : (ageMs < 90_000 ? "Live" : "\(max(1, ageMs / 60_000))m")
                                    HStack {
                                        Circle()
                                            .fill(Color(hex: peer.colorHex))
                                            .frame(width: 10, height: 10)
                                        Text(peer.displayName)
                                            .font(.subheadline.weight(.medium))
                                        Spacer()
                                        Text(statusText)
                                            .font(.caption)
                                            .foregroundColor(isLive ? .green : .secondary)
                                        if let myLoc = viewModel.locationManager.userLocation {
                                            let d = GeoUtils.haversineDistanceMeters(lat1: myLoc.lat, lon1: myLoc.lon, lat2: peer.lat, lon2: peer.lon)
                                            Text(UnitFormatter.formatDistance(d, units: units))
                                                .font(.caption.monospacedDigit())
                                                .foregroundColor(.secondary)
                                        }
                                    }
                                }
                            }
                        } else {
                            ForEach(backend.members) { member in
                                HStack {
                                    Circle()
                                        .fill(Color(hex: member.color))
                                        .frame(width: 10, height: 10)
                                    Text(member.name)
                                        .font(.subheadline.weight(.medium))
                                    if member.isLeader {
                                        Text("★")
                                            .font(.caption)
                                            .foregroundColor(.orange)
                                    }
                                    Spacer()
                                    if let myLoc = viewModel.locationManager.userLocation, member.id != "ios-me" {
                                        let d = GeoUtils.haversineDistanceMeters(lat1: myLoc.lat, lon1: myLoc.lon, lat2: member.lat, lon2: member.lon)
                                        Text(UnitFormatter.formatDistance(d, units: units))
                                            .font(.caption.monospacedDigit())
                                            .foregroundColor(.secondary)
                                    }
                                }
                            }
                        }
                    } else {
                        TextField(s.teamRoomNamePlaceholder, text: $roomNameInput)
                        Button {
                            viewModel.createTeam(name: roomNameInput)
                            roomNameInput = ""
                        } label: {
                            Label(s.teamCreate, systemImage: "person.badge.plus")
                        }
                        .buttonStyle(.borderedProminent)

                        if let syncErr = viewModel.firebaseSyncError {
                            Text(syncErr)
                                .font(.caption)
                                .foregroundColor(.orange)
                        }

                        if let qrErr = qrErrorMessage {
                            Text(qrErr)
                                .font(.caption)
                                .foregroundColor(.orange)
                        }

                        HStack(spacing: 8) {
                            TextField(s.teamJoinCodePlaceholder, text: $joinCodeInput)
                                .textFieldStyle(.roundedBorder)
                                .textInputAutocapitalization(.characters)
                            Button(s.teamJoin) {
                                viewModel.joinTeam(code: joinCodeInput)
                                if viewModel.teamBackend.activeRoom != nil {
                                    joinCodeInput = ""
                                }
                            }
                            .buttonStyle(.bordered)
                            .disabled(joinCodeInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            Button {
                                showQrScanner = true
                            } label: {
                                Image(systemName: "qrcode.viewfinder")
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                }

                // Offline BLE Safety Rope
                Section {
                    BleSafetyRopeCard(
                        manager: viewModel.bleSafetyRope,
                        units: units,
                        strings: s,
                        defaultCode: backend.activeRoom?.inviteCode
                    )
                }
            }
            .navigationTitle(s.tabTeam)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        viewModel.showSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                }
            }
            .sheet(isPresented: $showQrScanner) {
                QrScannerSheet { scanned in
                    if let code = TeamQrHelper.parseJoinCode(from: scanned) {
                        qrErrorMessage = nil
                        viewModel.joinTeam(code: code)
                    } else {
                        qrErrorMessage = "Invalid team invite QR code"
                    }
                }
            }
            .sheet(isPresented: $showQrShare) {
                if let code = backend.activeRoom?.inviteCode {
                    QrShareSheet(code: code, title: s.teamShowQr, closeLabel: s.close)
                }
            }
            .sheet(
                isPresented: $showAddTeamSheet,
                onDismiss: {
                    if pendingQrScanFromSheet {
                        pendingQrScanFromSheet = false
                        showQrScanner = true
                    }
                }
            ) {
                AddOrJoinTeamSheet(
                    strings: s,
                    onCreate: { name in
                        viewModel.createTeam(name: name)
                        showAddTeamSheet = false
                    },
                    onJoin: { code in
                        viewModel.joinTeam(code: code)
                        showAddTeamSheet = false
                    },
                    onScanQr: {
                        pendingQrScanFromSheet = true
                        showAddTeamSheet = false
                    }
                )
            }
        }
    }
}

private struct AddOrJoinTeamSheet: View {
    let strings: AppStrings
    let onCreate: (String) -> Void
    let onJoin: (String) -> Void
    let onScanQr: () -> Void
    @State private var roomName = ""
    @State private var joinCode = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section(strings.teamCreate) {
                    TextField(strings.teamRoomNamePlaceholder, text: $roomName)
                    Button {
                        onCreate(roomName)
                    } label: {
                        Label(strings.teamCreate, systemImage: "person.badge.plus")
                    }
                    .buttonStyle(.borderedProminent)
                }
                Section(strings.teamJoin) {
                    HStack(spacing: 8) {
                        TextField(strings.teamJoinCodePlaceholder, text: $joinCode)
                            .textFieldStyle(.roundedBorder)
                            .textInputAutocapitalization(.characters)
                        Button(strings.teamJoin) {
                            onJoin(joinCode)
                        }
                        .buttonStyle(.bordered)
                        .disabled(joinCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        Button {
                            onScanQr()
                        } label: {
                            Image(systemName: "qrcode.viewfinder")
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }
            .navigationTitle(strings.teamAddOrJoin)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(strings.close) { dismiss() }
                }
            }
        }
        .presentationDetents([.medium])
    }
}

private struct QrShareSheet: View {
    let code: String
    let title: String
    let closeLabel: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let joinURL = TeamQrHelper.joinURL(for: code)
        NavigationStack {
            VStack(spacing: 16) {
                if let img = TeamQrHelper.generateQrImage(for: joinURL) {
                    Image(uiImage: img)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 220, height: 220)
                        .padding()
                        .background(Color.white)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                Text(code)
                    .font(.title2.weight(.bold).monospaced())
                Text(joinURL)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(closeLabel) { dismiss() }
                }
            }
        }
        .presentationDetents([.medium])
    }
}

private extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r = Double((int >> 16) & 0xFF) / 255.0
        let g = Double((int >> 8) & 0xFF) / 255.0
        let b = Double(int & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b)
    }
}
