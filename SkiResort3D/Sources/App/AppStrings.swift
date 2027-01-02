import Foundation

enum AppLanguage: String, CaseIterable, Codable, Identifiable {
    case system
    case zhTW = "zh-TW"
    case ja
    case en

    var id: String { rawValue }

    var resolvedCode: String {
        switch self {
        case .zhTW: return "zh-TW"
        case .ja: return "ja"
        case .en: return "en"
        case .system:
            let preferred = Locale.preferredLanguages.first?.lowercased() ?? "en"
            if preferred.hasPrefix("zh") { return "zh-TW" }
            if preferred.hasPrefix("ja") { return "ja" }
            return "en"
        }
    }

    var displayName: String {
        switch self {
        case .system: return "System"
        case .zhTW: return "繁體中文"
        case .ja: return "日本語"
        case .en: return "English"
        }
    }
}

enum UnitSystem: String, CaseIterable, Codable, Identifiable {
    case metric
    case imperial

    var id: String { rawValue }
}

struct AppStrings {
    let languageCode: String

    init(language: AppLanguage) {
        self.languageCode = language.resolvedCode
    }

    init(code: String) {
        self.languageCode = code
    }

    private func t(_ zh: String, _ ja: String, _ en: String) -> String {
        switch languageCode {
        case "zh-TW": return zh
        case "ja": return ja
        default: return en
        }
    }

    // Tabs
    var tabResorts: String { t("雪場 3D", "ゲレンデ3D", "Resorts 3D") }
    var tabExplore: String { t("探索規劃", "探索・計画", "Explore") }
    var tabRecords: String { t("紀錄", "記録", "Records") }
    var tabTeam: String { t("小隊", "チーム", "Team") }
    var tabTutorials: String { t("教學", "ガイド", "Tutorials") }

    // Resorts list
    var searchPlaceholder: String { t("搜尋雪場、地區或 BC 區域", "スキー場・エリア・BCを検索", "Search resorts, areas, or BC zones") }
    var nearestResort: String { t("最近雪場", "最寄りのスキー場", "Nearest Resort") }
    var backcountryBadge: String { "BC" }
    var offlineReady: String { t("已離線", "オフライン可", "Offline") }
    var downloadable: String { t("可下載", "DL可", "Download") }
    var updateAvailable: String { t("可更新", "更新あり", "Update") }
    var deletePack: String { t("刪除圖資", "削除", "Delete") }
    var confirmDeletePack: String { t("確定要刪除此雪場的離線圖資以釋放空間？", "このオフラインマップを削除しますか？", "Delete this offline resort pack to free storage?") }
    var cancel: String { t("取消", "キャンセル", "Cancel") }
    var confirm: String { t("確定", "OK", "OK") }
    var close: String { t("關閉", "閉じる", "Close") }
    var retry: String { t("重試", "再試行", "Retry") }
    var open3D: String { t("開啟 3D 地圖", "3Dマップを開く", "Open 3D Map") }
    var downloadAndOpen: String { t("下載並開啟", "DLして開く", "Download & Open") }
    var updatePack: String { t("更新圖資", "マップを更新", "Update Pack") }
    var downloading: String { t("下載中...", "ダウンロード中...", "Downloading...") }
    var extracting: String { t("解壓縮中...", "展開中...", "Extracting...") }
    var packDownloadTitle: String { t("下載離線 3D 圖資", "オフライン3Dマップ", "Offline 3D Map Pack") }
    var noResults: String { t("找不到符合的雪場", "該当するスキー場がありません", "No matching resorts") }
    var resortCountSuffix: String { t("座雪場", "件", "resorts") }

    // Explore / 3D Viewer
    var back: String { t("返回", "戻る", "Back") }
    var gpsActive: String { t("GPS 定位中", "GPS測位中", "GPS Active") }
    var gpsWaiting: String { t("等待 GPS", "GPS待機中", "Waiting GPS") }
    var replayTitle: String { t("3D 軌跡重播", "3Dリプレイ", "3D Replay") }

