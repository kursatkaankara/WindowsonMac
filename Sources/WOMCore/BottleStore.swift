import Foundation

/// Ortamları (bottle) diskte saklar. Her ortam, `Bottles` altında kendi
/// klasörüdür ve meta verisi o klasördeki `WindowsOnMac-bottle.json` dosyasındadır.
public final class BottleStore {
    public let root: URL

    public init(root: URL = WOMPaths.bottles) {
        self.root = root
    }

    public func loadAll() -> [Bottle] {
        let fm = FileManager.default
        guard let dirs = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey]) else {
            return []
        }
        var bottles: [Bottle] = []
        for dir in dirs where !dir.lastPathComponent.hasPrefix(".") {
            if let bottle = load(at: dir) {
                bottles.append(bottle)
            }
        }
        return bottles.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    public func load(at directory: URL) -> Bottle? {
        let metadata = directory.appendingPathComponent(WOMPaths.metadataFileName)
        guard let data = try? Data(contentsOf: metadata),
              var bottle = try? JSONDecoder.wom.decode(Bottle.self, from: data) else {
            return nil
        }
        bottle.url = directory
        return bottle
    }

    public func save(_ bottle: Bottle) throws {
        try WOMPaths.ensureDirectory(bottle.url)
        let data = try JSONEncoder.wom.encode(bottle)
        try data.write(to: bottle.metadataURL, options: .atomic)
    }

    /// Diskte boş bir ortam klasörü ve meta verisi oluşturur. Wine prefix'i
    /// `BottleManager.initialize` ile hazırlanır.
    public func create(name: String, engineID: String?, windowsVersion: WindowsVersion = .win10, settings: BottleSettings = BottleSettings()) throws -> Bottle {
        try WOMPaths.ensureDirectory(root)
        let directory = uniqueDirectory(for: name)
        let bottle = Bottle(name: name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Ortam" : name,
                            url: directory,
                            engineID: engineID,
                            windowsVersion: windowsVersion,
                            settings: settings)
        try save(bottle)
        return bottle
    }

    /// Var olan bir Wine prefix'ini (ör. ~/.wine) WindowsOnMac'e tanıtır.
    /// Prefix taşınmaz; meta veri dosyası prefix'in içine yazılır ve ortamlar
    /// listesinde görünmesi için `Bottles` altına bir sembolik bağlantı eklenir.
    public func adopt(prefix: URL, name: String, engineID: String?) throws -> Bottle {
        let fm = FileManager.default
        guard fm.fileExists(atPath: prefix.appendingPathComponent("system.reg").path) else {
            throw WOMError.message("Seçilen klasör bir Wine prefix'i değil (system.reg bulunamadı).")
        }
        try WOMPaths.ensureDirectory(root)
        let isInsideRoot = prefix.standardizedFileURL.path.hasPrefix(root.standardizedFileURL.path + "/")
        var location = prefix
        if !isInsideRoot {
            let link = uniqueDirectory(for: name)
            try fm.createSymbolicLink(at: link, withDestinationURL: prefix)
            location = link
        }
        let bottle = Bottle(name: name, url: location, engineID: engineID, isInitialized: true)
        try save(bottle)
        return bottle
    }

    /// Ortamı siler. macOS'ta Çöp Sepeti'ne taşınır.
    public func delete(_ bottle: Bottle) throws {
        let fm = FileManager.default
        let attributes = try? fm.attributesOfItem(atPath: bottle.url.path)
        if let type = attributes?[.type] as? FileAttributeType, type == .typeSymbolicLink {
            // Benimsenmiş prefix: yalnızca bağlantıyı ve meta veriyi kaldır.
            try? fm.removeItem(at: bottle.metadataURL)
            try fm.removeItem(at: bottle.url)
            return
        }
        #if os(macOS)
        do {
            try fm.trashItem(at: bottle.url, resultingItemURL: nil)
            return
        } catch {
            // Çöp Sepeti kullanılamıyorsa (ör. ağ sürücüsü) kalıcı olarak sil.
        }
        #endif
        try fm.removeItem(at: bottle.url)
    }

    /// Ada ya da kimliğe göre ortam bulur (büyük/küçük harf duyarsız).
    public func find(_ query: String, in bottles: [Bottle]? = nil) -> Bottle? {
        let all = bottles ?? loadAll()
        if let uuid = UUID(uuidString: query), let match = all.first(where: { $0.id == uuid }) {
            return match
        }
        if let exact = all.first(where: { $0.name == query }) { return exact }
        let lowered = query.lowercased()
        if let match = all.first(where: { $0.name.lowercased() == lowered }) { return match }
        if let match = all.first(where: { $0.url.lastPathComponent.lowercased() == lowered }) { return match }
        return nil
    }

    private func uniqueDirectory(for name: String) -> URL {
        let fm = FileManager.default
        let base = WOMPaths.slug(name)
        var candidate = root.appendingPathComponent(base, isDirectory: true)
        var counter = 2
        while fm.fileExists(atPath: candidate.path) || (try? fm.destinationOfSymbolicLink(atPath: candidate.path)) != nil {
            candidate = root.appendingPathComponent("\(base)-\(counter)", isDirectory: true)
            counter += 1
        }
        return candidate
    }
}
