import Foundation

/// Hazır WINEDEBUG ayarları. Geliştirici testleri için en sık kullanılanlar.
public struct WineDebugPreset: Hashable, Identifiable {
    public var id: String { value }
    public var title: String
    public var value: String
    public var detail: String

    public static let all: [WineDebugPreset] = [
        WineDebugPreset(title: "Sessiz", value: "-all", detail: "Wine günlüklerini tamamen kapatır."),
        WineDebugPreset(title: "Standart", value: "fixme-all", detail: "Hatalar ve uyarılar görünür, 'fixme' gürültüsü gizlenir."),
        WineDebugPreset(title: "Hatalar", value: "-all,err+all", detail: "Yalnızca hata satırları."),
        WineDebugPreset(title: "Çökme analizi", value: "fixme-all,+seh,+tid", detail: "İstisnalar (SEH) ve iş parçacığı kimlikleri."),
        WineDebugPreset(title: "DLL yükleme", value: "fixme-all,+loaddll", detail: "Hangi DLL'in nereden (native/builtin) yüklendiğini gösterir."),
        WineDebugPreset(title: "Eksik modül", value: "fixme-all,+module,+loaddll", detail: "Bulunamayan bağımlılıkları teşhis eder."),
        WineDebugPreset(title: "Pencere / mesaj", value: "fixme-all,+win,+message", detail: "Pencere ve mesaj kuyruğu olayları (çok ayrıntılı)."),
        WineDebugPreset(title: "Relay (çok ağır)", value: "+relay,+seh,+tid", detail: "Tüm API çağrıları. Çok yavaş, çok büyük günlük."),
    ]
}

/// Bir dosyayı Wine ile açmak için gereken argümanları belirler.
public enum WineCommandBuilder {
    public static let runnableExtensions: Set<String> = ["exe", "com", "scr", "msi", "bat", "cmd", "lnk"]

    public static func isRunnable(_ url: URL) -> Bool {
        runnableExtensions.contains(url.pathExtension.lowercased())
    }

    /// `wine` ikilisinden sonra gelecek argümanlar.
    public static func arguments(forFile path: String, userArguments: [String] = [], driveC: String? = nil) -> [String] {
        let ext = (path as NSString).pathExtension.lowercased()
        switch ext {
        case "exe", "com", "scr":
            // wine yükleyicisi Unix yollarını doğrudan kabul eder.
            return [path] + userArguments
        case "msi":
            return ["msiexec", "/i", WinePath.windowsPath(forUnixPath: path, driveC: driveC)] + userArguments
        case "bat", "cmd":
            return ["cmd", "/c", WinePath.windowsPath(forUnixPath: path, driveC: driveC)] + userArguments
        default:
            return ["start", "/unix", path] + userArguments
        }
    }
}

/// Wine'ı belirli bir ortamda çalıştırmak için gereken her şey.
public struct WineLaunch {
    public var engine: WineEngine
    public var bottle: Bottle
    /// `wine` ikilisinden sonra gelecek argümanlar.
    public var arguments: [String]
    public var workingDirectory: URL?
    /// Programa özel ortam değişkenleri (ortam ayarlarını ezer).
    public var extraEnvironment: [EnvironmentVariable]
    /// nil ise ortam ayarı, o da nil ise genel ayar kullanılır.
    public var wineDebug: String?
    /// Ortamın DLL override'larına eklenir.
    public var dllOverrides: String
    /// Genel varsayılan WINEDEBUG (ayarlardan).
    public var defaultWineDebug: String
    /// Çalıştırılacak ikili (varsayılan: `wine`). Ör. `wineserver -k` için.
    public var executableOverride: URL?

    public init(engine: WineEngine,
                bottle: Bottle,
                arguments: [String],
                workingDirectory: URL? = nil,
                extraEnvironment: [EnvironmentVariable] = [],
                wineDebug: String? = nil,
                dllOverrides: String = "",
                defaultWineDebug: String = WOMSettings.standardWineDebug,
                executableOverride: URL? = nil) {
        self.engine = engine
        self.bottle = bottle
        self.arguments = arguments
        self.workingDirectory = workingDirectory
        self.extraEnvironment = extraEnvironment
        self.wineDebug = wineDebug
        self.dllOverrides = dllOverrides
        self.defaultWineDebug = defaultWineDebug
        self.executableOverride = executableOverride
    }

