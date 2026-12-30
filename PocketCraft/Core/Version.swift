import Foundation
import Compression

// MARK: - 目录结构

struct RuntimePaths {
    let root: URL

    var versions: URL { root.appendingPathComponent("versions", isDirectory: true) }
    var libraries: URL { root.appendingPathComponent("libraries", isDirectory: true) }
    var assets: URL { root.appendingPathComponent("assets", isDirectory: true) }
    var instances: URL { root.appendingPathComponent("instances", isDirectory: true) }
    var runtimes: URL { root.appendingPathComponent("runtimes", isDirectory: true) }

    func instanceDirectory(_ instance: GameInstance) -> URL {
        instances.appendingPathComponent(instance.id.uuidString, isDirectory: true)
    }

    func versionDirectory(_ versionID: String) -> URL {
        versions.appendingPathComponent(versionID, isDirectory: true)
    }

    func versionJSON(_ versionID: String) -> URL {
        versionDirectory(versionID).appendingPathComponent("\(versionID).json")
    }
}

// MARK: - 解析结果

struct ResolvedVersion {
    let versionID: String
    let mainClass: String
    let assetIndexID: String
    let assetIndex: AssetIndex?
    let client: Artifact?
    let libraries: [Library]
    let gameArguments: [AnyArgument]
    let jvmArguments: [AnyArgument]
    let legacyArguments: String?
    let javaMajor: Int
}

// MARK: - Fabric 元数据

struct FabricLoaderEntry: Decodable {
    struct Loader: Decodable {
        let version: String
        let stable: Bool?
    }

    let loader: Loader
}

enum FabricAPI {
    static func loaderVersions() async throws -> [String] {
        let entries = try await HTTPClient.shared.fetchJSON([FabricLoaderEntry].self, from: Endpoint.fabricLoaderList)
        let stable = entries.filter { $0.loader.stable == true }.map { $0.loader.version }
        if !stable.isEmpty { return stable }
        return entries.map { $0.loader.version }
    }
}

// MARK: - 版本解析

enum VersionResolver {
    /// iOS 上没有独立的 "ios" 平台标识，运行时按 macOS + arm64 的规则挑选库。
    static func platformAllows(_ rule: Ruleset.Rule) -> Bool {
        guard let os = rule.os else { return true }
        if let name = os.name, !name.isEmpty, name != "osx", name != "macos" { return false }
        if let arch = os.arch, !arch.isEmpty, arch != "arm64", arch != "aarch64" { return false }
        return true
    }

    static func allowed(_ rules: [Ruleset.Rule]?) -> Bool {
        guard let rules = rules, !rules.isEmpty else { return true }
        var verdict = false
        for rule in rules where platformAllows(rule) {
            verdict = (rule.action == "allow")
        }
        return verdict
    }

    static func resolve(
        instance: GameInstance,
        paths: RuntimePaths,
        manifest: VersionManifest?,
        step: @escaping (String) -> Void
    ) async throws -> ResolvedVersion {
        let remoteURL = manifest?.versions.first(where: { $0.id == instance.versionID }).flatMap { URL(string: $0.url) }
        step("读取 \(instance.versionID) 版本元数据")
        let parent = try await loadVersion(id: instance.versionID, remoteURL: remoteURL, paths: paths)

        var child: VersionDetail?
        if instance.loader == .fabric, let loaderVersion = instance.loaderVersion, !loaderVersion.isEmpty {
            step("获取 Fabric \(loaderVersion) 配置")
            child = try await loadFabricProfile(gameVersion: instance.versionID, loaderVersion: loaderVersion, paths: paths)
        }
        return merge(parent: parent, child: child, fallbackID: instance.versionID)
    }

    static func loadVersion(id: String, remoteURL: URL?, paths: RuntimePaths) async throws -> VersionDetail {
        let local = paths.versionJSON(id)
        if FileManager.default.fileExists(atPath: local.path),
           let data = try? Data(contentsOf: local),
           let detail = try? JSONDecoder().decode(VersionDetail.self, from: data) {
            return detail
        }
        guard let url = remoteURL else {
            throw LauncherError.missing("\(id).json 的下载地址")
        }
        let data = try await HTTPClient.shared.fetch(url)
        guard let detail = try? JSONDecoder().decode(VersionDetail.self, from: data) else {
            throw LauncherError.malformed("\(id).json")
        }
        try FileManager.default.createDirectory(at: paths.versionDirectory(id), withIntermediateDirectories: true, attributes: nil)
        try data.write(to: local, options: .atomic)
        return detail
    }

    static func loadFabricProfile(gameVersion: String, loaderVersion: String, paths: RuntimePaths) async throws -> VersionDetail {
        guard let url = URL(string: "\(Endpoint.fabricProfile)/\(gameVersion)/\(loaderVersion)/profile/json") else {
            throw LauncherError.malformed("Fabric profile 地址")
        }
        let data = try await HTTPClient.shared.fetch(url)
        guard let detail = try? JSONDecoder().decode(VersionDetail.self, from: data) else {
            throw LauncherError.malformed("Fabric profile")
        }
        let local = paths.versionJSON(detail.id)
        if !FileManager.default.fileExists(atPath: local.path) {
            try FileManager.default.createDirectory(at: local.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: nil)
            try data.write(to: local, options: .atomic)
        }
        return detail
    }