    // Recording & Records
    var skiMode: String { t("滑雪", "スキー", "Ski") }
    var hikeMode: String { t("登山", "登山", "Hike") }
    var startRecording: String { t("開始紀錄", "記録開始", "Start") }
    var pauseRecording: String { t("暫停", "一時停止", "Pause") }
    var resumeRecording: String { t("繼續", "再開", "Resume") }
    var stopRecording: String { t("結束並儲存", "停止・保存", "Stop & Save") }
    var recordingActive: String { t("紀錄中", "記録中", "Recording") }
    var recordingPaused: String { t("已暫停", "一時停止中", "Paused") }
    var savedTracks: String { t("已儲存軌跡", "保存済みトラック", "Saved Tracks") }
    var noTracks: String { t("尚未有任何 GPS 紀錄", "保存された記録はありません", "No recorded tracks yet") }
    var exportGpx: String { t("匯出 GPX", "GPX出力", "Export GPX") }
    var deleteTrack: String { t("刪除軌跡", "削除", "Delete Track") }
    var play3DReplay: String { t("3D 重播", "3D再生", "3D Replay") }
    var distance: String { t("距離", "距離", "Distance") }
    var verticalDrop: String { t("滑行落差", "滑走標高差", "Vertical Drop") }
    var runs: String { t("趟數", "本数", "Runs") }
    var maxSpeed: String { t("最高速度", "最高速度", "Max Speed") }
    var avgSpeed: String { t("平均速度", "平均速度", "Avg Speed") }
    var duration: String { t("時間", "時間", "Duration") }
    var ascent: String { t("爬升", "累積上昇", "Ascent") }
    var descent: String { t("下降", "累積下降", "Descent") }
    var elevationRange: String { t("海拔範圍", "標高範囲", "Elevation") }
    var segments: String { t("分段明細", "セグメント", "Segments") }

    // Segment labels
    func segmentLabel(_ kind: String) -> String {
        switch kind {
        case "run": return t("滑行", "滑走", "Run")
        case "lift": return t("纜車", "リフト", "Lift")
        case "walk": return t("步行", "歩行", "Walk")
        case "moving": return t("行進", "移動", "Moving")
        case "rest": return t("休息", "休憩", "Rest")
        default: return t("停留", "待機", "Idle")
        }
    }

    // Team placeholder
    var teamPhase2Title: String { t("團隊功能（Phase 2 開發中）", "チーム機能（Phase 2）", "Team Features (Phase 2)") }
    var teamPhase2Body: String {
        t(
            "Phase 1 已完成 81 座離線 3D 雪場、MapLibre 探索、GPS/氣壓計雙模式紀錄、DEM 高程修正與 3D 軌跡重播。團隊即時位置、QR 加入、AR 山峰識別、BLE 安全繩與 SOS 將於 Phase 2 陸續移植。",
            "Phase 1 では81スキー場の3Dオフラインマップ、探索、GPS/気圧計記録、DEM補正、3D再生に対応しています。チーム共有・AR・BLE・SOSはPhase 2で実装予定です。",
            "Phase 1 includes all 81 offline 3D ski resorts, Explore MapLibre planning, dual-mode GPS/barometer recording, DEM correction, and 3D replay. Team sharing, QR join, AR peak finder, BLE safety rope, and SOS are scheduled for Phase 2."
        )
    }

    // Settings & Updates
    var settings: String { t("設定", "設定", "Settings") }
    var language: String { t("語言", "言語", "Language") }
    var units: String { t("單位", "単位", "Units") }
    var metric: String { t("公制 (m / km)", "メートル法 (m / km)", "Metric (m / km)") }
    var imperial: String { t("英制 (ft / mi)", "ヤード・ポンド法 (ft / mi)", "Imperial (ft / mi)") }
    var powerMode: String { t("GPS 省電模式", "GPS省電力モード", "GPS Power Mode") }
    var powerStandard: String { t("標準 (高精準)", "標準（高精度）", "Standard (High Accuracy)") }
    var powerSaver: String { t("省電 (延長續航)", "省電力", "Battery Saver") }
    var offlineStorage: String { t("離線圖資空間", "オフライン容量", "Offline Storage") }
    var appVersion: String { t("版本資訊", "バージョン", "Version") }
    var checkUpdate: String { t("檢查更新", "更新を確認", "Check for Updates") }
    var upToDate: String { t("目前已是最新版本", "最新バージョンです", "You're up to date") }
    var updateFoundTitle: String { t("發現新版本", "新しいバージョン", "Update Available") }
    var openReleasePage: String { t("前往下載", "ダウンロードを開く", "Open Release") }
    var skipVersion: String { t("略過此版本", "スキップ", "Skip") }
    var later: String { t("稍後", "あとで", "Later") }

