import SwiftUI
import UIKit

struct SosSheet: View {
    @EnvironmentObject private var viewModel: MainViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false
    @State private var batteryPercent: Int?
    @State private var previousBatteryMonitoring = false

    private static let smsBodyAllowed: CharacterSet = {
        var cs = CharacterSet.urlQueryAllowed
        cs.remove(charactersIn: "&+=")
        return cs
    }()

    var body: some View {
        let s = viewModel.strings
        let lang = viewModel.settingsStore.settings.language.resolvedCode
        let loc = viewModel.locationManager.userLocation
        let resort = viewModel.activeResortSession?.resort
        let msg = SosMessageBuilder.buildSosMessage(
            resortName: resort?.localizedName(for: lang),
            lat: loc?.lat,
            lon: loc?.lon,
            elevationM: loc?.ele,
            accuracyM: loc?.accuracy,
            batteryPct: batteryPercent,
            timestampMs: Int64(Date().timeIntervalSince1970 * 1000),
            localeCode: lang
        )
        let contacts = ResortEmergencyDirectory.contacts(for: resort?.id)

        NavigationStack {
            List {
                Section(s.sosPreview) {
                    Text(msg)
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .padding(.vertical, 4)

                    HStack {
                        Button {
                            UIPasteboard.general.string = msg
                            copied = true
                        } label: {
                            Label(copied ? s.copied : s.copyMessage, systemImage: copied ? "checkmark" : "doc.on.doc")
                        }
                        Spacer()
                        ShareLink(item: msg) {
                            Label(s.share, systemImage: "square.and.arrow.up")
                        }
                    }

                    if let encoded = msg.addingPercentEncoding(withAllowedCharacters: Self.smsBodyAllowed),
                       let smsURL = URL(string: "sms:&body=\(encoded)") {
                        Link(destination: smsURL) {
                            Label(s.sendSms, systemImage: "message.fill")
                        }
                    }
                }

                Section(s.emergencyContacts) {
                    ForEach(contacts) { contact in
                        if let telURL = URL(string: "tel:\(contact.phone)") {
                            Link(destination: telURL) {
                                HStack {
                                    Image(systemName: "phone.fill")
                                        .foregroundColor(.red)
                                    Text(contact.localizedLabel(for: lang))
                                        .foregroundColor(.primary)
                                    Spacer()
                                    Text(contact.phone)
                                        .font(.caption.monospacedDigit())
                                        .foregroundColor(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle(s.sosTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(s.close) { dismiss() }
                }
            }
            .onAppear {
                previousBatteryMonitoring = UIDevice.current.isBatteryMonitoringEnabled
                UIDevice.current.isBatteryMonitoringEnabled = true
                let level = UIDevice.current.batteryLevel
                batteryPercent = level >= 0 ? Int(level * 100) : nil
            }
            .onDisappear {
                UIDevice.current.isBatteryMonitoringEnabled = previousBatteryMonitoring
            }
        }
    }
}
