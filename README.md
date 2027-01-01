# 3D Ski Resort (iOS)

<p>
  <img src="https://img.shields.io/badge/Platform-iOS%2016%2B-000000?logo=apple&logoColor=white" alt="iOS 16+" />
  <img src="https://img.shields.io/badge/Swift-5.9%20%7C%20SwiftUI-F05138?logo=swift&logoColor=white" alt="Swift 5.9 SwiftUI" />
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-GPLv3-22C55E" alt="GNU GPL v3.0 License" /></a>
</p>

Native **Swift + SwiftUI** iOS companion app (`app.skiresort3d.ios`) for **3D Ski Resort Map**, reusing 100% of the [3D Ski Resort Map Web](../3d_ski_resort_map_web) **Three.js offline 3D ski resort packs** and **MapLibre GL JS Japan-wide hiking planner** inside a dual-engine `WKWebView` (`WKURLSchemeHandler` + `window.AndroidHost` JS shim).

> **Zero external SPM / CocoaPods dependencies** for fast, reliable GitHub Actions (`macos-latest`) CI builds.
> See [IOS_DISTRIBUTION_PLAN.md](IOS_DISTRIBUTION_PLAN.md) for release repo setup & sideload instructions, and [PORTING_ROADMAP.md](PORTING_ROADMAP.md) for Android → iOS feature parity tracking.

---

## Download IPA

<div align="center">
  <img src="docs/qr/ios-ipa-qr.png" alt="iOS IPA Download QR Code" width="180" />
  <p>
    <a href="https://github.com/cheanlee0321/3d_ski_resort_map_ios-releases/releases/latest/download/SkiResort3D-unsigned.ipa"><strong>Download latest <code>SkiResort3D-unsigned.ipa</code></strong></a>
    ·
    <a href="https://github.com/cheanlee0321/3d_ski_resort_map_ios-releases/releases/latest">GitHub Releases</a>
  </p>
  <p><sub>iOS 16+ · Lightweight unsigned IPA for sideloading via <strong>AltStore</strong>, <strong>SideStore</strong>, or <strong>Sideloadly</strong> — download only the offline 3D resort packs you need (~7–10 MB each) inside the app.</sub></p>
</div>

---

## Key Features

