import Foundation

/// Bir Wine kurulumu ("motor"). Kimliği, `bin` klasörünün gerçek (symlink'i
/// çözülmüş) yoludur; böylece aynı kurulum iki farklı yerden bulunsa da tek görünür.
public struct WineEngine: Codable, Hashable, Identifiable {
    public enum Source: String, Codable, CaseIterable {
        /// WindowsOnMac'in indirip kendi klasörüne kurduğu motor.
        case managed
        /// /Applications altındaki "Wine Stable.app" gibi bir uygulama.
        case application
        /// Homebrew ile kurulmuş wine.
        case homebrew
        /// Kullanıcının elle eklediği konum.
        case custom

        public var displayName: String {
            switch self {
            case .managed: return "WindowsOnMac"
            case .application: return "Uygulama"
            case .homebrew: return "Homebrew"
            case .custom: return "Özel"
            }
        }
    }

    public var id: String
    public var name: String
    public var binDirectory: URL
    public var source: Source
    public var version: String?

    public init(name: String, binDirectory: URL, source: Source, version: String?) {
        let resolved = binDirectory.resolvingSymlinksInPath().standardizedFileURL
        self.id = resolved.path
        self.name = name
        self.binDirectory = resolved
        self.source = source
        self.version = version
    }

    /// Program çalıştırmak için kullanılacak `wine` yükleyicisi.
    /// Eski (wow64 olmayan) sürümlerde 64 bit yükleyici `wine64` adını taşır;
    /// yeni sürümlerde yalnızca `wine` vardır.
    public var wineExecutable: URL {
        let wine64 = binDirectory.appendingPathComponent("wine64")
        if FileManager.default.isExecutableFile(atPath: wine64.path) {
            return wine64
        }
        return binDirectory.appendingPathComponent("wine")
    }

    public var wineserverExecutable: URL {
        binDirectory.appendingPathComponent("wineserver")
    }

    /// Motorun içinde bulunduğu .app paketi (varsa).
    public var appBundle: URL? {
        var url = binDirectory
        for _ in 0..<5 {
            url = url.deletingLastPathComponent()
            if url.pathExtension == "app" { return url }
            if url.path == "/" { break }
        }
        return nil
    }

    public var isAvailable: Bool {
        FileManager.default.isExecutableFile(atPath: wineExecutable.path)
    }

    public var displayName: String {
        if let version, !version.isEmpty, !name.contains(version) {
            return "\(name) \(version)"
        }
        return name
    }

    /// WindowsOnMac tarafından kurulmuşsa motorun kök klasörü (silme için).
    public var managedRoot: URL? {
        guard source == .managed else { return nil }
        let enginesPath = WOMPaths.engines.resolvingSymlinksInPath().standardizedFileURL.path
        var url = binDirectory
        while url.path.count > enginesPath.count {
            let parent = url.deletingLastPathComponent()
            if parent.resolvingSymlinksInPath().standardizedFileURL.path == enginesPath {
                return url
            }
            url = parent
        }
        return nil
    }
}

/// Bilgisayardaki Wine kurulumlarını bulur.
public enum EngineLocator {
    /// Bir `bin` klasörünü doğrular ve motor oluşturur.
    public static func engine(binDirectory: URL, source: Source, fallbackName: String? = nil) -> WineEngine? {
        let fm = FileManager.default
        let candidates = ["wine64", "wine"].map { binDirectory.appendingPathComponent($0).path }
        guard candidates.contains(where: { fm.isExecutableFile(atPath: $0) }) else { return nil }

        var name = fallbackName ?? "Wine"
        var version: String? = nil
        let resolvedBin = binDirectory.resolvingSymlinksInPath()
        let probe = WineEngine(name: name, binDirectory: resolvedBin, source: source, version: nil)
        if let bundle = probe.appBundle, let info = bundleInfo(bundle) {
            if let bundleName = info["CFBundleName"] as? String, !bundleName.isEmpty {
                name = bundleName
            }
            version = info["CFBundleShortVersionString"] as? String
        }
        return WineEngine(name: name, binDirectory: resolvedBin, source: source, version: version)
    }

    public typealias Source = WineEngine.Source

