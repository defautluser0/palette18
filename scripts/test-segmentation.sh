#!/bin/sh
set -eu

project_directory=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
test_directory=$(mktemp -d "${TMPDIR:-/tmp}/palette18-tests.XXXXXX")
trap 'rm -rf "$test_directory"' EXIT HUP INT TERM

"${CXX:-c++}" -std=c++17 -O1 -g -ffp-contract=off \
    -fsanitize=address,undefined -fno-omit-frame-pointer \
    "$project_directory/tests/P18SegmentationTests.cpp" \
    "$project_directory/src/icons/segmentation/P18Segmentation.cpp" \
    "$project_directory/src/icons/segmentation/P18IconSegmentation.cpp" \
    "$project_directory/src/icons/segmentation/P18ColorConversion.cpp" \
    -o "$test_directory/segmentation-tests"
"$test_directory/segmentation-tests"

"${CXX:-c++}" -std=c++17 -O1 -g -ffp-contract=off \
    -fsanitize=address,undefined -fno-omit-frame-pointer \
    "$project_directory/tests/P18DimmingConversionTests.cpp" \
    "$project_directory/src/icons/segmentation/P18DimmingConversion.cpp" \
    -o "$test_directory/dimming-conversion-tests"
"$test_directory/dimming-conversion-tests"
