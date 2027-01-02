#!/usr/bin/env python3
"""Static, structural, and cross-platform contract verifier for SkiResort3D iOS.

Runs on Windows, macOS, and Linux with Python 3 stdlib only (no Xcode required).
Designed to catch high-impact Swift/SQLite/WebKit/BLE/SwiftUI regressions locally
before pushing to macOS CI.

Usage:
    python scripts/verify_ios_contracts.py
"""

from __future__ import annotations

import json
import re
import sys
from pathlib import Path

IOS_ROOT = Path(__file__).resolve().parents[1]
SOURCES_DIR = IOS_ROOT / "SkiResort3D" / "Sources"
TESTS_DIR = IOS_ROOT / "SkiResort3DTests"
WEB_ROOT = IOS_ROOT.parent / "3d_ski_resort_map_web"

FAILURES: list[str] = []


def check(condition: bool, message: str) -> None:
    if not condition:
        FAILURES.append(message)


def read_src(rel_path: str) -> str:
    p = SOURCES_DIR / rel_path
    if not p.is_file():
        FAILURES.append(f"Missing expected Swift source: {p}")
        return ""
    return p.read_text(encoding="utf-8")


def verify_sqlite_fk_cascade_safety() -> None:
    src = read_src("Data/SkiResortDatabase.swift")
    if not src:
        return
    # Identify parent tables referenced by ON DELETE CASCADE
    cascade_parents = set(re.findall(r"REFERENCES\s+(\w+)\s*\([^)]+\)\s+ON\s+DELETE\s+CASCADE", src, re.I))
    check("tracks" in cascade_parents, "Expected 'tracks' to be an ON DELETE CASCADE parent table")

    for parent in sorted(cascade_parents):
        pattern = re.compile(rf"INSERT\s+OR\s+REPLACE\s+INTO\s+{re.escape(parent)}\b", re.I)
        check(
            not pattern.search(src),
            f"SkiResortDatabase.swift uses INSERT OR REPLACE INTO {parent}, which fires ON DELETE CASCADE and wipes child rows! Use INSERT ... ON CONFLICT DO UPDATE.",
        )

    check("ON CONFLICT(id) DO UPDATE SET" in src, "SkiResortDatabase.upsertTrack must use ON CONFLICT(id) DO UPDATE SET")
    check("ROLLBACK;" in src, "SkiResortDatabase.replaceSegments must ROLLBACK on transaction errors")


def verify_webview_bridge_and_asset_handler() -> None:
    bridge_src = read_src("WebView/WebViewBridge.swift")
    webview_src = read_src("WebView/SkiResortWebView.swift")
    asset_src = read_src("WebView/AssetSchemeHandler.swift")

    # 1. Forbidden stub guard: onLoadReliveProjects must NOT be stubbed in androidHostShimScript
    shim_match = re.search(r"static var androidHostShimScript: String\s*\{(.*?)\n\s*\}", bridge_src, re.S)
    check(shim_match is not None, "Could not locate androidHostShimScript in WebViewBridge.swift")
    if shim_match:
        shim = shim_match.group(1)
        check(
            "onLoadReliveProjects" not in shim,
            "WebViewBridge.androidHostShimScript must NOT stub onLoadReliveProjects (bypasses web IndexedDB!)",
        )

    # 2. WeakScriptMessageHandler required for every WKUserContentController.add(...)
    for swift_file in list(SOURCES_DIR.rglob("*.swift")) + list(TESTS_DIR.rglob("*.swift")):
        txt = swift_file.read_text(encoding="utf-8")
        for m in re.finditer(r"\.add\(\s*([^,\n]+),\s*name:\s*WebViewBridgeHandler\.handlerName", txt):
            arg = m.group(1).strip()
            check(
                arg.startswith("WeakScriptMessageHandler("),
                f"{swift_file.relative_to(IOS_ROOT)} registers strong WKScriptMessageHandler '{arg}' (retain cycle!); wrap in WeakScriptMessageHandler(...)",
            )

    # 3. Private WebKit KVC ban
    for swift_file in SOURCES_DIR.rglob("*.swift"):
        txt = swift_file.read_text(encoding="utf-8")
        check(
            "allowFileAccessFromFileURLs" not in txt and "allowUniversalAccessFromFileURLs" not in txt,
            f"{swift_file.relative_to(IOS_ROOT)} uses private WebKit KVC key (App Store rejection risk)",
        )

    # 4. WebViewBridge must use evalBridgeRetry + jsQuotedString/jsJsonExpr
    check("evalBridgeRetry" in bridge_src, "WebViewBridge.swift must use evalBridgeRetry for native->web pushes")
    check("jsQuotedString" in bridge_src, "WebViewBridge.swift must escape JS strings via jsQuotedString")
    check("\\u{2028}" in bridge_src and "\\u{2029}" in bridge_src, "WebViewBridge.jsQuotedString must escape U+2028/U+2029")

    # 5. AssetSchemeHandler media MIME types, HTTP 206 Range, and activeTasks (not leaky stoppedTasks)
    for ext in ('"mp4"', '"mov"', '"webm"', '"m4a"', '"mp3"'):
        check(ext in asset_src, f"AssetSchemeHandler.swift missing media MIME type for {ext}")
    check("206" in asset_src and "Content-Range" in asset_src, "AssetSchemeHandler.swift must support HTTP 206 Range requests for video playback")
    check("activeTasks" in asset_src and "stoppedTasks" not in asset_src, "AssetSchemeHandler.swift must track activeTasks (not unbounded stoppedTasks)")

    # 6. WebViewPool must invalidate WKWebsiteDataStore cache on pack update/delete
    check("invalidateResort" in webview_src, "SkiResortWebView.swift WebViewPool must expose invalidateResort()")

    # 7. Cross-repo parity with 3d_ski_resort_map_web/src/core/androidBridge.ts (if sibling repo present)
    web_bridge_path = WEB_ROOT / "src" / "core" / "androidBridge.ts"
    if web_bridge_path.is_file():
        web_bridge_src = web_bridge_path.read_text(encoding="utf-8")
        api_match = re.search(r"export interface SkiResortBridgeApi\s*\{(.*?)\}", web_bridge_src, re.S)
        if api_match:
            web_api_methods = set(re.findall(r"^\s*(\w+)\s*:", api_match.group(1), re.M))
            ios_bridge_calls = set(re.findall(r"\bb\.([a-zA-Z_]\w*)\b", bridge_src))
            # Filter out JS keywords / common non-bridge helpers if any
            missing_on_web = sorted(m for m in ios_bridge_calls if m not in web_api_methods)
            check(
                not missing_on_web,
                f"WebViewBridge.swift calls SkiResortBridge methods missing from web androidBridge.ts: {missing_on_web}",
            )


