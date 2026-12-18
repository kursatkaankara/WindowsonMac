import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// İndirilebilir bir Wine paketi.
public struct WineDownload: Codable, Hashable, Identifiable {
    public var id: String { assetName }
    public var channel: String
    public var version: String
    public var assetName: String
    public var url: URL
    public var size: Int64
    public var releasePage: URL?

    public init(channel: String, version: String, assetName: String, url: URL, size: Int64, releasePage: URL?) {
        self.channel = channel
        self.version = version
        self.assetName = assetName
        self.url = url
        self.size = size
        self.releasePage = releasePage
    }

    public var displayName: String {
        "Wine \(channel.prefix(1).uppercased() + channel.dropFirst()) \(version)"
    }

    /// Motorun kurulacağı klasör adı.
    public var folderName: String {
        "wine-\(channel)-\(version)"
    }

    public var channelDescription: String {
        switch channel {
        case "stable": return "Kararlı sürüm. En az sürpriz."
        case "devel": return "Geliştirme sürümü. Daha yeni düzeltmeler, iki haftada bir güncellenir."
        case "staging": return "Devel + deneysel yamalar. Uyumluluk bazen daha iyi."
        default: return ""
        }
    }
}

/// macOS için derlenmiş Wine paketlerinin listesi.
///
/// Kaynak: Gcenx/macOS_Wine_builds (Homebrew'daki `wine-stable` / `wine@devel`
/// cask'larının da kullandığı paketler). Dosya adları zamanla değiştiği için
/// esnek bir kalıpla eşleştirilir: `wine-devel-11.23-macos-x64.tar.xz`,
/// `wine-stable-10.0-osx64.tar.xz` …
public enum WineCatalog {
    public static let repositories = ["Gcenx/macOS_Wine_builds"]
    public static let channelOrder = ["stable", "devel", "staging"]

    public static func parseAssetName(_ name: String) -> (channel: String, version: String)? {
        let lower = name.lowercased()
        guard lower.hasPrefix("wine-"), lower.hasSuffix(".tar.xz") || lower.hasSuffix(".tar.gz") else { return nil }
        guard lower.contains("osx") || lower.contains("macos") || lower.contains("darwin") else { return nil }
        // Apple Silicon'a özel (arm64) bir paket yayınlanırsa onu da kabul et; ama
        // bilinen tüm paketler x86_64'tür ve Rosetta 2 ile çalışır.
        let stem = String(lower.dropFirst("wine-".count))
        let parts = stem.split(separator: "-", omittingEmptySubsequences: true).map(String.init)
        guard parts.count >= 2 else { return nil }
        let channel = parts[0]
        guard channelOrder.contains(channel) else { return nil }
        let version = parts[1]
        guard let first = version.first, first.isNumber else { return nil }
        return (channel, version)
    }

    public static func downloads(from releases: [GitHubRelease]) -> [WineDownload] {
        var result: [WineDownload] = []
        for release in releases where !release.draft {
            for asset in release.assets {
                guard let parsed = parseAssetName(asset.name) else { continue }
                result.append(WineDownload(
                    channel: parsed.channel,
                    version: parsed.version,
                    assetName: asset.name,
                    url: asset.browserDownloadURL,
                    size: asset.size,
                    releasePage: release.htmlURL
                ))
            }
        }
        return result.sorted { lhs, rhs in
            let li = channelOrder.firstIndex(of: lhs.channel) ?? 99
            let ri = channelOrder.firstIndex(of: rhs.channel) ?? 99
            if li != ri { return li < ri }
            return LooseVersion(lhs.version) > LooseVersion(rhs.version)
        }
    }

    /// Her kanalın en yeni sürümü (stable, devel, staging sırasıyla).
    public static func newestPerChannel(_ downloads: [WineDownload]) -> [WineDownload] {
        var picked: [String: WineDownload] = [:]
        for item in downloads {
            if let existing = picked[item.channel], LooseVersion(existing.version) >= LooseVersion(item.version) {
                continue
            }
            picked[item.channel] = item
        }
        return channelOrder.compactMap { picked[$0] }
    }

    public static func fetchAvailable(session: URLSession = .shared) async throws -> [WineDownload] {
        var all: [GitHubRelease] = []
        for repo in repositories {
            all += try await GitHubAPI.releases(repository: repo, perPage: 50, session: session)
        }
        return downloads(from: all)
    }

    /// Kurulum için önerilen paket: stable varsa o, yoksa devel.
    public static func recommended(_ downloads: [WineDownload]) -> WineDownload? {
        let newest = newestPerChannel(downloads)
        return newest.first(where: { $0.channel == "stable" })
            ?? newest.first(where: { $0.channel == "devel" })
            ?? newest.first
    }
}

