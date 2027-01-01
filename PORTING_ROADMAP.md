# Android → iOS Porting Roadmap

Tracks feature parity between `3d_ski_resort_map_android` (Kotlin + Jetpack Compose) and `3d_ski_resort_map_ios` (Swift + SwiftUI).

---

## Phase 1 — Core App & Release Pipeline (Implemented)

- [x] XcodeGen project spec (`project.yml`, iOS 16+, Swift 5.9, zero external dependencies)
- [x] `Info.plist` permissions (Location WhenInUse / Always, Motion/Barometer, background location, `skiresort3d://` URL scheme)
- [x] `scripts/sync_web_assets.py` (thin / dev / full sync from `3d_ski_resort_map_web`, generates `ios_resorts_catalog.json` for 81 resorts & 16 prefectures)
- [x] Dual-engine `WKWebView` pool (`Explore` MapLibre + `Resort` Three.js 3D)
- [x] `WKURLSchemeHandler` (`skiresort://app/...`) serving local downloaded packs first, then bundled `WebAssets/`
- [x] `WKUserScript` shim mapping `window.AndroidHost` to `window.webkit.messageHandlers.iosHost`
- [x] On-demand offline pack manager (`PackDownloadManager` reusing Android `maps-manifest` / `maps-v1`)
- [x] Pure Swift ZIP extractor (`Compression` framework) with SHA-256 verification & zip-slip guard
- [x] Pack update detection (`.sha256` marker) & pack deletion to reclaim storage
- [x] Nearest resort GPS shortcut & prefecture-grouped search across 81 resorts / BC zones
- [x] `CoreLocation` + `CMAltimeter` dual-mode (`ski` / `hike`) background GPS recording
- [x] Actor-isolated `SQLite3` database (`tracks`, `track_points`, `track_segments`)
- [x] Pure Swift `ResortDemGrid` (`uint16` LE bilinear heightmap sampler) & `TrackStatsCalculator`
- [x] GPX 1.1 export via iOS `ShareLink`
- [x] 3D track replay (`ride-replay-v1`) with play/pause & speed controls
- [x] Trilingual (`zh-TW` / `ja` / `en`) & Metric/Imperial settings
- [x] Update checker (`ios_version.json` on `cheanlee0321/3d_ski_resort_map_ios-releases`)
- [x] Unit tests (`GeoAndDemTests`, `TrackStatsAndGpxTests`, `ZipAndUpdateTests`)
- [x] macOS build script (`scripts/build_ios.sh`), GitHub Actions CI (`.github/workflows/build-and-release-ios.yml`), Windows trigger script (`scripts/publish_ios.py`)

---

## Phase 2 — Advanced Features (Implemented)

- [x] **Navigation Engine**: Turn-by-turn / waypoint route following overlay (`SkiPlanPanelView` + collapsible `NavigationHudView` + 20 m arrival auto-advance + 50 m off-route haptic alert)
- [x] **Track Charts & File Import**: Swift Charts (`Charts` framework) elevation/speed profiles, GPX / TCX / FIT file importer, `RouteGpxSerializer`
- [x] **Relive Project DB Persistence**: SQLite `relive_projects` table + `onSaveReliveProject` / `onDeleteReliveProject` bridge wiring
- [x] **Team Sharing & QR Code**: `LocalDemoTeamBackend`, 6-char invite code, `CIQRCodeGenerator` + `AVFoundation` QR scanner, live teammate WebView overlay, `TeamTrackMerger` (`multi-replay-v1`)
- [x] **AR Peak Finder**: `ArPeakMath` (Earth curvature + atmospheric refraction `k = 0.13`, label de-overlap) + `AVFoundation` camera preview + `CoreMotion` attitude HUD
- [x] **BLE Safety Rope**: Android-compatible 24-byte `0x5352` packet encoder/decoder with CRC-8 & SHA-256 `teamHash`, `SafetyRopeStateMachine`, `CoreBluetooth` central/peripheral manager & UI card
- [x] **Emergency SOS & Watch Session**: `ResortEmergencyDirectory` (`110` / `119` / resort patrols), trilingual `SosMessageBuilder` (WGS84/DMS/Google Maps/SMS), `UNUserNotificationCenter` overdue safety watch timer

## Phase 3 — Future Cloud & Store Parity (Planned)

- [x] **Full Relive Video Export**: Native `PhotosPicker` media serving (`skiresort://app/relive-media/...`), `ReliveExportBridge` streaming base64 MP4 + GPX export, and `UIActivityViewController` Share Sheet
- [x] **Live Firebase Team Sync (REST)**: Zero-dependency `FirebaseRestTeamClient` matching Android's `teams/{teamId}/locations/{uid}` RTDB schema (falls back cleanly to `LocalDemoTeamBackend` when unconfigured)
- [ ] **App Store / TestFlight Signing Automation**: CI certificate & provisioning profile secrets + `ExportOptions.plist`
