#!/bin/bash
set -eu
cd "$(dirname "$0")"
scripts/sign-app.sh --check
app="build/OhMyClipboard.app"
mkdir -p "$app/Contents/MacOS" build/cache
swiftc -swift-version 5 -target "$(uname -m)-apple-macosx26.0" -module-cache-path "$PWD/build/cache" -O Sources/*.swift Sources/Themes/*.swift -o "$app/Contents/MacOS/OhMyClipboard"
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
<key>CFBundleVersion</key><string>10</string>
<key>CFBundleShortVersionString</key><string>0.4.4</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
XML
plutil -lint "$app/Contents/Info.plist"
scripts/sign-app.sh "$app" local.quickpaste.glass
codesign --verify --strict "$PWD/$app"
