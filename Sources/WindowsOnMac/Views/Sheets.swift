import AppKit
import SwiftUI
import WOMCore

// MARK: - Yeni ortam

struct NewBottleSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var windowsVersion: WindowsVersion = .win10
    @State private var engineID: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Yeni Windows Ortamı")
                .font(.title2.bold())
            Text("Her ortam (Wine prefix) kendi C: sürücüsü, kayıt defteri ve kurulu programlarıyla ayrı bir Windows'tur. Farklı Windows sürümlerini ya da temiz kurulum senaryolarını ayrı ortamlarda test edebilirsiniz.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Form {
                TextField("Ad", text: $name, prompt: Text("ör. Test, Temiz Kurulum, Win7 Uyumluluk"))
                Picker("Windows sürümü", selection: $windowsVersion) {
                    ForEach(WindowsVersion.allCases) { version in
                        Text(version.displayName).tag(version)
                    }
                }
                Picker("Wine motoru", selection: $engineID) {
                    ForEach(model.engines) { engine in
                        Text(engine.displayName).tag(engine.id)
                    }
                }
            }
            .formStyle(.grouped)
            .frame(minHeight: 170)

            HStack {
                if model.engines.isEmpty {
                    Label("Önce bir Wine motoru kurun.", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                        .font(.callout)
                }
                Spacer()
                Button("İptal") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Oluştur") {
                    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    model.createBottle(name: trimmed.isEmpty ? "Ortam \(model.bottles.count + 1)" : trimmed,
                                       windowsVersion: windowsVersion,
                                       engineID: engineID.isEmpty ? nil : engineID)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(model.engines.isEmpty)
            }
        }
        .padding(22)
        .frame(width: 520)
        .onAppear {
            engineID = model.defaultEngine?.id ?? ""
            if name.isEmpty {
                name = model.bottles.isEmpty ? "Varsayılan" : ""
            }
        }
    }
}

// MARK: - Dosya çalıştır

struct RunFileSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    let request: RunRequest
    @State private var bottleID: UUID?
    @State private var arguments = ""
    @State private var wineDebug: String?
    @State private var saveAsProgram = true
    @State private var watch = false

    private var fileURL: URL { request.fileURL }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: fileURL.path))
                    .resizable()
                    .frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(fileURL.lastPathComponent)
                        .font(.title3.bold())
                    Text(fileURL.deletingLastPathComponent().path)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }

            if model.bottles.isEmpty {
                Label("Önce bir ortam oluşturmanız gerekiyor.", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
            }

            Form {
                Picker("Ortam", selection: $bottleID) {
                    ForEach(model.bottles) { bottle in
                        Text("\(bottle.name) (\(bottle.windowsVersion.displayName))").tag(Optional(bottle.id))
                    }
                }
                TextField("Argümanlar", text: $arguments, prompt: Text("ör. --config test.json /verbose"))
                    .font(.system(.body, design: .monospaced))
                WineDebugField(value: $wineDebug, inheritLabel: "Varsayılan (\(model.settings.defaultWineDebug))")
                if isExecutable {
                    Toggle("Kayıtlı programlara ekle", isOn: $saveAsProgram)
                    Toggle("Dosya değişince yeniden başlat (derleme sonrası)", isOn: $watch)
                        .disabled(!saveAsProgram)
                }
            }
            .formStyle(.grouped)

            HStack {
                if !WineCommandBuilder.isRunnable(fileURL) {
                    Label("Bu dosya türü Wine'ın 'start' komutuyla açılacak.", systemImage: "info.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("İptal") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                if model.bottles.isEmpty {
                    Button("Ortam Oluştur…") {
                        dismiss()
                        model.showNewBottle = true
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.engines.isEmpty)
                } else {
                    Button("Çalıştır") {
                        guard let bottleID else { return }
                        model.runFile(fileURL, in: bottleID, arguments: arguments, wineDebug: wineDebug,
                                      saveAsProgram: isExecutable && saveAsProgram, watch: watch && saveAsProgram)
                        dismiss()
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled(bottleID == nil)
                }
            }
        }
        .padding(22)
        .frame(width: 560)
        .onAppear {
            bottleID = request.bottleID ?? model.bottles.first?.id
            // Daha önce kaydedilmişse ayarlarını getir.
            if let bottleID, let existing = model.bottle(bottleID)?.programs.first(where: { $0.path == fileURL.path }) {
                arguments = existing.arguments
                wineDebug = existing.wineDebug
                watch = existing.watchForChanges
            }
            let ext = fileURL.pathExtension.lowercased()
            saveAsProgram = ext == "exe"
        }
    }

    private var isExecutable: Bool {
        ["exe", "com", "bat", "cmd"].contains(fileURL.pathExtension.lowercased())
    }
}

