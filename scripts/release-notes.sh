#!/usr/bin/env bash
# GitHub Release açıklamasını üretir. Kullanım: scripts/release-notes.sh <sürüm>
set -euo pipefail
VERSION="${1#v}"
REPO="${GITHUB_REPOSITORY:-kursatkaankara/WindowsonMac}"
PREV_TAG="$(git describe --tags --abbrev=0 --match 'v*' "HEAD^" 2>/dev/null || true)"

cat <<NOTES
## WindowsOnMac $VERSION

Windows (x64 / x86) uygulamalarınızı Wine ile doğrudan Mac'inizde çalıştırın ve test edin.

### İndir

| Dosya | Açıklama |
|---|---|
| **[WindowsOnMac.dmg](https://github.com/$REPO/releases/download/v$VERSION/WindowsOnMac.dmg)** | Önerilen. Açın, uygulamayı **Applications** klasörüne sürükleyin. |
| [WindowsOnMac.zip](https://github.com/$REPO/releases/download/v$VERSION/WindowsOnMac.zip) | Aynı uygulama, zip olarak. |
| SHA256SUMS.txt | Sağlama toplamları. |

- **Universal:** Apple Silicon (M1–M4) ve Intel Mac'ler
- **Gereksinim:** macOS 13 Ventura veya sonrası. Apple Silicon'da Rosetta 2 (uygulama içinden tek tıkla kurulur).

### İlk açılış (Gatekeeper)

Uygulama Apple Developer ID ile imzalanmadığı (ad-hoc imzalı) için macOS ilk açılışta uyarı verir:

- **macOS 15 Sequoia ve sonrası:** Uygulamayı bir kez açmayı deneyin → *Sistem Ayarları → Gizlilik ve Güvenlik* → **Yine de Aç**.
- **macOS 13–14:** Finder'da uygulamaya sağ tıklayın → **Aç** → **Aç**.
- **Terminal ile:** \`xattr -dr com.apple.quarantine /Applications/WindowsOnMac.app\`

### İlk kullanım

1. Rosetta 2'yi (Apple Silicon) ve önerilen Wine motorunu uygulama içinden kurun.
2. Bir ortam (Windows prefix) oluşturun.
3. \`.exe\` / \`.msi\` dosyanızı pencereye sürükleyin. Çıktı, Wine günlükleri ve çıkış kodu canlı görünür.

### Değişiklikler
NOTES

if [[ -n "$PREV_TAG" ]]; then
  git log --no-merges --pretty='- %s' "$PREV_TAG..HEAD"
else
  git log --no-merges --pretty='- %s' -n 40
fi
