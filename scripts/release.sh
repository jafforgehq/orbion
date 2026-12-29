#!/bin/bash
# Local, universal Developer ID distribution. Upload only when explicitly
# invoked with --notarize and a notarytool Keychain profile.
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ $# -ne 0 && ( $# -ne 2 || "$1" != "--notarize" ) ]]; then
    echo "Usage: $0 [--notarize keychain-profile]" >&2
    exit 2
fi
derived="${DERIVED_DATA_PATH:-$PWD/build/ReleaseData}"
identity="${SIGN_IDENTITY:-Developer ID Application}"
xcodebuild -project Orbion.xcodeproj -scheme Orbion -configuration Release \
    -destination 'generic/platform=macOS' -derivedDataPath "$derived" \
    CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="$identity" CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO \
    OTHER_CODE_SIGN_FLAGS='--timestamp' ONLY_ACTIVE_ARCH=NO 'ARCHS=arm64 x86_64' build

sourceApp="$derived/Build/Products/Release/Orbion.app"
codesign --verify --deep --strict "$sourceApp"
for arch in arm64 x86_64; do
    lipo "$sourceApp/Contents/MacOS/Orbion" -verify_arch "$arch"
done
version=$(plutil -extract CFBundleShortVersionString raw "$sourceApp/Contents/Info.plist")
mkdir -p build
stage=$(mktemp -d "$PWD/build/staging.XXXXXX")
trap 'if [[ $? -eq 0 ]]; then rm -rf "$stage"; else echo "Staging files retained in $stage" >&2; fi' EXIT
codesign -d --entitlements - --xml "$sourceApp" > "$stage/entitlements.plist"
plutil -lint "$stage/entitlements.plist"
if /usr/libexec/PlistBuddy -c 'Print :com.apple.security.get-task-allow' "$stage/entitlements.plist" 2>/dev/null | grep -q true; then
    echo "Refusing to ship a debuggable app" >&2
    exit 1
fi
for capability in app-sandbox network.client files.user-selected.read-write; do
    /usr/libexec/PlistBuddy -c "Print :com.apple.security.$capability" "$stage/entitlements.plist" | grep -q true
done
mkdir "$stage/volume"
app="$stage/volume/Orbion.app"
ditto "$sourceApp" "$app"
ln -s /Applications "$stage/volume/Applications"
image="$stage/Orbion-$version.dmg"
hdiutil create -volname Orbion -srcfolder "$stage/volume" -format UDZO "$image"
codesign --sign "$identity" --timestamp "$image"
codesign --verify --strict "$image"
if [[ $# -eq 2 ]]; then
    xcrun notarytool submit "$image" --keychain-profile "$2" --wait
    xcrun stapler staple "$image"
    xcrun stapler validate "$image"
    xcrun stapler staple "$app"
    xcrun stapler validate "$app"
    spctl --assess --type execute --verbose "$app"
    spctl --assess --type open --context context:primary-signature --verbose "$image"
fi
hdiutil verify "$image"
codesign --verify --deep --strict "$app"
mv "$image" "build/Orbion-$version.dmg"
if [[ -e build/Orbion.app ]]; then mv build/Orbion.app "$stage/previous.app"; fi
mv "$app" build/Orbion.app
(cd build && shasum -a 256 "Orbion-$version.dmg" > "Orbion-$version.dmg.sha256")
