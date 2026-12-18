import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WOMCore

/// Hiçbir şey seçili değilken: kurulum adımları (Rosetta → Wine → ilk ortam).
struct WelcomeView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(spacing: 16) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable()
                        .frame(width: 72, height: 72)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("WindowsOnMac")
                            .font(.largeTitle.bold())
                        Text("Windows (x64) uygulamalarınızı Mac'te çalıştırın ve test edin.")
                            .foregroundStyle(.secondary)
                    }
                }

                VStack(alignment: .leading, spacing: 14) {
                    if SystemInfo.isAppleSilicon {
                        StepCard(number: 1,
                                 title: "Rosetta 2",
                                 detail: "Wine, Apple Silicon üzerinde x86_64 kodunu Rosetta 2 ile çalıştırır.",
                                 done: model.isRosettaInstalled) {
                            if model.isInstallingRosetta {
                                ProgressView().controlSize(.small)
                            } else {
                                Button("Rosetta 2'yi Kur") { model.installRosetta() }
                            }
                        }
                    }

                    StepCard(number: SystemInfo.isAppleSilicon ? 2 : 1,
                             title: "Wine motoru",
                             detail: engineDetail,
                             done: !model.engines.isEmpty) {
                        EngineQuickInstall()
                    }

                    StepCard(number: SystemInfo.isAppleSilicon ? 3 : 2,
                             title: "İlk Windows ortamı",
                             detail: "Her ortam kendi C: sürücüsü ve kayıt defteri olan ayrı bir Windows kurulumudur.",
                             done: !model.bottles.isEmpty) {
                        Button("Ortam Oluştur…") { model.showNewBottle = true }
                            .disabled(model.engines.isEmpty)
                    }

                    StepCard(number: SystemInfo.isAppleSilicon ? 4 : 3,
                             title: "Programınızı çalıştırın",
                             detail: "Bir .exe / .msi dosyasını pencereye sürükleyin ya da Finder'da \"Birlikte Aç → WindowsOnMac\" deyin.",
                             done: false) {
                        Button("Program Seç…") { model.chooseAndRun(in: nil) }
                            .disabled(model.bottles.isEmpty)
                    }
                }

                GroupBox {
                    VStack(alignment: .leading, spacing: 6) {
                        Label("Geliştiriciler için ipuçları", systemImage: "hammer")
                            .font(.headline)
                        Text("• Programları kaydedin; argüman, ortam değişkeni ve WINEDEBUG ayarlarıyla tek tıkla yeniden çalıştırın.")
                        Text("• \"Dosya değişince yeniden başlat\" ile her derlemeden sonra programınız otomatik açılır.")
                        Text("• Çıkış kodu, stdout / stderr ve Wine günlükleri \"Çalışanlar ve Günlükler\" ekranında canlı görünür.")
                        Text("• Komut satırından: wom run ./bin/Release/net8.0/win-x64/publish/App.exe (Uygulama menüsü → Komut Satırı Aracını Yükle)")
                    }
                    .font(.callout)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(6)
                }
            }
            .padding(28)
            .frame(maxWidth: 760, alignment: .leading)
        }
        .onDrop(of: [UTType.fileURL], isTargeted: nil) { providers in
            DropHelper.loadFileURL(from: providers) { url in
                model.requestRun(url)
            }
        }
    }

    private var engineDetail: String {
        if let engine = model.defaultEngine {
            return "Kullanılacak motor: \(engine.displayName)"
        }
        return "Windows API'lerini macOS'ta sağlayan Wine'ın macOS sürümü indirilip uygulamanın klasörüne kurulur (~220 MB)."
    }
}

struct StepCard<Accessory: View>: View {
    let number: Int
    let title: String
    let detail: String
    let done: Bool
    @ViewBuilder var accessory: () -> Accessory

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            ZStack {
                Circle()
                    .fill(done ? Color.green : Color.accentColor.opacity(0.15))
                    .frame(width: 30, height: 30)
                if done {
                    Image(systemName: "checkmark")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                } else {
                    Text("\(number)")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                }
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(detail)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            if !done {
                accessory()
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary.opacity(0.08)))
    }
}

/// Önerilen Wine paketini tek tıkla kurma düğmesi / ilerleme göstergesi.
struct EngineQuickInstall: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        if let progress = model.installProgress {
            VStack(alignment: .trailing, spacing: 4) {
                if let fraction = progress.fraction {
                    ProgressView(value: fraction).frame(width: 160)
                } else {
                    ProgressView().controlSize(.small)
                }
                Text(progress.detail).font(.caption).foregroundStyle(.secondary)
            }
        } else {
            switch model.catalogState {
            case .loading, .idle:
                ProgressView().controlSize(.small)
                    .task { await model.loadCatalog() }
            case .failed:
                VStack(alignment: .trailing, spacing: 4) {
                    Button("Tekrar Dene") { Task { await model.loadCatalog() } }
                    Button("Diğer Seçenekler…") { model.selection = .engines }
                        .buttonStyle(.link)
                        .font(.caption)
                }
            case .loaded:
                if let download = model.recommendedDownload {
                    VStack(alignment: .trailing, spacing: 4) {
                        Button("\(download.displayName) Kur") { model.install(download) }
                            .buttonStyle(.borderedProminent)
                        Button("Diğer Seçenekler…") { model.selection = .engines }
                            .buttonStyle(.link)
                            .font(.caption)
                    }
                } else {
                    Button("Wine Motorları…") { model.selection = .engines }
                }
            }
        }
    }
}

enum DropHelper {
    /// Finder'dan sürüklenen ilk dosyanın URL'sini ana iş parçacığında verir.
    static func loadFileURL(from providers: [NSItemProvider], perform: @escaping (URL) -> Void) -> Bool {
        guard let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }) else {
            return false
        }
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
            var url: URL?
            if let data = item as? Data {
                url = URL(dataRepresentation: data, relativeTo: nil)
            } else if let itemURL = item as? URL {
                url = itemURL
            } else if let string = item as? String {
                url = URL(string: string)
            }
            guard let url else { return }
            DispatchQueue.main.async { perform(url) }
        }
        return true
    }
}
