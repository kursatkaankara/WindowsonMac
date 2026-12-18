import Foundation
#if canImport(Darwin)
import Darwin
#endif

/// Donanım / işletim sistemi bilgileri.
public enum SystemInfo {
    /// Apple Silicon (M serisi) işlemci mi? Uygulama Rosetta altında çalışsa da doğru sonuç verir.
    public static var isAppleSilicon: Bool {
        #if os(macOS)
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        if sysctlbyname("hw.optional.arm64", &value, &size, nil, 0) == 0 {
            return value == 1
        }
        return false
        #else
        return false
        #endif
    }

    /// x86_64 Wine ikililerini çalıştırmak için Rosetta 2 kurulu mu?
    public static var isRosettaInstalled: Bool {
        #if os(macOS)
        guard isAppleSilicon else { return true }
        let fm = FileManager.default
        return fm.fileExists(atPath: "/Library/Apple/usr/share/rosetta/rosetta")
            || fm.fileExists(atPath: "/Library/Apple/usr/libexec/oah/libRosettaRuntime")
        #else
        return true
        #endif
    }

    /// Rosetta'yı kurmak için çalıştırılması gereken komut (yönetici izni ister).
    public static let rosettaInstallCommand = "/usr/sbin/softwareupdate --install-rosetta --agree-to-license"

    public static var operatingSystem: String {
        ProcessInfo.processInfo.operatingSystemVersionString
    }

    public static var architectureDescription: String {
        isAppleSilicon ? "Apple Silicon (arm64). Wine, Rosetta 2 ile x86_64 olarak çalışır." : "Intel (x86_64)"
    }
}