    // Phase 2: Navigation & Ski Plan
    var navNextWp: String { t("下一點", "次の地点", "WP") }
    var navArrived: String { t("已抵達終點", "目的地に到着", "Arrived") }
    var navRemaining: String { t("剩餘距離", "残り距離", "Remaining") }
    var navEta: String { t("預估時間", "予想時間", "ETA") }
    var navSkipWp: String { t("下一個", "次へ", "Next WP") }
    var navOffRoute: String { t("偏離路線", "ルート外", "Off Route") }
    var planTitle: String { t("雪場路線規劃", "ルート計画", "Ski Plan") }
    var planBrowse: String { t("瀏覽", "閲覧", "Browse") }
    var planTap: String { t("點選", "タップ", "Tap") }
    var planDraw: String { t("手繪", "描画", "Draw") }
    var planUndo: String { t("復原", "戻す", "Undo") }
    var planReverse: String { t("反轉", "反転", "Reverse") }
    var planClear: String { t("清除", "クリア", "Clear") }
    var planSave: String { t("儲存", "保存", "Save") }
    var planEmptyHint: String { t("切換至「點選」或「手繪」在地圖標記路線", "「タップ」または「描画」でルートを作成", "Switch to Tap or Draw to add waypoints") }
    var savedRoutes: String { t("已儲存路線", "保存済みルート", "Saved Routes") }
    var startNavigation: String { t("開始導航", "ナビ開始", "Navigate") }
    var importTrackFile: String { t("匯入 GPX / TCX / FIT", "GPX/TCX/FIT読込", "Import GPX/TCX/FIT") }

    // Phase 2: Safety, SOS, Watch
    var safetyToolsTitle: String { t("安全與 AR 工具", "安全・ARツール", "Safety & AR Tools") }
    var sosTitle: String { t("SOS 緊急求助", "SOS 緊急要請", "SOS Emergency") }
    var sosPreview: String { t("求助訊息預覽", "SOSメッセージ", "SOS Message") }
    var copyMessage: String { t("複製訊息", "コピー", "Copy") }
    var copied: String { t("已複製", "コピー済", "Copied") }
    var share: String { t("分享", "共有", "Share") }
    var sendSms: String { t("發送簡訊", "SMS送信", "Send SMS") }
    var emergencyContacts: String { t("緊急聯絡電話", "緊急連絡先", "Emergency Contacts") }
    var watchTitle: String { t("安全留守計時", "見守りタイマー", "Safety Watch") }
    var watchActive: String { t("留守中", "見守り中", "Active") }
    var watchLabel: String { t("行程名稱", "メモ", "Session") }
    var watchRemaining: String { t("剩餘時間", "残り時間", "Remaining") }
    var watchExtend: String { t("延長 30 分鐘", "30分延長", "Extend +30m") }
    var watchStop: String { t("結束留守", "終了", "End Watch") }
    var watchStartTitle: String { t("啟動安全留守", "見守り開始", "Start Watch Session") }
    var watchStart: String { t("開始計時", "開始", "Start") }

    // Phase 2: AR Peak Finder
    var arTitle: String { t("AR 山峰識別", "AR 山座同定", "AR Peak Finder") }
    var arCalibrate: String { t("方位微調", "方位補正", "Calibrate") }

    // Phase 2: BLE Safety Rope
    var bleTitle: String { t("BLE 安全繩 (離線)", "BLE セーフティロープ", "BLE Safety Rope") }
    var bleCodePlaceholder: String { t("安全繩代碼", "コード", "Rope Code") }
    var bleCodeLabel: String { t("代碼", "コード", "Code") }
    var bleStart: String { t("啟動", "開始", "Start") }
    var bleStop: String { t("停止", "停止", "Stop") }
    var bleWait: String { t("等我一下", "待って", "Wait") }
    var bleNoPeers: String { t("掃描附近隊友中...", "近くのメンバーを検索中...", "Scanning for nearby peers...") }

