import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct GitHubAsset: Codable, Hashable {
    public var name: String
    public var browserDownloadURL: URL
    public var size: Int64

    enum CodingKeys: String, CodingKey {
        case name
        case browserDownloadURL = "browser_download_url"
        case size
    }

    public init(name: String, browserDownloadURL: URL, size: Int64) {
        self.name = name
        self.browserDownloadURL = browserDownloadURL
        self.size = size
    }
}

public struct GitHubRelease: Codable, Hashable {
    public var tagName: String
    public var name: String?
    public var htmlURL: URL
    public var body: String?
    public var draft: Bool
    public var prerelease: Bool
    public var publishedAt: String?
    public var assets: [GitHubAsset]

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case name
        case htmlURL = "html_url"
        case body
        case draft
        case prerelease
        case publishedAt = "published_at"
        case assets
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        tagName = try c.decode(String.self, forKey: .tagName)
        name = try c.decodeIfPresent(String.self, forKey: .name)
        htmlURL = try c.decode(URL.self, forKey: .htmlURL)
        body = try c.decodeIfPresent(String.self, forKey: .body)
        draft = try c.decodeIfPresent(Bool.self, forKey: .draft) ?? false
        prerelease = try c.decodeIfPresent(Bool.self, forKey: .prerelease) ?? false
        publishedAt = try c.decodeIfPresent(String.self, forKey: .publishedAt)
        assets = try c.decodeIfPresent([GitHubAsset].self, forKey: .assets) ?? []
    }

    public init(tagName: String, name: String?, htmlURL: URL, body: String?, draft: Bool, prerelease: Bool, publishedAt: String?, assets: [GitHubAsset]) {
        self.tagName = tagName
        self.name = name
        self.htmlURL = htmlURL
        self.body = body
        self.draft = draft
        self.prerelease = prerelease
        self.publishedAt = publishedAt
        self.assets = assets
    }
}

public enum WOMError: LocalizedError, Equatable {
    case http(status: Int, url: String)
    case invalidResponse(String)
    case noEngine
    case engineNotFound(String)
    case bottleNotFound(String)
    case commandFailed(command: String, status: Int32, output: String)
    case archiveInvalid(String)
    case cancelled
    case message(String)

    public var errorDescription: String? {
        switch self {
        case let .http(status, url):
            return "Sunucu hatası (HTTP \(status)): \(url)"
        case let .invalidResponse(detail):
            return "Beklenmeyen yanıt: \(detail)"
        case .noEngine:
            return "Kurulu bir Wine motoru bulunamadı. Önce bir Wine motoru indirin veya ekleyin."
        case let .engineNotFound(id):
            return "Wine motoru bulunamadı: \(id)"
        case let .bottleNotFound(name):
            return "Ortam bulunamadı: \(name)"
        case let .commandFailed(command, status, output):
            let tail = output.split(separator: "\n").suffix(15).joined(separator: "\n")
            return "Komut başarısız oldu (\(status)): \(command)\n\(tail)"
        case let .archiveInvalid(detail):
            return "Arşiv geçersiz: \(detail)"
        case .cancelled:
            return "İşlem iptal edildi."
        case let .message(text):
            return text
        }
    }
}

public enum GitHubAPI {
    public static func request(_ url: URL) -> URLRequest {
        var request = URLRequest(url: url)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("WindowsOnMac", forHTTPHeaderField: "User-Agent")
        // İsteğe bağlı: oran sınırına takılmamak için (ör. CI) bir GitHub jetonu verilebilir.
        if let token = ProcessInfo.processInfo.environment["WOM_GITHUB_TOKEN"], !token.isEmpty {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        request.timeoutInterval = 30
        return request
    }

    public static func fetchData(_ url: URL, session: URLSession = .shared) async throws -> Data {
        let request = request(url)
        return try await withCheckedThrowingContinuation { continuation in
            let task = session.dataTask(with: request) { data, response, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                    continuation.resume(throwing: WOMError.http(status: http.statusCode, url: url.absoluteString))
                    return
                }
                continuation.resume(returning: data ?? Data())
            }
            task.resume()
        }
    }

    public static func releases(repository: String, perPage: Int = 40, session: URLSession = .shared) async throws -> [GitHubRelease] {
        guard let url = URL(string: "https://api.github.com/repos/\(repository)/releases?per_page=\(perPage)") else {
            throw WOMError.invalidResponse(repository)
        }
        let data = try await fetchData(url, session: session)
        return try JSONDecoder().decode([GitHubRelease].self, from: data)
    }

    public static func latestRelease(repository: String, session: URLSession = .shared) async throws -> GitHubRelease {
        guard let url = URL(string: "https://api.github.com/repos/\(repository)/releases/latest") else {
            throw WOMError.invalidResponse(repository)
        }
        let data = try await fetchData(url, session: session)
        return try JSONDecoder().decode(GitHubRelease.self, from: data)
    }
}

/// WindowsOnMac'in kendi sürümlerini GitHub Releases üzerinden kontrol eder.
public enum AppUpdateChecker {
    public static let repository = "kursatkaankara/WindowsonMac"

    public static var releasesPage: URL {
        URL(string: "https://github.com/\(repository)/releases")!
    }

    public static var latestDMG: URL {
        URL(string: "https://github.com/\(repository)/releases/latest/download/WindowsOnMac.dmg")!
    }

    public struct Update: Equatable {
        public var version: String
        public var release: GitHubRelease
        public var downloadURL: URL
        public var notes: String
    }

    public static func check(currentVersion: String, session: URLSession = .shared) async throws -> Update? {
        let release = try await GitHubAPI.latestRelease(repository: repository, session: session)
        return evaluate(release: release, currentVersion: currentVersion)
    }

    public static func evaluate(release: GitHubRelease, currentVersion: String) -> Update? {
        guard !release.draft, !release.prerelease else { return nil }
        let latest = LooseVersion(release.tagName)
        let current = LooseVersion(currentVersion)
        guard latest.isValid, latest > current else { return nil }
        let dmg = release.assets.first(where: { $0.name.lowercased().hasSuffix(".dmg") })?.browserDownloadURL
        return Update(
            version: latest.components.map(String.init).joined(separator: "."),
            release: release,
            downloadURL: dmg ?? release.htmlURL,
            notes: release.body ?? ""
        )
    }
}
