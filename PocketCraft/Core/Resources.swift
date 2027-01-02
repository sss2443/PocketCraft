import Foundation

// MARK: - 资源类型

enum ResourceKind: String, CaseIterable, Identifiable {
    case shader
    case resourcepack
    case mod
    case datapack
    case world

    var id: String { rawValue }

    var title: String {
        switch self {
        case .shader: return "光影"
        case .resourcepack: return "资源包"
        case .mod: return "模组"
        case .datapack: return "数据包"
        case .world: return "地图"
        }
    }

    var directory: String {
        switch self {
        case .shader: return "shaderpacks"
        case .resourcepack: return "resourcepacks"
        case .mod: return "mods"
        case .datapack: return "datapacks"
        case .world: return "saves"
        }
    }

    var symbol: String {
        switch self {
        case .shader: return "sun.max"
        case .resourcepack: return "photo.on.rectangle"
        case .mod: return "puzzlepiece"
        case .datapack: return "tablecells"
        case .world: return "map"
        }
    }

    /// Modrinth 只有 mod / modpack / resourcepack / shader / datapack，没有地图
    var modrinthFacet: String? {
        self == .world ? nil : "project_type:\(rawValue)"
    }

    /// CurseForge Minecraft（gameId 432）的 classId
    var curseClassID: Int? {
        switch self {
        case .mod: return 6
        case .resourcepack: return 12
        case .world: return 17
        case .shader: return 6552
        case .datapack: return 6945
        }
    }
}

// MARK: - 目录来源

enum CatalogSource: String, CaseIterable, Identifiable {
    case modrinth
    case curseforge

    var id: String { rawValue }

    var title: String {
        switch self {
        case .modrinth: return "Modrinth"
        case .curseforge: return "CurseForge"
        }
    }

    var kinds: [ResourceKind] {
        switch self {
        case .modrinth: return [.shader, .resourcepack, .mod, .datapack]
        case .curseforge: return [.mod, .resourcepack, .shader, .datapack, .world]
        }
    }

    var needsKey: Bool { self == .curseforge }
}

// MARK: - 统一模型

struct RemoteItem: Identifiable {
    let id: String
    let source: CatalogSource
    let projectID: String
    let title: String
    let summary: String
    let iconURL: URL?
    let downloadsLabel: String
}

struct RemoteVersion: Identifiable {
    let id: String
    let title: String
    let subtitle: String
    let sizeLabel: String
    let fileName: String
    let directURL: URL?
    let projectID: String
    let fileID: String
}

private func compactCount(_ value: Double) -> String {
    if value >= 1_000_000 { return String(format: "%.1fM", value / 1_000_000) }
    if value >= 1_000 { return String(format: "%.0fK", value / 1_000) }
    return String(format: "%.0f", value)
}

// MARK: - Modrinth

enum ModrinthAPI {
    private struct SearchResponse: Decodable {
        struct Hit: Decodable {
            let project_id: String
            let title: String
            let description: String
            let icon_url: String?
            let downloads: Int
        }

        let hits: [Hit]
    }

    private struct Version: Decodable {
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
        let files: [File]

        var primaryFile: File? {
            files.first(where: { $0.primary }) ?? files.first
        }
    }

    static func search(kind: ResourceKind, query: String, page: Int) async throws -> [RemoteItem] {
        guard let facet = kind.modrinthFacet else {
            throw LauncherError.malformed("Modrinth 没有地图分类")
        }
        var components = URLComponents(string: "https://api.modrinth.com/v2/search")
        var items: [URLQueryItem] = [
            URLQueryItem(name: "limit", value: "20"),
            URLQueryItem(name: "offset", value: String(page * 20)),
            URLQueryItem(name: "index", value: "downloads"),
            URLQueryItem(name: "facets", value: "[[\"\(facet)\"]]")
        ]
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            items.append(URLQueryItem(name: "query", value: trimmed))
        }
        components?.queryItems = items
        guard let url = components?.url else {
            throw LauncherError.malformed("Modrinth 搜索地址")
        }
        let response = try await HTTPClient.shared.fetchJSON(SearchResponse.self, from: url)
        return response.hits.map { hit in
            RemoteItem(
                id: "mr:\(hit.project_id)",
                source: .modrinth,
                projectID: hit.project_id,
                title: hit.title,
                summary: hit.description,
                iconURL: hit.icon_url.flatMap { URL(string: $0) },
                downloadsLabel: compactCount(Double(hit.downloads))
            )
        }
    }

    static func versions(projectID: String, gameVersion: String?, loader: LoaderKind, kind: ResourceKind) async throws -> [RemoteVersion] {
        var components = URLComponents(string: "https://api.modrinth.com/v2/project/\(projectID)/version")
        var items: [URLQueryItem] = [URLQueryItem(name: "limit", value: "40")]
        if let gameVersion = gameVersion, !gameVersion.isEmpty {
            items.append(URLQueryItem(name: "game_versions", value: "[\"\(gameVersion)\"]"))
        }
        if kind == .mod, loader != .vanilla {
            items.append(URLQueryItem(name: "loaders", value: "[\"\(loader.rawValue)\"]"))
        }
        components?.queryItems = items
        guard let url = components?.url else {
            throw LauncherError.malformed("Modrinth 版本地址")
        }
        let list = try await HTTPClient.shared.fetchJSON([Version].self, from: url)
        return list.compactMap { version in
            guard let file = version.primaryFile else { return nil }
            return RemoteVersion(
                id: "mr:\(version.id)",
                title: version.name,
                subtitle: "\(version.version_number) · \(version.game_versions.prefix(3).joined(separator: ", "))",
                sizeLabel: String(format: "%.1f MB", Double(file.size) / 1_048_576),
                fileName: file.filename,
                directURL: URL(string: file.url),
                projectID: projectID,
                fileID: version.id
            )
        }
    }
}

