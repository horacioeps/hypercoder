#!/bin/zsh
# Builds the iPhone and iPad app (Mobile/). Needs Xcode and xcodegen.
#   ./scripts/build-mobile.sh                    for the simulator, in build/mobile
#   ./scripts/build-mobile.sh --install <id>…    for those devices (xcrun devicectl list devices), signed with your team
# Your team and app id go in Mobile/Config/Local.xcconfig.
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
ICON=Mobile/App/Assets.xcassets/AppIcon.appiconset/icon-1024.png
if [[ ! -f "$ICON" || scripts/make-icon.swift -nt "$ICON" ]]; then
  mkdir -p build
  env -u DEVELOPER_DIR swift scripts/make-icon.swift build/icon-mobile.png 1024 mobile
  # Without transparency, as iOS wants it.
  sips -z 1024 1024 -s format jpeg -s formatOptions 100 build/icon-mobile.png --out build/icon-mobile.jpg >/dev/null
  sips -s format png build/icon-mobile.jpg --out "$ICON" >/dev/null
fi
(cd Mobile && xcodegen generate -q)
COMMON=(-project Mobile/HypercoderMobile.xcodeproj -scheme HypercoderMobile -derivedDataPath build/mobile -quiet
        "MARKETING_VERSION=$(<VERSION)" "CURRENT_PROJECT_VERSION=$(date +%Y%m%d.%H%M)")
if [[ "${1:-}" == "--install" ]]; then
  shift
  xcodebuild "${COMMON[@]}" -configuration Release -destination 'generic/platform=iOS' -allowProvisioningUpdates build
  for d in "$@"; do xcrun devicectl device install app --device "$d" build/mobile/Build/Products/Release-iphoneos/Hypercoder.app; done
else
  xcodebuild "${COMMON[@]}" -configuration Debug -destination 'generic/platform=iOS Simulator' ARCHS=arm64 CODE_SIGNING_ALLOWED=NO build
fi
