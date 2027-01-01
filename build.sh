#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p dist .build
tmp=$(mktemp -d .build/package.XXXXXXXX)
trap 'rm -rf "$tmp"' EXIT
dest="$tmp/MacBook Notch.app"
mkdir -p "$dest/Contents/"{MacOS,Resources}
cp Resources/Info.plist "$dest/Contents/"
swift Scripts/MakeIcon.swift
iconutil -c icns .build/Notch.iconset -o "$dest/Contents/Resources/Notch.icns"
install -m755 Resources/notch-activity "$dest/Contents/Resources/notch-activity"

archs=("$(uname -m)")
if [[ "${UNIVERSAL:-0}" == 1 ]]; then archs=(arm64 x86_64); fi
binaries=()
for arch in "${archs[@]}"; do
    flags=(-c release -debug-info-format none --triple "$arch-apple-macosx14.0" -Xswiftc -file-prefix-map -Xswiftc "$PWD=.")
    swift build "${flags[@]}"
    binaries+=("$(swift build "${flags[@]}" --show-bin-path)/Notch")
done
executable="$dest/Contents/MacOS/Notch"
lipo -create "${binaries[@]}" -output "$executable"
strip -S -x "$executable"
chmod 755 "$executable"
lipo "$executable" -verify_arch "${archs[@]}"

if [[ -n "${SIGN_IDENTITY:-}" ]]; then
    codesign --force --options runtime --timestamp --entitlements Resources/Release.entitlements --sign "$SIGN_IDENTITY" "$dest"
else
    codesign --force --sign - "$dest"
fi
codesign --verify --strict "$dest"
if [[ -e "dist/MacBook Notch.app" ]]; then mv "dist/MacBook Notch.app" "$tmp/previous.app"; fi
mv "$dest" dist/
