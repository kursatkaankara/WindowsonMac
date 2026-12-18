import Foundation

/// Uygulama ile `wom` aracının paylaştığı genel ayarlar (`settings.json`).
public struct WOMSettings: Codable, Equatable {
    /// Varsayılan Wine motorunun kimliği (bkz. `WineEngine.id`).
    public var defaultEngineID: String?
    /// Dosya açılırken / `wom run` içinde ortam belirtilmezse kullanılan ortam.
    public var defaultBottleID: UUID?
    /// Kullanıcının elle eklediği Wine konumları (.app, bin klasörü veya wine ikilisi).
    public var customEnginePaths: [String]
    /// Program / ortam düzeyinde belirtilmediğinde kullanılan WINEDEBUG değeri.
    public var defaultWineDebug: String
    /// Açılışta GitHub Releases üzerinden yeni sürüm kontrolü.
    public var checkForUpdates: Bool
    /// Atlanan uygulama sürümü (bildirim gösterilmez).
    public var skippedVersion: String?

    public init(
        defaultEngineID: String? = nil,
        defaultBottleID: UUID? = nil,
        customEnginePaths: [String] = [],
        defaultWineDebug: String = WOMSettings.standardWineDebug,
        checkForUpdates: Bool = true,
        skippedVersion: String? = nil
    ) {
        self.defaultEngineID = defaultEngineID
        self.defaultBottleID = defaultBottleID
        self.customEnginePaths = customEnginePaths
        self.defaultWineDebug = defaultWineDebug
        self.checkForUpdates = checkForUpdates
        self.skippedVersion = skippedVersion
    }

    public static let standardWineDebug = "fixme-all"

    enum CodingKeys: String, CodingKey {
        case defaultEngineID, defaultBottleID, customEnginePaths, defaultWineDebug, checkForUpdates, skippedVersion
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        defaultEngineID = try c.decodeIfPresent(String.self, forKey: .defaultEngineID)
        defaultBottleID = try c.decodeIfPresent(UUID.self, forKey: .defaultBottleID)
        customEnginePaths = try c.decodeIfPresent([String].self, forKey: .customEnginePaths) ?? []
        defaultWineDebug = try c.decodeIfPresent(String.self, forKey: .defaultWineDebug) ?? WOMSettings.standardWineDebug
        checkForUpdates = try c.decodeIfPresent(Bool.self, forKey: .checkForUpdates) ?? true
        skippedVersion = try c.decodeIfPresent(String.self, forKey: .skippedVersion)
    }

    public static func load(from url: URL = WOMPaths.settingsFile) -> WOMSettings {
        guard let data = try? Data(contentsOf: url),
              let settings = try? JSONDecoder.wom.decode(WOMSettings.self, from: data) else {
            return WOMSettings()
        }
        return settings
    }

    public func save(to url: URL = WOMPaths.settingsFile) throws {
        try WOMPaths.ensureDirectory(url.deletingLastPathComponent())
        let data = try JSONEncoder.wom.encode(self)
        try data.write(to: url, options: .atomic)
    }
}

extension JSONEncoder {
    public static var wom: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }
}

extension JSONDecoder {
    public static var wom: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
