#!/bin/bash
# Builds Click to Dial, runs the number-cleanup tests, and installs the app
# to /Applications. Run from this folder: ./build.sh
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="Click to Dial"
# Build outside the project folder: OneDrive syncs this folder and touches
# files mid-build (swiftc "modified during the build") and adds extended
# attributes that codesign rejects ("resource fork ... detritus not allowed").
BUILD="${HOME}/Library/Caches/net.rjtechnologies.clicktodial/build"
BUNDLE="${BUILD}/${APP_NAME}.app"
TARGET="arm64-apple-macos13.0"
if [ "$(uname -m)" = "x86_64" ]; then TARGET="x86_64-apple-macos13.0"; fi

if ! xcrun --find swiftc >/dev/null 2>&1; then
    echo "The Swift compiler isn't installed. Run: xcode-select --install" >&2
    exit 1
fi

rm -rf "${BUILD}" build
mkdir -p "${BUILD}" "${BUNDLE}/Contents/MacOS" "${BUNDLE}/Contents/Resources"

echo "==> Running number-cleanup tests"
# Swift allows top-level code only in main.swift, so copy the tests under that name.
mkdir -p "${BUILD}/tests"
cp Tests/NormalizerTests.swift "${BUILD}/tests/main.swift"
xcrun swiftc -O -target "$TARGET" \
    Sources/Normalizer.swift "${BUILD}/tests/main.swift" \
    -o "${BUILD}/normalizer-tests"
"${BUILD}/normalizer-tests"

echo "==> Building app"
xcrun swiftc -O -target "$TARGET" \
    Sources/main.swift Sources/AppDelegate.swift Sources/AMIClient.swift \
    Sources/Normalizer.swift Sources/Settings.swift Sources/SettingsWindow.swift \
    Sources/ContactLookup.swift \
    -framework AppKit -framework Network -framework Security -framework Contacts \
    -o "${BUNDLE}/Contents/MacOS/ClickToDial"

cp Info.plist "${BUNDLE}/Contents/Info.plist"
cp AppIcon.icns "${BUNDLE}/Contents/Resources/AppIcon.icns"
plutil -lint "${BUNDLE}/Contents/Info.plist" >/dev/null

# Ad-hoc signature so macOS can track Contacts and Keychain permissions.
xattr -cr "${BUNDLE}"
codesign --force --sign - "${BUNDLE}"

echo "==> Installing to /Applications"
if pgrep -x ClickToDial >/dev/null; then
    osascript -e "quit app \"${APP_NAME}\"" || true
    sleep 1
fi
rm -rf "/Applications/${APP_NAME}.app"
ditto "${BUNDLE}" "/Applications/${APP_NAME}.app"

# Register the URL schemes and refresh the Services menu.
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister \
    -f "/Applications/${APP_NAME}.app"
/System/Library/CoreServices/pbs -update || true

open "/Applications/${APP_NAME}.app"
echo "==> Done. Look for the phone icon in the menu bar."
