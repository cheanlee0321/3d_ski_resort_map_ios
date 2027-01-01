#!/usr/bin/env python3
"""Sync built web assets and generated iOS resort catalog from 3d_ski_resort_map_web.

Usage:
    python scripts/sync_web_assets.py --mode thin
    python scripts/sync_web_assets.py --mode dev
    python scripts/sync_web_assets.py --mode full
"""

from __future__ import annotations

import argparse
import json
import re
import shutil
import sys
from pathlib import Path
from typing import Any

# Representative resorts bundled in full in dev mode (covers standard, merged, and BC modes).
DEV_FULL_PACK_IDS = (
    "niseko-united",
    "hakuba-happo-one",
    "naeba",
    "asahidake",
    "sandanyama",
)

EXPECTED_TOTAL_RESORTS = 81
EXPECTED_BC_IDS = ("sandanyama", "asahidake", "kurodake", "hakkoda", "gassan")


def _extract_ts_block(source: str, pattern: str) -> str:
    match = re.search(pattern, source, re.DOTALL)
    if not match:
        raise ValueError(f"Could not locate TypeScript block matching: {pattern}")
    return match.group(1)


def parse_prefecture_list(ts_source: str) -> list[dict[str, Any]]:
    block = _extract_ts_block(
        ts_source,
        r"export\s+const\s+PREFECTURE_LIST[^=]*=\s*\[(.*?)\];",
    )
    items: list[dict[str, Any]] = []
    for obj_match in re.finditer(r"\{([^}]+)\}", block):
        body = obj_match.group(1)
        fields: dict[str, Any] = {}
        for k in ("regionName", "jaName", "enName", "areaGroup", "jaAreaGroup", "enAreaGroup"):
            m = re.search(rf"\b{k}\s*:\s*'([^']*)'", body)
            if not m:
                raise ValueError(f"Missing field '{k}' in PREFECTURE_LIST entry: {body}")
            fields[k] = m.group(1)
        order_m = re.search(r"\border\s*:\s*(\d+)", body)
        if not order_m:
            raise ValueError(f"Missing 'order' in PREFECTURE_LIST entry: {body}")
        fields["order"] = int(order_m.group(1))
        items.append(fields)
    items.sort(key=lambda p: p["order"])
    return items


def parse_localized_names(ts_source: str) -> dict[str, dict[str, str]]:
    block = _extract_ts_block(
        ts_source,
        r"export\s+const\s+RESORT_LOCALIZED_NAMES[^=]*=\s*\{(.*?)\n\};",
    )
    result: dict[str, dict[str, str]] = {}
    for m in re.finditer(
        r"(?:'([^']+)'|([a-zA-Z0-9_-]+))\s*:\s*\{\s*ja\s*:\s*'([^']*)'\s*,\s*en\s*:\s*'([^']*)'\s*\}",
        block,
    ):
        resort_id = m.group(1) or m.group(2)
        result[resort_id] = {"ja": m.group(3), "en": m.group(4)}
    return result


def parse_backcountry_ids(ts_source: str) -> set[str]:
    block = _extract_ts_block(
        ts_source,
        r"export\s+const\s+BACKCOUNTRY_RESORT_IDS\s*=\s*new\s+Set[^(]*\(\[(.*?)\]\);",
    )
    return set(re.findall(r"'([^']+)'", block))


def parse_weather_forecasts(ts_source: str) -> dict[str, list[dict[str, Any]]]:
    block = _extract_ts_block(
        ts_source,
        r"export\s+const\s+RESORT_WEATHER_FORECASTS[^=]*=\s*\{(.*?)\n\};",
    )
    forecasts: dict[str, list[dict[str, Any]]] = {}
    pos = 0
    entry_re = re.compile(r"(?:'([^']+)'|([a-zA-Z0-9_-]+))\s*:\s*\[")
    while True:
        m = entry_re.search(block, pos)
        if not m:
            break
        resort_id = m.group(1) or m.group(2)
        bracket_start = m.end() - 1
        depth = 0
        end = bracket_start
        while end < len(block):
            ch = block[end]
            if ch == "[":
                depth += 1
            elif ch == "]":
                depth -= 1
                if depth == 0:
                    break
            end += 1
        arr_text = block[bracket_start + 1 : end]
        pos = end + 1

        targets: list[dict[str, Any]] = []
        idx = 0
        while idx < len(arr_text):
            open_b = arr_text.find("{", idx)
            if open_b == -1:
                break
            b_depth = 0
            close_b = open_b
            while close_b < len(arr_text):
                if arr_text[close_b] == "{":
                    b_depth += 1
                elif arr_text[close_b] == "}":
                    b_depth -= 1
                    if b_depth == 0:
                        break
                close_b += 1
            obj_text = arr_text[open_b + 1 : close_b]
            idx = close_b + 1

            slug_m = re.search(r"slug\s*:\s*'([^']+)'", obj_text)
            if not slug_m:
                continue
            target: dict[str, Any] = {"slug": slug_m.group(1)}
            label_m = re.search(r"\blabel\s*:\s*'([^']*)'", obj_text)
            if label_m:
                target["label"] = label_m.group(1)
            labels_m = re.search(r"\blabels\s*:\s*\{([^}]*)\}", obj_text)
            if labels_m:
                labels_body = labels_m.group(1)
                zh_m = re.search(r"'zh-TW'\s*:\s*'([^']*)'", labels_body)
                ja_m = re.search(r"\bja\s*:\s*'([^']*)'", labels_body)
                en_m = re.search(r"\ben\s*:\s*'([^']*)'", labels_body)
                if zh_m:
                    target["labelZh"] = zh_m.group(1)
                if ja_m:
                    target["labelJa"] = ja_m.group(1)
                if en_m:
                    target["labelEn"] = en_m.group(1)
            targets.append(target)
        forecasts[resort_id] = targets
    return forecasts


