import AppKit
import SwiftUI
import WOMCore

struct SettingsView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        TabView {
            GeneralSettingsTab()
                .tabItem { Label("Genel", systemImage: "gearshape") }
            DeveloperSettingsTab()
                .tabItem { Label("Geliştirici", systemImage: "hammer") }
            AboutTab()
                .tabItem { Label("Hakkında", systemImage: "info.circle") }
        }
        .frame(width: 560, height: 420)
    }
}

private struct GeneralSettingsTab: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        Form {
            Section("Güncellemeler") {
                Toggle("Açılışta yeni sürümleri denetle (GitHub Releases)", isOn: Binding(
                    get: { model.settings.checkForUpdates },
                    set: { model.settings.checkForUpdates = $0; model.saveSettings() }
                ))
                HStack {
                    Button("Şimdi Denetle") { Task { await model.checkForUpdates(manual: true) } }
                        .disabled(model.isCheckingForUpdates)
                    if model.isCheckingForUpdates {
                        ProgressView().controlSize(.small)
                    }
                    Spacer()
                    Button("Sürümler Sayfası") { SystemActions.open(AppUpdateChecker.releasesPage) }
                        .buttonStyle(.link)
                }
            }

            Section("Varsayılanlar") {
                Picker("Varsayılan ortam", selection: Binding(
                    get: { model.settings.defaultBottleID },
                    set: { model.settings.defaultBottleID = $0; model.saveSettings() }
                )) {
                    Text("Yok").tag(UUID?.none)
                    ForEach(model.bottles) { bottle in
                        Text(bottle.name).tag(Optional(bottle.id))
                    }
                }
                Picker("Varsayılan Wine motoru", selection: Binding(
                    get: { model.defaultEngine?.id ?? "" },
                    set: { model.settings.defaultEngineID = $0.isEmpty ? nil : $0; model.saveSettings() }
                )) {
                    if model.engines.isEmpty {
                        Text("Motor yok").tag("")
                    }
                    ForEach(model.engines) { engine in
                        Text(engine.displayName).tag(engine.id)
                    }
                }
            }

            Section("Klasörler") {
                folderRow("Ortamlar", WOMPaths.bottles)
                folderRow("Wine motorları", WOMPaths.engines)
                folderRow("Günlükler", WOMPaths.logs)
            }
        }
        .formStyle(.grouped)
    }

    private func folderRow(_ title: String, _ url: URL) -> some View {
        LabeledContent(title) {
            HStack {
                Text(url.path)
                    .font(.caption)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .foregroundStyle(.secondary)
                Button {
                    try? WOMPaths.ensureDirectory(url)
                    SystemActions.open(url)
                } label: {
                    Image(systemName: "folder")
                }
                .buttonStyle(.borderless)
            }
        }
    }
}

private struct DeveloperSettingsTab: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        Form {
            Section("Wine günlükleri") {
                WineDebugField(value: Binding(
                    get: { Optional(model.settings.defaultWineDebug) },
                    set: { model.settings.defaultWineDebug = $0 ?? WOMSettings.standardWineDebug; model.saveSettings() }
                ), inheritLabel: nil)
                Text("Program ve ortam düzeyinde ayrıca belirlenebilir. Ayrıntılı kanallar (+relay gibi) programı belirgin şekilde yavaşlatır.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Komut satırı aracı (wom)") {
                HStack {
                    if model.cliInstalled {
                        Label("\(SystemActions.cliInstallPath) yüklü", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    } else {
                        Text("Derleme betiklerinden ve Terminal'den programlarınızı test etmek için.")
                            .font(.callout)
                    }
                    Spacer()
                    Button(model.cliInstalled ? "Yeniden Yükle" : "Yükle…") { model.installCLI() }
                        .disabled(SystemActions.bundledCLI == nil)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Örnekler").font(.caption.weight(.semibold))
                    Group {
                        Text("dotnet publish -c Release -r win-x64 --self-contained")
                        Text("wom run -b Test ./bin/Release/net8.0/win-x64/publish/App.exe --selftest")
                        Text("echo \"çıkış kodu: $?\"")
                        Text("wom run -d +seh,+loaddll --log crash.log App.exe")
                    }
                    .font(.system(size: 11, design: .monospaced))
                    .textSelection(.enabled)
                    .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct AboutTab: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(spacing: 12) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 96, height: 96)
            Text("WindowsOnMac").font(.title.bold())
            Text("Sürüm \(model.appVersion)").foregroundStyle(.secondary)
            Text("Windows (x64) uygulamalarını Wine ile macOS'ta çalıştırır ve test etmenizi kolaylaştırır.")
                .multilineTextAlignment(.center)
                .font(.callout)
                .frame(maxWidth: 420)
            Text(SystemInfo.architectureDescription)
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack {
                Button("GitHub'da Sürümler") { SystemActions.open(AppUpdateChecker.releasesPage) }
                Button("Wine Projesi") { SystemActions.open(URL(string: "https://www.winehq.org")!) }
            }
            Text("Wine, LGPL lisanslı açık kaynak bir projedir. WindowsOnMac, Microsoft ile bağlantılı değildir.")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
