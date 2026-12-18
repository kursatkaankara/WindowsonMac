import Foundation

/// Wine'ın yerleşik araçları.
public enum WineTool: String, CaseIterable, Identifiable {
    case winecfg, regedit, taskmgr, control, cmd, uninstaller, explorer, notepad, winver

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .winecfg: return "Wine Yapılandırması"
        case .regedit: return "Kayıt Defteri Düzenleyicisi"
        case .taskmgr: return "Görev Yöneticisi"
        case .control: return "Denetim Masası"
        case .cmd: return "Komut İstemi (cmd)"
        case .uninstaller: return "Program Kaldır"
        case .explorer: return "Dosya Gezgini"
        case .notepad: return "Not Defteri"
        case .winver: return "Windows Sürümü"
        }
    }

    public var symbol: String {
        switch self {
        case .winecfg: return "gearshape"
        case .regedit: return "list.bullet.indent"
        case .taskmgr: return "chart.bar.xaxis"
        case .control: return "slider.horizontal.3"
        case .cmd: return "terminal"
        case .uninstaller: return "trash"
        case .explorer: return "folder"
        case .notepad: return "doc.text"
        case .winver: return "info.circle"
        }
    }

    /// `wine` ikilisinden sonra gelecek argümanlar.
    public var arguments: [String] {
        switch self {
        case .cmd: return ["start", "cmd.exe"]
        case .explorer: return ["explorer.exe"]
        case .notepad: return ["notepad.exe"]
        case .control: return ["control.exe"]
        default: return [rawValue]
        }
    }
}

/// Wine kayıt defteri (.reg) içeriği üretir.
public enum RegistryFile {
    public static func settingsFile(for settings: BottleSettings) -> String {
        let yesNo: (Bool) -> String = { $0 ? "y" : "n" }
        let dpi = min(max(settings.dpi, 48), 480)
        let dpiHex = String(format: "%08x", dpi)
        let lines = [
            "REGEDIT4",
            "",
            "[HKEY_CURRENT_USER\\Software\\Wine\\Mac Driver]",
            "\"RetinaMode\"=\"\(yesNo(settings.retinaMode))\"",
            "\"LeftCommandIsCtrl\"=\"\(yesNo(settings.commandAsControl))\"",
            "\"RightCommandIsCtrl\"=\"\(yesNo(settings.commandAsControl))\"",
            "",
            "[HKEY_CURRENT_USER\\Control Panel\\Desktop]",
            "\"LogPixels\"=dword:\(dpiHex)",
            "",
            "[HKEY_CURRENT_USER\\Software\\Wine\\Fonts]",
            "\"LogPixels\"=dword:\(dpiHex)",
            "",
            // winemenubuilder devre dışı (bkz. WineLaunch.resolvedDllOverrides); her oturum
            // başında "Error running cmd ... winemenubuilder" hatası basılmasın.
            "[HKEY_LOCAL_MACHINE\\Software\\Microsoft\\Windows\\CurrentVersion\\RunServices]",
            "\"winemenubuilder\"=-",
            "",
        ]
        return lines.joined(separator: "\r\n")
    }
}

/// Ortam kurulumu ve bakımı: wineboot, Windows sürümü, kayıt defteri ayarları.
public enum BottleManager {
    public typealias LogHandler = (String) -> Void

    /// Yeni bir prefix'i hazırlar (ilk kurulum 1-2 dakika sürebilir).
    public static func initialize(_ bottle: Bottle,
                                  engine: WineEngine,
                                  store: BottleStore,
                                  defaultWineDebug: String = "-all",
                                  log: LogHandler? = nil) async throws -> Bottle {
        try WOMPaths.ensureDirectory(bottle.url)
        log?("Wine prefix oluşturuluyor: \(bottle.url.path)")

        var boot = WineLaunch(engine: engine, bottle: bottle, arguments: ["wineboot", "--init"], defaultWineDebug: defaultWineDebug)
        boot.extraEnvironment.append(EnvironmentVariable(key: "WINEARCH", value: "win64"))
        try await runChecked(boot, log: log)
        try await waitForServer(bottle: bottle, engine: engine)

        var updated = bottle
        try await applySettings(updated, engine: engine, log: log)
        updated.isInitialized = true
        updated.engineID = updated.engineID ?? engine.id
        try store.save(updated)
        log?("Ortam hazır.")
        return updated
    }