- **4 Bottom Tabs**:
  - **Resorts 3D**: Prefecture-grouped list of **81 Japanese ski resorts & BC backcountry zones** (16 prefectures, North to South), search, nearest-resort GPS shortcut, and on-demand offline 3D pack download / SHA-256 verification / update / delete (`PackDownloadManager`, sharing Android's `maps-v1` packs), plus full WebView 3D features: GPU terrain analysis (slope / avalanche 30°+ / aspect / flat-warning / solar shadow / `0°C` freezing level), **Last-Lift** countdown, and **Season Heatmap** / run bagging.
  - **Explore**: Persistent `WKWebView` hosting the shared **MapLibre GL JS** Japan-wide planner with live GPS location injection, real-time `contour://` lines, BRouter/ORS trail routing, and one-tap jump to offline 3D resort packs.
  - **Records & 3D Replay**: Dual-mode (`ski` / `hike`) background GPS + barometer (`CMAltimeter`) recording, actor-isolated SQLite persistence (`SkiResortDatabase`), native Swift `TrackStatsCalculator` (DEM bilinear correction + run/lift/walk/idle & moving/rest segmentation), `GPX` / `FIT` / `TCX` import & GPX 1.1 export (`ActivityShareSheet`), interactive SwiftUI charts (`TrackChartsView`), and **3D Replay** with `PhotosPicker` media serving & streaming MP4/GPX export.
  - **Team**: Supports **multi-team / multi-squad grouping** (creating, joining, and switching between multiple teams) with cross-platform live location sharing, invite codes, QR codes, and route sharing powered by a zero-dependency **Firebase RTDB REST client (`FirebaseRestTeamClient`)** — paste your own RTDB URL in **Settings** (no Firebase credentials baked into public IPAs; defaults to offline demo mode when unconfigured).
- **Dual-Mode Offline Navigation & Collapsible HUD**:
  - Native `NavigationEngine` + `NavigationHudView` + `SkiPlanPanelView` supporting `browse`/`tap`/`draw` 3D resort planning, arrival auto-advance, and off-route alerts.
- **Mountain Safety & Offline Tools**:
  - **Offline AR Peak Finder (`ArPeakFinderView`)**: Native camera + attitude sensors with offline DEM horizon occlusion and 45+ Japanese peaks + pack `landmarks.json` labels.
  - **BLE Safety Rope (`BleSafetyRopeManager`)**: Short-range Bluetooth LE teammate proximity & separation alerts with zero cell signal.
  - **One-Tap SOS & Live Watch Mode (`SosSheet`, `WatchSessionSheet`)**: Offline SOS composer with resort emergency directory plus optional live web watch links.
- **Trilingual, Metric/Imperial UI & Update Checker**: Traditional Chinese (`zh-TW`), Japanese (`ja`), and English (`en`), checking `cheanlee0321/3d_ski_resort_map_ios-releases/releases/latest/download/ios_version.json` with 24-hour cooldown and skip-build persistence.

---

## Project Structure

```text
3d_ski_resort_map_ios/
├── project.yml                                # XcodeGen spec (Swift 5.9, iOS 16+)
├── SkiResort3D/
│   ├── Info.plist
│   ├── Sources/
│   │   ├── App/           (SkiResort3DApp, AppStrings)
│   │   ├── AR/            (ArPeakMath, ArPeakRepository)
│   │   ├── BLE/           (BleSafetyRopeManager, SafetyRopePacket, SafetyRopeStateMachine)
│   │   ├── Data/          (AppUpdateManager, PackDownloadManager, PackRepository, SkiResortDatabase, ZipExtractor)
│   │   ├── Export/        (ReliveExportBridge)
│   │   ├── Geo/           (GeoUtils, DemElevationSampler)
│   │   ├── Models/        (AppSettings, CatalogModels, RouteModels, TrackModels)
│   │   ├── Navigation/    (NavigationEngine)
│   │   ├── Safety/        (ResortEmergencyDirectory, SosMessageBuilder, WatchSessionManager)
│   │   ├── Team/          (FirebaseRestTeamClient, TeamBackend, TeamModels, TeamQrHelper, TeamTrackMerger)
│   │   ├── Tracking/      (GpxSerializer, LocationRecordingManager, RouteGpxSerializer, TrackFileImporter, TrackStatsCalculator)
│   │   ├── ViewModels/    (MainViewModel)
│   │   ├── WebView/       (AssetSchemeHandler, SkiResortWebView, WebViewBridge)
│   │   └── UI/            (ContentView, ResortsListView, Resort3DView, ExploreView, RecordsView, TrackChartsView,
│   │                       SkiPlanPanelView, NavigationHudView, ArPeakFinderView, BleSafetyRopeCard, TeamView,
│   │                       SosSheet, WatchSessionSheet, SettingsView, ActivityShareSheet)
│   └── Resources/         (gitignored; populated by scripts/sync_web_assets.py)
│       ├── WebAssets/
│       └── Catalog/ios_resorts_catalog.json
├── SkiResort3DTests/      (11 test suites: ArAndSafety, BleAndTeam, CrossPlatformContract,
│                           DatabaseAndPackRepoRegression, FirebaseRestTeam, GeoAndDem,
│                           NavigationAndImporter, ReliveExport, TrackStatsAndGpx,
│                           WebViewBridgeRegression, ZipAndUpdate)
├── scripts/
│   ├── sync_web_assets.py # Sync web dist & generate ios_resorts_catalog.json
│   ├── build_ios.sh       # macOS / CI XcodeGen + xcodebuild + IPA + ios_version.json
│   └── publish_ios.py     # Windows-friendly web build, sync, version bump & CI trigger
└── .github/workflows/
    └── build-and-release-ios.yml
```

---

## Quick Start

### 1. Sync Web Assets (Windows or macOS)

```powershell
python scripts/sync_web_assets.py --mode thin
```

### 2. Build Locally on macOS

```bash
brew install xcodegen
./scripts/build_ios.sh --signing-mode unsigned --test
```

Outputs:
- `build/SkiResort3D-unsigned.ipa`
- `build/ios_version.json`

### 3. Build & Publish from Windows via GitHub Actions

```powershell
# Preview version bump & CI dispatch plan
python scripts/publish_ios.py --dry-run

# Sync web assets, bump project.yml, and trigger macos-latest workflow
python scripts/publish_ios.py --tag v1.0.5 --release-notes "Clean-room GPL v3.0 release and 3D Replay naming"
```

---

## Tech Stack

- **UI & Architecture**: Swift 5.9, SwiftUI (iOS 16+), XcodeGen
- **Map Bridge & Export**: `WKWebView`, `WKURLSchemeHandler` (`skiresort://app/...`), `WKUserScript` (`window.AndroidHost` shim), `PhotosUI` (`PhotosPicker`), streaming MP4/GPX export
- **Sensors, Geo & Safety**: `CoreLocation`, `CoreMotion` (`CMAltimeter`), `AVFoundation`, `CoreBluetooth` (BLE Safety Rope), custom `uint16` bilinear DEM sampler
- **Persistence, Security & Team**: `SQLite3` (actor-isolated), `CryptoKit` (SHA-256), `Compression` (ZIP deflate extractor with zip-slip protection), `URLSession` Firebase RTDB REST client

---

## Feature Inspiration & References

The feature design of this app draws inspiration from leading outdoor, ski, and mountain apps—including **Strava**, **FATMAP**, **YAMAP**, **Tabide**, **SnowCompass**, **Relive**, and **PEAKSTW**—covering 3D terrain & slope analysis, trail and multi-day itinerary planning, 3D fly-through replay, activity analytics & heatmaps, ski resort navigation, AR peak finding, and group safety. All code and offline 3D pipelines in this repository are independently implemented.

---

## License

Original code in this project is licensed under the [GNU General Public License v3.0 (GPL-3.0)](LICENSE).
© 2026 Che-An Lee
