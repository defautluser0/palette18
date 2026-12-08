#!/bin/bash
set -e

cd "$(dirname "$0")/.."
build=$(mktemp -d "${TMPDIR:-/tmp}/palette18-caches.XXXXXX")
trap 'rm -rf "$build"' EXIT
sdk=$(xcrun --sdk macosx --show-sdk-path)
support="$sdk/System/iOSSupport"
target="$(uname -m)-apple-ios16.0-macabi"
flags=(-target "$target" -isysroot "$sdk" -iframework "$support/System/Library/Frameworks" -fobjc-arc)

# Mac Catalyst provides UIKit for the production cache code without a SpringBoard process.
sources=(
    src/icons/P18IconRenderingCache.m src/icons/P18IconRenderer.m src/icons/P18ApplicationIconAssets.m
    src/icons/P18SystemIconAssets.m src/icons/P18TintGraphicArtwork.m src/icons/segmentation/*.{cpp,mm,m}
    src/customization/P18PublishedAppearance.m src/customization/P18AppearanceNotification.m
    src/customization/P18TweakPreferences.m src/consumers/P18Settings*Sources.m
    src/consumers/P18SettingsDiskCache.m tests/P18CacheTests.m
    src/consumers/P18ConsumerIcons.m src/icons/P18PreferencePaneArtwork.m
)
objects=()
for source in "${sources[@]}"; do
    object="$build/${source##*/}.o"
    cppflags=()
    case "$source" in *.cpp|*.mm) cppflags=(-std=c++17 -ffp-contract=off);; esac
    xcrun clang "${flags[@]}" "${cppflags[@]}" -c "$source" -o "$object"
    objects+=("$object")
done

xcrun clang++ "${flags[@]}" -F"$support/System/Library/Frameworks" -L"$support/usr/lib" \
    -framework Foundation -framework UIKit -framework CoreGraphics -framework QuartzCore \
    -framework CoreImage -framework ImageIO -framework Metal "${objects[@]}" -o "$build/test-caches"
"$build/test-caches"
