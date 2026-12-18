import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WOMCore

struct ProgramEditorItem: Identifiable {
    var id: UUID { program.id }
    var program: ProgramConfig
    var isNew: Bool
}

struct BottleDetailView: View {
    @EnvironmentObject var model: AppModel
    let bottleID: UUID

    @State private var editingProgram: ProgramEditorItem?
    @State private var showSettings = false
    @State private var shortcuts: [ShortcutScanner.Shortcut] = []
    @State private var isDropTargeted = false
    @State private var showSetupLog = false
    @State private var programToDelete: ProgramConfig?

    var body: some View {
        if let bottle = model.bottle(bottleID) {
            content(bottle)
        } else {
            Text("Ortam bulunamadı").foregroundStyle(.secondary)
        }
    }

    private func content(_ bottle: Bottle) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header(bottle)
                if let activity = model.bottleActivity[bottle.id] {
                    activityCard(bottle, activity: activity)
                } else if !bottle.hasPrefix {
                    notInitializedCard(bottle)
                }
                actionBar(bottle)
                dropZone(bottle)
                runningSection(bottle)
                programsSection(bottle)
                shortcutsSection(bottle)
            }
            .padding(24)
            .frame(maxWidth: 980, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onDrop(of: [UTType.fileURL], isTargeted: $isDropTargeted) { providers in
            DropHelper.loadFileURL(from: providers) { url in
                model.requestRun(url, preferredBottle: bottle.id)
            }
        }
        .sheet(item: $editingProgram) { item in
            ProgramEditorSheet(bottleID: bottle.id, program: item.program, isNew: item.isNew)
                .environmentObject(model)
        }
        .sheet(isPresented: $showSettings) {
            BottleSettingsSheet(bottle: bottle)
                .environmentObject(model)
        }
        .confirmationDialog(
            "Program listeden kaldırılsın mı?",
            isPresented: Binding(get: { programToDelete != nil }, set: { if !$0 { programToDelete = nil } }),
            presenting: programToDelete
        ) { program in
            Button("\(program.name) kaldır", role: .destructive) {
                model.deleteProgram(program, from: bottle.id)
            }
        } message: { _ in
            Text("Yalnızca kayıtlı yapılandırma silinir; .exe dosyanıza dokunulmaz.")
        }
        .task(id: "\(bottle.hasPrefix)-\(model.runningCount)") {
            shortcuts = ShortcutScanner.shortcuts(in: bottle)
        }
        .navigationTitle(bottle.name)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    model.chooseAndRun(in: bottle)
                } label: {
                    Label("Program Çalıştır", systemImage: "play.fill")
                }
                .help("Bir .exe / .msi seçip bu ortamda çalıştır (⌘O)")

                Button {
                    showSettings = true
                } label: {
                    Label("Ortam Ayarları", systemImage: "slider.horizontal.3")
                }
                .help("Windows sürümü, Retina, DPI, ortam değişkenleri…")
            }
        }
    }

    // MARK: Başlık

    private func header(_ bottle: Bottle) -> some View {
        HStack(alignment: .center, spacing: 16) {
            ZStack {
                RoundedRectangle(cornerRadius: 14)
                    .fill(LinearGradient(colors: [Color.accentColor, Color.accentColor.opacity(0.6)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 58, height: 58)
                Image(systemName: "macwindow")
                    .font(.system(size: 26, weight: .medium))
                    .foregroundStyle(.white)
            }
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Text(bottle.name)
                        .font(.title.bold())
                    if model.settings.defaultBottleID == bottle.id {
                        Badge(text: "Varsayılan", color: .yellow, systemImage: "star.fill")
                    }
                }
                HStack(spacing: 6) {
                    Badge(text: bottle.windowsVersion.displayName, color: .accentColor, systemImage: "display")
                    Badge(text: model.engineName(for: bottle), color: .purple, systemImage: "cpu")
                    if bottle.settings.retinaMode {
                        Badge(text: "Retina", color: .teal, systemImage: "sparkles")
                    }
                }
                Text(bottle.url.path)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
            }
            Spacer()
        }
    }

    private func activityCard(_ bottle: Bottle, activity: String) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text(activity).font(.callout.weight(.medium))
                    Spacer()
                    Button(showSetupLog ? "Ayrıntıları Gizle" : "Ayrıntılar") { showSetupLog.toggle() }
                        .buttonStyle(.link)
                }
                if showSetupLog {
                    ScrollView {
                        Text(model.setupLog(for: bottle).suffix(200).joined(separator: "\n"))
                            .font(.system(size: 10.5, design: .monospaced))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                    .frame(height: 140)
                }
            }
            .padding(12)
        }
    }

    private func notInitializedCard(_ bottle: Bottle) -> some View {
        Card {
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Bu ortam henüz hazırlanmamış").font(.callout.weight(.medium))
                    Text("Wine prefix'i oluşturulmadı ya da kurulum yarıda kaldı.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Şimdi Hazırla") {
                    if let engine = model.engine(for: bottle) {
                        model.initialize(bottle, engine: engine)
                    } else {
                        model.show(WOMError.noEngine)
                    }
                }
            }
            .padding(12)
        }
    }

    // MARK: Eylemler

    private func actionBar(_ bottle: Bottle) -> some View {
        HStack(spacing: 10) {
            Button {
                model.chooseAndRun(in: bottle)
            } label: {
                Label("Program Çalıştır…", systemImage: "play.fill")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)

            Button {
                SystemActions.open(bottle.driveC)
            } label: {
                Label("C: Sürücüsü", systemImage: "internaldrive")
            }
            .controlSize(.large)

            Button {
                model.openTerminal(for: bottle)
            } label: {
                Label("Terminal", systemImage: "terminal")
            }
            .controlSize(.large)

            Menu {
                ForEach(WineTool.allCases) { tool in
                    Button {
                        model.runTool(tool, in: bottle)
                    } label: {
                        Label(tool.title, systemImage: tool.symbol)
                    }
                }
            } label: {
                Label("Windows Araçları", systemImage: "wrench.and.screwdriver")
            }
            .controlSize(.large)
            .fixedSize()

            Spacer()

            Button(role: .destructive) {
                model.killAll(in: bottle)
            } label: {
                Label("Tümünü Durdur", systemImage: "stop.circle")
            }
            .controlSize(.large)
            .help("Bu ortamdaki tüm Windows süreçlerini sonlandır (wineserver -k)")
        }
    }

    private func dropZone(_ bottle: Bottle) -> some View {
        HStack(spacing: 14) {
            Image(systemName: "arrow.down.doc")
                .font(.system(size: 26))
                .foregroundStyle(isDropTargeted ? Color.accentColor : .secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text("Test etmek istediğiniz .exe / .msi dosyasını buraya sürükleyin")
                    .font(.callout.weight(.medium))
                Text("x64 ve x86 Windows programları, kurulum paketleri (.msi), toplu iş dosyaları (.bat) ve kısayollar (.lnk) desteklenir.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                .foregroundStyle(isDropTargeted ? Color.accentColor : Color.secondary.opacity(0.5))
        )
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(isDropTargeted ? Color.accentColor.opacity(0.08) : Color.clear)
        )
    }

    // MARK: Çalışanlar

    @ViewBuilder
    private func runningSection(_ bottle: Bottle) -> some View {
        let running = model.runningSessions(in: bottle)
        if !running.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(title: "Çalışan Programlar", systemImage: "bolt.fill")
                Card {
                    ForEach(Array(running.enumerated()), id: \.element.id) { index, session in
                        if index > 0 { Divider() }
                        RunningSessionRow(session: session)
                    }
                }
            }
        }
    }

    // MARK: Kayıtlı programlar

    private func programsSection(_ bottle: Bottle) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Kayıtlı Programlar", systemImage: "hammer") {
                Button {
                    guard let url = SystemActions.chooseWindowsFile() else { return }
                    editingProgram = ProgramEditorItem(
                        program: ProgramConfig(name: url.deletingPathExtension().lastPathComponent, path: url.path),
                        isNew: true
                    )
                } label: {
                    Label("Program Ekle", systemImage: "plus")
                }
            }
            if bottle.programs.isEmpty {
                Card {
                    Text("Geliştirdiğiniz programı kaydedin: argümanları, çalışma klasörünü, ortam değişkenlerini ve WINEDEBUG ayarını saklayın, tek tıkla yeniden çalıştırın. \"Dosya değişince yeniden başlat\" seçeneğiyle her derlemeden sonra otomatik açılır.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                Card {
                    ForEach(Array(bottle.programs.enumerated()), id: \.element.id) { index, program in
                        if index > 0 { Divider() }
                        ProgramRow(program: program, bottleID: bottle.id,
                                   onEdit: { editingProgram = ProgramEditorItem(program: program, isNew: false) },
                                   onDelete: { programToDelete = program })
                    }
                }
            }
        }
    }

    // MARK: Kısayollar

    @ViewBuilder
    private func shortcutsSection(_ bottle: Bottle) -> some View {
        if !shortcuts.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(title: "Kurulu Uygulamalar", systemImage: "square.grid.2x2")
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 10)], spacing: 10) {
                    ForEach(shortcuts) { shortcut in
                        Button {
                            model.runShortcut(shortcut, in: bottle)
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "app.dashed")
                                    .font(.title3)
                                    .foregroundStyle(Color.accentColor)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(shortcut.name).lineLimit(1)
                                    Text(shortcut.category).font(.caption2).foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor)))
                            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.primary.opacity(0.08)))
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button("Çalıştır") { model.runShortcut(shortcut, in: bottle) }
                            Button("Finder'da Göster") { SystemActions.revealInFinder(shortcut.url) }
                        }
                    }
                }
            }
        }
    }
}

