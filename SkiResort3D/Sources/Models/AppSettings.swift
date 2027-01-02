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
    static var bundledDefaultFirebaseDatabaseURL: String {
        let raw = Bundle.main.object(forInfoDictionaryKey: "DEFAULT_FIREBASE_RTDB_URL") as? String ?? ""
        return raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var language: AppLanguage = .system
    var unitSystem: UnitSystem = .metric
    var defaultActivityType: RecordingActivityType = .ski
    var powerMode: RecordingPowerMode = .standard
    var lastUpdateCheckAtMs: Int64 = 0
    var skippedUpdateBuildNumber: Int = 0
    var firebaseDatabaseURL: String = ""
    var firebaseAuthToken: String = ""
    var teamLocationIntervalSec: Int = FirebaseRestTeamClient.defaultIntervalSec

    init(
        language: AppLanguage = .system,
        unitSystem: UnitSystem = .metric,
        defaultActivityType: RecordingActivityType = .ski,
        powerMode: RecordingPowerMode = .standard,
        lastUpdateCheckAtMs: Int64 = 0,
        skippedUpdateBuildNumber: Int = 0,
        firebaseDatabaseURL: String = "",
        firebaseAuthToken: String = "",
        teamLocationIntervalSec: Int = FirebaseRestTeamClient.defaultIntervalSec
    ) {
        self.language = language
        self.unitSystem = unitSystem
        self.defaultActivityType = defaultActivityType
        self.powerMode = powerMode
        self.lastUpdateCheckAtMs = lastUpdateCheckAtMs
        self.skippedUpdateBuildNumber = skippedUpdateBuildNumber
        self.firebaseDatabaseURL = firebaseDatabaseURL
        self.firebaseAuthToken = firebaseAuthToken
        self.teamLocationIntervalSec = FirebaseRestTeamClient.sanitizeIntervalSec(teamLocationIntervalSec)
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.language = try c.decodeIfPresent(AppLanguage.self, forKey: .language) ?? .system
        self.unitSystem = try c.decodeIfPresent(UnitSystem.self, forKey: .unitSystem) ?? .metric
        self.defaultActivityType = try c.decodeIfPresent(RecordingActivityType.self, forKey: .defaultActivityType) ?? .ski
        self.powerMode = try c.decodeIfPresent(RecordingPowerMode.self, forKey: .powerMode) ?? .standard
        self.lastUpdateCheckAtMs = try c.decodeIfPresent(Int64.self, forKey: .lastUpdateCheckAtMs) ?? 0
        self.skippedUpdateBuildNumber = try c.decodeIfPresent(Int.self, forKey: .skippedUpdateBuildNumber) ?? 0
        self.firebaseDatabaseURL = try c.decodeIfPresent(String.self, forKey: .firebaseDatabaseURL) ?? ""
        self.firebaseAuthToken = try c.decodeIfPresent(String.self, forKey: .firebaseAuthToken) ?? ""
        let rawInterval = try c.decodeIfPresent(Int.self, forKey: .teamLocationIntervalSec) ?? FirebaseRestTeamClient.defaultIntervalSec
        self.teamLocationIntervalSec = FirebaseRestTeamClient.sanitizeIntervalSec(rawInterval)
    }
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
        var loaded: AppSettings
        if let data = defaults.data(forKey: key),
           let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) {
            loaded = decoded
        } else {
            loaded = AppSettings()
        }
        if loaded.firebaseDatabaseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           !AppSettings.bundledDefaultFirebaseDatabaseURL.isEmpty {
            loaded.firebaseDatabaseURL = AppSettings.bundledDefaultFirebaseDatabaseURL
        }
        self.settings = loaded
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
