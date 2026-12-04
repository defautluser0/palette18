#!/bin/bash
set -euo pipefail

project_directory=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
test_directory=$(mktemp -d "${TMPDIR:-/tmp}/palette18-wallpaper.XXXXXX")
trap 'rm -rf "$test_directory"' EXIT HUP INT TERM

sdk=$(xcrun --sdk macosx --show-sdk-path)
support="$sdk/System/iOSSupport"
target="$(uname -m)-apple-ios16.0-macabi"
flags=(-target "$target" -isysroot "$sdk" -iframework "$support/System/Library/Frameworks"
    -fobjc-arc)

sources=(
    src/customization/P18WallpaperProfile.m
    src/springboard/P18WallpaperDimming.m
    tests/P18WallpaperProfileTests.m
)
objects=()
for source in "${sources[@]}"; do
    object="$test_directory/${source##*/}.o"
    xcrun clang "${flags[@]}" -c "$project_directory/$source" -o "$object"
    objects+=("$object")
done

xcrun clang++ "${flags[@]}" -F"$support/System/Library/Frameworks" -L"$support/usr/lib" \
    -framework Foundation -framework UIKit -framework QuartzCore -framework CoreGraphics "${objects[@]}" \
    -o "$test_directory/wallpaper-profile-tests"
"$test_directory/wallpaper-profile-tests"
