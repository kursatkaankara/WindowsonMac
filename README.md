<p align="center">
  <img src="docs/icon.png" width="128" alt="WindowsOnMac ikonu">
</p>

<h1 align="center">WindowsOnMac</h1>

<p align="center">
  Windows (x64 / x86) uygulamalarınızı Mac'inizde çalıştırın ve test edin.<br>
  Sanal makine yok, Windows lisansı yok: <a href="https://www.winehq.org">Wine</a> + Rosetta 2.
</p>

<p align="center">
  <a href="https://github.com/kursatkaankara/WindowsonMac/releases/latest/download/WindowsOnMac.dmg"><b>⬇︎ WindowsOnMac.dmg (son sürüm)</b></a>
  &nbsp;·&nbsp;
  <a href="https://github.com/kursatkaankara/WindowsonMac/releases">Tüm sürümler</a>
</p>

---

## Ne işe yarar?

WindowsOnMac, kendi geliştirdiğiniz Windows uygulamalarını MacBook üzerinde hızlıca denemek için yazılmış bir macOS uygulamasıdır. `.exe` dosyanızı pencereye sürükleyin; program Wine üzerinde açılır, stdout/stderr çıktısı ve Wine günlükleri canlı akar, program kapanınca çıkış kodunu görürsünüz.

| | |
|---|---|
| **Ortamlar (bottle)** | Her ortam kendi `C:` sürücüsü ve kayıt defteri olan ayrı bir Windows'tur. Windows 11/10/8.1/7/XP sürümü, Retina, DPI ve ⌘=Ctrl ayarı ortam başına seçilir. |
| **Kayıtlı programlar** | Argümanlar, çalışma klasörü, ortam değişkenleri, `WINEDEBUG` ve DLL override'ları saklanır; tek tıkla yeniden çalıştırılır. |
| **Derlemede otomatik yeniden başlat** | "Dosya değişince yeniden başlat" açıkken `.exe` her yeniden derlendiğinde program kendiliğinden kapanıp yeniden açılır. |
| **Canlı günlük konsolu** | stdout/stderr ve Wine günlükleri renkli, süzülebilir, kaydedilebilir. Her çalıştırma `~/Library/Logs/WindowsOnMac` altına da yazılır. |
| **Hazır WINEDEBUG ayarları** | Çökme analizi (`+seh`), DLL yükleme (`+loaddll`), eksik modül, relay… |
| **`wom` komut satırı aracı** | Derleme betiklerinden çalıştırın; program hangi çıkış koduyla kapanırsa `wom` da onunla çıkar. |
| **Wine motoru yönetimi** | Wine Stable/Devel/Staging tek tıkla indirilip kurulur. Var olan kurulumlar (Homebrew, `/Applications/Wine*.app`) otomatik bulunur. |
| **Finder entegrasyonu** | `.exe`, `.msi`, `.bat`, `.lnk` dosyaları için *Birlikte Aç → WindowsOnMac*. |
| **Güncelleme denetimi** | Yeni sürümler GitHub Releases üzerinden denetlenir; uygulama içinde bildirilir. |

## Ekran görüntüleri

<p align="center">
  <img src="docs/screenshots/ortam.png" width="720" alt="Ortam ekranı: kayıtlı programlar, sürükle-bırak alanı ve Windows araçları">
</p>

| Canlı günlük konsolu | Wine motorları |
|---|---|
| <img src="docs/screenshots/gunluk.png" alt="Çalıştırma günlüğü: komut satırı, stdout/stderr ve çıkış kodu"> | <img src="docs/screenshots/motorlar.png" alt="Wine motorları: Rosetta durumu, kurulu ve indirilebilir motorlar"> |
| **İlk açılış** | **MinGW ile derlenmiş Win32 x64 GUI, macOS'ta** |
| <img src="docs/screenshots/hosgeldin.png" alt="İlk açılış adımları"> | <img src="docs/screenshots/win32-gui.png" alt="Wine üzerinde çalışan Win32 x64 penceresi"> |

<sub>Görüntüler GitHub Actions'taki uçtan uca testten (macOS 15, Apple Silicon, Wine Stable 11.0) otomatik alınmıştır.</sub>

## Kurulum

