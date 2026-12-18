import Foundation

public enum WindowsVersion: String, Codable, CaseIterable, Identifiable {
    case win11, win10, win81, win8, win7, winxp

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .win11: return "Windows 11"
        case .win10: return "Windows 10"
        case .win81: return "Windows 8.1"
        case .win8: return "Windows 8"
        case .win7: return "Windows 7"
        case .winxp: return "Windows XP"
        }
    }
}

public struct EnvironmentVariable: Codable, Hashable, Identifiable {
    public var id: UUID
    public var key: String
    public var value: String

    public init(id: UUID = UUID(), key: String, value: String) {
        self.id = id
        self.key = key
        self.value = value
    }

    enum CodingKeys: String, CodingKey { case id, key, value }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        key = try c.decodeIfPresent(String.self, forKey: .key) ?? ""
        value = try c.decodeIfPresent(String.self, forKey: .value) ?? ""
    }

    /// "KEY=VALUE" biçimini ayrıştırır.
    public static func parse(_ assignment: String) -> EnvironmentVariable? {
        guard let eq = assignment.firstIndex(of: "=") else { return nil }
        let key = String(assignment[..<eq]).trimmingCharacters(in: .whitespaces)
        guard !key.isEmpty else { return nil }
        return EnvironmentVariable(key: key, value: String(assignment[assignment.index(after: eq)...]))
    }
}

/// Ortam düzeyindeki Wine ayarları.
public struct BottleSettings: Codable, Hashable {
    /// Retina ekranlarda tam çözünürlük (Mac sürücüsü RetinaMode).
    public var retinaMode: Bool
    /// ⌘ tuşu Windows'taki Ctrl gibi davransın (⌘C / ⌘V kopyala-yapıştır).
    public var commandAsControl: Bool
    /// Ekran DPI değeri (96 = %100, 144 = %150, 192 = %200).
    public var dpi: Int
    /// Bu ortamdaki tüm programlara uygulanacak ek ortam değişkenleri.
    public var environment: [EnvironmentVariable]
    /// Ör. "d3d11,dxgi=n,b;msvcp140=n".
    public var dllOverrides: String
    /// nil ise genel ayardaki WINEDEBUG değeri kullanılır.
    public var wineDebug: String?

    public init(retinaMode: Bool = false,
                commandAsControl: Bool = true,
                dpi: Int = 96,
                environment: [EnvironmentVariable] = [],
                dllOverrides: String = "",
                wineDebug: String? = nil) {
        self.retinaMode = retinaMode
        self.commandAsControl = commandAsControl
        self.dpi = dpi
        self.environment = environment
        self.dllOverrides = dllOverrides
        self.wineDebug = wineDebug
    }

    enum CodingKeys: String, CodingKey {
        case retinaMode, commandAsControl, dpi, environment, dllOverrides, wineDebug
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        retinaMode = try c.decodeIfPresent(Bool.self, forKey: .retinaMode) ?? false
        commandAsControl = try c.decodeIfPresent(Bool.self, forKey: .commandAsControl) ?? true
        dpi = try c.decodeIfPresent(Int.self, forKey: .dpi) ?? 96
        environment = try c.decodeIfPresent([EnvironmentVariable].self, forKey: .environment) ?? []
        dllOverrides = try c.decodeIfPresent(String.self, forKey: .dllOverrides) ?? ""
        wineDebug = try c.decodeIfPresent(String.self, forKey: .wineDebug)
    }
}

/// Kayıtlı bir çalıştırma yapılandırması: geliştirdiğiniz bir .exe'yi aynı
/// argümanlar ve ayarlarla tekrar tekrar test etmek için.
public struct ProgramConfig: Codable, Hashable, Identifiable {
    public var id: UUID
    public var name: String
    /// macOS (Unix) yolu: /Users/ben/proje/bin/Release/App.exe
    public var path: String
    /// Ham argüman dizesi; çalıştırırken `ShellWords.split` ile bölünür.
    public var arguments: String
    /// nil ise .exe'nin bulunduğu klasör.
    public var workingDirectory: String?
    public var environment: [EnvironmentVariable]
    /// nil ise ortamın / genel ayarın WINEDEBUG değeri.
    public var wineDebug: String?
    public var dllOverrides: String
    /// Dosya değişince (yeniden derleme) programı otomatik yeniden başlat.
    public var watchForChanges: Bool
    public var lastExitCode: Int32?
    public var lastRunAt: Date?

    public init(id: UUID = UUID(),
                name: String,
                path: String,
                arguments: String = "",
                workingDirectory: String? = nil,
                environment: [EnvironmentVariable] = [],
                wineDebug: String? = nil,
                dllOverrides: String = "",
                watchForChanges: Bool = false,
                lastExitCode: Int32? = nil,
                lastRunAt: Date? = nil) {
        self.id = id
        self.name = name
        self.path = path
        self.arguments = arguments
        self.workingDirectory = workingDirectory
        self.environment = environment
        self.wineDebug = wineDebug
        self.dllOverrides = dllOverrides
        self.watchForChanges = watchForChanges
        self.lastExitCode = lastExitCode
        self.lastRunAt = lastRunAt
    }

