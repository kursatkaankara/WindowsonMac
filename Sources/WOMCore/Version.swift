import Foundation

public enum WOMVersion {
    /// Derleme betiği (scripts/build-app.sh) bu değeri VERSION dosyasındaki sürümle değiştirir.
    public static let fallback = "1.0.0"

    /// Uygulama paketinin Info.plist'indeki sürüm; yoksa derleme sırasında gömülen sürüm.
    public static var current: String {
        if let value = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String, !value.isEmpty {
            return value
        }
        return fallback
    }
}