1. **[WindowsOnMac.dmg](https://github.com/kursatkaankara/WindowsonMac/releases/latest/download/WindowsOnMac.dmg)** dosyasını indirin, açın ve uygulamayı **Applications** klasörüne sürükleyin.
2. **İlk açılış:** Uygulama Apple Developer ID ile imzalanmadığı (ad-hoc imzalı) için macOS bir uyarı gösterir:
   - **macOS 15 Sequoia ve sonrası:** Uygulamayı bir kez açmayı deneyin, sonra *Sistem Ayarları → Gizlilik ve Güvenlik* bölümünde **Yine de Aç**'a basın.
   - **macOS 13–14:** Finder'da uygulamaya sağ tıklayın → **Aç** → **Aç**.
   - **Terminal ile:** `xattr -dr com.apple.quarantine /Applications/WindowsOnMac.app`
3. Uygulamadaki adımları izleyin:
   1. **Rosetta 2** (yalnızca Apple Silicon): tek tıkla kurulur, yönetici parolası ister.
   2. **Wine motoru:** önerilen sürüm (~220 MB) indirilip `~/Library/Application Support/WindowsOnMac/Engines` altına kurulur.
   3. **İlk ortam:** örneğin "Test", Windows 10.
4. `.exe` dosyanızı pencereye sürükleyin. 🎉

**Gereksinimler:** macOS 13 Ventura veya sonrası · Apple Silicon (M1–M4) ya da Intel Mac.

## Geliştirici iş akışı

### Uygulama içinden

1. Ortamı seçin → **Kayıtlı Programlar → Program Ekle**.
2. Derleme çıktınızı seçin (örn. `bin/Release/net8.0/win-x64/publish/App.exe`).
3. Argümanları, `WINEDEBUG` ayarını ve ortam değişkenlerini girin; **Dosya değişince yeniden başlat**'ı açın.
4. **Kaydet ve Çalıştır.** Bundan sonra her derlemede program kendiliğinden yeniden açılır; günlükler *Çalışanlar ve Günlükler* ekranında görünür.

### Komut satırından (`wom`)

Uygulama menüsünden **Komut Satırı Aracını Yükle…** deyin (`/usr/local/bin/wom` bağlantısı oluşturulur).

```bash
# .NET uygulamasını Mac'te Windows için derleyip doğrudan test etmek
dotnet publish -c Release -r win-x64 --self-contained
wom run -b Test ./bin/Release/net8.0/win-x64/publish/App.exe --selftest
echo "çıkış kodu: $?"          # programın kendi çıkış kodu

# Çökme analizi: istisnalar + DLL yüklemeleri, günlük dosyaya da yazılır
wom run -d fixme-all,+seh,+loaddll --log crash.log App.exe

# Ortam değişkeni ve çalışma klasörü
wom run -e MY_APP_ENV=Test -C ~/proje/veri App.exe

# Kurulum paketini test etmek (yeni, temiz bir ortamda)
wom create "Temiz Kurulum" --windows win11
wom run -b "Temiz Kurulum" Setup.msi

# Ortamın Wine ayarlarını kabuğa aktarıp wine'ı doğrudan kullanmak
eval "$(wom env -b Test)"
wine cmd /c ver
```

Tüm komutlar için `wom help`:

```
wom run [-b ortam] [-d WINEDEBUG] [-e K=V]... [-C klasör] [--dll override] [--log dosya] <dosya> [argümanlar...]
wom bottles | create <ad> [--windows win10] [--engine no] | delete <ad> --yes | default-bottle <ad>
wom path | env | kill [-b ortam]
wom engines | install-engine [stable|devel|staging] [--list] | add-engine <yol> | default-engine <no>
wom winecfg | regedit | taskmgr | control | cmd | uninstaller | explorer | notepad | winver [-b ortam]
```

### Hangi uygulamalar çalışır?

Wine, Windows API'lerini macOS'ta yeniden uygular; uyumluluk uygulamaya göre değişir:

- ✅ **Genelde iyi:** Win32/WinForms, konsol uygulamaları, C/C++ (MSVC, MinGW), Delphi, self-contained .NET 6/7/8/9 uygulamaları, Qt, Electron'un çoğu.
- ✅ **.NET Framework:** Wine Mono pakete dahildir; çoğu WinForms uygulaması ek kurulum olmadan açılır.
- ⚠️ **Kısmen:** WPF (yazılımla çizim), DirectX 9–11 (wined3d/OpenGL üzerinden), MSI kurulumları.
- ❌ **Çalışmaz:** Çekirdek sürücüleri, bazı kopya korumaları ve anti-cheat sistemleri, Windows'a özgü donanım erişimi.

> **İpucu:** Programınız Wine'da çalışmıyorsa *Çökme analizi* (`+seh`) ve *Eksik modül* (`+module,+loaddll`) WINEDEBUG ayarları sorunun büyük kısmını gösterir. Wine, gerçek Windows'un yerini tutmaz; sürüm öncesi son testi gerçek Windows'ta yapın.

## Nasıl çalışır?

```
WindowsOnMac.app (SwiftUI, universal)
 ├─ WOMCore          Ortamlar, motorlar, süreç çalıştırma (Foundation)
 └─ wom              Komut satırı aracı (aynı çekirdek)
        │  WINEPREFIX=…/Bottles/<ortam>  WINEDEBUG=…  WINEDLLOVERRIDES=…
        ▼
 Wine (x86_64, wow64)  ──Rosetta 2──▶  Apple Silicon
        │
        ▼
 Windows programınız (x64 / x86)
```

- Wine paketleri: [Gcenx/macOS_Wine_builds](https://github.com/Gcenx/macOS_Wine_builds). Homebrew'daki `wine-stable` / `wine@devel` cask'ları da bu paketleri kullanır. Paketler x86_64'tür; Apple Silicon'da Rosetta 2 ile çalışır. 32 bit Windows programları wow64 sayesinde desteklenir.
- Disk düzeni:
  - `~/Library/Application Support/WindowsOnMac/Bottles/<ortam>/`: Wine prefix'i (`drive_c`, `system.reg`…) ve `WindowsOnMac-bottle.json`
  - `~/Library/Application Support/WindowsOnMac/Engines/`: indirilen Wine motorları
  - `~/Library/Application Support/WindowsOnMac/settings.json`: uygulama ile `wom`'un paylaştığı ayarlar
  - `~/Library/Logs/WindowsOnMac/`: çalıştırma günlükleri

## Kaynaktan derleme

```bash
git clone https://github.com/kursatkaankara/WindowsonMac.git
cd WindowsonMac
swift build                     # uygulama + wom (macOS 13+, Xcode 15+)
swift test                      # birim testleri (çekirdek Linux'ta da test edilir)
scripts/build-app.sh            # dist/WindowsOnMac.app, .dmg, .zip (universal)
open dist/WindowsOnMac.app
```

## Sürüm yayınlama

Sürümler GitHub Actions ile otomatik derlenip **Releases** sayfasına yüklenir (`.github/workflows/release.yml`):

1. `VERSION` dosyasındaki sürümü artırın (örn. `1.1.0`) ve deponun varsayılan dalına gönderin. `v1.1.0` etiketi ve GitHub Release otomatik oluşturulur; `WindowsOnMac.dmg`, `.zip` ve `SHA256SUMS.txt` eklenir. (O sürüm zaten yayınlanmışsa iş hiçbir şey yapmadan biter.)
2. Ya da etiketi elle gönderin: `git tag v1.1.0 && git push origin v1.1.0`

Her gönderimde iki iş akışı çalışır:

- **CI:** uygulamayı macOS'ta universal olarak derler, birim testlerini macOS ve Linux'ta çalıştırır, DMG'yi doğrulayıp *artifact* olarak saklar.
- **E2E (uçtan uca):** `Tests/e2e` altındaki C programlarını MinGW ile gerçek Windows x64 `.exe` dosyalarına derler; macOS'ta `wom install-engine` ile Wine'ı indirir, `wom create` ile ortam kurar, konsol programının çıktısını / argümanlarını / ortam değişkenini / Windows sürümünü / çıkış kodunu, `cmd.exe`'yi ve Win32 GUI penceresini doğrular, uygulamanın ekran görüntülerini *artifact* olarak saklar.

Uygulama açılışta GitHub Releases'taki en yeni sürümü denetler ve yeni sürüm varsa bildirir. Son sürümün DMG'si her zaman şu adrestedir:
`https://github.com/kursatkaankara/WindowsonMac/releases/latest/download/WindowsOnMac.dmg`

## Sık sorulanlar

**"WindowsOnMac hasarlı, Çöp Sepeti'ne taşıyın" uyarısı alıyorum.**
Bu, internetten indirilen ve notarize edilmemiş uygulamalarda Gatekeeper'ın verdiği uyarıdır. `xattr -dr com.apple.quarantine /Applications/WindowsOnMac.app` komutu sorunu giderir.

**Wine motoru indirilemiyor.**
Paket listesi GitHub API'sinden alınır. Ağ kısıtlıysa paketi [buradan](https://github.com/Gcenx/macOS_Wine_builds/releases) elle indirip *Wine Motorları → Ekle → Arşivden Kur…* ile kurabilirsiniz. Homebrew kullanıyorsanız `brew install --cask --no-quarantine wine-stable` sonrası motor otomatik bulunur.

**Program penceresi bulanık görünüyor.**
*Ortam Ayarları → Retina modu*'nu açın; gerekiyorsa DPI'yı %150–200 yapın.

**Kopyala / yapıştır çalışmıyor.**
*⌘ tuşu Ctrl gibi davransın* ayarı açıkken ⌘C / ⌘V kullanabilirsiniz (varsayılan olarak açık).

---

WindowsOnMac, Microsoft ile bağlantılı değildir. Wine, [LGPL](https://www.winehq.org/license) lisanslı açık kaynak bir projedir.
