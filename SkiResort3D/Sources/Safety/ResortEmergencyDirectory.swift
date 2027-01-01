import Foundation

struct EmergencyContact: Identifiable, Equatable {
    let id: String
    let labelZh: String
    let labelJa: String
    let labelEn: String
    let phone: String

    func localizedLabel(for localeCode: String) -> String {
        switch localeCode {
        case "ja": return labelJa
        case "en": return labelEn
        default: return labelZh
        }
    }
}

enum ResortEmergencyDirectory {
    static let standardJapanContacts: [EmergencyContact] = [
        EmergencyContact(
            id: "jp-police",
            labelZh: "日本警察 / 山難救助 (110)",
            labelJa: "警察・山岳救助 (110)",
            labelEn: "Japan Police / Mountain Rescue (110)",
            phone: "110"
        ),
        EmergencyContact(
            id: "jp-fire",
            labelZh: "消防 / 救護車 (119)",
            labelJa: "消防・救急 (119)",
            labelEn: "Fire / Ambulance (119)",
            phone: "119"
        ),
    ]

    private static let resortPatrols: [String: EmergencyContact] = [
        "niseko-united": EmergencyContact(
            id: "patrol-niseko",
            labelZh: "二世谷雪場巡邏隊",
            labelJa: "ニセコパトロール",
            labelEn: "Niseko Ski Patrol",
            phone: "0136220109"
        ),
        "hakuba-happo-one": EmergencyContact(
            id: "patrol-happo",
            labelZh: "白馬八方尾根巡邏隊",
            labelJa: "八方尾根パトロール",
            labelEn: "Hakuba Happo-one Patrol",
            phone: "0261722715"
        ),
        "noazawa-onsen": EmergencyContact(
            id: "patrol-nozawa",
            labelZh: "野澤溫泉巡邏隊",
            labelJa: "野沢温泉パトロール",
            labelEn: "Nozawa Onsen Patrol",
            phone: "0269853166"
        ),
        "nozawa-onsen": EmergencyContact(
            id: "patrol-nozawa",
            labelZh: "野澤溫泉巡邏隊",
            labelJa: "野沢温泉パトロール",
            labelEn: "Nozawa Onsen Patrol",
            phone: "0269853166"
        ),
    ]

    static func contacts(for resortId: String?) -> [EmergencyContact] {
        var list = standardJapanContacts
        if let resortId, let patrol = resortPatrols[resortId] {
            list.insert(patrol, at: 0)
        }
        return list
    }
}
