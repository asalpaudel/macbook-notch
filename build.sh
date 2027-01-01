#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release
dest="dist/MacBook Notch.app"
mkdir -p "$dest/Contents/"{MacOS,Resources}
cp Resources/Info.plist "$dest/Contents/"
cp Resources/Notch.icns "$dest/Contents/Resources/"
install -m755 Resources/notch-activity "$dest/Contents/Resources/notch-activity"
install -m755 .build/release/Notch "$dest/Contents/MacOS/Notch"
codesign --force --sign - "$dest"
codesign --verify --strict "$dest"
