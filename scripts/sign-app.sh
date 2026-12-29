#!/bin/bash
# A private workstation may supply a stricter, pinned signing policy.
set -euo pipefail
cd "$(dirname "$0")/.."
if ! { [[ $# == 1 && "${1:-}" == --check ]] || [[ $# == 2 && "${2:-}" == local.quickpaste.glass ]]; }; then
  echo "Usage: $0 --check | APP_PATH local.quickpaste.glass" >&2
  exit 2
fi
if [[ -x scripts/sign-macos.sh ]]; then
  exec scripts/sign-macos.sh "$@"
fi

if [[ -d ../00.Signing ]]; then
  echo "Local signing policy is missing. Restore it before building." >&2
  exit 1
fi
export LC_ALL=C
ids="$(security find-identity -v -p codesigning | awk '/"Apple Development: / && length($2)==40 {print toupper($2)}' | sort -u)"
selected="$(printenv SIGN_IDENTITY || true)"
if [[ -z "$selected" ]]; then selected="$ids"; fi
selected="$(printf '%s' "$selected" | tr '[:lower:]' '[:upper:]')"
if [[ ! "$selected" =~ ^[0-9A-F]{40}$ ]] || ! grep -Fxq "$selected" <<< "$ids"; then
  echo 'Select one valid Apple Development certificate in Xcode, or set SIGN_IDENTITY to its SHA-1 fingerprint.' >&2
  exit 1
fi
if [[ "$1" == --check ]]; then exit 0; fi
app="$1"
expected="$2"
if [[ "$expected" != local.quickpaste.glass || ! -d "$app" || -L "$app" ||
      "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" != "$expected" ]]; then
  echo "Invalid application bundle." >&2
  exit 1
fi
codesign --force --options runtime --timestamp=none --sign "$selected" "$app"
codesign --verify --deep --strict "$app"
