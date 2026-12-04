#!/usr/bin/env python3
"""Export native iOS 18 icon renditions from extracted Assets.car files."""

from __future__ import annotations

import argparse
import json
import os
import plistlib
import subprocess
import sys
from pathlib import Path


DARK_APPEARANCE = "UIAppearanceDark"
TINT_APPEARANCE = "ISAppearanceTintable"
RTL_DIRECTION = "4 - Pointing Left"
LTR_DIRECTION = "5 - Pointing Right"
ROOT_APP_BUNDLES = {
    "AppStore",
    "Camera",
    "MobilePhone",
    "MobileSMS",
    "MobileSafari",
    "MobileSlideShow",
    "PassbookUIService",
    "Preferences",
    "PreviewShell",
    "TVRemoteUIService",
}


def load_asset_catalog(path: Path) -> list[dict]:
    result = subprocess.run(
        ["assetutil", "-I", str(path)], check=True, capture_output=True, text=True
    )
    return json.loads(result.stdout)


def app_icon_name(info_path: Path) -> tuple[str, str] | None:
    try:
        with info_path.open("rb") as stream:
            info = plistlib.load(stream)
    except (OSError, plistlib.InvalidFileException) as error:
        print(f"warning: cannot read {info_path}: {error}", file=sys.stderr)
        return None

    bundle_id = info.get("CFBundleIdentifier")
    icon_name = info.get("CFBundleIconName")
    if not icon_name:
        primary = info.get("CFBundleIcons", {}).get("CFBundlePrimaryIcon", {})
        icon_name = primary.get("CFBundleIconName")
    if isinstance(bundle_id, str) and isinstance(icon_name, str):
        return bundle_id, icon_name
    print(f"warning: missing bundle identifier or icon name in {info_path}", file=sys.stderr)
    return None


def choose(records: list[dict], predicate) -> dict | None:
    candidates = [record for record in records if predicate(record)]
    if not candidates:
        return None
    # Prefer the phone idiom, then universal, and stable ordering for repeatable exports.
    candidates.sort(
        key=lambda record: (
            {"phone": 0, "universal": 1}.get(record.get("Idiom"), 2),
            record.get("NameIdentifier", 0),
            record.get("RenditionName", ""),
        )
    )
    return candidates[0]


def rendition_records(records: list[dict], name: str) -> list[dict]:
    return [
        record
        for record in records
        if record.get("AssetType") == "Icon Image"
        and record.get("Name") == name
        and record.get("PixelWidth") == 1024
        and record.get("PixelHeight") == 1024
        and record.get("Scale") == 1
        and record.get("Idiom") in ("phone", "universal")
        and record.get("State", "Normal") == "Normal"
    ]


def export(car: Path, destination: Path, exporter: Path, mappings: list[tuple[dict, str, str]]) -> None:
    if not mappings:
        return
    destination.mkdir(parents=True, exist_ok=True)
    arguments = [str(exporter), str(car), str(destination)]
    for record, space, filename in mappings:
        arguments.append(
            f"{record['RenditionName']}#{record['NameIdentifier']}|{space}={filename}"
        )
    subprocess.run(arguments, check=True)


def appearance_mappings(records: list[dict], stem: str) -> list[tuple[dict, str, str]]:
    mappings = []
    for direction, suffix in ((LTR_DIRECTION, ""), (RTL_DIRECTION, "-rtl")):
        directional = [r for r in records if r.get("LayoutDirection") == direction]
        if not directional and not suffix:
            directional = [r for r in records if "LayoutDirection" not in r]
        base = choose(directional, lambda r: r.get("Colorspace") == "srgb")
        gray = choose(directional, lambda r: "gray" in r.get("Colorspace", "").lower())
        if stem.startswith("tintable") and gray:
            base = gray
        if base:
            space = "gray" if "gray" in base.get("Colorspace", "").lower() else "srgb"
            mappings.append((base, space, f"{stem}{suffix}.png"))
        if stem.startswith("dark"):
            p3 = choose(directional, lambda r: r.get("DisplayGamut") == "P3"
                        and "extended" in r.get("Colorspace", "").lower())
            if p3:
                mappings.append((p3, "extended-srgb", f"{stem}-p3{suffix}.png"))
    return mappings


def export_app(car: Path, info: Path, output: Path, exporter: Path) -> tuple[str, int] | None:
    parsed = app_icon_name(info)
    if not parsed:
        return None
    bundle_id, icon_name = parsed
    all_records = load_asset_catalog(car)
    records = rendition_records(all_records, icon_name)
    mappings = []
    for appearance, stem in ((DARK_APPEARANCE, "dark"), (TINT_APPEARANCE, "tintable")):
        matching = [r for r in records if r.get("Appearance") == appearance]
        masters = appearance_mappings(matching, stem)
        if not masters:
            print(f"warning: {bundle_id} has no {stem} master", file=sys.stderr)
        mappings.extend(masters)
        # Preserve exact Home Screen/preview rasters when present. Master art is
        # retained for sizes without a dedicated rendition, including Large.
        for pixels in (120, 128, 152, 167, 180, 192):
            for idioms, idiom_suffix in ((("phone", "universal"), ""), (("pad",), "-ipad")):
                exact = [r for r in all_records
                         if r.get("AssetType") == "Icon Image" and r.get("Name") == icon_name
                         and r.get("Appearance") == appearance and r.get("Idiom") in idioms
                         and r.get("PixelWidth") == pixels and r.get("PixelHeight") == pixels
                         and r.get("State", "Normal") == "Normal"]
                mappings.extend(appearance_mappings(exact, f"{stem}{idiom_suffix}-{pixels}"))
    if mappings:
        export(car, output / bundle_id, exporter, mappings)
    return bundle_id, len(mappings)