/// İlerleme bildirimli dosya indirici.
public final class FileDownloader: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    public typealias Progress = (_ received: Int64, _ expected: Int64) -> Void

    private let destination: URL
    private let progress: Progress?
    private var continuation: CheckedContinuation<URL, Error>?
    private var session: URLSession?
    private var task: URLSessionDownloadTask?
    private var moveError: Error?
    private let lock = NSLock()

    public init(destination: URL, progress: Progress?) {
        self.destination = destination
        self.progress = progress
    }

    public func download(from url: URL) async throws -> URL {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<URL, Error>) in
                lock.lock()
                self.continuation = continuation
                lock.unlock()
                let configuration = URLSessionConfiguration.default
                configuration.timeoutIntervalForRequest = 60
                configuration.timeoutIntervalForResource = 60 * 60 * 2
                let session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
                self.session = session
                var request = URLRequest(url: url)
                request.setValue("WindowsOnMac", forHTTPHeaderField: "User-Agent")
                let task = session.downloadTask(with: request)
                self.task = task
                task.resume()
            }
        } onCancel: {
            self.cancel()
        }
    }

    public func cancel() {
        task?.cancel()
    }

    private func finish(_ result: Result<URL, Error>) {
        lock.lock()
        let continuation = self.continuation
        self.continuation = nil
        lock.unlock()
        continuation?.resume(with: result)
        session?.finishTasksAndInvalidate()
    }

    public func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        progress?(totalBytesWritten, totalBytesExpectedToWrite)
    }

    public func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        if let http = downloadTask.response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            moveError = WOMError.http(status: http.statusCode, url: downloadTask.originalRequest?.url?.absoluteString ?? "")
            return
        }
        do {
            let fm = FileManager.default
            try WOMPaths.ensureDirectory(destination.deletingLastPathComponent())
            if fm.fileExists(atPath: destination.path) {
                try fm.removeItem(at: destination)
            }
            try fm.moveItem(at: location, to: destination)
        } catch {
            moveError = error
        }
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error {
            let nsError = error as NSError
            if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled {
                finish(.failure(WOMError.cancelled))
            } else {
                finish(.failure(error))
            }
        } else if let moveError {
            finish(.failure(moveError))
        } else {
            finish(.success(destination))
        }
    }
}

/// Wine paketlerini indirip `Engines` klasörüne kurar.
public enum EngineInstaller {
    public enum Stage: Equatable {
        case downloading(received: Int64, expected: Int64)
        case extracting
        case finishing
    }

    public static func install(_ download: WineDownload,
                               enginesRoot: URL = WOMPaths.engines,
                               onStage: @escaping (Stage) -> Void) async throws -> WineEngine {
        let archive = WOMPaths.downloads.appendingPathComponent(download.assetName)
        let downloader = FileDownloader(destination: archive) { received, expected in
            onStage(.downloading(received: received, expected: expected > 0 ? expected : download.size))
        }
        _ = try await downloader.download(from: download.url)
        defer { try? FileManager.default.removeItem(at: archive) }
        try Task.checkCancellation()
        onStage(.extracting)
        let engine = try await installArchive(at: archive, folderName: download.folderName, enginesRoot: enginesRoot)
        onStage(.finishing)
        return engine
    }

    /// Yerel bir `.tar.xz` / `.tar.gz` Wine paketini kurar.
    public static func installArchive(at archive: URL, folderName: String, enginesRoot: URL = WOMPaths.engines) async throws -> WineEngine {
        let fm = FileManager.default
        try WOMPaths.ensureDirectory(enginesRoot)
        let staging = enginesRoot.appendingPathComponent(".staging-\(UUID().uuidString)", isDirectory: true)
        try WOMPaths.ensureDirectory(staging)
        defer { try? fm.removeItem(at: staging) }

        let flags = archive.lastPathComponent.lowercased().hasSuffix(".gz") ? "-xzf" : "-xJf"
        let result = try await ProcessRunner.run(
            executable: URL(fileURLWithPath: "/usr/bin/tar"),
            arguments: [flags, archive.path, "-C", staging.path]
        )
        guard result.status == 0 else {
            throw WOMError.commandFailed(command: "tar \(flags) \(archive.lastPathComponent)", status: result.status, output: result.output)
        }

        guard EngineLocator.engine(fromUserPath: staging, source: .managed) != nil else {
            throw WOMError.archiveInvalid("Arşivde wine ikilisi bulunamadı (\(archive.lastPathComponent)).")
        }

        let destination = enginesRoot.appendingPathComponent(WOMPaths.slug(folderName), isDirectory: true)
        if fm.fileExists(atPath: destination.path) {
            try fm.removeItem(at: destination)
        }
        try fm.moveItem(at: staging, to: destination)

        #if os(macOS)
        // İnternetten gelen dosyalar karantinaya alınmışsa Gatekeeper wine'ı engeller.
        _ = try? await ProcessRunner.run(
            executable: URL(fileURLWithPath: "/usr/bin/xattr"),
            arguments: ["-dr", "com.apple.quarantine", destination.path]
        )
        #endif

        guard let engine = EngineLocator.engine(fromUserPath: destination, source: .managed) else {
            throw WOMError.archiveInvalid("Kurulan motor doğrulanamadı.")
        }
        return engine
    }

    /// WindowsOnMac'in kurduğu bir motoru siler.
    public static func uninstall(_ engine: WineEngine) throws {
        guard let root = engine.managedRoot else {
            throw WOMError.message("Bu motor WindowsOnMac tarafından kurulmadı; kendi konumundan silinmelidir.")
        }
        try FileManager.default.removeItem(at: root)
    }
}