def verify_dem_manifest_schema_parity() -> None:
    dem_src = read_src("Geo/DemElevationSampler.swift")
    for key in ('"terrain"', '"heightmap"', '"backdrop"', '"heightmapUrl"'):
        check(key in dem_src, f"DemElevationSampler.swift missing ski3d-pack-v1 manifest key {key}")

    # Spot-check real manifests from WebAssets or sibling web repo
    pack_dirs = [
        IOS_ROOT / "SkiResort3D" / "Resources" / "WebAssets" / "packs",
        WEB_ROOT / "public" / "packs",
    ]
    checked = 0
    for root in pack_dirs:
        if not root.is_dir():
            continue
        for manifest_path in sorted(root.glob("*/manifest.json")):
            checked += 1
            data = json.loads(manifest_path.read_text(encoding="utf-8"))
            origin = data.get("origin") or {}
            terrain = data.get("terrain") or {}
            hm = terrain.get("heightmap") or {}
            bd = terrain.get("backdrop") or {}
            ok = (
                isinstance(origin.get("lat"), (int, float))
                and isinstance(origin.get("lon"), (int, float))
                and "url" in hm
                and "width" in hm
                and "radius" in hm
                and "heightmapUrl" in bd
            )
            check(ok, f"Manifest schema mismatch in {manifest_path.parent.name}/manifest.json")
        if checked > 0:
            break
    if checked == 0:
        print("[verify_ios_contracts] Note: no pack manifest.json directory present in this checkout; verified DemElevationSampler.swift schema keys only.")


