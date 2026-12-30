import Foundation
import CryptoKit

enum LauncherError: LocalizedError {
    case http(Int, String)
    case malformed(String)
    case missing(String)
    case runtime(String)

    var errorDescription: String? {
        switch self {
        case let .http(code, what): return "网络请求失败（HTTP \(code)）：\(what)"
        case let .malformed(what): return "数据解析失败：\(what)"
        case let .missing(what): return "缺少文件：\(what)"
        case let .runtime(what): return "运行时：\(what)"
        }
    }
}

enum Endpoint {
    static let versionManifest = URL(string: "https://piston-meta.mojang.com/mc/game/version_manifest_v2.json")!
    static let resources = "https://resources.download.minecraft.net"
    static let libraries = "https://libraries.minecraft.net"
    static let fabricLoaderList = URL(string: "https://meta.fabricmc.net/v2/versions/loader")!
    static let fabricProfile = "https://meta.fabricmc.net/v2/versions/loader"
}

final class HTTPClient {
    static let shared = HTTPClient()

    private let session: URLSession

    init() {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 900
        configuration.httpMaximumConnectionsPerHost = 8
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: configuration)
    }

    private func makeRequest(_ url: URL) -> URLRequest {
        var request = URLRequest(url: url)
        request.setValue("PocketCraft/1.0 (iOS)", forHTTPHeaderField: "User-Agent")
        return request
    }

    func fetch(_ url: URL) async throws -> Data {
        let (data, response) = try await session.data(for: makeRequest(url))
        try validate(response, url: url)
        return data
    }

    func fetchJSON<T: Decodable>(_ type: T.Type, from url: URL) async throws -> T {
        let data = try await fetch(url)
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw LauncherError.malformed(url.lastPathComponent)
        }
    }

    func download(_ url: URL, to destination: URL) async throws {
        let (temporary, response) = try await session.download(for: makeRequest(url))
        try validate(response, url: url)
        let manager = FileManager.default
        try manager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: nil)
        if manager.fileExists(atPath: destination.path) {
            try manager.removeItem(at: destination)
        }
        try manager.moveItem(at: temporary, to: destination)
    }

    private func validate(_ response: URLResponse, url: URL) throws {
        guard let http = response as? HTTPURLResponse else {
            throw LauncherError.http(-1, url.lastPathComponent)
        }
        guard (200..<300).contains(http.statusCode) else {
            throw LauncherError.http(http.statusCode, url.lastPathComponent)
        }
    }
}

enum Digest {
    static func sha1(ofFileAt url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = Insecure.SHA1()
        while true {
            let chunk = try handle.read(upToCount: 1 << 20) ?? Data()
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    static func matches(file: URL, sha1: String?) -> Bool {
        guard let sha1 = sha1, !sha1.isEmpty else { return true }
        guard let actual = try? Digest.sha1(ofFileAt: file) else { return false }
        return actual.lowercased() == sha1.lowercased()
    }
}