struct RunningSessionRow: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var session: RunSession

    var body: some View {
        HStack(spacing: 10) {
            Circle().fill(Color.green).frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 1) {
                Text(session.title).font(.callout.weight(.medium))
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    Text("\(Formatters.duration(session.duration)) · \(session.lines.count) satır günlük")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button("Günlük") { model.showLog(session) }
            Button("Durdur") { model.stop(session) }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}

struct ProgramRow: View {
    @EnvironmentObject var model: AppModel
    let program: ProgramConfig
    let bottleID: UUID
    let onEdit: () -> Void
    let onDelete: () -> Void

    var body: some View {
        let running = model.runningSession(for: program)
        HStack(spacing: 12) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: program.path))
                .resizable()
                .frame(width: 32, height: 32)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(program.name).font(.body.weight(.semibold))
                    if program.watchForChanges {
                        Badge(text: "izleniyor", color: .blue, systemImage: "eye")
                            .help("Dosya değişince (yeniden derleme) program otomatik yeniden başlatılır.")
                    }
                    if let code = program.lastExitCode, running == nil {
                        ExitCodeBadge(code: code)
                    }
                    if !program.fileExists {
                        Badge(text: "dosya yok", color: .orange, systemImage: "questionmark.folder")
                    }
                }
                Text(program.path)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if !program.arguments.isEmpty {
                    Text(program.arguments)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            Spacer(minLength: 8)
            if let lastRun = program.lastRunAt {
                Text(Formatters.relativeDate(lastRun))
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            if let session = model.lastSession(for: program) {
                Button {
                    model.showLog(session)
                } label: {
                    Image(systemName: "text.alignleft")
                }
                .help("Son çalıştırmanın günlüğü")
            }
            Button(action: onEdit) {
                Image(systemName: "pencil")
            }
            .help("Düzenle")
            if let running {
                Button {
                    model.stop(running)
                } label: {
                    Label("Durdur", systemImage: "stop.fill")
                }
                .tint(.red)
            } else {
                Button {
                    model.run(program, in: bottleID)
                } label: {
                    Label("Çalıştır", systemImage: "play.fill")
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            if running == nil { model.run(program, in: bottleID) }
        }
        .contextMenu {
            Button("Çalıştır") { model.run(program, in: bottleID) }
            Button("Düzenle…") { onEdit() }
            Divider()
            Button("Finder'da Göster") { SystemActions.revealInFinder(program.fileURL) }
            Button("Komut Satırını Kopyala") {
                if let bottle = model.bottle(bottleID), let engine = model.engine(for: bottle) {
                    let launch = WineLaunch.forProgram(program, bottle: bottle, engine: engine, defaultWineDebug: model.settings.defaultWineDebug)
                    SystemActions.copyToPasteboard(launch.commandLine)
                }
            }
            Button("wom Komutunu Kopyala") {
                let bottleName = model.bottle(bottleID)?.name ?? ""
                var parts = ["wom", "run", "-b", ShellWords.posixQuote(bottleName)]
                if let debug = program.wineDebug { parts += ["-d", ShellWords.posixQuote(debug)] }
                parts.append(ShellWords.posixQuote(program.path))
                parts += program.argumentList.map(ShellWords.posixQuote)
                SystemActions.copyToPasteboard(parts.joined(separator: " "))
            }
            Divider()
            Button("Kaldır…", role: .destructive) { onDelete() }
        }
    }
}
