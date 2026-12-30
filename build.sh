#!/bin/bash
set -eu
cd "$(dirname "$0")"
scripts/sign-app.sh --check
app="build/OhMyClipboard.app"
mkdir -p "$app/Contents/MacOS" build/cache
sources=()
for file in Sources/*.swift Sources/Themes/*.swift; do
  case "$file" in Sources/Verify*) continue;; esac
  sources+=("$file")
done
swiftc -swift-version 6 -target "$(uname -m)-apple-macosx26.0" -module-cache-path "$PWD/build/cache" -O "${sources[@]}" -o "$app/Contents/MacOS/OhMyClipboard"
mkdir -p "$app/Contents/Resources/Samples"
cp Resources/Samples/*.jpg "$app/Contents/Resources/Samples/"
cp Resources/OhMyClipboard.icns "$app/Contents/Resources/"
cat >"$app/Contents/Info.plist" <<'XML'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIconFile</key><string>OhMyClipboard.icns</string>
<key>CFBundleName</key><string>OhMyClipboard</string>
<key>CFBundleDisplayName</key><string>OhMyClipboard</string>
<key>CFBundleIdentifier</key><string>local.quickpaste.glass</string>
<key>CFBundleExecutable</key><string>OhMyClipboard</string>
<key>CFBundleVersion</key><string>14</string>
<key>CFBundleShortVersionString</key><string>0.5.0</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
XML
plutil -lint "$app/Contents/Info.plist"
scripts/sign-app.sh "$app" local.quickpaste.glass
codesign -dv --verbose=4 "$app" 2>&1 | grep -q 'flags=.*(runtime)'
if LC_ALL=C grep -aqE -- '--self-test|--start-trial|/usr/sbin/screencapture|PASS sample isolation' "$app/Contents/MacOS/OhMyClipboard"; then
  echo "Unexpected test or capture entry point in release binary" >&2
  exit 1
fi