    /// Kullanıcının seçtiği herhangi bir konumdan motoru çözer:
    /// `.app` paketi, `bin` klasörü, `wine` ikilisi ya da içinde `bin` olan kök klasör.
    public static func engine(fromUserPath url: URL, source: Source = .custom) -> WineEngine? {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { return nil }

        if !isDir.boolValue {
            // Doğrudan wine / wine64 ikilisi seçildi.
            return engine(binDirectory: url.resolvingSymlinksInPath().deletingLastPathComponent(), source: source)
        }
        let candidates = [
            url,
            url.appendingPathComponent("bin"),
            url.appendingPathComponent("Contents/Resources/wine/bin"),
            url.appendingPathComponent("wine/bin"),
        ]
        for candidate in candidates {
            if let found = engine(binDirectory: candidate, source: source, fallbackName: url.deletingPathExtension().lastPathComponent) {
                return found
            }
        }
        // Bir klasör seviyesi aşağıda .app arayalım (ör. indirilmiş arşiv klasörü).
        if let children = try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil) {
            for child in children.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) where child.pathExtension == "app" {
                if let found = engine(binDirectory: child.appendingPathComponent("Contents/Resources/wine/bin"), source: source) {
                    return found
                }
            }
        }
        return nil
    }

    /// Bilinen tüm konumları tarar.
    public static func discover(settings: WOMSettings = WOMSettings.load(),
                                managedRoot: URL = WOMPaths.engines,
                                applicationFolders: [URL] = defaultApplicationFolders,
                                homebrewBinFolders: [URL] = defaultHomebrewFolders) -> [WineEngine] {
        var found: [WineEngine] = []
        var seen = Set<String>()

        func add(_ engine: WineEngine?) {
            guard let engine, !seen.contains(engine.id) else { return }
            seen.insert(engine.id)
            found.append(engine)
        }

        let fm = FileManager.default

        // 1) WindowsOnMac'in kurduğu motorlar
        if let dirs = try? fm.contentsOfDirectory(at: managedRoot, includingPropertiesForKeys: nil) {
            for dir in dirs.sorted(by: { $0.lastPathComponent > $1.lastPathComponent }) where !dir.lastPathComponent.hasPrefix(".") {
                add(engine(fromUserPath: dir, source: .managed))
            }
        }

        // 2) /Applications ve ~/Applications içindeki Wine*.app
        for folder in applicationFolders {
            guard let apps = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { continue }
            for app in apps.sorted(by: { $0.lastPathComponent < $1.lastPathComponent })
            where app.pathExtension == "app" && app.lastPathComponent.lowercased().hasPrefix("wine") {
                add(engine(binDirectory: app.appendingPathComponent("Contents/Resources/wine/bin"), source: .application))
            }
        }

        // 3) Homebrew
        for folder in homebrewBinFolders {
            for binary in ["wine64", "wine"] {
                let path = folder.appendingPathComponent(binary)
                guard fm.isExecutableFile(atPath: path.path) else { continue }
                let realBin = path.resolvingSymlinksInPath().deletingLastPathComponent()
                let isAppBundle = realBin.path.contains(".app/")
                add(engine(binDirectory: realBin,
                           source: isAppBundle ? .application : .homebrew,
                           fallbackName: "Homebrew Wine"))
                break
            }
        }

        // 4) Kullanıcının eklediği konumlar
        for path in settings.customEnginePaths {
            add(engine(fromUserPath: URL(fileURLWithPath: path), source: .custom))
        }

        return found
    }

    public static var defaultApplicationFolders: [URL] {
        [
            URL(fileURLWithPath: "/Applications", isDirectory: true),
            URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true).appendingPathComponent("Applications", isDirectory: true),
        ]
    }

    public static var defaultHomebrewFolders: [URL] {
        [
            URL(fileURLWithPath: "/opt/homebrew/bin", isDirectory: true),
            URL(fileURLWithPath: "/usr/local/bin", isDirectory: true),
        ]
    }

    static func bundleInfo(_ bundle: URL) -> [String: Any]? {
        let plist = bundle.appendingPathComponent("Contents/Info.plist")
        guard let data = try? Data(contentsOf: plist),
              let object = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let dict = object as? [String: Any] else {
            return nil
        }
        return dict
    }

    /// Ayarlara ve mevcut motorlara göre kullanılacak motoru seçer.
    public static func resolve(preferredID: String?, settings: WOMSettings, engines: [WineEngine]) -> WineEngine? {
        if let preferredID, let match = engines.first(where: { $0.id == preferredID }) {
            return match
        }
        if let defaultID = settings.defaultEngineID, let match = engines.first(where: { $0.id == defaultID }) {
            return match
        }
        return engines.first
    }
}
