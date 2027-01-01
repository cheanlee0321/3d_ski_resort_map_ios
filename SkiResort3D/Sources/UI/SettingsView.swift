import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var viewModel: MainViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let s = viewModel.strings

        NavigationStack {
            Form {
                Section(s.language) {
                    Picker(
                        s.language,
                        selection: Binding(
                            get: { viewModel.settingsStore.settings.language },
                            set: { viewModel.settingsStore.settings.language = $0 }
                        )
                    ) {
                        ForEach(AppLanguage.allCases) { lang in
                            Text(lang.displayName).tag(lang)
                        }
                    }
                }

                Section(s.units) {
                    Picker(
                        s.units,
                        selection: Binding(
                            get: { viewModel.settingsStore.settings.unitSystem },
                            set: { viewModel.settingsStore.settings.unitSystem = $0 }
                        )
                    ) {
                        Text(s.metric).tag(UnitSystem.metric)
                        Text(s.imperial).tag(UnitSystem.imperial)
                    }
                }

                Section(s.powerMode) {
                    Picker(
                        s.powerMode,
                        selection: Binding(
                            get: { viewModel.settingsStore.settings.powerMode },
                            set: { viewModel.settingsStore.settings.powerMode = $0 }
                        )
                    ) {
                        Text(s.powerStandard).tag(RecordingPowerMode.standard)
                        Text(s.powerSaver).tag(RecordingPowerMode.batterySaver)
                    }
                }

                Section("Firebase RTDB (Cross-Platform Team)") {
                    TextField(
                        "https://<project>.firebaseio.com",
                        text: Binding(
                            get: { viewModel.settingsStore.settings.firebaseDatabaseURL },
                            set: { viewModel.settingsStore.settings.firebaseDatabaseURL = $0 }
                        )
                    )
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)

                    SecureField(
                        "Auth Token (optional)",
                        text: Binding(
                            get: { viewModel.settingsStore.settings.firebaseAuthToken },
                            set: { viewModel.settingsStore.settings.firebaseAuthToken = $0 }
                        )
                    )
                }

                Section(s.offlineStorage) {
                    LabeledContent(s.offlineStorage, value: viewModel.totalOfflineStorageText())
                    LabeledContent("Packs", value: "\(viewModel.catalog.bundledPacks) / \(viewModel.catalog.totalResorts)")
                }

                Section(s.appVersion) {
                    LabeledContent(
                        s.appVersion,
                        value: "v\(AppUpdateManager.currentVersionName) (build \(AppUpdateManager.currentBuildNumber))"
                    )
                    Button {
                        Task { await viewModel.checkForAppUpdate(auto: false) }
                    } label: {
                        Text(s.checkUpdate)
                    }
                    if let msg = viewModel.updateStatusMessage {
                        Text(msg)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
            }
            .navigationTitle(s.settings)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(s.close) { dismiss() }
                }
            }
        }
    }
}
