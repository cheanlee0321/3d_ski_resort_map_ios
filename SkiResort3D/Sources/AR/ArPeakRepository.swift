import Foundation

enum ArPeakRepository {
    static let iconicJapanPeaks: [ArPeak] = [
        // Hokkaido
        ArPeak(id: "mt-rishiri", nameZh: "利尻山", nameJa: "利尻山", nameEn: "Mt. Rishiri", lat: 45.1822, lon: 141.2422, elevationM: 1721),
        ArPeak(id: "mt-asahidake", nameZh: "大雪山旭岳", nameJa: "旭岳", nameEn: "Mt. Asahidake", lat: 43.6636, lon: 142.8542, elevationM: 2291),
        ArPeak(id: "mt-kurodake", nameZh: "黑岳", nameJa: "黒岳", nameEn: "Mt. Kurodake", lat: 43.6975, lon: 142.9203, elevationM: 1984),
        ArPeak(id: "mt-tokachi", nameZh: "十勝岳", nameJa: "十勝岳", nameEn: "Mt. Tokachi", lat: 43.4178, lon: 142.6861, elevationM: 2077),
        ArPeak(id: "mt-yotei", nameZh: "羊蹄山", nameJa: "羊蹄山", nameEn: "Mt. Yotei", lat: 42.8267, lon: 140.8114, elevationM: 1898),
        // Tohoku
        ArPeak(id: "mt-iwaki", nameZh: "岩木山", nameJa: "岩木山", nameEn: "Mt. Iwaki", lat: 40.6558, lon: 140.3028, elevationM: 1625),
        ArPeak(id: "mt-hakkoda", nameZh: "八甲田山", nameJa: "八甲田山", nameEn: "Mt. Hakkoda", lat: 40.6589, lon: 140.8772, elevationM: 1585),
        ArPeak(id: "mt-hachimantai", nameZh: "八幡平", nameJa: "八幡平", nameEn: "Mt. Hachimantai", lat: 39.9578, lon: 140.8542, elevationM: 1613),
        ArPeak(id: "mt-iwate", nameZh: "岩手山", nameJa: "岩手山", nameEn: "Mt. Iwate", lat: 39.8528, lon: 141.0008, elevationM: 2038),
        ArPeak(id: "mt-akita-koma", nameZh: "秋田駒岳", nameJa: "秋田駒ヶ岳", nameEn: "Mt. Akita-Komagatake", lat: 39.7611, lon: 140.7997, elevationM: 1637),
        ArPeak(id: "mt-chokai", nameZh: "鳥海山", nameJa: "鳥海山", nameEn: "Mt. Chokai", lat: 39.0992, lon: 140.0511, elevationM: 2236),
        ArPeak(id: "mt-gassan", nameZh: "月山", nameJa: "月山", nameEn: "Mt. Gassan", lat: 38.5486, lon: 140.0267, elevationM: 1984),
        ArPeak(id: "mt-zao", nameZh: "藏王山", nameJa: "蔵王山", nameEn: "Mt. Zao", lat: 38.1436, lon: 140.4397, elevationM: 1841),
        ArPeak(id: "mt-bandai", nameZh: "磐梯山", nameJa: "磐梯山", nameEn: "Mt. Bandai", lat: 37.6008, lon: 140.0722, elevationM: 1816),
        // Kanto / Joshinetsu
        ArPeak(id: "mt-tanigawa", nameZh: "谷川岳", nameJa: "谷川岳", nameEn: "Mt. Tanigawa", lat: 36.8372, lon: 138.9300, elevationM: 1977),
        ArPeak(id: "mt-naeba", nameZh: "苗場山", nameJa: "苗場山", nameEn: "Mt. Naeba", lat: 36.8458, lon: 138.6903, elevationM: 2145),
        ArPeak(id: "mt-myoko", nameZh: "妙高山", nameJa: "妙高山", nameEn: "Mt. Myoko", lat: 36.8914, lon: 138.1136, elevationM: 2454),
        ArPeak(id: "mt-hiuchiyama", nameZh: "火打山", nameJa: "火打山", nameEn: "Mt. Hiuchiyama", lat: 36.9242, lon: 138.0672, elevationM: 2462),
        ArPeak(id: "mt-asama", nameZh: "淺間山", nameJa: "浅間山", nameEn: "Mt. Asama", lat: 36.4064, lon: 138.5231, elevationM: 2568),
        // Northern / Central / Southern Alps & Fuji
        ArPeak(id: "mt-hakuba", nameZh: "白馬岳", nameJa: "白馬岳", nameEn: "Mt. Shirouma", lat: 36.7586, lon: 137.7586, elevationM: 2932),
        ArPeak(id: "mt-karamatsu", nameZh: "唐松岳", nameJa: "唐松岳", nameEn: "Mt. Karamatsu", lat: 36.6872, lon: 137.7547, elevationM: 2696),
        ArPeak(id: "mt-goryu", nameZh: "五龍岳", nameJa: "五竜岳", nameEn: "Mt. Goryu", lat: 36.6583, lon: 137.7528, elevationM: 2814),
        ArPeak(id: "mt-kashimayari", nameZh: "鹿島槍岳", nameJa: "鹿島槍ヶ岳", nameEn: "Mt. Kashimayari", lat: 36.6247, lon: 137.7472, elevationM: 2889),
        ArPeak(id: "mt-tsurugi", nameZh: "劍岳", nameJa: "剱岳", nameEn: "Mt. Tsurugi", lat: 36.6233, lon: 137.6175, elevationM: 2999),
        ArPeak(id: "mt-tateyama", nameZh: "立山（大汝山）", nameJa: "立山（大汝山）", nameEn: "Mt. Tateyama", lat: 36.5758, lon: 137.6194, elevationM: 3015),
        ArPeak(id: "mt-yarigatake", nameZh: "槍岳", nameJa: "槍ヶ岳", nameEn: "Mt. Yarigatake", lat: 36.3419, lon: 137.6475, elevationM: 3180),
        ArPeak(id: "mt-okuhotaka", nameZh: "奧穗高岳", nameJa: "奥穂高岳", nameEn: "Mt. Okuhotaka", lat: 36.2892, lon: 137.6481, elevationM: 3190),
        ArPeak(id: "mt-norikura", nameZh: "乘鞍岳（劍峰）", nameJa: "乗鞍岳（剣ヶ峰）", nameEn: "Mt. Norikura", lat: 36.1064, lon: 137.5536, elevationM: 3026),
        ArPeak(id: "mt-ontake", nameZh: "御嶽山", nameJa: "御嶽山", nameEn: "Mt. Ontake", lat: 35.8928, lon: 137.4803, elevationM: 3067),
        ArPeak(id: "mt-kisokoma", nameZh: "木曾駒岳", nameJa: "木曽駒ヶ岳", nameEn: "Mt. Kisokoma", lat: 35.7894, lon: 137.8044, elevationM: 2956),
        ArPeak(id: "mt-akadake", nameZh: "赤岳（八岳）", nameJa: "赤岳（八ヶ岳）", nameEn: "Mt. Akadake", lat: 35.9708, lon: 138.3700, elevationM: 2899),
        ArPeak(id: "mt-kitadake", nameZh: "北岳", nameJa: "北岳", nameEn: "Mt. Kitadake", lat: 35.6744, lon: 138.2389, elevationM: 3193),
        ArPeak(id: "mt-fuji", nameZh: "富士山", nameJa: "富士山", nameEn: "Mt. Fuji", lat: 35.3606, lon: 138.7274, elevationM: 3776),
        // West Japan
        ArPeak(id: "mt-hakusan", nameZh: "白山", nameJa: "白山", nameEn: "Mt. Hakusan", lat: 36.1550, lon: 136.7714, elevationM: 2702),
        ArPeak(id: "mt-daisen", nameZh: "大山", nameJa: "大山", nameEn: "Mt. Daisen", lat: 35.3711, lon: 133.5419, elevationM: 1729),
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