// MARK: - CurseForge

struct CFMod: Decodable {
    struct Logo: Decodable {
        let thumbnailUrl: String?
        let url: String?
    }

    let id: Int
    let name: String
    let slug: String?
    let summary: String
    let downloadCount: Double
    let logo: Logo?
    let latestFiles: [CFFile]?
}

struct CFFile: Decodable {
    let id: Int
    let displayName: String
    let fileName: String
    let fileLength: Double
    let downloadUrl: String?
    let gameVersions: [String]
}

enum CurseForgeAPI {
    static let base = URL(string: "https://api.curseforge.com/v1")!
    static let minecraftGameID = "432"

    private struct ListEnvelope<T: Decodable>: Decodable {
        let data: [T]
    }

    private struct StringEnvelope: Decodable {
        let data: String
    }

    static func headers(_ key: String) -> [String: String] {
        ["x-api-key": key, "Accept": "application/json"]
    }

    static func search(kind: ResourceKind, query: String, page: Int, key: String, gameVersion: String?) async throws -> [RemoteItem] {
        guard let classID = kind.curseClassID else {
            throw LauncherError.malformed("CurseForge 不支持的分类")
        }
        var components = URLComponents(url: base.appendingPathComponent("mods/search"), resolvingAgainstBaseURL: false)
        var items: [URLQueryItem] = [
            URLQueryItem(name: "gameId", value: minecraftGameID),
            URLQueryItem(name: "classId", value: String(classID)),
            URLQueryItem(name: "sortField", value: "6"),
            URLQueryItem(name: "sortOrder", value: "desc"),
            URLQueryItem(name: "pageSize", value: "20"),
            URLQueryItem(name: "index", value: String(page * 20))
        ]
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            items.append(URLQueryItem(name: "searchFilter", value: trimmed))
        }
        if kind != .world, let gameVersion = gameVersion, !gameVersion.isEmpty {
            items.append(URLQueryItem(name: "gameVersion", value: gameVersion))
        }
        components?.queryItems = items
        guard let url = components?.url else {
            throw LauncherError.malformed("CurseForge 搜索地址")
        }
        let response = try await HTTPClient.shared.fetchJSON(ListEnvelope<CFMod>.self, from: url, headers: headers(key))
        return response.data.map { mod in
            RemoteItem(
                id: "cf:\(mod.id)",
                source: .curseforge,
                projectID: String(mod.id),
                title: mod.name,
                summary: mod.summary,
                iconURL: mod.logo.flatMap { $0.thumbnailUrl }.flatMap { URL(string: $0) },
                downloadsLabel: compactCount(mod.downloadCount)
            )
        }
    }

    static func versions(modID: String, kind: ResourceKind, gameVersion: String?, loader: LoaderKind, key: String) async throws -> [RemoteVersion] {
        var components = URLComponents(url: base.appendingPathComponent("mods/\(modID)/files"), resolvingAgainstBaseURL: false)
        var items: [URLQueryItem] = [URLQueryItem(name: "pageSize", value: "50")]
        if kind != .world, let gameVersion = gameVersion, !gameVersion.isEmpty {
            items.append(URLQueryItem(name: "gameVersion", value: gameVersion))
        }
        if kind == .mod, let loaderType = modLoaderType(loader) {
            items.append(URLQueryItem(name: "modLoaderType", value: String(loaderType)))
        }
        components?.queryItems = items
        guard let url = components?.url else {
            throw LauncherError.malformed("CurseForge 文件地址")
        }
        let response = try await HTTPClient.shared.fetchJSON(ListEnvelope<CFFile>.self, from: url, headers: headers(key))
        return response.data.map { file in
            RemoteVersion(
                id: "cf:\(modID):\(file.id)",
                title: file.displayName.isEmpty ? file.fileName : file.displayName,
                subtitle: file.gameVersions.prefix(4).joined(separator: ", "),
                sizeLabel: String(format: "%.1f MB", file.fileLength / 1_048_576),
                fileName: file.fileName,
                directURL: file.downloadUrl.flatMap { URL(string: $0) },
                projectID: modID,
                fileID: String(file.id)
            )
        }
    }

    /// 作者关闭了第三方分发时 downloadUrl 为 null，要单独请求一次 download-url
    static func resolveDownload(modID: String, fileID: String, key: String) async throws -> URL {
        let url = base.appendingPathComponent("mods/\(modID)/files/\(fileID)/download-url")
        let envelope = try await HTTPClient.shared.fetchJSON(StringEnvelope.self, from: url, headers: headers(key))
        guard let resolved = URL(string: envelope.data) else {
            throw LauncherError.malformed("CurseForge download-url")
        }
        return resolved
    }

    private static func modLoaderType(_ loader: LoaderKind) -> Int? {
        switch loader {
        case .vanilla: return nil
        case .fabric: return 4
        }
    }
}