    // Phase 2: Team
    var teamTitle: String { t("團隊即時共享 (Demo)", "チーム共有 (Demo)", "Team Sharing (Demo)") }
    var teamRoomNamePlaceholder: String { t("輸入隊伍名稱", "チーム名", "Team name") }
    var teamCreate: String { t("建立隊伍", "チーム作成", "Create Team") }
    var teamJoinCodePlaceholder: String { t("6碼邀請碼", "招待コード", "Invite code") }
    var teamJoin: String { t("加入", "参加", "Join") }
    var teamLeave: String { t("離開", "退出", "Leave") }
    var teamShowQr: String { t("邀請 QR", "招待QR", "Share QR") }
    var teamMultiReplay: String { t("多人重播", "全員再生", "Group Replay") }
    var teamMySquads: String { t("我的小隊", "参加中のチーム", "My Squads") }
    var teamAddOrJoin: String { t("新增 / 加入", "作成・参加", "Add / Join") }

    // Record Organization, Batch Edit & ZIP Export
    var tracksSubTab: String { t("軌跡", "トラック", "Tracks") }
    var routesSubTab: String { t("路線", "ルート", "Routes") }
    var importRouteGpx: String { t("匯入路線 GPX", "ルートGPX読込", "Import Route GPX") }
    var noRoutes: String { t("尚未儲存任何規劃路線", "保存されたルートはありません", "No saved routes yet") }
    var save: String { t("儲存", "保存", "Save") }
    var expandAll: String { t("全部展開", "すべて展開", "Expand All") }
    var collapseAll: String { t("全部收合", "すべて折りたたむ", "Collapse All") }
    var selectAll: String { t("全選", "すべて選択", "Select All") }
    var selectModeBtn: String { t("批次選取", "複数選択", "Select") }
    var categoryAll: String { t("全部", "すべて", "All") }
    var categoryResort3d: String { t("3D 雪場", "3D スキー場", "3D Resorts") }
    var categoryExplore: String { t("探索登山規劃", "探索・登山計画", "Explore & Hike") }
    var categoryExploreShort: String { t("探索登山", "探索・登山", "Explore") }
    var groupByDate: String { t("依日期", "日付順", "By Date") }
    var groupByLocation: String { t("依地點", "場所別", "By Location") }
    var searchRecordsPlaceholder: String { t("搜尋標題、地點、縣市、備註…", "タイトル・場所・都道府県・メモ…", "Search title, place, region, notes…") }
    var periodAll: String { t("全部期間", "全期間", "All Dates") }
    func seasonLabel(_ season: String) -> String {
        t("\(season) 雪季", "\(season) シーズン", "\(season) Season")
    }
    func yearMonthLabel(_ year: Int, _ month: Int) -> String {
        switch languageCode {
        case "zh-TW", "ja": return "\(year)年\(month)月"
        default: return String(format: "%04d-%02d", year, month)
        }
    }
    var sourceAll: String { t("全部來源", "すべて", "All Sources") }
    var sourceRecorded: String { t("錄製", "記録", "Recorded") }
    var sourceImported: String { t("匯入", "取込", "Imported") }
    var starredOnly: String { t("收藏", "お気に入り", "Starred") }
    var importedBadge: String { t("匯入", "取込", "Imported") }
    var unclassifiedLocation: String { t("未分類地點", "未分類の場所", "Uncategorized Location") }
    func itemCountLabel(_ count: Int) -> String {
        t("\(count) 筆", "\(count)件", "\(count) items")
    }
    var editMetaTitle: String { t("編輯分類與地點", "分類・場所を編集", "Edit Category & Location") }
    func batchEditTitle(_ count: Int) -> String {
        t("批次修改分類與地點 (\(count) 筆)", "一括で分類・場所を変更 (\(count)件)", "Batch Edit (\(count) items)")
    }
    var fieldTitleLabel: String { t("標題", "タイトル", "Title") }
    var fieldCategoryLabel: String { t("所屬分類", "カテゴリ", "Category") }
    var fieldResortLabel: String { t("綁定 3D 雪場", "3D スキー場を選択", "Link 3D Ski Resort") }
    var fieldResortSearchHint: String { t("搜尋雪場名稱或縣市…", "スキー場名・都道府県で検索…", "Search resort or region…") }
    var fieldResortNone: String { t("未綁定特定雪場", "スキー場未選択", "No resort linked") }
    var fieldRegionLabel: String { t("縣市 / 山域（選填）", "都道府県・エリア（任意）", "Region / Area (optional)") }
    var fieldLocationLabel: String { t("地點 / 山岳名稱", "場所・山名", "Location / Peak Name") }
    var fieldNotesLabel: String { t("備註（選填）", "メモ（任意）", "Notes (optional)") }
    func batchSelectedCount(_ count: Int) -> String {
        t("已選 \(count) 筆", "\(count)件選択中", "\(count) selected")
    }
    var batchEditBtn: String { t("分類/地點", "分類・場所", "Classify") }
    var batchExportZipBtn: String { t("匯出 ZIP", "ZIP 出力", "Export ZIP") }
    var batchDeleteBtn: String { t("刪除", "削除", "Delete") }
    func batchDeleteConfirmTitle(_ count: Int) -> String {
        t("刪除已選取的 \(count) 筆紀錄？", "選択した \(count)件を削除しますか？", "Delete \(count) selected items?")
    }
    var batchDeleteConfirmBody: String { t("刪除後無法復原。", "削除すると元に戻せません。", "This action cannot be undone.") }
    var autoClassifyBtn: String { t("自動辨識地點與分類", "場所・分類を自動判定", "Auto-Classify Locations") }
    var exportAllZipBtn: String { t("匯出目前清單 ZIP", "表示中を ZIP 出力", "Export Filtered ZIP") }
    var noMatchingRecordsTitle: String { t("找不到符合條件的紀錄", "一致する記録がありません", "No matching records") }
    var noMatchingRecordsBody: String { t("試試清除搜尋關鍵字或切換分類與日期篩選。", "検索やフィルタ条件を変更してお試しください。", "Try clearing search or changing category/date filters.") }
    var resetFiltersBtn: String { t("重設篩選", "フィルタ解除", "Reset Filters") }
    func batchUpdatedToast(_ count: Int) -> String {
        t("已更新 \(count) 筆分類與地點", "\(count)件の分類・場所を更新しました", "Updated \(count) items")
    }
    func batchDeletedToast(_ count: Int) -> String {
        t("已刪除 \(count) 筆紀錄", "\(count)件を削除しました", "Deleted \(count) items")
    }
    func zipExportedToast(_ count: Int) -> String {
        t("已打包匯出 \(count) 筆 GPX（ZIP）", "\(count)件の GPX を ZIP 出力しました", "Exported \(count) GPX files as ZIP")
    }
    var zipExportFailedToast: String { t("ZIP 匯出失敗", "ZIP 出力に失敗しました", "ZIP export failed") }
    func autoClassifiedToast(_ count: Int) -> String {
        if count > 0 {
            return t("已自動更新 \(count) 筆地點與分類", "\(count)件の場所・分類を自動更新しました", "Auto-classified \(count) items")
        }
        return t("所有紀錄皆已完成分類", "すべての記録はすでに分類済みです", "All items already classified")
    }
    var longPressHint: String { t("長按卡片可進入批次多選、修改分類或匯出 ZIP", "長押しで複数選択・一括分類・ZIP 出力", "Long-press a card for batch edit or ZIP export") }
    var editMetaBtn: String { t("分類/地點", "分類・場所", "Edit Info") }
}

