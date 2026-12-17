#!/bin/bash
# Builds a universal (Apple Silicon + Intel) Adacık.app and zips it into docs/ for the website.
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION="${1:-1.0}"
OUT=build/universal
APP="$OUT/Adacık.app"
rm -rf "$OUT"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
for arch in arm64 x86_64; do
  swiftc -O -swift-version 5 -target "$arch-apple-macos14.0" -Xlinker -weak_framework -Xlinker FoundationModels -o "$OUT/Adacik-$arch" Sources/*.swift
done
lipo -create -output "$APP/Contents/MacOS/Adacik" "$OUT/Adacik-arm64" "$OUT/Adacik-x86_64"
cp Info.plist "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist" 2>/dev/null || true
cp AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
codesign --force --sign - --identifier local.adacik.Adacik "$APP"
rm -f docs/Adacik.zip
ditto -c -k --keepParent "$APP" docs/Adacik.zip
echo "Paket: docs/Adacik.zip ($(du -h docs/Adacik.zip | cut -f1)), sürüm $VERSION"
lipo -archs "$APP/Contents/MacOS/Adacik"

# Installer disk image to send to friends: the app, a shortcut to Applications and a short guide.
STAGE="$OUT/dmg"
rm -rf "$STAGE"; mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Uygulamalar"
cat > "$STAGE/Önce Beni Oku.txt" <<'TXT'
Adacık kurulumu
====================

1) Adacık simgesini yandaki "Uygulamalar" klasörüne sürükle.

2) Uygulamalar klasöründen Adacık'ı aç.
   macOS "Apple doğrulayamadı" derse "Bitti"ye bas, sonra:
   Sistem Ayarları > Gizlilik ve Güvenlik > aşağı kaydır >
   "Adacık engellendi" satırında "Yine de Aç"a bas ve parolanı gir.
   (Bu yalnızca bir kez gerekir. Uygulama ücretsiz ve açık kaynak olduğu
   için Apple'ın ücretli imzasını taşımıyor.)

3) Açılan hoş geldin penceresini oku ve "Başla"ya bas.
   - Çentikli MacBook'ta: fareyi kamera çentiğine götür.
   - Çentiksiz Mac'te: fareyi menü çubuğunun ortasındaki siyah kapsüle götür.

Gereksinim: macOS 14 Sonoma veya üzeri (Apple Silicon ve Intel).
Ayarlar ve kaldırma: menü çubuğundaki kapsül simgesi.
TXT
rm -f "docs/Adacik.dmg"
hdiutil create -volname "Adacık Kurulum" -srcfolder "$STAGE" -ov -format UDZO -fs HFS+ "docs/Adacik.dmg" >/dev/null
echo "Kurulum: docs/Adacik.dmg ($(du -h docs/Adacik.dmg | cut -f1))"
