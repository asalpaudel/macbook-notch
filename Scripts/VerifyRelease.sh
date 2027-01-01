#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)
folder="${1:-dist}"
name="MacBook-Notch-$version.dmg"
(cd "$folder" && shasum -a 256 -c "$name.sha256")
hdiutil verify "$folder/$name"
mount=$(mktemp -d)
trap 'hdiutil detach "$mount" -quiet || true; rmdir "$mount" 2>/dev/null || true' EXIT
hdiutil attach -quiet -readonly -nobrowse -noautoopen -mountpoint "$mount" "$folder/$name"
test "$(readlink "$mount/Applications")" = "/Applications"
cmp Resources/Install.txt "$mount/Install.txt"
cmp LICENSE "$mount/LICENSE.txt"
app="$mount/MacBook Notch.app"
test -d "$app" && test ! -L "$app"
codesign --verify --deep --strict --verbose=2 "$app"
cmp Resources/Info.plist "$app/Contents/Info.plist"
test -s "$app/Contents/Resources/Notch.icns"
test -x "$app/Contents/Resources/notch-activity"
bin="$app/Contents/MacOS/Notch"
test -x "$bin"
lipo "$bin" -verify_arch arm64 x86_64
for arch in arm64 x86_64; do
    otool -arch "$arch" -L "$bin" | awk 'NR>1 && $1 !~ /^\/(System\/Library|usr\/lib)\// && $1 !~ /^@rpath\/libswift/ {print "Check dependency", $1; exit 1}'
    otool -arch "$arch" -l "$bin" | grep -E 'minos 14\.0$'
done
if LC_ALL=C grep -aqF '/Users/' "$bin"; then
    echo "Check for embedded user paths." >&2
    exit 1
fi
echo "Verified MacBook Notch $version for $(lipo -archs "$bin")"
