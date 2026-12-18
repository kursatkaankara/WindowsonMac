import AppKit
import Foundation
import SwiftUI
import WOMCore

enum SidebarItem: Hashable {
    case bottle(UUID)
    case sessions
    case engines
}

struct AlertItem: Identifiable {
    let id = UUID()
    let title: String
    let message: String
}

/// Dosya açıldığında / sürüklendiğinde gösterilen "Çalıştır" penceresinin verisi.
struct RunRequest: Identifiable {
    let id = UUID()
    let fileURL: URL
    var bottleID: UUID?
}

enum CatalogState: Equatable {
    case idle
    case loading
    case loaded
    case failed(String)
}

struct EngineInstallProgress: Equatable {
    var title: String
    var fraction: Double?
    var detail: String
}

@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    @Published var settings: WOMSettings
    @Published private(set) var engines: [WineEngine] = []
    @Published private(set) var bottles: [Bottle] = []
    @Published var selection: SidebarItem?
    @Published private(set) var sessions: [RunSession] = []
    @Published var selectedSessionID: UUID?

    @Published var catalog: [WineDownload] = []
    @Published var catalogState: CatalogState = .idle
    @Published private(set) var installProgress: EngineInstallProgress?

    /// Kurulum / ayar uygulama sürerken ortamın durum metni.
    @Published private(set) var bottleActivity: [UUID: String] = [:]
    @Published private(set) var bottleSetupLog: [UUID: [String]] = [:]

    @Published var runRequest: RunRequest?
    @Published var alert: AlertItem?
    @Published var update: AppUpdateChecker.Update?
    @Published var isCheckingForUpdates = false
    @Published private(set) var isRosettaInstalled = SystemInfo.isRosettaInstalled
    @Published private(set) var isInstallingRosetta = false
    @Published var showNewBottle = false
    @Published private(set) var cliInstalled = SystemActions.isCLIInstalled

    let store = BottleStore()
    private var watchers: [UUID: FileWatcher] = [:]
    /// Bu oturumda en az bir kez çalıştırılan programlar (yeniden derlemede otomatik başlatılır).
    private var launchedPrograms = Set<UUID>()
    private var installTask: Task<Void, Never>?
    private var didStart = false

    private init() {
        settings = WOMSettings.load()
    }

    var appVersion: String { WOMVersion.current }

    // MARK: - Başlangıç

    func start() {
        guard !didStart else { return }
        didStart = true
        try? WOMPaths.ensureDirectory(WOMPaths.bottles)
        try? WOMPaths.ensureDirectory(WOMPaths.engines)
        reload()
        if selection == nil {
            if let id = settings.defaultBottleID, bottles.contains(where: { $0.id == id }) {
                selection = .bottle(id)
            } else if let first = bottles.first {
                selection = .bottle(first.id)
            }
        }
        if engines.isEmpty {
            Task { await loadCatalog() }
        }
        applyLaunchEnvironment()
        if settings.checkForUpdates && ProcessInfo.processInfo.environment["WOM_SCREEN"] == nil {
            Task { await checkForUpdates(manual: false) }
        }
    }

    /// Otomasyon / ekran görüntüsü için başlangıç seçenekleri:
    /// `WOM_SCREEN=welcome|engines|sessions|bottle`, `WOM_AUTORUN=/yol/App.exe`, `WOM_AUTORUN_ARGS="…"`.
    private func applyLaunchEnvironment() {
        let env = ProcessInfo.processInfo.environment
        switch env["WOM_SCREEN"] {
        case "engines": selection = .engines
        case "sessions": selection = .sessions
        case "welcome": selection = nil
        case "bottle":
            if let first = bottles.first { selection = .bottle(first.id) }
        default: break
        }
        if let autorun = env["WOM_AUTORUN"], !autorun.isEmpty, let bottle = selectedBottle ?? bottles.first {
            let url = URL(fileURLWithPath: (autorun as NSString).expandingTildeInPath)
            runFile(url, in: bottle.id, arguments: env["WOM_AUTORUN_ARGS"] ?? "", wineDebug: nil, saveAsProgram: true, watch: true)
        }
    }

    func reload() {
        settings = WOMSettings.load()
        engines = EngineLocator.discover(settings: settings)
        bottles = store.loadAll()
        isRosettaInstalled = SystemInfo.isRosettaInstalled
        cliInstalled = SystemActions.isCLIInstalled
        refreshWatchers()
    }

    func saveSettings() {
        do {
            try settings.save()
        } catch {
            show(error, title: "Ayarlar kaydedilemedi")
        }
    }

    // MARK: - Hata gösterimi

    func show(_ error: Error, title: String = "Bir sorun oluştu") {
        if let womError = error as? WOMError, womError == .cancelled { return }
        if error is CancellationError { return }
        let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        alert = AlertItem(title: title, message: message)
    }

    func showMessage(_ title: String, _ message: String) {
        alert = AlertItem(title: title, message: message)
    }

    // MARK: - Motorlar

    var defaultEngine: WineEngine? {
        EngineLocator.resolve(preferredID: nil, settings: settings, engines: engines)
    }

    func engine(for bottle: Bottle) -> WineEngine? {
        EngineLocator.resolve(preferredID: bottle.engineID, settings: settings, engines: engines)
    }

    func engineName(for bottle: Bottle) -> String {
        guard let engine = engine(for: bottle) else { return "Motor yok" }
        if let id = bottle.engineID, id != engine.id {
            return "\(engine.displayName) (asıl motor bulunamadı)"
        }
        return engine.displayName
    }

    func setDefaultEngine(_ engine: WineEngine) {
        settings.defaultEngineID = engine.id
        saveSettings()
        objectWillChange.send()
    }

    func loadCatalog() async {
        guard catalogState != .loading else { return }
        catalogState = .loading
        do {
            catalog = try await WineCatalog.fetchAvailable()
            catalogState = .loaded
        } catch {
            catalogState = .failed((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
        }
    }

    var newestDownloads: [WineDownload] { WineCatalog.newestPerChannel(catalog) }
    var recommendedDownload: WineDownload? { WineCatalog.recommended(catalog) }

    var isInstallingEngine: Bool { installProgress != nil }

    func install(_ download: WineDownload) {
        guard installTask == nil else { return }
        installProgress = EngineInstallProgress(title: download.displayName, fraction: 0, detail: "İndirme başlıyor…")
        let title = download.displayName
        installTask = Task {
            do {
                let engine = try await EngineInstaller.install(download) { stage in
                    Task { @MainActor in
                        AppModel.shared.updateInstall(stage: stage, title: title)
                    }
                }
                AppModel.shared.finishInstall(engine: engine, error: nil)
            } catch {
                AppModel.shared.finishInstall(engine: nil, error: error)
            }
        }
    }

    func installArchive(_ url: URL) {
        guard installTask == nil else { return }
        let name = url.lastPathComponent
            .replacingOccurrences(of: ".tar.xz", with: "")
            .replacingOccurrences(of: ".tar.gz", with: "")
        installProgress = EngineInstallProgress(title: name, fraction: nil, detail: "Arşiv açılıyor…")
        installTask = Task {
            do {
                let engine = try await EngineInstaller.installArchive(at: url, folderName: name)
                AppModel.shared.finishInstall(engine: engine, error: nil)
            } catch {
                AppModel.shared.finishInstall(engine: nil, error: error)
            }
        }
    }

    func cancelInstall() {
        installTask?.cancel()
    }

    private func updateInstall(stage: EngineInstaller.Stage, title: String) {
        guard installTask != nil else { return }
        switch stage {
        case let .downloading(received, expected):
            let fraction = expected > 0 ? Double(received) / Double(expected) : nil
            let receivedText = ByteCountFormatter.string(fromByteCount: received, countStyle: .file)
            let expectedText = expected > 0 ? ByteCountFormatter.string(fromByteCount: expected, countStyle: .file) : "?"
            installProgress = EngineInstallProgress(title: title, fraction: fraction, detail: "İndiriliyor: \(receivedText) / \(expectedText)")
        case .extracting:
            installProgress = EngineInstallProgress(title: title, fraction: nil, detail: "Arşiv açılıyor…")
        case .finishing:
            installProgress = EngineInstallProgress(title: title, fraction: 1, detail: "Tamamlanıyor…")
        }
    }

    private func finishInstall(engine: WineEngine?, error: Error?) {
        installTask = nil
        installProgress = nil
        if let error {
            show(error, title: "Wine motoru kurulamadı")
            return
        }
        guard let engine else { return }
        if settings.defaultEngineID == nil || !engines.contains(where: { $0.id == settings.defaultEngineID }) {
            settings.defaultEngineID = engine.id
            saveSettings()
        }
        reload()
        if bottles.isEmpty {
            showNewBottle = true
        }
    }

    func addCustomEngine(_ url: URL) {
        guard let engine = EngineLocator.engine(fromUserPath: url) else {
            showMessage("Wine bulunamadı", "Seçilen konumda çalıştırılabilir bir wine / wine64 dosyası yok:\n\(url.path)")
            return
        }
        if !settings.customEnginePaths.contains(url.path) {
            settings.customEnginePaths.append(url.path)
            saveSettings()
        }
        if settings.defaultEngineID == nil {
            settings.defaultEngineID = engine.id
            saveSettings()
        }
        reload()
    }

    func remove(_ engine: WineEngine) {
        do {
            switch engine.source {
            case .managed:
                try EngineInstaller.uninstall(engine)
            case .custom:
                settings.customEnginePaths.removeAll { path in
                    EngineLocator.engine(fromUserPath: URL(fileURLWithPath: path))?.id == engine.id
                }
            case .application, .homebrew:
                showMessage("Kaldırılamaz", "Bu motor WindowsOnMac dışında kurulmuş. Kaldırmak için kendi konumundan silin:\n\(engine.binDirectory.path)")
                return
            }
            if settings.defaultEngineID == engine.id {
                settings.defaultEngineID = nil
            }
            saveSettings()
            reload()
        } catch {
            show(error, title: "Motor kaldırılamadı")
        }
    }

    // MARK: - Rosetta

    func installRosetta() {
        guard !isInstallingRosetta else { return }
        isInstallingRosetta = true
        Task {
            do {
                try await SystemActions.runWithAdministratorPrivileges(SystemInfo.rosettaInstallCommand)
            } catch {
                show(error, title: "Rosetta 2 kurulamadı")
            }
            isInstallingRosetta = false
            isRosettaInstalled = SystemInfo.isRosettaInstalled
        }
    }

    // MARK: - Ortamlar

    func bottle(_ id: UUID) -> Bottle? {
        bottles.first(where: { $0.id == id })
    }

    var selectedBottle: Bottle? {
        if case let .bottle(id) = selection { return bottle(id) }
        return nil
    }

    func isBusy(_ bottle: Bottle) -> Bool {
        bottleActivity[bottle.id] != nil
    }

    func createBottle(name: String, windowsVersion: WindowsVersion, engineID: String?) {
        guard let engine = EngineLocator.resolve(preferredID: engineID, settings: settings, engines: engines) else {
            show(WOMError.noEngine)
            return
        }
        do {
            let bottle = try store.create(name: name, engineID: engine.id, windowsVersion: windowsVersion)
            bottles = store.loadAll()
            selection = .bottle(bottle.id)
            if settings.defaultBottleID == nil {
                settings.defaultBottleID = bottle.id
                saveSettings()
            }
            initialize(bottle, engine: engine)
        } catch {
            show(error, title: "Ortam oluşturulamadı")
        }
    }

    func initialize(_ bottle: Bottle, engine: WineEngine) {
        bottleActivity[bottle.id] = "Windows ortamı hazırlanıyor… (ilk kurulum 1-2 dakika sürebilir)"
        bottleSetupLog[bottle.id] = []
        let bottleID = bottle.id
        let store = self.store
        Task {
            do {
                let ready = try await BottleManager.initialize(bottle, engine: engine, store: store) { line in
                    Task { @MainActor in
                        AppModel.shared.appendSetupLog(line, for: bottleID)
                    }
                }
                replace(ready)
            } catch {
                show(error, title: "Ortam hazırlanamadı")
            }
            bottleActivity[bottleID] = nil
        }
    }

    private func appendSetupLog(_ line: String, for id: UUID) {
        guard !line.isEmpty else { return }
        var log = bottleSetupLog[id] ?? []
        log.append(line)
        if log.count > 400 { log.removeFirst(log.count - 400) }
        bottleSetupLog[id] = log
    }

    func setupLog(for bottle: Bottle) -> [String] {
        bottleSetupLog[bottle.id] ?? []
    }

    /// Ortamı kaydeder (Wine'a uygulamadan).
    func save(_ bottle: Bottle) {
        do {
            try store.save(bottle)
            replace(bottle)
        } catch {
            show(error, title: "Ortam kaydedilemedi")
        }
    }

    /// Ortamı kaydeder ve Windows sürümü / Retina / DPI ayarlarını Wine'a uygular.
    func saveAndApply(_ bottle: Bottle) {
        save(bottle)
        guard let engine = engine(for: bottle) else { return }
        guard bottle.hasPrefix else {
            initialize(bottle, engine: engine)
            return
        }
        bottleActivity[bottle.id] = "Ayarlar uygulanıyor…"
        let bottleID = bottle.id
        Task {
            do {
                try await BottleManager.applySettings(bottle, engine: engine)
            } catch {
                show(error, title: "Ayarlar uygulanamadı")
            }
            bottleActivity[bottleID] = nil
        }
    }

    private func replace(_ bottle: Bottle) {
        if let index = bottles.firstIndex(where: { $0.id == bottle.id }) {
            bottles[index] = bottle
        } else {
            bottles = store.loadAll()
        }
        refreshWatchers()
    }

    func delete(_ bottle: Bottle) {
        Task {
            if let engine = engine(for: bottle) {
                await BottleManager.killAll(bottle, engine: engine)
            }
            do {
                try store.delete(bottle)
                if settings.defaultBottleID == bottle.id {
                    settings.defaultBottleID = nil
                    saveSettings()
                }
                if selection == .bottle(bottle.id) {
                    selection = nil
                }
                reload()
                if selection == nil, let first = bottles.first {
                    selection = .bottle(first.id)
                }
            } catch {
                show(error, title: "Ortam silinemedi")
            }
        }
    }

    func setDefaultBottle(_ bottle: Bottle) {
        settings.defaultBottleID = bottle.id
        saveSettings()
        objectWillChange.send()
    }

    func adoptPrefix(_ url: URL) {
        do {
            let bottle = try store.adopt(prefix: url, name: url.lastPathComponent, engineID: defaultEngine?.id)
            reload()
            selection = .bottle(bottle.id)
        } catch {
            show(error, title: "Prefix eklenemedi")
        }
    }

    func killAll(in bottle: Bottle) {
        guard let engine = engine(for: bottle) else { return }
        Task {
            await BottleManager.killAll(bottle, engine: engine)
        }
    }

    func openTerminal(for bottle: Bottle) {
        guard let engine = engine(for: bottle) else {
            show(WOMError.noEngine)
            return
        }
        do {
            try SystemActions.openTerminal(bottle: bottle, engine: engine, defaultWineDebug: settings.defaultWineDebug)
        } catch {
            show(error, title: "Terminal açılamadı")
        }
    }

    // MARK: - Programlar

    func upsertProgram(_ program: ProgramConfig, in bottleID: UUID) {
        guard var bottle = bottle(bottleID) else { return }
        if let index = bottle.programs.firstIndex(where: { $0.id == program.id }) {
            bottle.programs[index] = program
        } else {
            bottle.programs.append(program)
        }
        save(bottle)
    }

    func deleteProgram(_ program: ProgramConfig, from bottleID: UUID) {
        guard var bottle = bottle(bottleID) else { return }
        bottle.programs.removeAll { $0.id == program.id }
        save(bottle)
    }

    private func readyEngine(for bottle: Bottle) -> WineEngine? {
        guard let engine = engine(for: bottle) else {
            show(WOMError.noEngine)
            return nil
        }
        guard engine.isAvailable else {
            show(WOMError.engineNotFound(engine.binDirectory.path))
            return nil
        }
        if SystemInfo.isAppleSilicon && !SystemInfo.isRosettaInstalled {
            showMessage("Rosetta 2 gerekli", "Wine, Apple Silicon Mac'lerde Rosetta 2 ile çalışır. Wine Motorları ekranından Rosetta 2'yi kurun.")
            isRosettaInstalled = false
            return nil
        }
        if isBusy(bottle) {
            showMessage("Ortam hazırlanıyor", "Bu ortam şu anda hazırlanıyor. İşlem bitince tekrar deneyin.")
            return nil
        }
        return engine
    }

    /// Kayıtlı bir programı çalıştırır.
    @discardableResult
    func run(_ program: ProgramConfig, in bottleID: UUID, reveal: Bool = false) -> RunSession? {
        guard var bottle = bottle(bottleID), let engine = readyEngine(for: bottle) else { return nil }
        guard program.fileExists else {
            showMessage("Dosya bulunamadı", program.path)
            return nil
        }
        let launch = WineLaunch.forProgram(program, bottle: bottle, engine: engine, defaultWineDebug: settings.defaultWineDebug)
        guard let session = startSession(title: program.name, launch: launch, programID: program.id, reveal: reveal) else { return nil }
        launchedPrograms.insert(program.id)
        if let index = bottle.programs.firstIndex(where: { $0.id == program.id }) {
            bottle.programs[index].lastRunAt = Date()
            save(bottle)
        }
        return session
    }

    /// Bir dosyayı (kaydetmeden ya da kaydederek) çalıştırır.
    func runFile(_ url: URL, in bottleID: UUID, arguments: String, wineDebug: String?, saveAsProgram: Bool, watch: Bool) {
        var program = ProgramConfig(name: url.deletingPathExtension().lastPathComponent,
                                    path: url.path,
                                    arguments: arguments,
                                    wineDebug: wineDebug,
                                    watchForChanges: watch)
        if saveAsProgram, let bottle = bottle(bottleID) {
            if let existing = bottle.programs.first(where: { $0.path == url.path }) {
                program.id = existing.id
                program.environment = existing.environment
                program.dllOverrides = existing.dllOverrides
                program.workingDirectory = existing.workingDirectory
                program.name = existing.name
            }
            upsertProgram(program, in: bottleID)
        }
        run(program, in: bottleID, reveal: false)
    }

    func runTool(_ tool: WineTool, in bottle: Bottle) {
        guard let engine = readyEngine(for: bottle) else { return }
        let launch = WineLaunch(engine: engine, bottle: bottle, arguments: tool.arguments, defaultWineDebug: settings.defaultWineDebug)
        startSession(title: tool.title, launch: launch, programID: nil, reveal: false)
    }

    func runShortcut(_ shortcut: ShortcutScanner.Shortcut, in bottle: Bottle) {
        guard let engine = readyEngine(for: bottle) else { return }
        let launch = WineLaunch(engine: engine, bottle: bottle,
                                arguments: WineCommandBuilder.arguments(forFile: shortcut.url.path),
                                workingDirectory: shortcut.url.deletingLastPathComponent(),
                                defaultWineDebug: settings.defaultWineDebug)
        startSession(title: shortcut.name, launch: launch, programID: nil, reveal: false)
    }

    @discardableResult
    private func startSession(title: String, launch: WineLaunch, programID: UUID?, reveal: Bool) -> RunSession? {
        let session = RunSession(title: title, launch: launch, programID: programID)
        session.onExit = { [weak self] session, code in
            self?.sessionDidExit(session, code: code)
        }
        do {
            try session.start()
        } catch {
            show(error, title: "\(title) başlatılamadı")
            return nil
        }
        sessions.insert(session, at: 0)
        selectedSessionID = session.id
        if reveal { selection = .sessions }
        return session
    }

    private func sessionDidExit(_ session: RunSession, code: Int32) {
        objectWillChange.send()
        guard let programID = session.programID, var bottle = bottle(session.bottleID),
              let index = bottle.programs.firstIndex(where: { $0.id == programID }) else { return }
        bottle.programs[index].lastExitCode = code
        save(bottle)
    }

    func stop(_ session: RunSession) {
        session.stop()
    }

    func removeFinishedSessions() {
        sessions.removeAll { !$0.isRunning }
        if let id = selectedSessionID, !sessions.contains(where: { $0.id == id }) {
            selectedSessionID = sessions.first?.id
        }
    }

    func runningSessions(in bottle: Bottle) -> [RunSession] {
        sessions.filter { $0.bottleID == bottle.id && $0.isRunning }
    }

    func runningSession(for program: ProgramConfig) -> RunSession? {
        sessions.first { $0.programID == program.id && $0.isRunning }
    }

    func lastSession(for program: ProgramConfig) -> RunSession? {
        sessions.first { $0.programID == program.id }
    }

    var runningCount: Int {
        sessions.filter(\.isRunning).count
    }

    func showLog(_ session: RunSession) {
        selectedSessionID = session.id
        selection = .sessions
    }

    // MARK: - Dosya izleme (yeniden derlemede otomatik başlatma)

    private func refreshWatchers() {
        var wanted: [UUID: (URL, UUID)] = [:]
        for bottle in bottles {
            for program in bottle.programs where program.watchForChanges {
                wanted[program.id] = (program.fileURL, bottle.id)
            }
        }
        for (id, watcher) in watchers where wanted[id] == nil || wanted[id]?.0 != watcher.url {
            watcher.stop()
            watchers[id] = nil
        }
        for (programID, value) in wanted where watchers[programID] == nil {
            let bottleID = value.1
            let watcher = FileWatcher(url: value.0) { [weak self] in
                self?.programFileChanged(programID: programID, bottleID: bottleID)
            }
            watcher.start()
            watchers[programID] = watcher
        }
    }

    private func programFileChanged(programID: UUID, bottleID: UUID) {
        guard let bottle = bottle(bottleID),
              let program = bottle.programs.first(where: { $0.id == programID }),
              program.watchForChanges else { return }
        let running = runningSession(for: program)
        guard running != nil || launchedPrograms.contains(programID) else { return }

        if let running {
            running.appendLocal("⟳ \(program.fileURL.lastPathComponent) değişti; program yeniden başlatılıyor…", isError: false)
            running.stop()
            relaunchWhenStopped(running, programID: programID, bottleID: bottleID, attempts: 0)
        } else {
            run(program, in: bottleID)
        }
    }

    private func relaunchWhenStopped(_ session: RunSession, programID: UUID, bottleID: UUID, attempts: Int) {
        Task { @MainActor in
            var attempts = attempts
            while session.isRunning && attempts < 50 {
                try? await Task.sleep(nanoseconds: 200_000_000)
                attempts += 1
            }
            guard let program = AppModel.shared.bottle(bottleID)?.programs.first(where: { $0.id == programID }) else { return }
            AppModel.shared.run(program, in: bottleID)
        }
    }

    // MARK: - Dosya açma

    func handleOpen(urls: [URL]) {
        guard let url = urls.first(where: { WineCommandBuilder.isRunnable($0) }) ?? urls.first else { return }
        requestRun(url)
    }

    func requestRun(_ url: URL, preferredBottle: UUID? = nil) {
        let bottleID = preferredBottle ?? selectedBottle?.id ?? settings.defaultBottleID ?? bottles.first?.id
        runRequest = RunRequest(fileURL: url, bottleID: bottleID)
    }

    func chooseAndRun(in bottle: Bottle?) {
        guard let url = SystemActions.chooseWindowsFile() else { return }
        requestRun(url, preferredBottle: bottle?.id)
    }

    // MARK: - Güncellemeler

    func checkForUpdates(manual: Bool) async {
        guard !isCheckingForUpdates else { return }
        isCheckingForUpdates = true
        defer { isCheckingForUpdates = false }
        do {
            let result = try await AppUpdateChecker.check(currentVersion: appVersion)
            if let result {
                if manual || result.version != settings.skippedVersion {
                    update = result
                }
            } else if manual {
                showMessage("WindowsOnMac güncel", "Kullandığınız sürüm (\(appVersion)) en yeni sürüm.")
            }
        } catch {
            if manual {
                if let womError = error as? WOMError, case let .http(status, _) = womError, status == 404 {
                    showMessage("Henüz yayın yok", "GitHub Releases'ta yayınlanmış bir sürüm bulunamadı.")
                } else {
                    show(error, title: "Güncelleme denetlenemedi")
                }
            }
        }
    }

    func skip(_ update: AppUpdateChecker.Update) {
        settings.skippedVersion = update.version
        saveSettings()
        self.update = nil
    }

    // MARK: - Komut satırı aracı

    func installCLI() {
        Task {
            do {
                try await SystemActions.installCLI()
                cliInstalled = SystemActions.isCLIInstalled
                showMessage("Komut satırı aracı yüklendi", "Artık Terminal'de `wom` komutunu kullanabilirsiniz.\nÖrnek: wom run ./bin/Release/App.exe")
            } catch {
                show(error, title: "Komut satırı aracı yüklenemedi")
            }
        }
    }
}