    static func merge(parent: VersionDetail, child: VersionDetail?, fallbackID: String) -> ResolvedVersion {
        let mainClass = child?.mainClass ?? parent.mainClass ?? "net.minecraft.client.main.Main"

        var libraries: [Library] = []
        var seen = Set<String>()
        for library in (child?.libraries ?? []) + (parent.libraries ?? []) {
            if seen.insert(library.name).inserted {
                libraries.append(library)
            }
        }

        let gameArguments = (parent.arguments?.game ?? []) + (child?.arguments?.game ?? [])
        let jvmArguments = (parent.arguments?.jvm ?? []) + (child?.arguments?.jvm ?? [])
        let assetIndexID = parent.assetIndex?.id ?? parent.assets ?? "legacy"

        return ResolvedVersion(
            versionID: child?.id ?? fallbackID,
            mainClass: mainClass,
            assetIndexID: assetIndexID,
            assetIndex: parent.assetIndex,
            client: parent.downloads?["client"],
            libraries: libraries,
            gameArguments: gameArguments,
            jvmArguments: jvmArguments,
            legacyArguments: parent.minecraftArguments,
            javaMajor: child?.javaVersion?.majorVersion ?? parent.javaVersion?.majorVersion ?? 17
        )
    }
}

// MARK: - 下载任务

struct DownloadTask {
    let url: URL
    let destination: URL
    let sha1: String?
    let label: String
}

// MARK: - 安装器

final class Installer {
    private let paths: RuntimePaths

    init(paths: RuntimePaths) {
        self.paths = paths
    }

    func install(
        instance: GameInstance,
        resolved: ResolvedVersion,
        progress: @escaping (String, Double) -> Void
    ) async throws {
        let manager = FileManager.default
        let versionDir = paths.versionDirectory(resolved.versionID)
        let nativesDir = versionDir.appendingPathComponent("natives", isDirectory: true)

        let directories = [
            versionDir,
            nativesDir,
            paths.libraries,
            paths.assets.appendingPathComponent("indexes", isDirectory: true),
            paths.assets.appendingPathComponent("objects", isDirectory: true),
            paths.instanceDirectory(instance)
        ]
        for directory in directories {
            try manager.createDirectory(at: directory, withIntermediateDirectories: true, attributes: nil)
        }

        // 1. 客户端 jar
        var tasks: [DownloadTask] = []
        if let client = resolved.client, let url = URL(string: client.url) {
            tasks.append(DownloadTask(
                url: url,
                destination: versionDir.appendingPathComponent("\(resolved.versionID).jar"),
                sha1: client.sha1,
                label: "客户端 jar"
            ))
        }

        // 2. 依赖库与本地库
        var nativeArchives: [DownloadTask] = []
        for library in resolved.libraries where VersionResolver.allowed(library.rules) {
            if let artifact = library.downloads?.artifact, let url = URL(string: artifact.url) {
                let relative = artifact.path ?? MavenPath.path(for: library.name)
                tasks.append(DownloadTask(
                    url: url,
                    destination: paths.libraries.appendingPathComponent(relative),
                    sha1: artifact.sha1,
                    label: relative
                ))
            }
            if let natives = library.natives,
               let classifier = natives["osx"] ?? natives["macos"],
               let archive = library.downloads?.classifiers?[classifier],
               let url = URL(string: archive.url) {
                let name = archive.path ?? "\(library.name.replacingOccurrences(of: ":", with: "-"))-\(classifier).jar"
                nativeArchives.append(DownloadTask(
                    url: url,
                    destination: paths.libraries.appendingPathComponent("natives-cache/\(name)"),
                    sha1: archive.sha1,
                    label: name
                ))
            }
        }
        tasks.append(contentsOf: nativeArchives)

        progress("下载依赖（\(tasks.count) 个文件）", 0)
        try await Installer.run(tasks) { label, value in progress(label, value * 0.85) }

        if !nativeArchives.isEmpty {
            progress("解包本地库", 0.86)
            for archive in nativeArchives {
                _ = try? MiniZip.extract(archive.destination, into: nativesDir, extensions: ["dylib", "jnilib"])
            }
        }

        // 3. 资源文件
        if let index = resolved.assetIndex, let url = URL(string: index.url) {
            let indexFile = paths.assets.appendingPathComponent("indexes/\(resolved.assetIndexID).json")
            progress("下载资源索引", 0.88)
            try await HTTPClient.shared.download(url, to: indexFile)

            if let data = try? Data(contentsOf: indexFile),
               let parsed = try? JSONDecoder().decode(AssetIndexFile.self, from: data) {
                var assetTasks: [DownloadTask] = []
                for object in parsed.objects.values {
                    let prefix = String(object.hash.prefix(2))
                    guard let assetURL = URL(string: "\(Endpoint.resources)/\(prefix)/\(object.hash)") else { continue }
                    assetTasks.append(DownloadTask(
                        url: assetURL,
                        destination: paths.assets.appendingPathComponent("objects/\(prefix)/\(object.hash)"),
                        sha1: object.hash,
                        label: "资源"
                    ))
                }
                progress("下载资源（\(assetTasks.count) 个文件）", 0.9)
                try await Installer.run(assetTasks) { _, value in progress("下载资源", 0.9 + value * 0.09) }
            }
        }

        progress("写入安装记录", 1.0)
        let record = InstallRecord(
            versionID: resolved.versionID,
            mainClass: resolved.mainClass,
            libraryCount: resolved.libraries.count,
            installedAt: Date()
        )
        if let data = try? JSONEncoder().encode(record) {
            try? data.write(to: versionDir.appendingPathComponent("pocketcraft.json"), options: .atomic)
        }
        progress("安装完成", 1.0)
    }

