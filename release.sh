#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || exit 2
if [[ -n "${NOTARY_PROFILE:-}" && -z "${SIGN_IDENTITY:-}" ]]; then
    echo "Set SIGN_IDENTITY to a Developer ID Application identity." >&2
    exit 1
fi
UNIVERSAL=1 ./build.sh
app="dist/MacBook Notch.app"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
if [[ -n "${NOTARY_PROFILE:-}" ]]; then
    ditto -c -k --keepParent "$app" "$tmp/notch.zip"
    xcrun notarytool submit "$tmp/notch.zip" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$app"
fi
mkdir "$tmp/image"
ditto "$app" "$tmp/image/MacBook Notch.app"
ln -s /Applications "$tmp/image/Applications"
cp LICENSE "$tmp/image/LICENSE.txt"
cp Resources/Install.txt "$tmp/image/Install.txt"
dmg="dist/MacBook-Notch-$version.dmg"
hdiutil create -ov -format UDZO -volname "MacBook Notch" -srcfolder "$tmp/image" "$tmp/package.dmg"
if [[ -n "${SIGN_IDENTITY:-}" ]]; then
    codesign --force --timestamp --sign "$SIGN_IDENTITY" "$tmp/package.dmg"
    codesign --verify --strict "$tmp/package.dmg"
fi
if [[ -n "${NOTARY_PROFILE:-}" ]]; then
    xcrun notarytool submit "$tmp/package.dmg" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$tmp/package.dmg"
    xcrun stapler validate "$tmp/package.dmg"
fi
hdiutil verify "$tmp/package.dmg"
mv "$tmp/package.dmg" "$dmg"
(cd dist && shasum -a 256 "${dmg##*/}") > "$dmg.sha256"
printf 'Created %s\n' "$dmg"
