#!/bin/bash
# Builds a universal (Apple silicon and Intel) release of Click to Dial, signs
# it with your Developer ID, notarizes and staples it, and creates a draft
# GitHub release with the zip attached. Run from this folder: ./release.sh
#
# Before you run it for the first time, see "Publish a release" in SETUP.md:
# you need a Developer ID Application certificate and a notarytool keychain
# profile.
#
# Environment variables:
#   SIGN_IDENTITY   Signing identity. Default: the first "Developer ID
#                   Application" identity in your keychain.
#   NOTARY_PROFILE  notarytool keychain profile. Default: clicktodial-notary.
#   SKIP_GITHUB=1   Build and notarize only; don't create a GitHub release.
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="Click to Dial"
NOTARY_PROFILE="${NOTARY_PROFILE:-clicktodial-notary}"
# Build outside the project folder (see build.sh for why).
BUILD="${HOME}/Library/Caches/net.rjtechnologies.clicktodial/release"
BUNDLE="${BUILD}/${APP_NAME}.app"
MIN_MACOS="13.0"

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Info.plist)"
TAG="v${VERSION}"
ZIP="${BUILD}/ClickToDial-${VERSION}.zip"

if [ -z "${SIGN_IDENTITY:-}" ]; then
    SIGN_IDENTITY="$(security find-identity -v -p codesigning \
        | sed -n 's/.*"\(Developer ID Application: .*\)"/\1/p' | head -n 1)"
fi
if [ -z "${SIGN_IDENTITY}" ]; then
    echo "No Developer ID Application certificate found. See SETUP.md." >&2
    exit 1
fi

if [ -z "${SKIP_GITHUB:-}" ]; then
    if [ -n "$(git status --porcelain)" ]; then
        echo "Commit or stash your changes first: the release must match a commit." >&2
        exit 1
    fi
    if git rev-parse -q --verify "refs/tags/${TAG}" >/dev/null; then
        echo "Tag ${TAG} already exists. Raise CFBundleShortVersionString in Info.plist." >&2
        exit 1
    fi
fi

echo "==> Releasing ${APP_NAME} ${VERSION}, signed by: ${SIGN_IDENTITY}"
rm -rf "${BUILD}"
mkdir -p "${BUILD}/tests" "${BUNDLE}/Contents/MacOS" "${BUNDLE}/Contents/Resources"

echo "==> Running number-cleanup tests"
cp Tests/NormalizerTests.swift "${BUILD}/tests/main.swift"
xcrun swiftc -O Sources/Normalizer.swift "${BUILD}/tests/main.swift" \
    -o "${BUILD}/normalizer-tests"
"${BUILD}/normalizer-tests"

echo "==> Building universal binary"
for ARCH in arm64 x86_64; do
    xcrun swiftc -O -target "${ARCH}-apple-macos${MIN_MACOS}" \
        Sources/main.swift Sources/AppDelegate.swift Sources/AMIClient.swift \
        Sources/Normalizer.swift Sources/Settings.swift Sources/SettingsWindow.swift \
        Sources/ContactLookup.swift \
        -framework AppKit -framework Network -framework Security -framework Contacts \
        -o "${BUILD}/ClickToDial-${ARCH}"
done
lipo -create "${BUILD}/ClickToDial-arm64" "${BUILD}/ClickToDial-x86_64" \
    -output "${BUNDLE}/Contents/MacOS/ClickToDial"

cp Info.plist "${BUNDLE}/Contents/Info.plist"
cp AppIcon.icns "${BUNDLE}/Contents/Resources/AppIcon.icns"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $(git rev-list --count HEAD)" \
    "${BUNDLE}/Contents/Info.plist"
plutil -lint "${BUNDLE}/Contents/Info.plist" >/dev/null

echo "==> Signing"
xattr -cr "${BUNDLE}"
codesign --force --options runtime --timestamp \
    --entitlements ClickToDial.entitlements \
    --sign "${SIGN_IDENTITY}" "${BUNDLE}"
codesign --verify --strict --verbose=2 "${BUNDLE}"

echo "==> Notarizing (this usually takes a few minutes)"
ditto -c -k --keepParent "${BUNDLE}" "${BUILD}/notarize.zip"
xcrun notarytool submit "${BUILD}/notarize.zip" \
    --keychain-profile "${NOTARY_PROFILE}" --wait
xcrun stapler staple "${BUNDLE}"
spctl --assess --type execute --verbose=2 "${BUNDLE}"

# Zip the stapled app so it opens without a network check.
ditto -c -k --keepParent "${BUNDLE}" "${ZIP}"
echo "==> Built ${ZIP}"

if [ -n "${SKIP_GITHUB:-}" ]; then
    exit 0
fi

echo "==> Creating draft GitHub release ${TAG}"
git tag "${TAG}"
git push origin "${TAG}"
gh release create "${TAG}" "${ZIP}" --draft --title "${APP_NAME} ${VERSION}" \
    --notes "Download ClickToDial-${VERSION}.zip, unzip it, and drag Click to Dial to your Applications folder. See SETUP.md to configure FreePBX."
echo "==> Done. Review the draft on GitHub, then click Publish release."