def copy_file_filtered(src: Path, dst: Path) -> int:
    dst.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(src, dst)
    return src.stat().st_size


def copy_tree_filtered(src: Path, dst: Path, skip_suffixes: tuple[str, ...] = (".map",)) -> tuple[int, int]:
    file_count = 0
    total_bytes = 0
    for item in src.rglob("*"):
        if not item.is_file():
            continue
        if any(item.name.endswith(s) for s in skip_suffixes):
            continue
        rel = item.relative_to(src)
        target = dst / rel
        total_bytes += copy_file_filtered(item, target)
        file_count += 1
    return file_count, total_bytes


def sync_web_dist(web_root: Path, ios_root: Path, mode: str) -> tuple[int, int, set[str]]:
    dist_dir = web_root / "dist"
    packs_src = web_root / "public" / "packs"
    if not dist_dir.is_dir():
        raise FileNotFoundError(f"Web dist directory not found: {dist_dir}. Run 'npm run build' in web repo first.")
    if not (dist_dir / "index.html").is_file():
        raise FileNotFoundError(f"Missing index.html in {dist_dir}")

    assets_web = ios_root / "SkiResort3D" / "Resources" / "WebAssets"
    if assets_web.exists():
        shutil.rmtree(assets_web)
    assets_web.mkdir(parents=True, exist_ok=True)

    total_files = 0
    total_bytes = 0

    for entry in dist_dir.iterdir():
        if entry.name == "packs":
            continue
        dst = assets_web / entry.name
        if entry.is_dir():
            fc, tb = copy_tree_filtered(entry, dst, skip_suffixes=(".map",))
            total_files += fc
            total_bytes += tb
        elif entry.is_file() and not entry.name.endswith(".map"):
            total_bytes += copy_file_filtered(entry, dst)
            total_files += 1

    packs_dst = assets_web / "packs"
    packs_dst.mkdir(parents=True, exist_ok=True)
    bundled_ids: set[str] = set()
    dev_set = set(DEV_FULL_PACK_IDS)

    source_packs = packs_src if packs_src.is_dir() else (dist_dir / "packs")
    for pack_dir in sorted(p for p in source_packs.iterdir() if p.is_dir()):
        resort_id = pack_dir.name
        dst_pack = packs_dst / resort_id
        if mode == "full" or (mode == "dev" and resort_id in dev_set):
            fc, tb = copy_tree_filtered(pack_dir, dst_pack, skip_suffixes=(".map",))
            total_files += fc
            total_bytes += tb
            bundled_ids.add(resort_id)
        else:
            manifest = pack_dir / "manifest.json"
            if manifest.is_file():
                total_bytes += copy_file_filtered(manifest, dst_pack / "manifest.json")
                total_files += 1

    return total_files, total_bytes, bundled_ids


