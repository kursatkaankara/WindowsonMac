import SwiftUI
import WOMCore

struct EnginesView: View {
    @EnvironmentObject var model: AppModel
    @State private var engineToRemove: WineEngine?
    @State private var versions: [String: String] = [:]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Wine Motorları")
                        .font(.largeTitle.bold())
                    Text("Wine, Windows API'lerini macOS üzerinde sağlayan uyumluluk katmanıdır. Windows programlarınız sanal makine olmadan, doğrudan Mac'inizde çalışır. Apple Silicon'da x86_64 kodu Rosetta 2 ile çevrilir.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if SystemInfo.isAppleSilicon {
                    rosettaCard
                }

                installedSection
                downloadSection
            }
            .padding(24)
            .frame(maxWidth: 900, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle("Wine Motorları")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    model.reload()
                    Task { await model.loadCatalog() }
                } label: {
                    Label("Yenile", systemImage: "arrow.clockwise")
                }
            }
        }
        .task {
            if model.catalogState == .idle { await model.loadCatalog() }
        }
        .confirmationDialog(
            "Motor kaldırılsın mı?",
            isPresented: Binding(get: { engineToRemove != nil }, set: { if !$0 { engineToRemove = nil } }),
            presenting: engineToRemove
        ) { engine in
            Button(engine.source == .managed ? "\(engine.displayName) sil" : "Listeden kaldır", role: .destructive) {
                model.remove(engine)
            }
        } message: { engine in
            Text(engine.source == .managed
                 ? "Motor dosyaları silinecek. Bu motoru kullanan ortamlar varsayılan motora geçer."
                 : "Motor yalnızca listeden kaldırılır; dosyalarına dokunulmaz.")
        }
    }

    private var rosettaCard: some View {
        Card {
            HStack(spacing: 12) {
                Image(systemName: model.isRosettaInstalled ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                    .font(.title2)
                    .foregroundStyle(model.isRosettaInstalled ? Color.green : Color.orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.isRosettaInstalled ? "Rosetta 2 kurulu" : "Rosetta 2 gerekli")
                        .font(.headline)
                    Text("Bu Mac: \(SystemInfo.architectureDescription)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if !model.isRosettaInstalled {
                    if model.isInstallingRosetta {
                        ProgressView().controlSize(.small)
                    } else {
                        Button("Rosetta 2'yi Kur") { model.installRosetta() }
                            .buttonStyle(.borderedProminent)
                    }
                }
            }
            .padding(14)
        }
    }

    private var installedSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Kurulu Motorlar", systemImage: "cpu") {
                Menu {
                    Button("Var Olan Kurulumu Ekle… (.app / klasör)") {
                        if let url = SystemActions.chooseEngineLocation() { model.addCustomEngine(url) }
                    }
                    Button("Arşivden Kur… (.tar.xz)") {
                        if let url = SystemActions.chooseArchive() { model.installArchive(url) }
                    }
                    Divider()
                    Button("Motor Klasörünü Finder'da Aç") {
                        try? WOMPaths.ensureDirectory(WOMPaths.engines)
                        SystemActions.open(WOMPaths.engines)
                    }
                } label: {
                    Label("Ekle", systemImage: "plus")
                }
                .fixedSize()
            }

            if model.engines.isEmpty {
                Card {
                    Text("Henüz Wine motoru yok. Aşağıdan bir sürüm indirin ya da /Applications'daki bir Wine kurulumunu ekleyin (ör. `brew install --cask wine-stable`).")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                Card {
                    ForEach(Array(model.engines.enumerated()), id: \.element.id) { index, engine in
                        if index > 0 { Divider() }
                        engineRow(engine)
                    }
                }
            }
        }
    }

    private func engineRow(_ engine: WineEngine) -> some View {
        let isDefault = model.defaultEngine?.id == engine.id
        return HStack(spacing: 12) {
            Image(systemName: "shippingbox.fill")
                .font(.title2)
                .foregroundStyle(Color.purple)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(engine.displayName).font(.body.weight(.semibold))
                    Badge(text: engine.source.displayName, color: .secondary)
                    if isDefault {
                        Badge(text: "Varsayılan", color: .yellow, systemImage: "star.fill")
                    }
                    if !engine.isAvailable {
                        Badge(text: "bulunamadı", color: .red)
                    }
                }
                Text(engine.binDirectory.path)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                if let version = versions[engine.id] {
                    Text(version)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            if !isDefault {
                Button("Varsayılan Yap") { model.setDefaultEngine(engine) }
            }
            Menu {
                Button("Finder'da Göster") { SystemActions.revealInFinder(engine.appBundle ?? engine.binDirectory) }
                Button("Sürümü Sorgula (wine --version)") {
                    Task {
                        let version = await BottleManager.wineVersion(engine: engine)
                        versions[engine.id] = version ?? "Sürüm alınamadı (Rosetta / izin sorunu olabilir)"
                    }
                }
                if engine.source == .managed || engine.source == .custom {
                    Divider()
                    Button(engine.source == .managed ? "Sil…" : "Listeden Kaldır…", role: .destructive) {
                        engineToRemove = engine
                    }
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var downloadSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "İndir", systemImage: "arrow.down.circle")

            if let progress = model.installProgress {
                Card {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("\(progress.title) kuruluyor").font(.headline)
                            Spacer()
                            Button("İptal") { model.cancelInstall() }
                        }
                        if let fraction = progress.fraction {
                            ProgressView(value: fraction)
                        } else {
                            ProgressView().progressViewStyle(.linear)
                        }
                        Text(progress.detail)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    .padding(14)
                }
            }

            switch model.catalogState {
            case .idle, .loading:
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Wine sürümleri GitHub'dan alınıyor…").foregroundStyle(.secondary)
                }
            case let .failed(message):
                Card {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Sürüm listesi alınamadı", systemImage: "wifi.exclamationmark")
                            .font(.headline)
                        Text(message).font(.caption).foregroundStyle(.secondary)
                        HStack {
                            Button("Tekrar Dene") { Task { await model.loadCatalog() } }
                            Button("Paketleri Tarayıcıda Aç") {
                                SystemActions.open(URL(string: "https://github.com/Gcenx/macOS_Wine_builds/releases")!)
                            }
                        }
                        Text("Paketi elle indirip \"Ekle → Arşivden Kur…\" ile de kurabilirsiniz.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(14)
                }
            case .loaded:
                if model.newestDownloads.isEmpty {
                    Text("İndirilebilir paket bulunamadı.").foregroundStyle(.secondary)
                } else {
                    Card {
                        ForEach(Array(model.newestDownloads.enumerated()), id: \.element.id) { index, download in
                            if index > 0 { Divider() }
                            downloadRow(download)
                        }
                    }
                }
                Text("Paketler: Gcenx/macOS_Wine_builds (Homebrew'daki wine-stable / wine@devel paketlerinin kaynağı). Wine Mono ve Gecko pakete dahildir; .NET Framework ve gömülü web içerikli uygulamalar ek kurulum olmadan çalışabilir.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func downloadRow(_ download: WineDownload) -> some View {
        let installed = model.engines.contains { $0.source == .managed && $0.binDirectory.path.contains("/\(WOMPaths.slug(download.folderName))/") }
        let isRecommended = model.recommendedDownload?.id == download.id
        return HStack(spacing: 12) {
            Image(systemName: "shippingbox")
                .font(.title2)
                .foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(download.displayName).font(.body.weight(.semibold))
                    if isRecommended {
                        Badge(text: "Önerilen", color: .green)
                    }
                    Text(ByteCountFormatter.string(fromByteCount: download.size, countStyle: .file))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text(download.channelDescription)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if installed {
                Label("Kurulu", systemImage: "checkmark")
                    .foregroundStyle(.green)
            } else {
                Button("Kur") { model.install(download) }
                    .disabled(model.isInstallingEngine)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }
}
