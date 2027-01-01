import Foundation
import Combine

enum RecordingActivityType: String, CaseIterable, Codable, Identifiable {
    case ski
    case hike

    var id: String { rawValue }
}

enum RecordingPowerMode: String, CaseIterable, Codable, Identifiable {
    case standard
    case batterySaver

    var id: String { rawValue }
}

struct AppSettings: Codable, Equatable {
    var language: AppLanguage = .system
    var unitSystem: UnitSystem = .metric
    var defaultActivityType: RecordingActivityType = .ski
    var powerMode: RecordingPowerMode = .standard
    var lastUpdateCheckAtMs: Int64 = 0
    var skippedUpdateBuildNumber: Int = 0
    var firebaseDatabaseURL: String = ""
    var firebaseAuthToken: String = ""
}

@MainActor
final class SettingsStore: ObservableObject {
    @Published var settings: AppSettings {
        didSet { save() }
    }

    private let defaults: UserDefaults
    private let key = "skiresort3d.ios.settings.v1"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: key),
           let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) {
            self.settings = decoded
        } else {
            self.settings = AppSettings()
        }
    }

    var strings: AppStrings {
        AppStrings(language: settings.language)
    }

    private func save() {
        if let data = try? JSONEncoder().encode(settings) {
            defaults.set(data, forKey: key)
        }
    }
}