    static func run(_ tasks: [DownloadTask], onProgress: @escaping (String, Double) -> Void) async throws {
        guard !tasks.isEmpty else { return }
        let total = Double(tasks.count)
        var completed = 0.0

        try await withThrowingTaskGroup(of: Void.self) { group in
            var cursor = 0
            let limit = 4
            while cursor < tasks.count && cursor < limit {
                let task = tasks[cursor]
                group.addTask { try await Installer.perform(task) }
                cursor += 1
            }
            while (try await group.next()) != nil {
                completed += 1
                onProgress(tasks[min(cursor, tasks.count - 1)].label, completed / total)
                if cursor < tasks.count {
                    let task = tasks[cursor]
                    group.addTask { try await Installer.perform(task) }
                    cursor += 1
                }
            }
        }
    }

    static func perform(_ task: DownloadTask) async throws {
        let manager = FileManager.default
        if manager.fileExists(atPath: task.destination.path), Digest.matches(file: task.destination, sha1: task.sha1) {
            return
        }
        try await HTTPClient.shared.download(task.url, to: task.destination)
        if !Digest.matches(file: task.destination, sha1: task.sha1) {
            throw LauncherError.malformed("校验失败：\(task.label)")
        }
    }
}

// MARK: - 极简 zip 解包（只处理依赖库里的 dylib/jnilib）

enum MiniZip {
    static func extract(_ archive: URL, into directory: URL, extensions allowed: Set<String>) throws -> [String] {
        let manager = FileManager.default
        try manager.createDirectory(at: directory, withIntermediateDirectories: true, attributes: nil)
        let data = try Data(contentsOf: archive)
        var offset = 0
        var written: [String] = []

        while offset + 30 <= data.count {
            guard zipValue(data, offset, width: 4) == 0x04034b50 else { break }
            let method = Int(zipValue(data, offset + 8, width: 2))
            let compressedSize = Int(zipValue(data, offset + 18, width: 4))
            let uncompressedSize = Int(zipValue(data, offset + 22, width: 4))
            let nameLength = Int(zipValue(data, offset + 26, width: 2))
            let extraLength = Int(zipValue(data, offset + 28, width: 2))

            let nameStart = offset + 30
            guard nameStart + nameLength <= data.count else { break }
            let name = String(decoding: data.subdata(in: nameStart..<(nameStart + nameLength)), as: UTF8.self)
            let dataStart = nameStart + nameLength + extraLength
            guard dataStart + compressedSize <= data.count else { break }

            if !name.hasSuffix("/") {
                let fileExtension = (name as NSString).pathExtension.lowercased()
                let baseName = (name as NSString).lastPathComponent
                if allowed.contains(fileExtension), !baseName.isEmpty {
                    let payload = data.subdata(in: dataStart..<(dataStart + compressedSize))
                    let target = directory.appendingPathComponent(baseName)
                    if method == 0 {
                        try payload.write(to: target, options: .atomic)
                        written.append(baseName)
                    } else if method == 8, uncompressedSize > 0 {
                        if let inflated = inflate(payload, expectedSize: uncompressedSize) {
                            try inflated.write(to: target, options: .atomic)
                            written.append(baseName)
                        }
                    }
                }
            }
            offset = dataStart + compressedSize
        }
        return written
    }

    private static func zipValue(_ data: Data, _ offset: Int, width: Int) -> UInt32 {
        var value: UInt32 = 0
        for index in 0..<width {
            let byte = UInt32(data[offset + index])
            value |= byte << (8 * UInt32(index))
        }
        return value
    }

    private static func inflate(_ payload: Data, expectedSize: Int) -> Data? {
        var output = Data(count: expectedSize)
        let produced = output.withUnsafeMutableBytes { destination -> Int in
            payload.withUnsafeBytes { source -> Int in
                guard let destinationPointer = destination.bindMemory(to: UInt8.self).baseAddress,
                      let sourcePointer = source.bindMemory(to: UInt8.self).baseAddress else {
                    return 0
                }
                return compression_decode_buffer(
                    destinationPointer,
                    expectedSize,
                    sourcePointer,
                    payload.count,
                    nil,
                    COMPRESSION_ZLIB
                )
            }
        }
        guard produced > 0 else { return nil }
        if produced < output.count {
            output.removeSubrange(produced..<output.count)
        }
        return output
    }
}
