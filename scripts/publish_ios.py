#!/usr/bin/env python3
"""Sync web assets, bump version in project.yml, and trigger iOS CI release build.

Target release repo: cheanlee0321/3d_ski_resort_map_ios-releases
Shared offline packs repo: cheanlee0321/3d_ski_resort_map_android-releases (maps-manifest / maps-v1)

Usage:
    python scripts/publish_ios.py [--tag v1.0.0] [--signing-mode unsigned] [--skip-web-build] [--local-sync-only] [--dry-run]
"""

from __future__ import annotations

import argparse
import json
import re
import shutil
import subprocess
import sys
from pathlib import Path

IOS_ROOT = Path(__file__).resolve().parent.parent
WEB_ROOT = IOS_ROOT.parent / "3d_ski_resort_map_web"
SOURCE_REPO = "cheanlee0321/3d_ski_resort_map_ios"
RELEASE_REPO = "cheanlee0321/3d_ski_resort_map_ios-releases"
WORKFLOW_FILE = "build-and-release-ios.yml"

FALLBACK_GH = Path(r"C:\Program Files\GitHub CLI\gh.exe")
FALLBACK_NPM = Path(r"C:\Program Files\nodejs\npm.cmd")

SEMVER_TAG_RE = re.compile(r"^v(\d+)\.(\d+)\.(\d+)$")


def find_gh() -> Path | None:
    found = shutil.which("gh")
    if found:
        return Path(found)
    if FALLBACK_GH.is_file():
        return FALLBACK_GH
    return None


def find_npm() -> Path | None:
    found = shutil.which("npm.cmd") or shutil.which("npm")
    if found:
        return Path(found)
    if FALLBACK_NPM.is_file():
        return FALLBACK_NPM
    return None


def run_cmd(cmd: list[str], cwd: Path | None = None) -> subprocess.CompletedProcess[str]:
    print(f"[cmd] ({cwd or Path.cwd()})> {' '.join(cmd)}")
    return subprocess.run(
        cmd,
        cwd=str(cwd) if cwd else None,
        text=True,
        encoding="utf-8",
        errors="replace",
        check=True,
    )


def repo_exists(gh: Path, repo: str) -> bool:
    res = subprocess.run(
        [str(gh), "repo", "view", repo],
        text=True,
        encoding="utf-8",
        errors="replace",
        capture_output=True,
    )
    return res.returncode == 0


def get_highest_semver_tag(gh: Path, repo: str) -> tuple[str | None, tuple[int, int, int] | None]:
    res = subprocess.run(
        [str(gh), "release", "list", "--repo", repo, "--limit", "30", "--json", "tagName"],
        text=True,
        encoding="utf-8",
        errors="replace",
        capture_output=True,
    )
    if res.returncode != 0:
        return None, None
    releases = json.loads(res.stdout or "[]")
    best_tag: str | None = None
    best_ver: tuple[int, int, int] | None = None
    for entry in releases:
        tag = str(entry.get("tagName", ""))
        m = SEMVER_TAG_RE.match(tag)
        if not m:
            continue
        ver = (int(m.group(1)), int(m.group(2)), int(m.group(3)))
        if best_ver is None or ver > best_ver:
            best_ver = ver
            best_tag = tag
    return best_tag, best_ver


def parse_project_versions(project_yml: str) -> tuple[int, str]:
    vn_m = re.search(r'^\s*MARKETING_VERSION:\s*"?([^\s"]+)"?\s*$', project_yml, re.MULTILINE)
    bn_m = re.search(r"^\s*CURRENT_PROJECT_VERSION:\s*(\d+)\s*$", project_yml, re.MULTILINE)
    if not vn_m or not bn_m:
        raise ValueError("Could not extract MARKETING_VERSION or CURRENT_PROJECT_VERSION from project.yml")
    return int(bn_m.group(1)), vn_m.group(1)


