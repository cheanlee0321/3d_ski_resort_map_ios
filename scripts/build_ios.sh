#!/usr/bin/env bash
set -euo pipefail

# Build and package SkiResort3D iOS app into an .ipa + ios_version.json.
# Designed for GitHub Actions (macos-latest) and local macOS builds.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
BUILD_DIR="$ROOT_DIR/build"
DERIVED_DATA="$BUILD_DIR/DerivedData"
RELEASE_REPO="cheanlee0321/3d_ski_resort_map_ios-releases"

SIGNING_MODE="unsigned"
RUN_TESTS="false"
TAG=""
RELEASE_NOTES=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --signing-mode) SIGNING_MODE="$2"; shift 2 ;;
    --release-repo) RELEASE_REPO="$2"; shift 2 ;;
    --test) RUN_TESTS="true"; shift ;;
    --tag) TAG="$2"; shift 2 ;;
    --release-notes) RELEASE_NOTES="$2"; shift 2 ;;
    *) echo "Unknown argument: $1" >&2; exit 1 ;;
  esac
done

command -v xcodegen >/dev/null 2>&1 || { echo "ERROR: xcodegen is required (brew install xcodegen)" >&2; exit 1; }
command -v xcodebuild >/dev/null 2>&1 || { echo "ERROR: xcodebuild is required (macOS + Xcode)" >&2; exit 1; }

cd "$ROOT_DIR"

echo "[build_ios] Generating Xcode project via XcodeGen..."
xcodegen generate --spec "$ROOT_DIR/project.yml"

VERSION_NAME="$(python3 -c '
import re, pathlib
txt = pathlib.Path("project.yml").read_text(encoding="utf-8")
m = re.search(r"MARKETING_VERSION:\s*\"?([^\s\"]+)\"?", txt)
print(m.group(1) if m else "1.0.0")
')"
BUILD_NUMBER="$(python3 -c '
import re, pathlib
txt = pathlib.Path("project.yml").read_text(encoding="utf-8")
m = re.search(r"CURRENT_PROJECT_VERSION:\s*(\d+)", txt)
print(m.group(1) if m else "1")
')"

if [[ -z "$TAG" ]]; then
  TAG="v${VERSION_NAME}"
fi

rm -rf "$BUILD_DIR"
mkdir -p "$BUILD_DIR"

if [[ "$RUN_TESTS" == "true" ]]; then
  echo "[build_ios] Running iOS static & cross-platform contract verifier..."
  python3 "$SCRIPT_DIR/verify_ios_contracts.py"

  echo "[build_ios] Running unit tests on iOS Simulator..."
  DEST="$(xcrun simctl list devices available | grep -m1 -E 'iPhone 16|iPhone 15|iPhone 14|iPhone' | sed -E 's/.*\(([0-9A-F-]+)\).*/id=\1/' || true)"
  if [[ -n "$DEST" ]]; then
    xcodebuild test \
      -project SkiResort3D.xcodeproj \
      -scheme SkiResort3D \
      -destination "platform=iOS Simulator,${DEST}" \
      -derivedDataPath "$DERIVED_DATA" \
      CODE_SIGNING_ALLOWED=NO \
      ENABLE_DEBUG_DYLIB=NO
  else
    echo "ERROR: --test was requested but no available iPhone simulator was found." >&2
    exit 1
  fi
fi

IPA_NAME="SkiResort3D-${SIGNING_MODE}.ipa"
IPA_PATH="$BUILD_DIR/$IPA_NAME"

