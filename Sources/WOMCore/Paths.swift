import Foundation

/// Uygulamanın disk üzerindeki tüm konumları.
///
/// Varsayılan kök: `~/Library/Application Support/WindowsOnMac`.
/// Testler ve özel kurulumlar için `WOM_HOME` ortam değişkeni ile değiştirilebilir.
public enum WOMPaths {
    public static let metadataFileName = "WindowsOnMac-bottle.json"

    public static var root: URL {
        if let override = ProcessInfo.processInfo.environment["WOM_HOME"], !override.isEmpty {
            return URL(fileURLWithPath: (override as NSString).expandingTildeInPath, isDirectory: true)
        }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
                .appendingPathComponent("Library/Application Support", isDirectory: true)
        return base.appendingPathComponent("WindowsOnMac", isDirectory: true)
    }

    /// Uygulamanın indirip kurduğu Wine motorları.
    public static var engines: URL { root.appendingPathComponent("Engines", isDirectory: true) }

    /// Wine prefix'leri (ortamlar / bottles).
    public static var bottles: URL { root.appendingPathComponent("Bottles", isDirectory: true) }

    /// Yarım kalan / geçici indirmeler.
    public static var downloads: URL { root.appendingPathComponent("Downloads", isDirectory: true) }

    /// Ortak ayar dosyası (uygulama ve `wom` aracı birlikte kullanır).
    public static var settingsFile: URL { root.appendingPathComponent("settings.json") }

    /// Program çalıştırma günlükleri.
    public static var logs: URL {
        if let override = ProcessInfo.processInfo.environment["WOM_HOME"], !override.isEmpty {
            return root.appendingPathComponent("Logs", isDirectory: true)
        }
        #if os(macOS)
        return URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
            .appendingPathComponent("Library/Logs/WindowsOnMac", isDirectory: true)
        #else
        return root.appendingPathComponent("Logs", isDirectory: true)
        #endif
    }

    /// Klasörü (gerekirse ara klasörlerle birlikte) oluşturur ve geri döndürür.
    @discardableResult
    public static func ensureDirectory(_ url: URL) throws -> URL {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Dosya sistemi için güvenli, okunabilir bir klasör adı üretir.
    public static func slug(_ name: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_."))
        var result = ""
        var lastWasDash = false
        for scalar in name.unicodeScalars {
            if allowed.contains(scalar) && scalar.isASCII {
                result.unicodeScalars.append(scalar)
                lastWasDash = false
            } else if let ascii = transliterate(scalar) {
                result += ascii
                lastWasDash = false
            } else if !lastWasDash {
                result += "-"
                lastWasDash = true
            }
        }
        let trimmed = result.trimmingCharacters(in: CharacterSet(charactersIn: "-."))
        return trimmed.isEmpty ? "bottle" : trimmed
    }

    private static func transliterate(_ scalar: Unicode.Scalar) -> String? {
        switch scalar {
        case "ç": return "c"
        case "Ç": return "C"
        case "ğ": return "g"
        case "Ğ": return "G"
        case "ı": return "i"
        case "İ": return "I"
        case "ö": return "o"
        case "Ö": return "O"
        case "ş": return "s"
        case "Ş": return "S"
        case "ü": return "u"
        case "Ü": return "U"
        default: return nil
        }
    }
}
