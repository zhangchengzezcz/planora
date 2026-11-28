#!/bin/bash
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
derived="${1:?Provide a dedicated derived-data directory}"
cd "$root"
xcodebuild -project planora.xcodeproj -scheme planora -configuration Release \
    -destination 'platform=macOS,arch=arm64' -derivedDataPath "$derived" \
    CODE_SIGNING_ALLOWED=NO COPY_PHASE_STRIP=NO build
app="$derived/Build/Products/Release/planora.app"
/usr/bin/codesign --force --sign - "$app/Contents/Frameworks/Sparkle.framework"
/usr/bin/codesign --verify --deep --strict "$app/Contents/Frameworks/Sparkle.framework"
/usr/bin/codesign --force --sign - --options runtime \
    --entitlements "$root/scripts/adhoc-release.entitlements" "$app"
bash scripts/verify-mac-signing.sh "$app"
