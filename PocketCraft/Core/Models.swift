import Foundation

// MARK: - 加载器

enum LoaderKind: String, Codable, CaseIterable, Identifiable {
    case vanilla
    case fabric

    var id: String { rawValue }

    var title: String {
        switch self {
        case .vanilla: return "Vanilla"
        case .fabric: return "Fabric"
        }
    }
}

// MARK: - 实例

struct GameInstance: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var name: String
    var versionID: String
    var loader: LoaderKind = .vanilla
    var loaderVersion: String?
    var memoryMB: Int = 2048
    var createdAt: Date = Date()
    var installedAt: Date?
    var lastPlayedAt: Date?

    var versionLabel: String {
        if loader == .vanilla { return versionID }
        if let loaderVersion = loaderVersion, !loaderVersion.isEmpty {
            return "\(versionID) · \(loader.title) \(loaderVersion)"
        }
        return "\(versionID) · \(loader.title)"
    }
}

enum InstancePhase: Equatable {
    case idle
    case working(String, Double)
    case starting
    case running
    case failed(String)

    var isBusy: Bool {
        switch self {
        case .working, .starting, .running: return true
        case .idle, .failed: return false
        }
    }

    var shortLabel: String {
        switch self {
        case .idle: return "空闲"
        case .working: return "处理中"
        case .starting: return "启动中"
        case .running: return "运行中"
        case .failed: return "出错"
        }
    }

    var isFailure: Bool {
        if case .failed = self { return true }
        return false
    }
}

// MARK: - 账号

struct PlayerAccount: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var username: String
    var uuid: String
    var createdAt: Date = Date()

    static func offline(named username: String) -> PlayerAccount {
        PlayerAccount(username: username, uuid: UUID().uuidString.lowercased())
    }

    var shortUUID: String {
        String(uuid.replacingOccurrences(of: "-", with: "").prefix(8))
    }
}

// MARK: - Mojang 版本清单

struct VersionManifest: Decodable {
    struct Latest: Decodable {
        let release: String
        let snapshot: String
    }

    struct Entry: Decodable, Identifiable {
        let id: String
        let type: String
        let url: String
        let releaseTime: String

        var isRelease: Bool { type == "release" }
    }

    let latest: Latest
    let versions: [Entry]
}

// MARK: - 版本 JSON

struct Ruleset {
    struct Rule: Decodable {
        struct OperatingSystem: Decodable {
            let name: String?
            let arch: String?
        }

        let action: String
        let os: OperatingSystem?
    }
}

struct AnyArgument: Decodable {
    let rules: [Ruleset.Rule]?
    let values: [String]

    private enum CodingKeys: String, CodingKey {
        case rules
        case value
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        rules = try container.decodeIfPresent([Ruleset.Rule].self, forKey: .rules)
        if let single = try? container.decode(String.self, forKey: .value) {
            values = [single]
        } else if let many = try? container.decode([String].self, forKey: .value) {
            values = many
        } else {
            values = []
        }
    }
}

struct Artifact: Decodable {
    let path: String?
    let sha1: String?
    let size: Int?
    let url: String
}

struct Library: Decodable {
    struct Downloads: Decodable {
        let artifact: Artifact?
        let classifiers: [String: Artifact]?
    }

    struct Extract: Decodable {
        let exclude: [String]?
    }

    let name: String
    let downloads: Downloads?
    let natives: [String: String]?
    let rules: [Ruleset.Rule]?
    let extract: Extract?
}

struct VersionDetail: Decodable {
    struct Arguments: Decodable {
        let game: [AnyArgument]?
        let jvm: [AnyArgument]?
    }

    struct JavaVersion: Decodable {
        let component: String?
        let majorVersion: Int?
    }

    let id: String
    let type: String?
    let mainClass: String?
    let inheritsFrom: String?
    let assets: String?
    let assetIndex: AssetIndex?
    let downloads: [String: Artifact]?
    let libraries: [Library]?
    let arguments: Arguments?
    let minecraftArguments: String?
    let javaVersion: JavaVersion?
}

struct AssetIndex: Decodable {
    let id: String
    let url: String
    let sha1: String?
    let size: Int?
    let totalSize: Int?
}

struct AssetIndexFile: Decodable {
    struct Object: Decodable {
        let hash: String
        let size: Int
    }

    let objects: [String: Object]
}

struct InstallRecord: Codable {
    let versionID: String
    let mainClass: String
    let libraryCount: Int
    let installedAt: Date
}

// MARK: - Maven 坐标

enum MavenPath {
    static func path(for coordinate: String) -> String {
        let parts = coordinate.split(separator: ":").map(String.init)
        guard parts.count >= 3 else {
            return coordinate.replacingOccurrences(of: ".", with: "/") + ".jar"
        }
        let group = parts[0].replacingOccurrences(of: ".", with: "/")
        let artifact = parts[1]
        let version = parts[2]
        return "\(group)/\(artifact)/\(version)/\(artifact)-\(version).jar"
    }
}
