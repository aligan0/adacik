#!/bin/bash
# Adacık'ı derler, .app paketini oluşturur ve ad-hoc imzalar.
set -euo pipefail
cd "$(dirname "$0")"
APP="build/Adacık.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
swiftc -O -swift-version 5 -target "$(uname -m)-apple-macos14.0" -Xlinker -weak_framework -Xlinker FoundationModels \
  -o "$APP/Contents/MacOS/Adacik" Sources/*.swift
cp Info.plist "$APP/Contents/Info.plist"
[ -f AppIcon.icns ] && cp AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
codesign --force --sign - --identifier local.adacik.Adacik "$APP"
echo "Hazır: $APP"