def update_project_versions(project_yml: str, new_build: int, new_version: str) -> str:
    updated, vn_count = re.subn(
        r'^(\s*MARKETING_VERSION:\s*)"?[^\s"]+"?(\s*)$',
        rf'\g<1>"{new_version}"\g<2>',
        project_yml,
        count=1,
        flags=re.MULTILINE,
    )
    updated, bn_count = re.subn(
        r"^(\s*CURRENT_PROJECT_VERSION:\s*)\d+(\s*)$",
        rf"\g<1>{new_build}\g<2>",
        updated,
        count=1,
        flags=re.MULTILINE,
    )
    if vn_count != 1 or bn_count != 1:
        raise ValueError(f"Unexpected replacement count in project.yml (version={vn_count}, build={bn_count})")
    return updated


def main() -> int:
    parser = argparse.ArgumentParser(description="Prepare and trigger iOS build & GitHub Release via GitHub Actions.")
    parser.add_argument("--tag", default=None, help="Explicit release tag (e.g. v1.0.0). Default: auto-bump patch.")
    parser.add_argument("--release-notes", default="", help="Custom release notes for ios_version.json and GitHub Release.")
    parser.add_argument("--signing-mode", choices=("unsigned", "adhoc", "testflight"), default="unsigned")
    parser.add_argument("--skip-web-build", action="store_true", help="Skip 'npm run build' in web repo.")
    parser.add_argument("--local-sync-only", action="store_true", help="Only sync web assets & bump version locally without triggering CI.")
    parser.add_argument("--dry-run", action="store_true", help="Print plan without modifying files, building, or triggering CI.")
    args = parser.parse_args()

    if not WEB_ROOT.is_dir():
        print(f"ERROR: Web repo not found: {WEB_ROOT}", file=sys.stderr)
        return 1

    project_file = IOS_ROOT / "project.yml"
    if not project_file.is_file():
        print(f"ERROR: project.yml not found: {project_file}", file=sys.stderr)
        return 1

    gh = find_gh()
    if not gh:
        print("ERROR: GitHub CLI (gh) not found in PATH or at C:\\Program Files\\GitHub CLI\\gh.exe", file=sys.stderr)
        return 1

    npm = find_npm()
    if not npm:
        print("ERROR: npm not found in PATH or at C:\\Program Files\\nodejs\\npm.cmd", file=sys.stderr)
        return 1

    auth_res = subprocess.run([str(gh), "auth", "status"], text=True, encoding="utf-8", errors="replace", capture_output=True)
    gh_authed = auth_res.returncode == 0
    if not gh_authed and not args.dry_run:
        print("ERROR: GitHub CLI is not authenticated. Run 'gh auth login' first.", file=sys.stderr)
        return 1

    release_repo_ready = repo_exists(gh, RELEASE_REPO) if gh_authed else False
    highest_tag, highest_ver = get_highest_semver_tag(gh, RELEASE_REPO) if release_repo_ready else (None, None)

    if args.tag:
        tag = args.tag.strip()
    elif highest_ver is not None:
        tag = f"v{highest_ver[0]}.{highest_ver[1]}.{highest_ver[2] + 1}"
    else:
        tag = "v1.0.0"

    project_text = project_file.read_text(encoding="utf-8")
    current_build, current_ver = parse_project_versions(project_text)
    next_build = current_build + 1
    next_ver = tag.lstrip("v")

    if args.dry_run:
        print("=== DRY RUN: publish_ios.py ===")
        print(f"IOS_ROOT       : {IOS_ROOT}")
        print(f"WEB_ROOT       : {WEB_ROOT}")
        print(f"SOURCE_REPO    : {SOURCE_REPO}")
        print(f"RELEASE_REPO   : {RELEASE_REPO} ({'EXISTS' if release_repo_ready else 'NOT CREATED YET'})")
        print(f"gh             : {gh} (auth={'OK' if gh_authed else 'NOT AUTHENTICATED'})")
        print(f"npm            : {npm}")
        print(f"signingMode    : {args.signing_mode}")
        print(f"highest tag    : {highest_tag or '(none)'} -> next tag: {tag}")
        print(f"buildNumber    : {current_build} -> {next_build}")
        print(f"versionName    : {current_ver} -> {next_ver}")
        print(f"skip web       : {args.skip_web_build}")
        print(f"local sync only: {args.local_sync_only}")
        if not release_repo_ready:
            print("\n[ACTION NEEDED] Create the public iOS releases repo before publishing:")
            print(f"  gh repo create {RELEASE_REPO} --public --description \"SkiResort3D iOS release binaries\"")
        print("\nPlanned steps:")
        step = 1
        if not args.skip_web_build:
            print(f"  {step}. ({WEB_ROOT}) {npm} run build")
            step += 1
        print(f"  {step}. ({IOS_ROOT}) {sys.executable} scripts/sync_web_assets.py --mode thin")
        step += 1
        print(f"  {step}. Update {project_file}: MARKETING_VERSION=\"{next_ver}\", CURRENT_PROJECT_VERSION={next_build}")
        step += 1
        if not args.local_sync_only:
            print(
                f"  {step}. {gh} workflow run {WORKFLOW_FILE} --repo {SOURCE_REPO} "
                f"-f tag={tag} -f build_number={next_build} -f signing_mode={args.signing_mode} "
                f"-f publish_release=true"
            )
        print(f"\nLatest Version JSON: https://github.com/{RELEASE_REPO}/releases/latest/download/ios_version.json")
        print(f"Latest IPA URL     : https://github.com/{RELEASE_REPO}/releases/latest/download/SkiResort3D-{args.signing_mode}.ipa")
        return 0

    if not args.local_sync_only and not release_repo_ready:
        print(f"ERROR: Release repo '{RELEASE_REPO}' does not exist yet.", file=sys.stderr)
        print(f"Create it first with:\n  gh repo create {RELEASE_REPO} --public --description \"SkiResort3D iOS release binaries\"", file=sys.stderr)
        return 1

    if not args.skip_web_build:
        run_cmd([str(npm), "run", "build"], cwd=WEB_ROOT)
    else:
        print("[skip] Skipping web build (--skip-web-build).")

    run_cmd([sys.executable, "scripts/sync_web_assets.py", "--mode", "thin"], cwd=IOS_ROOT)

    updated_project = update_project_versions(project_text, next_build, next_ver)
    project_file.write_text(updated_project, encoding="utf-8")
    print(f"[version] Updated project.yml: {current_ver} (build {current_build}) -> {next_ver} (build {next_build})")

    if args.local_sync_only:
        print("[done] Local sync & version bump completed (--local-sync-only).")
        return 0

    cmd = [
        str(gh), "workflow", "run", WORKFLOW_FILE,
        "--repo", SOURCE_REPO,
        "-f", f"tag={tag}",
        "-f", f"build_number={next_build}",
        "-f", f"signing_mode={args.signing_mode}",
        "-f", "publish_release=true",
    ]
    if args.release_notes.strip():
        cmd.extend(["-f", f"release_notes={args.release_notes.strip()}"])
    run_cmd(cmd, cwd=IOS_ROOT)

    print("\n=== IOS RELEASE WORKFLOW TRIGGERED ===")
    print(f"Tag                 : {tag}")
    print(f"versionName         : {next_ver}")
    print(f"buildNumber         : {next_build}")
    print(f"signingMode         : {args.signing_mode}")
    print(f"Actions URL         : https://github.com/{SOURCE_REPO}/actions/workflows/{WORKFLOW_FILE}")
    print(f"Release Repo        : https://github.com/{RELEASE_REPO}/releases")
    print(f"Latest Version JSON : https://github.com/{RELEASE_REPO}/releases/latest/download/ios_version.json")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
