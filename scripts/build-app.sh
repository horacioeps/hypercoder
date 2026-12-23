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
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.developer-tools</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>CFBundleDevelopmentRegion</key><string>es</string>
  <key>NSMicrophoneUsageDescription</key><string>Para dictar a Claude Code con /voice en las sesiones abiertas en Hypercoder.</string>
</dict></plist>
PLIST
codesign --force --sign - "$APP"
echo "Listo: $APP"
if [[ "${1:-}" == "--install" ]]; then
  mkdir -p ~/Applications
  rm -rf ~/Applications/Hypercoder.app
  cp -R "$APP" ~/Applications/
  echo "Instalada en ~/Applications/Hypercoder.app"
fi