// MARK: - Program düzenleyici

struct ProgramEditorSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    let bottleID: UUID
    @State var program: ProgramConfig
    let isNew: Bool

    init(bottleID: UUID, program: ProgramConfig, isNew: Bool) {
        self.bottleID = bottleID
        self._program = State(initialValue: program)
        self.isNew = isNew
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(isNew ? "Program Ekle" : "Programı Düzenle")
                .font(.title2.bold())

            Form {
                Section {
                    TextField("Ad", text: $program.name)
                    HStack {
                        TextField("Dosya", text: $program.path)
                            .font(.system(.body, design: .monospaced))
                        Button("Seç…") {
                            if let url = SystemActions.chooseWindowsFile(startingAt: program.fileURL.deletingLastPathComponent()) {
                                program.path = url.path
                                if program.name.isEmpty { program.name = url.deletingPathExtension().lastPathComponent }
                            }
                        }
                    }
                    TextField("Argümanlar", text: $program.arguments, prompt: Text("ör. --port 8080 \"C:\\Veri\\test dosyası.txt\""))
                        .font(.system(.body, design: .monospaced))
                    HStack {
                        TextField("Çalışma klasörü", text: Binding(get: { program.workingDirectory ?? "" },
                                                                    set: { program.workingDirectory = $0.isEmpty ? nil : $0 }),
                                  prompt: Text("Boş: programın bulunduğu klasör"))
                            .font(.system(.body, design: .monospaced))
                        Button("Seç…") {
                            if let url = SystemActions.chooseDirectory(title: "Çalışma klasörünü seçin", startingAt: program.fileURL.deletingLastPathComponent()) {
                                program.workingDirectory = url.path
                            }
                        }
                    }
                    Toggle("Dosya değişince yeniden başlat (her derlemeden sonra otomatik aç)", isOn: $program.watchForChanges)
                }

                Section("Hata ayıklama") {
                    WineDebugField(value: $program.wineDebug, inheritLabel: "Ortam / genel ayarı kullan")
                    TextField("DLL override", text: $program.dllOverrides, prompt: Text("ör. d3d11,dxgi=n,b;msvcp140=n"))
                        .font(.system(.body, design: .monospaced))
                }

                Section("Ortam değişkenleri") {
                    EnvironmentEditor(variables: $program.environment)
                }
            }
            .formStyle(.grouped)
            .frame(minHeight: 420)

            HStack {
                if !isNew {
                    Button("Kaldır", role: .destructive) {
                        model.deleteProgram(program, from: bottleID)
                        dismiss()
                    }
                }
                Spacer()
                Button("İptal") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Kaydet") {
                    save()
                    dismiss()
                }
                Button("Kaydet ve Çalıştır") {
                    save()
                    dismiss()
                    let saved = program
                    let targetBottle = bottleID
                    Task { @MainActor in
                        AppModel.shared.run(saved, in: targetBottle)
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(program.path.isEmpty)
            }
        }
        .padding(22)
        .frame(width: 640)
    }

    private func save() {
        program.name = program.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if program.name.isEmpty {
            program.name = program.fileURL.deletingPathExtension().lastPathComponent
        }
        program.environment.removeAll { $0.key.trimmingCharacters(in: .whitespaces).isEmpty }
        model.upsertProgram(program, in: bottleID)
    }
}

