#!/bin/zsh
# Builds Hypercoder into build/Hypercoder.app. With --install it also copies it to ~/Applications.
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release
APP=build/Hypercoder.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/Hypercoder "$APP/Contents/MacOS/Hypercoder"
ICONSET=build/AppIcon.iconset
# Regenerate the icon when it is missing or the drawing script changed.
if [[ ! -f build/AppIcon.icns || scripts/make-icon.swift -nt build/AppIcon.icns ]]; then
  rm -rf "$ICONSET"; mkdir -p "$ICONSET"
  for s in 16 32 128 256 512; do
    swift scripts/make-icon.swift "$ICONSET/icon_${s}x${s}.png" $s
    swift scripts/make-icon.swift "$ICONSET/icon_${s}x${s}@2x.png" $((s*2))
  done
  iconutil -c icns "$ICONSET" -o build/AppIcon.icns
fi
cp build/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp -R Resources/*.lproj "$APP/Contents/Resources/"
# Claude runs as our child process, so macOS asks for the microphone (/voice) on behalf of this app.
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Hypercoder</string>
  <key>CFBundleDisplayName</key><string>Hypercoder</string>
  <key>CFBundleIdentifier</key><string>com.horacio.hypercoder</string>
  <key>CFBundleExecutable</key><string>Hypercoder</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleURLTypes</key><array><dict><key>CFBundleURLName</key><string>com.horacio.hypercoder</string><key>CFBundleURLSchemes</key><array><string>hypercoder</string></array></dict></array>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$(<VERSION)</string>
  <key>CFBundleVersion</key><string>$(date +%Y%m%d.%H%M)</string>
  <key>HCBuildDate</key><string>$(date -u +%Y-%m-%dT%H:%M:%SZ)</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.developer-tools</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleLocalizations</key><array><string>en</string><string>es</string></array>
  <key>NSMicrophoneUsageDescription</key><string>Para dictar a Claude Code con /voice en las sesiones abiertas en Hypercoder.</string>
</dict></plist>
PLIST
# With an "Apple Development" certificate the app keeps the same identity between builds, so macOS remembers
# its permissions (microphone…). Without one, or if signing fails, an ad hoc signature.
# HYPERCODER_SIGN_ID picks another identity ("-" = ad hoc).
SIGN_ID="${HYPERCODER_SIGN_ID:-$(security find-identity -v -p codesigning 2>/dev/null | awk '/"Apple Development:/ {print $2; exit}')}"
if [[ -z "$SIGN_ID" || "$SIGN_ID" == "-" ]]; then
  codesign --force --sign - "$APP"
elif ! codesign --force --sign "$SIGN_ID" "$APP"; then
  echo "WARNING: could not sign with the certificate; signed ad hoc (macOS will ask for permissions again)"
  codesign --force --sign - "$APP"
fi
echo "Done: $APP"
if [[ "${1:-}" == "--install" ]]; then
  mkdir -p ~/Applications
  # Copied aside first and swapped at the end, so a running Hypercoder never sees a half-copied app.
  rm -rf ~/Applications/.Hypercoder-new.app
  cp -R "$APP" ~/Applications/.Hypercoder-new.app
  rm -rf ~/Applications/Hypercoder.app
  mv ~/Applications/.Hypercoder-new.app ~/Applications/Hypercoder.app
  # hypercoder:// links open this copy, not the one in build/.
  LS=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
  "$LS" -u "$PWD/$APP" 2>/dev/null || true; "$LS" -f ~/Applications/Hypercoder.app || true
  echo "Installed in ~/Applications/Hypercoder.app"
fi
