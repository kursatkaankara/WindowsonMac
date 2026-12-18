#!/usr/bin/env bash
# WindowsOnMac.app paketini derler ve dağıtım dosyalarını üretir.
#
# Kullanım: scripts/build-app.sh [sürüm] [derleme-no]
#   sürüm       Varsayılan: VERSION dosyası
#   derleme-no  Varsayılan: GITHUB_RUN_NUMBER ya da 1
#
# Çıktılar (dist/):
#   WindowsOnMac.app      Universal (Apple Silicon + Intel), ad-hoc imzalı
#   WindowsOnMac.dmg      Sürükle-bırak kurulum diski
#   WindowsOnMac.zip      Aynı uygulamanın zip'i
#   SHA256SUMS.txt        Sağlama toplamları
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

VERSION="${1:-$(tr -d '[:space:]' < VERSION)}"
VERSION="${VERSION#v}"
BUILD_NUMBER="${2:-${GITHUB_RUN_NUMBER:-1}}"
APP_NAME="WindowsOnMac"
DIST="$ROOT/dist"
APP="$DIST/$APP_NAME.app"
ARCH_FLAGS=(--arch arm64 --arch x86_64)
if [[ "${WOM_NATIVE_ONLY:-0}" == "1" ]]; then
  ARCH_FLAGS=()
fi

echo "==> WindowsOnMac $VERSION ($BUILD_NUMBER) derleniyor"

# CLI'nın gömülü sürümünü güncelle (Info.plist dışından çalıştırıldığında kullanılır).
VERSION_FILE="Sources/WOMCore/Version.swift"
cp "$VERSION_FILE" "$VERSION_FILE.bak"
trap 'mv -f "$ROOT/$VERSION_FILE.bak" "$ROOT/$VERSION_FILE"' EXIT
sed -i '' -e "s/public static let fallback = \".*\"/public static let fallback = \"$VERSION\"/" "$VERSION_FILE" 2>/dev/null \
  || sed -i -e "s/public static let fallback = \".*\"/public static let fallback = \"$VERSION\"/" "$VERSION_FILE"

swift build -c release ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"} --product WindowsOnMac
swift build -c release ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"} --product wom
BIN_DIR="$(swift build -c release ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"} --show-bin-path)"

echo "==> Uygulama paketi oluşturuluyor"
rm -rf "$DIST"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/WindowsOnMac" "$APP/Contents/MacOS/WindowsOnMac"
cp "$BIN_DIR/wom" "$APP/Contents/MacOS/wom"
sed -e "s/__VERSION__/$VERSION/g" -e "s/__BUILD__/$BUILD_NUMBER/g" Resources/Info.plist > "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
printf 'APPL????' > "$APP/Contents/PkgInfo"
plutil -lint "$APP/Contents/Info.plist"

echo "==> Mimari bilgisi"
lipo -info "$APP/Contents/MacOS/WindowsOnMac"
lipo -info "$APP/Contents/MacOS/wom"

echo "==> Ad-hoc imzalama"
codesign --force --sign - --timestamp=none "$APP/Contents/MacOS/wom"
codesign --force --sign - --timestamp=none "$APP"
codesign --verify --deep --strict --verbose=2 "$APP"

echo "==> ZIP"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$DIST/$APP_NAME.zip"

echo "==> DMG"
STAGING="$(mktemp -d)"
cp -R "$APP" "$STAGING/"
ln -s /Applications "$STAGING/Applications"
cat > "$STAGING/İlk Açılış - Oku.txt" <<'TXT'
WindowsOnMac kurulumu
=====================

1. WindowsOnMac.app'i Applications (Uygulamalar) klasörüne sürükleyin.

2. Uygulama Apple Developer ID ile imzalanmadığı için macOS ilk açılışta
   uyarı verir. Açmak için şu yollardan birini kullanın:

   a) Finder'da Uygulamalar klasöründe WindowsOnMac'e sağ tıklayın → Aç → Aç
      (macOS 14 ve öncesi).

   b) macOS 15 (Sequoia) ve sonrası: Uygulamayı bir kez açmayı deneyin, sonra
      Sistem Ayarları → Gizlilik ve Güvenlik → "Yine de Aç" düğmesine basın.

   c) Terminal'de:
      xattr -dr com.apple.quarantine /Applications/WindowsOnMac.app

3. Uygulama açılınca Rosetta 2'yi (Apple Silicon) ve Wine motorunu tek tıkla
   kurun, ardından bir ortam oluşturup .exe dosyanızı sürükleyin.
TXT
hdiutil create -volname "$APP_NAME $VERSION" -srcfolder "$STAGING" -ov -format UDZO -fs HFS+ "$DIST/$APP_NAME.dmg" >/dev/null
rm -rf "$STAGING"

echo "==> Sağlama toplamları"
(cd "$DIST" && shasum -a 256 "$APP_NAME.dmg" "$APP_NAME.zip" > SHA256SUMS.txt && cat SHA256SUMS.txt)

echo "==> Tamamlandı: $DIST"
ls -la "$DIST"
