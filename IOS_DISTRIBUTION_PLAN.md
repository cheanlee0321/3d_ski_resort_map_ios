# iOS IPA 與離線雪場圖資分發架構（GitHub Releases）

本文件說明 iOS App 的發佈倉庫策略、與 Android 共用離線圖資的方式、GitHub Actions 自動編譯流程，以及未來升級 TestFlight / Ad-Hoc 簽章的擴充點。

---

## 1. 倉庫分工策略（App 分離、圖資共用）

| 資源 | GitHub Repository | 說明 |
| :--- | :--- | :--- |
| **iOS 原始碼 & CI** | `cheanlee0321/3d_ski_resort_map_ios`（私有） | SwiftUI 專案、`project.yml`、GitHub Actions (`macos-latest`) |
| **iOS Release Assets** | `cheanlee0321/3d_ski_resort_map_ios-releases`（公開） | 獨立存放 `SkiResort3D-unsigned.ipa` 與 `ios_version.json`（`--latest` 不會覆蓋 Android APK） |
| **離線 3D 雪場圖資 (81 座, 573 MiB)** | `cheanlee0321/3d_ski_resort_map_android-releases`（共用） | iOS App 直接讀取 `maps-manifest/packs_manifest.json`（fallback `maps-v1`），圖資更新一次雙平台同步生效 |

### 首次建立 iOS Releases 倉庫

```powershell
gh repo create cheanlee0321/3d_ski_resort_map_ios-releases --public --description "SkiResort3D iOS release binaries"
```

---

## 2. 固定線上資源位址

* **最新版 IPA**：
  `https://github.com/cheanlee0321/3d_ski_resort_map_ios-releases/releases/latest/download/SkiResort3D-unsigned.ipa`
* **最新版版本中繼檔（App 內更新檢查使用）**：
  `https://github.com/cheanlee0321/3d_ski_resort_map_ios-releases/releases/latest/download/ios_version.json`
* **共用離線圖資 Manifest**：
  `https://github.com/cheanlee0321/3d_ski_resort_map_android-releases/releases/download/maps-manifest/packs_manifest.json`
  （Fallback：`.../maps-v1/packs_manifest.json`）

---

## 3. GitHub Actions Secrets 設定

在 `cheanlee0321/3d_ski_resort_map_ios` → **Settings → Secrets and variables → Actions** 新增：

1. **`RELEASE_REPO_TOKEN`**（必填，用於自動發佈 Release）：
   - 具有 `cheanlee0321/3d_ski_resort_map_ios-releases` 的 `Contents: Read and write` 權限之 Fine-grained PAT（或 classic `repo` token）。
2. **`WEB_REPO_TOKEN`**（若 `3d_ski_resort_map_web` 為私有倉庫則必填）：
   - 具有 `cheanlee0321/3d_ski_resort_map_web` 的 `Contents: Read-only` 權限，讓 CI 能在 `WebAssets/` 未進 git 的情況下自動 `git clone` → `npm ci && npm run build` → `sync_web_assets.py --mode thin`。

---

## 4. `ios_version.json` Schema

```json
{
  "schemaVersion": 1,
  "tag": "v1.0.0",
  "buildNumber": 1,
  "versionName": "1.0.0",
  "ipaUrl": "https://github.com/cheanlee0321/3d_ski_resort_map_ios-releases/releases/download/v1.0.0/SkiResort3D-unsigned.ipa",
  "releaseUrl": "https://github.com/cheanlee0321/3d_ski_resort_map_ios-releases/releases/tag/v1.0.0",
  "sizeBytes": 12345678,
  "sha256": "...",
  "releaseNotes": "...",
  "distributionMode": "unsigned"
}
```

---

## 5. 免費版 Unsigned `.ipa` 側載安裝方式

由於 iOS 不允許瀏覽器直接安裝未簽章 `.ipa`，免費方案（$0/年）請使用以下工具安裝到 iPhone：

- **AltStore / SideStore**：將 `SkiResort3D-unsigned.ipa` 透過 AltServer 或 SideStore 簽章安裝（免費 Apple ID 每 7 天需續簽一次，SideStore 可在 Wi-Fi 下自動續簽）。
- **Sideloadly (Windows / macOS)**：拖入 `.ipa` 並登入 Apple ID 即可安裝。
- **Mac Xcode 直接安裝**：執行 `xcodegen generate` 後開啟 `SkiResort3D.xcodeproj`，在 Signing & Capabilities 選 Personal Team，連接 iPhone 按 Run。

---

## 6. 未來升級路徑（Apple Developer Program $99/年）

`scripts/build_ios.sh` 與 `.github/workflows/build-and-release-ios.yml` 已預留 `--signing-mode adhoc` 與 `--signing-mode testflight` 分支：

1. **TestFlight（親友推薦）**：
   - 在 CI 設定 App Store Connect API Key（`.p8`）與 distribution certificate / provisioning profile。
   - 傳入 `EXPORT_OPTIONS_PLIST`（`method: app-store-connect`）執行 `--signing-mode testflight`，即可上傳至 TestFlight，親友免 UDID 且每個 build 有效 90 天。
2. **Ad-Hoc `.ipa` + OTA `manifest.plist`**：
   - 預先登記親友 UDID（上限 100 台），傳入 `EXPORT_OPTIONS_PLIST`（`method: ad-hoc`）產出簽章 `.ipa`，搭配 HTTPS `manifest.plist` 提供 `itms-services://` 一鍵安裝連結。
