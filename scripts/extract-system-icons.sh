#!/bin/sh
set -eu

usage() {
    echo "usage: $0 <output-directory>" >&2
    echo "Set IPSW_BIN to an ipsw CLI build that supports ranged APFS extraction." >&2
}

if [ "$#" -ne 1 ]; then
    usage
    exit 2
fi

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
OUTPUT_DIR=$1
IPSW_URL=${IPSW_URL:-https://updates.cdn-apple.com/2024FallFCS/fullrestores/062-77778/2D0C56D2-7F47-4346-8397-9BBFA1E1DB9D/iPhone15,2_18.0_22A3354_Restore.ipsw}
IPSW_BIN=${IPSW_BIN:-ipsw}

if ! command -v "$IPSW_BIN" >/dev/null 2>&1 && [ ! -x "$IPSW_BIN" ]; then
    echo "ipsw executable not found: $IPSW_BIN" >&2
    usage
    exit 1
fi
for tool in assetutil clang python3 plutil; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "required tool not found: $tool" >&2
        exit 1
    fi
done

TEMP_DIR=$(mktemp -d /private/tmp/p18-system-icons.XXXXXX)
trap 'rm -rf "$TEMP_DIR"' EXIT HUP INT TERM
SOURCE_ROOT="$TEMP_DIR/source"
MODULE_CACHE="$TEMP_DIR/module-cache"
EXPORTER="$TEMP_DIR/extract-system-icons"
mkdir -p "$SOURCE_ROOT" "$MODULE_CACHE"

PATTERN='^(/private/var/staged_system_apps/[^/]+\.app/(Assets\.car|Info\.plist)|/Applications/(AppStore|Camera|MobilePhone|MobileSMS|MobileSafari|MobileSlideShow|PassbookUIService|Preferences|PreviewShell|TVRemoteUIService)\.app/(Assets\.car|Info\.plist)|/System/Library/CoreServices/IconsetResources\.bundle/Assets\.car|/System/Library/PrivateFrameworks/SpringBoardHome\.framework/Assets\.car|/System/Library/FeatureFlags/Domain/IconServices\.plist|/System/Library/CoreServices/SystemVersion\.plist)$'

"$IPSW_BIN" extract --remote --files --ranged --ranged-dmg fs --device D73AP \
    --pattern "$PATTERN" --output "$SOURCE_ROOT" "$IPSW_URL"

SYSTEM_VERSION=$(find "$SOURCE_ROOT" -path '*/System/Library/CoreServices/SystemVersion.plist' -type f -print -quit)
if [ -n "$SYSTEM_VERSION" ]; then
    SOURCE_ROOT=${SYSTEM_VERSION%/System/Library/CoreServices/SystemVersion.plist}
fi
FEATURE_FLAGS="$SOURCE_ROOT/System/Library/FeatureFlags/Domain/IconServices.plist"
if [ ! -f "$SYSTEM_VERSION" ] || [ ! -f "$FEATURE_FLAGS" ]; then
    echo "firmware extraction did not return the version and appearance feature flag plists" >&2
    exit 1
fi
PRODUCT_VERSION=$(plutil -extract ProductVersion raw -o - "$SYSTEM_VERSION")
PRODUCT_BUILD=$(plutil -extract ProductBuildVersion raw -o - "$SYSTEM_VERSION")
if [ "$PRODUCT_VERSION" != "18.0" ] || [ "$PRODUCT_BUILD" != "22A3354" ]; then
    echo "expected iOS 18.0 build 22A3354, got $PRODUCT_VERSION ($PRODUCT_BUILD)" >&2
    exit 1
fi

clang -fobjc-arc -isysroot "$(xcrun --sdk macosx --show-sdk-path)" \
    -fmodules -fmodules-cache-path="$MODULE_CACHE" \
    -F/System/Library/PrivateFrameworks -framework Foundation -framework ImageIO \
    -framework CoreUI -framework CoreGraphics "$SCRIPT_DIR/extract-system-icons.m" -o "$EXPORTER"

python3 "$SCRIPT_DIR/extract-system-icons.py" \
    --root "$SOURCE_ROOT" --output "$OUTPUT_DIR" --exporter "$EXPORTER"

python3 - "$FEATURE_FLAGS" <<'PY'
import plistlib
import sys

with open(sys.argv[1], "rb") as source:
    flags = plistlib.load(source)
enabled = flags.get("dim_dedicated_dark_assets", {}).get("Enabled")
if enabled is not True:
    raise SystemExit("iOS 18.0 IconServices dim_dedicated_dark_assets is not enabled")
print("IconServices.dim_dedicated_dark_assets: enabled")
PY
