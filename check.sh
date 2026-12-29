#!/bin/bash
set -eu
cd "$(dirname "$0")"
mkdir -p private build/cache
if [[ "${1:-}" == --source-only ]]; then
  shift
  swiftc -swift-version 5 -target "$(uname -m)-apple-macosx26.0" -module-cache-path "$PWD/build/cache" Sources/*.swift Sources/Themes/*.swift -o build/SourceChecks
  executable=build/SourceChecks
else
  executable=build/OhMyClipboard.app/Contents/MacOS/OhMyClipboard
fi
"$executable" --self-test "$PWD/private" "$@"
swiftc -swift-version 5 -target "$(uname -m)-apple-macosx26.0" -module-cache-path "$PWD/build/cache" -parse-as-library Sources/{Clippings,Panel,Surface,Samples,PanelControls,GlassControls,FilmStrip,ItemActions}.swift Sources/Themes/*.swift Checks/Click.swift Checks/Optics.swift -o build/Click
build/Click