// MARK: - 统一入口

enum RemoteCatalog {
    static func search(source: CatalogSource, kind: ResourceKind, query: String, page: Int, key: String?, gameVersion: String?) async throws -> [RemoteItem] {
        switch source {
        case .modrinth:
            return try await ModrinthAPI.search(kind: kind, query: query, page: page)
        case .curseforge:
            guard let key = key else {
                throw LauncherError.key("CurseForge 需要 API Key，在下载页填一次就行")
            }
            return try await CurseForgeAPI.search(kind: kind, query: query, page: page, key: key, gameVersion: gameVersion)
        }
    }

    static func versions(item: RemoteItem, kind: ResourceKind, gameVersion: String?, loader: LoaderKind, key: String?) async throws -> [RemoteVersion] {
        switch item.source {
        case .modrinth:
            return try await ModrinthAPI.versions(projectID: item.projectID, gameVersion: gameVersion, loader: loader, kind: kind)
        case .curseforge:
            guard let key = key else {
                throw LauncherError.key("CurseForge 需要 API Key")
            }
            return try await CurseForgeAPI.versions(modID: item.projectID, kind: kind, gameVersion: gameVersion, loader: loader, key: key)
        }
    }

    static func destination(fileName: String, kind: ResourceKind, instance: GameInstance, paths: RuntimePaths) -> URL {
        paths.instanceDirectory(instance)
            .appendingPathComponent(kind.directory, isDirectory: true)
            .appendingPathComponent(fileName)
    }

    static func isInstalled(fileName: String, kind: ResourceKind, instance: GameInstance, paths: RuntimePaths) -> Bool {
        FileManager.default.fileExists(atPath: destination(fileName: fileName, kind: kind, instance: instance, paths: paths).path)
    }

    static func install(item: RemoteItem, version: RemoteVersion, kind: ResourceKind, instance: GameInstance, paths: RuntimePaths, key: String?) async throws -> URL {
        let url: URL
        if let direct = version.directURL {
            url = direct
        } else if item.source == .curseforge, let key = key {
            url = try await CurseForgeAPI.resolveDownload(modID: version.projectID, fileID: version.fileID, key: key)
        } else {
            throw LauncherError.malformed("没有可用的下载链接（\(version.fileName)）")
        }

        if kind == .world {
            let temporary = FileManager.default.temporaryDirectory
                .appendingPathComponent("pc-world-\(UUID().uuidString).zip")
            try await HTTPClient.shared.download(url, to: temporary)
            defer { try? FileManager.default.removeItem(at: temporary) }
            return try WorldInstaller.install(archive: temporary, name: version.title, instance: instance, paths: paths)
        }

        let target = destination(fileName: version.fileName, kind: kind, instance: instance, paths: paths)
        try await HTTPClient.shared.download(url, to: target)
        let attributes = (try? FileManager.default.attributesOfItem(atPath: target.path)) ?? [:]
        let size = (attributes[.size] as? NSNumber)?.intValue ?? 0
        guard size > 0 else {
            throw LauncherError.missing(version.fileName)
        }
        return target
    }
}