enum UnitFormatter {
    static func formatDistance(_ meters: Double, units: UnitSystem) -> String {
        switch units {
        case .metric:
            if meters >= 1000 {
                return String(format: "%.2f km", meters / 1000.0)
            }
            return String(format: "%.0f m", meters)
        case .imperial:
            let miles = meters / 1609.344
            if miles >= 0.25 {
                return String(format: "%.2f mi", miles)
            }
            return String(format: "%.0f ft", meters * 3.28084)
        }
    }

    static func formatElevation(_ meters: Double, units: UnitSystem) -> String {
        switch units {
        case .metric:
            return String(format: "%.0f m", meters)
        case .imperial:
            return String(format: "%.0f ft", meters * 3.28084)
        }
    }

    static func formatSpeed(_ kmh: Double, units: UnitSystem) -> String {
        switch units {
        case .metric:
            return String(format: "%.1f km/h", kmh)
        case .imperial:
            return String(format: "%.1f mph", kmh * 0.621371)
        }
    }

    static func formatDuration(_ seconds: Int64) -> String {
        let clamped = max(0, seconds)
        let h = clamped / 3600
        let m = (clamped % 3600) / 60
        let s = clamped % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%02d:%02d", m, s)
    }

    static func formatBytes(_ bytes: Int64) -> String {
        let mb = Double(bytes) / (1024.0 * 1024.0)
        if mb >= 1024.0 {
            return String(format: "%.2f GB", mb / 1024.0)
        }
        return String(format: "%.1f MB", mb)
    }
}
