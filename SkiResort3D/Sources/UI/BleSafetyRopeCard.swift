import SwiftUI

struct BleSafetyRopeCard: View {
    @ObservedObject var manager: BleSafetyRopeManager
    let units: UnitSystem
    let strings: AppStrings
    var defaultCode: String? = nil
    @State private var codeInput = "SNOW01"

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(strings.bleTitle, systemImage: "wave.3.right.circle.fill")
                    .font(.subheadline.weight(.bold))
                Spacer()
                Text(manager.bluetoothStateText)
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }

            if !manager.isActive {
                HStack(spacing: 8) {
                    TextField(strings.bleCodePlaceholder, text: $codeInput)
                        .textFieldStyle(.roundedBorder)
                        .textInputAutocapitalization(.characters)
                    Button(strings.bleStart) {
                        manager.start(ropeCode: codeInput)
                    }
                    .buttonStyle(.borderedProminent)
                }
            } else {
                HStack {
                    Text("\(strings.bleCodeLabel): \(manager.ropeCode)")
                        .font(.caption.weight(.semibold))
                    Spacer()
                    Button(strings.bleStop, role: .destructive) {
                        manager.stop()
                    }
                    .font(.caption)
                }

                HStack(spacing: 8) {
                    Toggle(strings.bleWait, isOn: $manager.waitForMe)
                        .toggleStyle(.button)
                        .font(.caption)
                    Toggle("SOS", isOn: $manager.sosAlert)
                        .toggleStyle(.button)
                        .tint(.red)
                        .font(.caption)
                }

                if manager.peers.isEmpty {
                    Text(strings.bleNoPeers)
                        .font(.caption)
                        .foregroundColor(.secondary)
                } else {
                    ForEach(manager.peers) { peer in
                        HStack {
                            Text("#\(peer.memberSlot)")
                                .font(.caption.weight(.bold))
                            if peer.packet.sosAlert {
                                Text("SOS")
                                    .font(.caption2.weight(.bold))
                                    .foregroundColor(.red)
                            } else if peer.packet.waitForMe {
                                Text(strings.bleWait)
                                    .font(.caption2)
                                    .foregroundColor(.orange)
                            }
                            Spacer()
                            if let d = peer.distanceM {
                                Text(UnitFormatter.formatDistance(d, units: units))
                                    .font(.caption.monospacedDigit())
                            } else {
                                Text("\(peer.rssi) dBm")
                                    .font(.caption.monospacedDigit())
                            }
                            Text(peer.proximity.rawValue.uppercased())
                                .font(.caption2.weight(.semibold))
                                .foregroundColor(peer.proximity == .near ? .green : (peer.proximity == .lost ? .red : .orange))
                        }
                    }
                }
            }
        }
        .padding(.vertical, 4)
        .onAppear {
            if !manager.isActive, let code = defaultCode, !code.isEmpty {
                codeInput = code
            }
        }
        .onChange(of: defaultCode) { newCode in
            if !manager.isActive, let code = newCode, !code.isEmpty {
                codeInput = code
            }
        }
    }
}