if [[ "$SIGNING_MODE" == "unsigned" ]]; then
  echo "[build_ios] Building unsigned Release .app..."
  xcodebuild build \
    -project SkiResort3D.xcodeproj \
    -scheme SkiResort3D \
    -configuration Release \
    -sdk iphoneos \
    -derivedDataPath "$DERIVED_DATA" \
    CODE_SIGN_IDENTITY="" \
    CODE_SIGNING_REQUIRED=NO \
    CODE_SIGNING_ALLOWED=NO

  APP_PATH="$DERIVED_DATA/Build/Products/Release-iphoneos/SkiResort3D.app"
  if [[ ! -d "$APP_PATH" ]]; then
    echo "ERROR: Built app not found at $APP_PATH" >&2
    exit 1
  fi

  echo "[build_ios] Packaging unsigned IPA..."
  PAYLOAD_DIR="$BUILD_DIR/Payload"
  mkdir -p "$PAYLOAD_DIR"
  cp -R "$APP_PATH" "$PAYLOAD_DIR/SkiResort3D.app"
  (cd "$BUILD_DIR" && zip -qry "$IPA_PATH" Payload)
  rm -rf "$PAYLOAD_DIR"
elif [[ "$SIGNING_MODE" == "adhoc" || "$SIGNING_MODE" == "testflight" ]]; then
  echo "[build_ios] Archiving signed build for mode=$SIGNING_MODE..."
  if [[ -z "${EXPORT_OPTIONS_PLIST:-}" || ! -f "${EXPORT_OPTIONS_PLIST}" ]]; then
    echo "ERROR: EXPORT_OPTIONS_PLIST must point to a valid plist for signing mode '$SIGNING_MODE'." >&2
    exit 1
  fi
  ARCHIVE_PATH="$BUILD_DIR/SkiResort3D.xcarchive"
  EXPORT_DIR="$BUILD_DIR/export"
  xcodebuild archive \
    -project SkiResort3D.xcodeproj \
    -scheme SkiResort3D \
    -configuration Release \
    -destination "generic/platform=iOS" \
    -archivePath "$ARCHIVE_PATH"
  xcodebuild -exportArchive \
    -archivePath "$ARCHIVE_PATH" \
    -exportPath "$EXPORT_DIR" \
    -exportOptionsPlist "$EXPORT_OPTIONS_PLIST"
  FOUND_IPA="$(find "$EXPORT_DIR" -maxdepth 1 -name '*.ipa' | head -n1)"
  if [[ -z "$FOUND_IPA" ]]; then
    echo "ERROR: No .ipa produced in $EXPORT_DIR" >&2
    exit 1
  fi
  cp "$FOUND_IPA" "$IPA_PATH"
else
  echo "ERROR: Unsupported signing mode: $SIGNING_MODE" >&2
  exit 1
fi

SIZE_BYTES="$(wc -c < "$IPA_PATH" | tr -d ' ')"
SHA256="$(shasum -a 256 "$IPA_PATH" | awk '{print $1}')"

python3 - "$BUILD_DIR/ios_version.json" "$TAG" "$BUILD_NUMBER" "$VERSION_NAME" "$RELEASE_REPO" "$IPA_NAME" "$SIZE_BYTES" "$SHA256" "$RELEASE_NOTES" "$SIGNING_MODE" <<'PY'
import json, pathlib, sys
out_path, tag, build_num, ver_name, repo, ipa_name, size_bytes, sha256, notes, dist_mode = sys.argv[1:]
size_mb = int(size_bytes) / (1024 * 1024)
payload = {
    "schemaVersion": 1,
    "tag": tag,
    "buildNumber": int(build_num),
    "versionName": ver_name,
    "ipaUrl": f"https://github.com/{repo}/releases/download/{tag}/{ipa_name}",
    "releaseUrl": f"https://github.com/{repo}/releases/tag/{tag}",
    "sizeBytes": int(size_bytes),
    "sha256": sha256,
    "releaseNotes": notes.strip() or f"SkiResort3D iOS {tag} ({dist_mode}, {size_mb:.2f} MB)",
    "distributionMode": dist_mode,
}
pathlib.Path(out_path).write_text(json.dumps(payload, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
PY

echo "[build_ios] Done!"
echo "  IPA     : $IPA_PATH ($SIZE_BYTES bytes)"
echo "  SHA-256 : $SHA256"
echo "  Version : $BUILD_DIR/ios_version.json"