    /// Windows sürümünü ve Mac sürücüsü / DPI ayarlarını prefix'e uygular.
    public static func applySettings(_ bottle: Bottle, engine: WineEngine, log: LogHandler? = nil) async throws {
        log?("Windows sürümü ayarlanıyor: \(bottle.windowsVersion.displayName)")
        let winver = WineLaunch(engine: engine, bottle: bottle, arguments: ["winecfg", "-v", bottle.windowsVersion.rawValue], defaultWineDebug: "-all")
        try await runChecked(winver, log: log)

        log?("Kayıt defteri ayarları uygulanıyor")
        let tempDir = bottle.driveC.appendingPathComponent("windows/temp", isDirectory: true)
        try WOMPaths.ensureDirectory(tempDir)
        let regFile = tempDir.appendingPathComponent("windowsonmac-settings.reg")
        try RegistryFile.settingsFile(for: bottle.settings).write(to: regFile, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: regFile) }
        let regedit = WineLaunch(engine: engine, bottle: bottle,
                                 arguments: ["regedit", "/S", "C:\\windows\\temp\\windowsonmac-settings.reg"],
                                 defaultWineDebug: "-all")
        try await runChecked(regedit, log: log)
        try await waitForServer(bottle: bottle, engine: engine)
    }

    /// Ortamdaki tüm Windows süreçlerini sonlandırır (`wineserver -k`).
    public static func killAll(_ bottle: Bottle, engine: WineEngine) async {
        let launch = WineLaunch(engine: engine, bottle: bottle, arguments: ["-k"], executableOverride: engine.wineserverExecutable)
        _ = try? await run(launch)
    }

    /// wineserver kapanana kadar bekler (`wineserver -w`).
    public static func waitForServer(bottle: Bottle, engine: WineEngine) async throws {
        let launch = WineLaunch(engine: engine, bottle: bottle, arguments: ["-w"], executableOverride: engine.wineserverExecutable)
        _ = try await run(launch)
    }

    /// `wine --version` çıktısını döndürür (ör. "wine-11.23").
    public static func wineVersion(engine: WineEngine) async -> String? {
        guard let result = try? await ProcessRunner.run(executable: engine.wineExecutable, arguments: ["--version"]),
              result.status == 0 else { return nil }
        let line = result.output.split(separator: "\n").first.map(String.init)?.trimmingCharacters(in: .whitespaces)
        return line?.isEmpty == false ? line : nil
    }

    @discardableResult
    public static func run(_ launch: WineLaunch, log: LogHandler? = nil) async throws -> ProcessRunner.Result {
        let process = launch.makeProcess()
        return try await ProcessRunner.run(
            executable: process.executableURL ?? launch.executable,
            arguments: launch.arguments,
            environment: process.environment,
            currentDirectory: process.currentDirectoryURL,
            onLine: log
        )
    }

    private static func runChecked(_ launch: WineLaunch, log: LogHandler?) async throws {
        let result = try await run(launch, log: log)
        guard result.status == 0 else {
            throw WOMError.commandFailed(command: launch.arguments.joined(separator: " "), status: result.status, output: result.output)
        }
    }
}

/// Ortamda kurulu programların Başlat menüsü / masaüstü kısayollarını bulur.
public enum ShortcutScanner {
    public struct Shortcut: Hashable, Identifiable {
        public var id: String { url.path }
        public var name: String
        public var url: URL
        public var category: String
    }

    public static func shortcuts(in bottle: Bottle) -> [Shortcut] {
        let fm = FileManager.default
        let driveC = bottle.driveC
        var roots: [(URL, String)] = [
            (driveC.appendingPathComponent("ProgramData/Microsoft/Windows/Start Menu/Programs"), "Başlat Menüsü"),
            (driveC.appendingPathComponent("users/Public/Desktop"), "Masaüstü"),
        ]
        if let users = try? fm.contentsOfDirectory(at: driveC.appendingPathComponent("users"), includingPropertiesForKeys: nil) {
            for user in users where user.lastPathComponent != "Public" {
                roots.append((user.appendingPathComponent("AppData/Roaming/Microsoft/Windows/Start Menu/Programs"), "Başlat Menüsü"))
                roots.append((user.appendingPathComponent("Desktop"), "Masaüstü"))
            }
        }

        var seen = Set<String>()
        var result: [Shortcut] = []
        for (root, category) in roots {
            guard let enumerator = fm.enumerator(at: root, includingPropertiesForKeys: nil) else { continue }
            for case let url as URL in enumerator where url.pathExtension.lowercased() == "lnk" {
                let name = url.deletingPathExtension().lastPathComponent
                let lowered = name.lowercased()
                if lowered.hasPrefix("uninstall") || lowered.contains("kaldır") { continue }
                if seen.insert(lowered).inserted {
                    result.append(Shortcut(name: name, url: url, category: category))
                }
            }
        }
        return result.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}