def verify_swift_static_footguns() -> None:
    # 1. Unguarded `for i in 1..<x.count`
    for swift_file in SOURCES_DIR.rglob("*.swift"):
        lines = swift_file.read_text(encoding="utf-8").splitlines()
        for idx, line in enumerate(lines):
            m = re.search(r"for\s+\w+\s+in\s+1\.\.<(\w+)\.count\b", line)
            if not m:
                continue
            var = m.group(1)
            prev_window = "\n".join(lines[max(0, idx - 20) : idx + 1])
            guarded = bool(
                re.search(rf"{re.escape(var)}\.count\s*(?:>=?\s*[12]|>\s*1|<\s*2|isEmpty)", prev_window)
                or re.search(rf"!\s*{re.escape(var)}\.isEmpty", prev_window)
                or re.search(r"guard\s+.*count\s*>=\s*2", prev_window)
            )
            check(
                guarded,
                f"{swift_file.relative_to(IOS_ROOT)}:{idx + 1} has unguarded `1..<{var}.count` (traps when count == 0!)",
            )

    # 2. SMS URL encoding must not use raw .urlQueryAllowed
    sos_src = read_src("UI/SosSheet.swift")
    check(
        "addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed)" not in sos_src,
        "SosSheet.swift must exclude '&+=' when percent-encoding sms: body URLs (raw .urlQueryAllowed truncates links!)",
    )

    # 3. AVCaptureSession UIViewRepresentable must implement dismantleUIView & requestAccess
    for swift_file in SOURCES_DIR.rglob("*.swift"):
        txt = swift_file.read_text(encoding="utf-8")
        if "AVCaptureSession" in txt and "UIViewRepresentable" in txt:
            rel = swift_file.relative_to(IOS_ROOT)
            check("dismantleUIView" in txt, f"{rel} uses AVCaptureSession without dismantleUIView cleanup")
            check("AVCaptureDevice.requestAccess" in txt, f"{rel} uses AVCaptureSession without AVCaptureDevice.requestAccess")

    # 4. ContentView modals gated on activeResortSession == nil and mirrored in Resort3DView
    content_src = read_src("UI/ContentView.swift")
    resort3d_src = read_src("UI/Resort3DView.swift")
    check("activeResortSession == nil" in content_src, "ContentView.swift must gate root sheets on activeResortSession == nil")
    for prop in ("showSosSheet", "showWatchSheet", "showArPeakFinder"):
        check(prop in resort3d_src, f"Resort3DView.swift must mirror modal presenter for {prop}")

    # 5. BLE peripheral advertising waits for didAdd & checks request.offset
    ble_src = read_src("BLE/BleSafetyRopeManager.swift")
    check("didAdd service:" in ble_src, "BleSafetyRopeManager.swift must wait for peripheralManager(_:didAdd:error:) before advertising")
    check("request.offset" in ble_src, "BleSafetyRopeManager.swift must validate request.offset on GATT read requests")

    # 6. TrackChartsView tracks lastRawEleM in meters before imperial conversion
    charts_src = read_src("UI/TrackChartsView.swift")
    check("lastRawEleM" in charts_src, "TrackChartsView.swift must track lastRawEleM before unit conversion to prevent compounding *3.28084")

    # 7. Balanced braces check across all Sources and Tests
    for swift_file in list(SOURCES_DIR.rglob("*.swift")) + list(TESTS_DIR.rglob("*.swift")):
        txt = swift_file.read_text(encoding="utf-8")
        # Strip comments and string literals roughly? Use simple check on multiline-safe counts only for obvious mismatches
        # Better: lightweight Swift tokenizer skipping // comments, /* */ comments, and "..." / """...""" strings
        i, n = 0, len(txt)
        braces = 0
        parens = 0
        while i < n:
            c = txt[i]
            nxt = txt[i + 1] if i + 1 < n else ""
            if c == "/" and nxt == "/":
                nl = txt.find("\n", i)
                i = n if nl == -1 else nl + 1
                continue
            if c == "/" and nxt == "*":
                depth = 1
                i += 2
                while i < n and depth > 0:
                    if txt[i : i + 2] == "/*":
                        depth += 1
                        i += 2
                    elif txt[i : i + 2] == "*/":
                        depth -= 1
                        i += 2
                    else:
                        i += 1
                continue
            if c == "#" and nxt == '"':
                end = txt.find('"#', i + 2)
                i = n if end == -1 else end + 2
                continue
            if txt[i : i + 3] == '"""':
                end = txt.find('"""', i + 3)
                i = n if end == -1 else end + 3
                continue
            if c == '"':
                i += 1
                while i < n:
                    if txt[i] == "\\":
                        if i + 1 < n and txt[i + 1] == "(":
                            # Skip Swift string interpolation \(...) balancing nested parens/quotes
                            i += 2
                            interp_depth = 1
                            while i < n and interp_depth > 0:
                                ch = txt[i]
                                if ch == '"':
                                    i += 1
                                    while i < n:
                                        if txt[i] == "\\":
                                            i += 2
                                        elif txt[i] == '"':
                                            i += 1
                                            break
                                        else:
                                            i += 1
                                    continue
                                if ch == "(":
                                    interp_depth += 1
                                elif ch == ")":
                                    interp_depth -= 1
                                i += 1
                            continue
                        i += 2
                        continue
                    if txt[i] == '"':
                        i += 1
                        break
                    i += 1
                continue
            if c == "{":
                braces += 1
            elif c == "}":
                braces -= 1
            elif c == "(":
                parens += 1
            elif c == ")":
                parens -= 1
            i += 1
        rel = swift_file.relative_to(IOS_ROOT)
        check(braces == 0, f"{rel}: unbalanced curly braces (delta={braces})")
        check(parens == 0, f"{rel}: unbalanced parentheses (delta={parens})")


def main() -> int:
    verify_sqlite_fk_cascade_safety()
    verify_webview_bridge_and_asset_handler()
    verify_dem_manifest_schema_parity()
    verify_swift_static_footguns()

    if FAILURES:
        print(f"[verify_ios_contracts] FAILED with {len(FAILURES)} violation(s):", file=sys.stderr)
        for msg in FAILURES:
            print(f"  - {msg}", file=sys.stderr)
        return 1

    print("[verify_ios_contracts] ALL iOS contract & static regression checks PASSED.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
