import Foundation

enum ArPeakRepository {
    static let iconicJapanPeaks: [ArPeak] = [
        ArPeak(id: "mt-yotei", nameZh: "羊蹄山", nameJa: "羊蹄山", nameEn: "Mt. Yotei", lat: 42.8267, lon: 140.8114, elevationM: 1898),
        ArPeak(id: "mt-asahidake", nameZh: "大雪山旭岳", nameJa: "旭岳", nameEn: "Mt. Asahidake", lat: 43.6636, lon: 142.8542, elevationM: 2291),
        ArPeak(id: "mt-iwaki", nameZh: "岩木山", nameJa: "岩木山", nameEn: "Mt. Iwaki", lat: 40.6558, lon: 140.3028, elevationM: 1625),
        ArPeak(id: "mt-hakkoda", nameZh: "八甲田山", nameJa: "八甲田山", nameEn: "Mt. Hakkoda", lat: 40.6589, lon: 140.8772, elevationM: 1585),
        ArPeak(id: "mt-iwate", nameZh: "岩手山", nameJa: "岩手山", nameEn: "Mt. Iwate", lat: 39.8528, lon: 141.0008, elevationM: 2038),
        ArPeak(id: "mt-zao", nameZh: "藏王山", nameJa: "蔵王山", nameEn: "Mt. Zao", lat: 38.1436, lon: 140.4397, elevationM: 1841),
        ArPeak(id: "mt-bandai", nameZh: "磐梯山", nameJa: "磐梯山", nameEn: "Mt. Bandai", lat: 37.6008, lon: 140.0722, elevationM: 1816),
        ArPeak(id: "mt-myoko", nameZh: "妙高山", nameJa: "妙高山", nameEn: "Mt. Myoko", lat: 36.8914, lon: 138.1136, elevationM: 2454),
        ArPeak(id: "mt-hakuba", nameZh: "白馬岳", nameJa: "白馬岳", nameEn: "Mt. Shirouma", lat: 36.7586, lon: 137.7586, elevationM: 2932),
        ArPeak(id: "mt-goryu", nameZh: "五龍岳", nameJa: "五竜岳", nameEn: "Mt. Goryu", lat: 36.6583, lon: 137.7528, elevationM: 2814),
        ArPeak(id: "mt-fuji", nameZh: "富士山", nameJa: "富士山", nameEn: "Mt. Fuji", lat: 35.3606, lon: 138.7274, elevationM: 3776),
    ]

    static func peaks(from catalog: IOSResortCatalog) -> [ArPeak] {
        var result = iconicJapanPeaks
        for resort in catalog.resorts {
            result.append(
                ArPeak(
                    id: "resort-\(resort.id)",
                    nameZh: resort.nameZh,
                    nameJa: resort.nameJa,
                    nameEn: resort.nameEn,
                    lat: resort.lat,
                    lon: resort.lon,
                    elevationM: resort.topEle,
                    source: "pack"
                )
            )
        }
        return result
    }
}
