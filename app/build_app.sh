#!/bin/bash
# Baut "CCX Queue.app" (nur Xcode Command Line Tools noetig) und legt das ccx-Paket hinein.
set -euo pipefail
A=$(cd "$(dirname "$0")" && pwd); R=$(dirname "$A"); APP="$R/CCX Queue.app"
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/ccx"
swiftc -O -parse-as-library -target arm64-apple-macos14 "$A/CCXQueue.swift" -o "$APP/Contents/MacOS/CCXQueue"
cp -R "$R/bin" "$R/lib" "$R/share" "$APP/Contents/Resources/ccx/"
cat > "$APP/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>CCX Queue</string>
<key>CFBundleIdentifier</key><string>io.github.ccx-accel-macos.queue</string>
<key>CFBundleExecutable</key><string>CCXQueue</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.1.0</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>CFBundleDocumentTypes</key><array><dict>
  <key>CFBundleTypeName</key><string>CalculiX Input Deck</string>
  <key>CFBundleTypeRole</key><string>Editor</string>
  <key>LSHandlerRank</key><string>Alternate</string>
  <key>CFBundleTypeExtensions</key><array><string>inp</string></array>
  <key>LSItemContentTypes</key><array><string>public.data</string></array>
</dict></array>
</dict></plist>
P
codesign --force --deep -s - "$APP"
echo "fertig: $APP"
