#!/bin/bash
set -eu
cd "$(dirname "$0")"
mkdir -p private build/cache
if [[ "${1:-}" == --source-only ]]; then
  shift
else
  app=build/OhMyClipboard.app
  codesign --verify --strict --deep "$app"
  codesign -dv --verbose=4 "$app" 2>&1 | grep -q 'flags=.*(runtime)'
  for asset in Resources/Samples/*.jpg Resources/*.lproj/Localizable.strings; do cmp "$asset" "$app/Contents/$asset"; done
  if LC_ALL=C grep -aqE -- '--self-test|--start-trial|/usr/sbin/screencapture|PASS sample isolation' "$app/Contents/MacOS/OhMyClipboard"; then exit 1; fi
fi
flags=(-whole-module-optimization -Onone -swift-version 6 -warnings-as-errors -target "$(uname -m)-apple-macosx26.0" -module-cache-path "$PWD/build/cache")
swiftc "${flags[@]}" -DSELF_TEST Sources/*.swift Sources/Themes/*.swift -o build/SourceChecks
build/SourceChecks --self-test "$PWD/private" "$@"
swiftc "${flags[@]}" -parse-as-library Sources/{Localization,Clippings,Groups,Storage,Media,Panel,Surface,Samples,PanelControls,GlassControls,FilmStrip,ItemActions}.swift Sources/Themes/*.swift Checks/Click.swift Checks/Optics.swift -o build/Click
language=system
while [[ $# -gt 0 ]]; do
  if [[ "$1" == --language ]]; then language="${2:?Expected en, zh-Hans or system}"; shift; fi
  shift
done
build/Click "$language"