    /// Kayıtlı bir program yapılandırmasından başlatma isteği üretir.
    public static func forProgram(_ program: ProgramConfig, bottle: Bottle, engine: WineEngine, defaultWineDebug: String) -> WineLaunch {
        let fileURL = program.fileURL
        let workingDirectory: URL
        if let dir = program.workingDirectory, !dir.isEmpty {
            workingDirectory = URL(fileURLWithPath: (dir as NSString).expandingTildeInPath, isDirectory: true)
        } else {
            workingDirectory = fileURL.deletingLastPathComponent()
        }
        return WineLaunch(
            engine: engine,
            bottle: bottle,
            arguments: WineCommandBuilder.arguments(forFile: program.path, userArguments: program.argumentList, driveC: bottle.driveC.path),
            workingDirectory: workingDirectory,
            extraEnvironment: program.environment,
            wineDebug: program.wineDebug,
            dllOverrides: program.dllOverrides,
            defaultWineDebug: defaultWineDebug
        )
    }

    public var executable: URL { executableOverride ?? engine.wineExecutable }

    public var resolvedWineDebug: String {
        if let wineDebug, !wineDebug.isEmpty { return wineDebug }
        if let bottleDebug = bottle.settings.wineDebug, !bottleDebug.isEmpty { return bottleDebug }
        return defaultWineDebug
    }

    public var resolvedDllOverrides: String {
        // winemenubuilder macOS'ta ~/Applications altında kısayol uygulamaları
        // üretir; test ortamlarında bu istenmediği için kapatılır.
        var parts = ["winemenubuilder.exe=d"]
        for value in [bottle.settings.dllOverrides, dllOverrides] {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { parts.append(trimmed) }
        }
        return parts.joined(separator: ";")
    }

    public func environment(base: [String: String] = ProcessInfo.processInfo.environment) -> [String: String] {
        var env = base
        // Başka bir Wine kurulumundan sızan değişkenleri temizle.
        for key in ["WINEPREFIX", "WINEARCH", "WINELOADER", "WINESERVER", "WINEDLLPATH", "WINEDEBUG", "WINEDLLOVERRIDES"] {
            env.removeValue(forKey: key)
        }
        env["WINEPREFIX"] = bottle.url.path
        env["WINEDEBUG"] = resolvedWineDebug
        env["WINEDLLOVERRIDES"] = resolvedDllOverrides
        let existingPath = env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
        env["PATH"] = engine.binDirectory.path + ":" + existingPath
        for variable in bottle.settings.environment where !variable.key.isEmpty {
            env[variable.key] = variable.value
        }
        for variable in extraEnvironment where !variable.key.isEmpty {
            env[variable.key] = variable.value
        }
        return env
    }

    /// Kullanıcıya gösterilebilir komut satırı (kopyalanıp Terminal'de çalıştırılabilir).
    public var commandLine: String {
        var pieces: [String] = []
        pieces.append("WINEPREFIX=\(ShellWords.posixQuote(bottle.url.path))")
        pieces.append("WINEDEBUG=\(ShellWords.posixQuote(resolvedWineDebug))")
        pieces.append("WINEDLLOVERRIDES=\(ShellWords.posixQuote(resolvedDllOverrides))")
        for variable in bottle.settings.environment + extraEnvironment where !variable.key.isEmpty {
            pieces.append("\(variable.key)=\(ShellWords.posixQuote(variable.value))")
        }
        pieces.append(ShellWords.posixQuote(executable.path))
        pieces.append(contentsOf: arguments.map(ShellWords.posixQuote))
        var line = pieces.joined(separator: " ")
        if let workingDirectory {
            line = "cd \(ShellWords.posixQuote(workingDirectory.path)) && " + line
        }
        return line
    }

    /// Var olan ilk klasör: istenen çalışma klasörü → C: sürücüsü → prefix → ev klasörü.
    /// (İlk kurulumda `drive_c` henüz yoktur.)
    public var resolvedWorkingDirectory: URL {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        for candidate in [workingDirectory, bottle.driveC, bottle.url].compactMap({ $0 }) {
            if fm.fileExists(atPath: candidate.path, isDirectory: &isDir), isDir.boolValue {
                return candidate
            }
        }
        return URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
    }

    public func makeProcess() -> Process {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.environment = environment()
        process.currentDirectoryURL = resolvedWorkingDirectory
        process.standardInput = FileHandle.nullDevice
        return process
    }
}
