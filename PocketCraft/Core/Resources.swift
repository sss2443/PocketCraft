import Foundation

// MARK: - 资源类型

enum ResourceKind: String, CaseIterable, Identifiable {
    case shader
    case resourcepack
    case mod
    case datapack

    var id: String { rawValue }

    var title: String {
        switch self {
        case .shader: return "光影"
        case .resourcepack: return "资源包"
        case .mod: return "模组"
        case .datapack: return "数据包"
        }
    }

    var directory: String {
        switch self {
        case .shader: return "shaderpacks"
        case .resourcepack: return "resourcepacks"
        case .mod: return "mods"
        case .datapack: return "datapacks"
        }
    }

    var facet: String { "project_type:\(rawValue)" }

    var symbol: String {
        switch self {
        case .shader: return "sun.max"
        case .resourcepack: return "photo.on.rectangle"
        case .mod: return "puzzlepiece"
        case .datapack: return "tablecells"
        }
    }
}

// MARK: - Modrinth 模型

struct ModrinthSearchResponse: Decodable {
    struct Hit: Decodable, Identifiable {
        let project_id: String
        let slug: String?
        let title: String
        let description: String
        let icon_url: String?
        let downloads: Int
        let categories: [String]?

        var id: String { project_id }

        var downloadsLabel: String {
            if downloads >= 1000000 {
                return String(format: "%.1fM", Double(downloads) / 1000000.0)
            }
            if downloads >= 1000 {
                return String(format: "%.0fK", Double(downloads) / 1000.0)
            }
            return "\(downloads)"
        }
    }

    let hits: [Hit]
    let total_hits: Int?
}

struct ModrinthVersion: Decodable, Identifiable {
    struct File: Decodable {
        let url: String
        let filename: String
        let size: Int
        let primary: Bool
    }

    let id: String
    let name: String
    let version_number: String
    let game_versions: [String]
    let loaders: [String]
    let files: [File]

    var primaryFile: File? {
        files.first(where: { $0.primary }) ?? files.first
    }

    var sizeLabel: String {
        guard let file = primaryFile else { return "-" }
        return String(format: "%.1f MB", Double(file.size) / 1048576.0)
    }
}

// MARK: - Modrinth 接口

enum ModrinthAPI {
    static func search(kind: ResourceKind, query: String) async throws -> [ModrinthSearchResponse.Hit] {
        var components = URLComponents(string: "https://api.modrinth.com/v2/search")
        var items: [URLQueryItem] = [
            URLQueryItem(name: "limit", value: "20"),
            URLQueryItem(name: "index", value: "downloads"),
            URLQueryItem(name: "facets", value: "[[\"\(kind.facet)\"]]")
        ]
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            items.append(URLQueryItem(name: "query", value: trimmed))
        }
        components?.queryItems = items
        guard let url = components?.url else {
            throw LauncherError.malformed("Modrinth 搜索地址")
        }
        let response = try await HTTPClient.shared.fetchJSON(ModrinthSearchResponse.self, from: url)
        return response.hits
    }

    static func versions(projectID: String, gameVersion: String?, loader: String?) async throws -> [ModrinthVersion] {
        var components = URLComponents(string: "https://api.modrinth.com/v2/project/\(projectID)/version")
        var items: [URLQueryItem] = [URLQueryItem(name: "limit", value: "40")]
        if let gameVersion = gameVersion, !gameVersion.isEmpty {
            items.append(URLQueryItem(name: "game_versions", value: "[\"\(gameVersion)\"]"))
        }
        if let loader = loader, !loader.isEmpty {
            items.append(URLQueryItem(name: "loaders", value: "[\"\(loader)\"]"))
        }
        components?.queryItems = items
        guard let url = components?.url else {
            throw LauncherError.malformed("Modrinth 版本地址")
        }
        return try await HTTPClient.shared.fetchJSON([ModrinthVersion].self, from: url)
    }
}

// MARK: - 安装到实例目录

enum ResourceInstaller {
    static func destination(for file: ModrinthVersion.File, kind: ResourceKind, instance: GameInstance, paths: RuntimePaths) -> URL {
        paths.instanceDirectory(instance)
            .appendingPathComponent(kind.directory, isDirectory: true)
            .appendingPathComponent(file.filename)
    }

    static func isInstalled(file: ModrinthVersion.File, kind: ResourceKind, instance: GameInstance, paths: RuntimePaths) -> Bool {
        FileManager.default.fileExists(atPath: destination(for: file, kind: kind, instance: instance, paths: paths).path)
    }

    static func install(file: ModrinthVersion.File, kind: ResourceKind, instance: GameInstance, paths: RuntimePaths) async throws -> URL {
        guard let url = URL(string: file.url) else {
            throw LauncherError.malformed(file.filename)
        }
        let target = destination(for: file, kind: kind, instance: instance, paths: paths)
        try await HTTPClient.shared.download(url, to: target)
        let attributes = (try? FileManager.default.attributesOfItem(atPath: target.path)) ?? [:]
        let size = (attributes[.size] as? NSNumber)?.intValue ?? 0
        guard size > 0 else {
            throw LauncherError.missing(file.filename)
        }
        return target
    }
}

// MARK: - 浏览状态

final class ResourceBrowser: ObservableObject {
    @Published var hits: [ModrinthSearchResponse.Hit] = []
    @Published var isLoading = false
    @Published var message: String?

    func search(kind: ResourceKind, query: String) async {
        await MainActor.run {
            self.isLoading = true
            self.message = nil
        }
        do {
            let result = try await ModrinthAPI.search(kind: kind, query: query)
            await MainActor.run {
                self.hits = result
                self.isLoading = false
                if result.isEmpty {
                    self.message = "没有搜到结果"
                }
            }
        } catch {
            await MainActor.run {
                self.hits = []
                self.message = error.localizedDescription
                self.isLoading = false
            }
        }
    }
}
