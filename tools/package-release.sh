#!/bin/bash
# Build a signed, notarized disk image for direct distribution.
set -euo pipefail

if [ "$#" -ne 3 ]; then
    echo "Usage: bash tools/package-release.sh <Developer ID fingerprint> <notarytool keychain profile> <new output.dmg>" >&2
    exit 2
fi
identity="$1"
profile="$2"
case "$3" in
    *.dmg) output="$(cd "$(dirname "$3")" && pwd)/$(basename "$3")" ;;
    *) echo "The output must have a .dmg extension." >&2; exit 2 ;;
esac
if [ -e "$output" ]; then
    echo "The output already exists: $output" >&2
    exit 2
fi
/usr/bin/security find-identity -v -p codesigning |
    awk -v identity="$identity" '$2 == identity && /"Developer ID Application:/ { found = 1 } END { exit !found }' || {
    echo "A valid Developer ID Application certificate with its private key is required." >&2
    exit 2
}

cd "$(dirname "$0")/.."
scratch="$(mktemp -d "$(dirname "$output")/.notch-release.XXXXXX")"
mounted=false
cleanup() {
    if "$mounted"; then
        hdiutil detach "$scratch/mount" >/dev/null || return
    fi
    rm -rf "$scratch"
}
trap cleanup EXIT
mkdir "$scratch/staging" "$scratch/mount"

xcodegen generate
xcodebuild -project Notch.xcodeproj -scheme Notch -configuration Release \
    -derivedDataPath "$scratch/build" CURRENT_PROJECT_VERSION="$(date +%Y%m%d%H%M)" \
    ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO CODE_SIGNING_ALLOWED=NO build
app="$scratch/staging/Notch.app"
ditto "$scratch/build/Build/Products/Release/Notch.app" "$app"
lipo -verify_arch arm64 x86_64 "$app/Contents/MacOS/Notch"
entitlements="$scratch/entitlements.plist"
/usr/libexec/PlistBuddy -c 'Add :com.apple.security.automation.apple-events bool true' "$entitlements"
codesign --force --timestamp --options runtime --entitlements "$entitlements" --sign "$identity" "$app"
codesign --verify --strict "$app"

ln -s /Applications "$scratch/staging/Applications"
tools="$scratch/staging/Notch Tools"
mkdir "$tools"
for helper in notch codex-relay codex-attention codex-approval notch-statusline; do
    install -m 0755 "tools/$helper" "$tools/$helper"
done
install -m 0644 README.md "$tools/README.md"
image="$scratch/Notch.dmg"
hdiutil create -volname Notch -srcfolder "$scratch/staging" -format UDZO "$image"
codesign --timestamp --sign "$identity" "$image"
codesign --verify "$image"
xcrun notarytool submit "$image" --keychain-profile "$profile" --wait
xcrun stapler staple "$image"
xcrun stapler validate "$image"
hdiutil verify "$image"
hdiutil attach -readonly -nobrowse -mountpoint "$scratch/mount" "$image"
mounted=true
codesign --verify --strict "$scratch/mount/Notch.app"
syspolicy_check distribution "$scratch/mount/Notch.app"
hdiutil detach "$scratch/mount"
mounted=false

# Creating the final link fails if a file with that name appeared while notarization was running.
ln "$image" "$output"
shasum -a 256 "$output"