def export_generic(car: Path, output: Path, exporter: Path) -> int:
    records = load_asset_catalog(car)
    names = {record.get("Name") for record in records}
    name = "GenericAppIcon_iOS" if "GenericAppIcon_iOS" in names else "GenericAppIcon"
    selected = rendition_records(records, name)
    mappings = []
    for appearance, stem in (
        (DARK_APPEARANCE, "dark"),
        (TINT_APPEARANCE, "tintable"),
    ):
        choices = [record for record in selected if record.get("Appearance") == appearance]
        match = choose(
            choices,
            lambda record: record.get("Colorspace") == "srgb"
            if stem == "dark"
            else "gray" in record.get("Colorspace", "").lower(),
        )
        if not match and stem == "dark":
            match = choose(choices, lambda record: "gray" in record.get("Colorspace", "").lower())
        if match:
            space = "gray" if "gray" in match.get("Colorspace", "").lower() else "srgb"
            mappings.append((match, space, f"{stem}.png"))
    if not mappings:
        print(f"warning: no native generic icon renditions named {name}", file=sys.stderr)
        return 0
    export(car, output / "GenericAppIcon", exporter, mappings)
    return len(mappings)


def export_clock(car: Path, output: Path, exporter: Path) -> int:
    all_records = load_asset_catalog(car)
    mappings = []
    locale_suffixes = {
        "ClockIconNumbers": "",
        "ClockIconNumbersArabic": "-arabic",
        "ClockIconNumbersDevanagari": "-devanagari",
    }
    for record in all_records:
        name = record.get("Name", "")
        for prefix, suffix in sorted(locale_suffixes.items(), key=lambda item: -len(item[0])):
            if not name.startswith(prefix):
                continue
            if record.get("PixelWidth", 0) > 1024 or record.get("PixelHeight", 0) > 1024:
                continue
            if record.get("Colorspace") != "srgb" or record.get("Idiom") != "universal":
                continue
            size_name = name.removeprefix(prefix)
            if size_name not in {"1024", "60", "76", "83"}:
                continue
            size_suffix = "" if size_name == "1024" else f"-{size_name}"
            mappings.append((record, "srgb", f"clock{suffix}{size_suffix}.png"))
    if not mappings:
        print("warning: no clock number renditions found", file=sys.stderr)
        return 0
    export(car, output / "ClockNumbers", exporter, mappings)
    return len(mappings)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--root",
        type=Path,
        required=True,
        action="append",
        help="root directory containing extracted iOS files (repeatable)",
    )
    parser.add_argument("--output", type=Path, required=True, help="directory for bundle ID PNG assets")
    parser.add_argument("--exporter", type=Path, required=True, help="compiled extract-system-icons helper")
    parser.add_argument(
        "--info-root",
        type=Path,
        action="append",
        default=[],
        help="optional root containing matching app Info.plist files (repeatable)",
    )
    args = parser.parse_args()

    roots = [path.resolve() for path in args.root]
    output = args.output.resolve()
    exporter = args.exporter.resolve()
    info_roots = [path.resolve() for path in args.info_root]
    if not exporter.is_file() or not os.access(exporter, os.X_OK):
        parser.error(f"exporter is not executable: {exporter}")

    apps: list[tuple[Path, Path]] = []
    for root in roots:
        apps.extend((car, root) for car in sorted(root.glob("private/var/staged_system_apps/*.app/Assets.car")))
        apps.extend(
            (car, root)
            for car in sorted(root.glob("Applications/*.app/Assets.car"))
            if car.parent.name.removesuffix(".app") in ROOT_APP_BUNDLES
        )
    exported: dict[str, int] = {}
    for car, root in apps:
        info = car.parent / "Info.plist"
        if not info.is_file():
            relative_info = car.relative_to(root).parent / "Info.plist"
            info = next(
                (candidate for candidate in (base / relative_info for base in info_roots) if candidate.is_file()),
                info,
            )
        parsed = app_icon_name(info)
        if parsed and parsed[0] == "com.apple.mobiletimer":
            continue  # Clock's Home Screen icon is composed from live SpringBoardHome assets.
        icon = export_app(car, info, output, exporter)
        if icon:
            bundle_id, count = icon
            exported[bundle_id] = exported.get(bundle_id, 0) + count

    generic_car = next(
        (root / "System/Library/CoreServices/IconsetResources.bundle/Assets.car" for root in roots
         if (root / "System/Library/CoreServices/IconsetResources.bundle/Assets.car").is_file()),
        None,
    )
    if generic_car:
        exported["GenericAppIcon"] = export_generic(generic_car, output, exporter)
    else:
        print(f"warning: generic icon catalog not found at {generic_car}", file=sys.stderr)

    clock_car = next(
        (root / "System/Library/PrivateFrameworks/SpringBoardHome.framework/Assets.car" for root in roots
         if (root / "System/Library/PrivateFrameworks/SpringBoardHome.framework/Assets.car").is_file()),
        None,
    )
    if clock_car:
        exported["ClockNumbers"] = export_clock(clock_car, output, exporter)
    else:
        print(f"warning: clock catalog not found at {clock_car}", file=sys.stderr)

    for bundle_id, count in sorted(exported.items()):
        print(f"{bundle_id}: {count} native renditions")
    return 0 if sum(exported.values()) else 1


if __name__ == "__main__":
    raise SystemExit(main())
