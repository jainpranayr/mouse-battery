#!/bin/sh
# Builds "Mouse Battery.app", ad-hoc signs it, installs to /Applications and launches it.
# --zip: build only and write build/MouseBattery.zip (release artifact).
set -eu
cd "$(dirname "$0")"
APP="build/Mouse Battery.app"
rm -rf build && mkdir -p "$APP/Contents/MacOS"
swiftc -O -import-objc-header reenum.h main.swift -o "$APP/Contents/MacOS/MouseBattery"
cat > "$APP/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>com.pranay.mousebattery</string>
  <key>CFBundleName</key><string>Mouse Battery</string>
  <key>CFBundleExecutable</key><string>MouseBattery</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.2</string>
  <key>CFBundleVersion</key><string>3</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
</dict></plist>
EOF
codesign --force -s - "$APP"
if [ "${1:-}" = "--zip" ]; then # release artifact only, no install
  ditto -c -k --norsrc --keepParent "$APP" build/MouseBattery.zip && echo build/MouseBattery.zip && exit 0
fi
pkill -x MouseBattery || true
rm -rf /Applications/"Mouse Battery.app"
defaults delete com.pranay.mousebattery loginItemRegistered 2>/dev/null || true  # re-register Login Item at the install path
ditto "$APP" /Applications/"Mouse Battery.app"
open /Applications/"Mouse Battery.app"