    enum CodingKeys: String, CodingKey {
        case id, name, path, arguments, workingDirectory, environment, wineDebug, dllOverrides, watchForChanges, lastExitCode, lastRunAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        path = try c.decodeIfPresent(String.self, forKey: .path) ?? ""
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? (path as NSString).lastPathComponent
        arguments = try c.decodeIfPresent(String.self, forKey: .arguments) ?? ""
        workingDirectory = try c.decodeIfPresent(String.self, forKey: .workingDirectory)
        environment = try c.decodeIfPresent([EnvironmentVariable].self, forKey: .environment) ?? []
        wineDebug = try c.decodeIfPresent(String.self, forKey: .wineDebug)
        dllOverrides = try c.decodeIfPresent(String.self, forKey: .dllOverrides) ?? ""
        watchForChanges = try c.decodeIfPresent(Bool.self, forKey: .watchForChanges) ?? false
        lastExitCode = try c.decodeIfPresent(Int32.self, forKey: .lastExitCode)
        lastRunAt = try c.decodeIfPresent(Date.self, forKey: .lastRunAt)
    }

    public var fileURL: URL { URL(fileURLWithPath: path) }

    public var argumentList: [String] { ShellWords.split(arguments) }

    public var fileExists: Bool { FileManager.default.fileExists(atPath: path) }
}

/// Bir Wine prefix'i: kendi C: sürücüsü, kayıt defteri ve ayarları olan ayrı
/// bir Windows kurulumu.
public struct Bottle: Codable, Hashable, Identifiable {
    public var id: UUID
    public var name: String
    public var engineID: String?
    public var windowsVersion: WindowsVersion
    public var createdAt: Date
    public var settings: BottleSettings
    public var programs: [ProgramConfig]
    /// `wineboot` ile ilk kurulum tamamlandı mı?
    public var isInitialized: Bool

    /// Prefix klasörü (diske yazılmaz; yükleme sırasında belirlenir).
    public var url: URL

    public init(id: UUID = UUID(),
                name: String,
                url: URL,
                engineID: String? = nil,
                windowsVersion: WindowsVersion = .win10,
                createdAt: Date = Date(),
                settings: BottleSettings = BottleSettings(),
                programs: [ProgramConfig] = [],
                isInitialized: Bool = false) {
        self.id = id
        self.name = name
        self.url = url
        self.engineID = engineID
        self.windowsVersion = windowsVersion
        self.createdAt = createdAt
        self.settings = settings
        self.programs = programs
        self.isInitialized = isInitialized
    }

    enum CodingKeys: String, CodingKey {
        case id, name, engineID, windowsVersion, createdAt, settings, programs, isInitialized
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "Ortam"
        engineID = try c.decodeIfPresent(String.self, forKey: .engineID)
        windowsVersion = (try? c.decodeIfPresent(WindowsVersion.self, forKey: .windowsVersion)) ?? .win10
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        settings = try c.decodeIfPresent(BottleSettings.self, forKey: .settings) ?? BottleSettings()
        programs = try c.decodeIfPresent([ProgramConfig].self, forKey: .programs) ?? []
        isInitialized = try c.decodeIfPresent(Bool.self, forKey: .isInitialized) ?? false
        url = URL(fileURLWithPath: "/")
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encodeIfPresent(engineID, forKey: .engineID)
        try c.encode(windowsVersion, forKey: .windowsVersion)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encode(settings, forKey: .settings)
        try c.encode(programs, forKey: .programs)
        try c.encode(isInitialized, forKey: .isInitialized)
    }

    public var metadataURL: URL { url.appendingPathComponent(WOMPaths.metadataFileName) }
    public var driveC: URL { url.appendingPathComponent("drive_c", isDirectory: true) }

    /// Wine kayıt dosyası varsa prefix gerçekten oluşturulmuştur.
    public var hasPrefix: Bool {
        FileManager.default.fileExists(atPath: url.appendingPathComponent("system.reg").path)
    }

    /// Unix yolunu bu ortamdaki Windows yoluna çevirir (C: içindeyse C:\…, değilse Z:\…).
    public func windowsPath(forUnixPath path: String) -> String {
        WinePath.windowsPath(forUnixPath: path, driveC: driveC.path)
    }
}

public enum WinePath {
    /// Varsayılan Wine prefix'inde Z: sürücüsü `/` köküne bağlıdır.
    public static func windowsPath(forUnixPath path: String, driveC: String? = nil) -> String {
        let standardized = (path as NSString).standardizingPath
        if let driveC {
            let root = (driveC as NSString).standardizingPath
            if standardized == root {
                return "C:\\"
            }
            if standardized.hasPrefix(root + "/") {
                let rest = standardized.dropFirst(root.count + 1)
                return "C:\\" + rest.replacingOccurrences(of: "/", with: "\\")
            }
        }
        return "Z:" + standardized.replacingOccurrences(of: "/", with: "\\")
    }
}