def build_ios_catalog(
    web_root: Path,
    ios_root: Path,
    bundled_ids: set[str],
    mode: str,
) -> dict[str, Any]:
    catalog_path = web_root / "src" / "data" / "resortsCatalog.json"
    locations_path = web_root / "src" / "data" / "resortLocations.json"
    metadata_path = web_root / "src" / "data" / "resortMetadata.ts"

    raw_catalog = json.loads(catalog_path.read_text(encoding="utf-8"))
    raw_locations = json.loads(locations_path.read_text(encoding="utf-8"))
    meta_ts = metadata_path.read_text(encoding="utf-8")

    prefectures = parse_prefecture_list(meta_ts)
    localized_names = parse_localized_names(meta_ts)
    bc_ids = parse_backcountry_ids(meta_ts)
    weather_forecasts = parse_weather_forecasts(meta_ts)

    resorts_out: list[dict[str, Any]] = []
    for item in raw_catalog["resorts"]:
        rid = item["id"]
        loc = raw_locations.get(rid)
        if not loc:
            raise ValueError(f"Missing location metadata for resort '{rid}' in resortLocations.json")
        names = localized_names.get(rid, {})
        props = item.get("props", {})
        image_rel = str(item.get("image", "")).lstrip("/")
        resorts_out.append(
            {
                "id": rid,
                "nameZh": item["name"],
                "nameJa": names.get("ja", item["name"]),
                "nameEn": names.get("en", item["name"]),
                "subtitle": props.get("subtitle", ""),
                "regionName": item["regionName"],
                "imagePath": f"WebAssets/{image_rel}" if image_rel else "",
                "routeCount": int(item.get("routeCount", 0)),
                "aboutResorts": list(item.get("aboutResorts", [])),
                "isBackcountry": rid in bc_ids,
                "packUrl": props.get("packUrl", f"/packs/{rid}/"),
                "packBundled": rid in bundled_ids,
                "lat": float(loc["lat"]),
                "lon": float(loc["lon"]),
                "botEle": float(loc["botEle"]),
                "midEle": float(loc["midEle"]),
                "topEle": float(loc["topEle"]),
                "snowForecastSlugs": weather_forecasts.get(rid, []),
            }
        )

    if len(resorts_out) < EXPECTED_TOTAL_RESORTS:
        raise AssertionError(
            f"Expected at least {EXPECTED_TOTAL_RESORTS} resorts, got {len(resorts_out)}"
        )
    actual_bc = {r["id"] for r in resorts_out if r["isBackcountry"]}
    if not set(EXPECTED_BC_IDS).issubset(actual_bc):
        raise AssertionError(
            f"BC resort set mismatch: expected at least {sorted(EXPECTED_BC_IDS)}, got {sorted(actual_bc)}"
        )

    output = {
        "schemaVersion": 1,
        "packBundleMode": mode,
        "totalResorts": len(resorts_out),
        "bundledPacks": len(bundled_ids),
        "prefectures": prefectures,
        "resorts": resorts_out,
    }

    out_path = ios_root / "SkiResort3D" / "Resources" / "Catalog" / "ios_resorts_catalog.json"
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_text(json.dumps(output, ensure_ascii=False, indent=2), encoding="utf-8")
    return output


def main() -> int:
    parser = argparse.ArgumentParser(description="Sync 3d_ski_resort_map_web assets into iOS project.")
    parser.add_argument(
        "--mode",
        choices=("thin", "dev", "full"),
        default="thin",
        help="thin bundles 0 full packs; dev bundles 5 representative full packs; full bundles all 81 packs.",
    )
    parser.add_argument(
        "--web-root",
        default=None,
        help="Override path to 3d_ski_resort_map_web (default: sibling directory).",
    )
    args = parser.parse_args()

    ios_root = Path(__file__).resolve().parent.parent
    web_root = Path(args.web_root).resolve() if args.web_root else (ios_root.parent / "3d_ski_resort_map_web")
    if not web_root.is_dir():
        print(f"ERROR: Web repo not found at {web_root}", file=sys.stderr)
        return 1

    print(f"[sync_web_assets] mode={args.mode}")
    print(f"[sync_web_assets] web_root={web_root}")
    print(f"[sync_web_assets] ios_root={ios_root}")

    file_count, total_bytes, bundled_ids = sync_web_dist(web_root, ios_root, args.mode)
    catalog = build_ios_catalog(web_root, ios_root, bundled_ids, args.mode)

    print(
        f"[sync_web_assets] Copied {file_count} files ({total_bytes / (1024 * 1024):.2f} MiB) "
        f"into SkiResort3D/Resources/WebAssets/"
    )
    print(
        f"[sync_web_assets] Generated ios_resorts_catalog.json: "
        f"{catalog['totalResorts']} resorts, {len(catalog['prefectures'])} prefectures, "
        f"{catalog['bundledPacks']} full packs bundled."
    )
    if args.mode == "thin":
        bundled_label = "NONE (0)"
    elif args.mode == "dev":
        bundled_label = ", ".join(sorted(bundled_ids))
    else:
        bundled_label = f"ALL ({len(bundled_ids)})"
    print(f"[sync_web_assets] Bundled full packs: {bundled_label}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