// MARK: - Ortam ayarları

struct BottleSettingsSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    let original: Bottle
    @State private var bottle: Bottle
    @State private var engineID: String

    init(bottle: Bottle) {
        self.original = bottle
        self._bottle = State(initialValue: bottle)
        self._engineID = State(initialValue: bottle.engineID ?? "")
    }

    private static let dpiValues: [Int] = [96, 120, 144, 192]

    private static func dpiLabel(_ dpi: Int) -> String {
        "%\(dpi * 100 / 96) (\(dpi) DPI)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Ortam Ayarları")
                .font(.title2.bold())

            Form {
                Section("Genel") {
                    TextField("Ad", text: $bottle.name)
                    Picker("Windows sürümü", selection: $bottle.windowsVersion) {
                        ForEach(WindowsVersion.allCases) { version in
                            Text(version.displayName).tag(version)
                        }
                    }
                    Picker("Wine motoru", selection: $engineID) {
                        Text("Varsayılan motor").tag("")
                        ForEach(model.engines) { engine in
                            Text(engine.displayName).tag(engine.id)
                        }
                    }
                }

                Section("Görüntü ve klavye") {
                    Toggle("Retina modu (yüksek çözünürlük, daha keskin metin)", isOn: $bottle.settings.retinaMode)
                    Picker("Ölçek (DPI)", selection: $bottle.settings.dpi) {
                        ForEach(Self.dpiValues, id: \.self) { dpi in
                            Text(Self.dpiLabel(dpi)).tag(dpi)
                        }
                    }
                    Toggle("⌘ tuşu Ctrl gibi davransın (⌘C, ⌘V, ⌘S…)", isOn: $bottle.settings.commandAsControl)
                }

                Section("Hata ayıklama") {
                    WineDebugField(value: $bottle.settings.wineDebug, inheritLabel: "Genel ayarı kullan (\(model.settings.defaultWineDebug))")
                    TextField("DLL override", text: $bottle.settings.dllOverrides, prompt: Text("ör. d3d11,dxgi=n,b"))
                        .font(.system(.body, design: .monospaced))
                }

                Section("Ortam değişkenleri (tüm programlar)") {
                    EnvironmentEditor(variables: $bottle.settings.environment)
                }

                Section("Konum") {
                    LabeledContent("Prefix") {
                        Text(bottle.url.path)
                            .font(.caption)
                            .textSelection(.enabled)
                            .lineLimit(2)
                            .truncationMode(.middle)
                    }
                    HStack {
                        Button("Finder'da Göster") { SystemActions.revealInFinder(bottle.url) }
                        Button("Varsayılan Ortam Yap") { model.setDefaultBottle(original) }
                            .disabled(model.settings.defaultBottleID == original.id)
                    }
                }
            }
            .formStyle(.grouped)
            .frame(minHeight: 480)

            HStack {
                if needsApply {
                    Label("Windows sürümü / görüntü ayarları Wine'a uygulanacak.", systemImage: "arrow.triangle.2.circlepath")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("İptal") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Kaydet") {
                    var updated = bottle
                    updated.name = updated.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? original.name : updated.name
                    updated.engineID = engineID.isEmpty ? nil : engineID
                    updated.settings.environment.removeAll { $0.key.trimmingCharacters(in: .whitespaces).isEmpty }
                    if needsApply {
                        model.saveAndApply(updated)
                    } else {
                        model.save(updated)
                    }
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 640)
    }

    private var needsApply: Bool {
        bottle.windowsVersion != original.windowsVersion
            || bottle.settings.retinaMode != original.settings.retinaMode
            || bottle.settings.dpi != original.settings.dpi
            || bottle.settings.commandAsControl != original.settings.commandAsControl
    }
}
